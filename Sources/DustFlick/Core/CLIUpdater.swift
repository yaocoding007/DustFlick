import Foundation

struct CLIUpdateInfo: Sendable {
    let latestTag: String
    let latestVersion: String
    let releaseNotes: String
    let releaseURL: URL
    let isUpdateAvailable: Bool
}

/// Handles checking for and installing the latest tw93/Mole CLI directly into
/// ~/Library/Application Support/DustFlick/cli/ without requiring Homebrew or external tools.
@MainActor
final class CLIUpdater: ObservableObject {
    enum UpdateState: Equatable {
        case idle
        case checking
        case upToDate(version: String)
        case available(tag: String, version: String, notes: String)
        case downloading(progressText: String)
        case installed(version: String)
        case failed(message: String)
    }

    @Published var state: UpdateState = .idle
    @Published var lastCheckedAt: Date?

    private let repo = "tw93/Mole"

    func checkForUpdates(currentVersion: String) async {
        state = .checking
        do {
            let info = try await fetchLatestRelease(currentVersion: currentVersion)
            lastCheckedAt = Date()
            if info.isUpdateAvailable {
                state = .available(tag: info.latestTag, version: info.latestVersion, notes: info.releaseNotes)
            } else {
                state = .upToDate(version: info.latestVersion)
            }
        } catch {
            state = .failed(message: error.localizedDescription)
        }
    }

    func installLatest(tag: String, cliManager: CLIManager) async {
        let normalizedVer = CLIManager.normalizeVersion(tag)
        state = .downloading(progressText: "正在下载 Mole CLI \(tag) 核心脚本...")

        do {
            let arch = Self.currentArch()
            let fm = FileManager.default
            let tmpRoot = fm.temporaryDirectory.appendingPathComponent("MoleUpdate-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: tmpRoot) }

            // 1) Download source tarball
            let sourceURL = URL(string: "https://github.com/\(repo)/archive/refs/tags/\(tag).tar.gz")!
            let (sourceTarURL, sourceResp) = try await URLSession.shared.download(from: sourceURL)
            guard let http = sourceResp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw NSError(domain: "CLIUpdater", code: 1, userInfo: [NSLocalizedDescriptionKey: "下载源码归档失败"])
            }
            let localSrcTar = tmpRoot.appendingPathComponent("source.tar.gz")
            try fm.moveItem(at: sourceTarURL, to: localSrcTar)

            let srcExtractDir = tmpRoot.appendingPathComponent("src", isDirectory: true)
            try fm.createDirectory(at: srcExtractDir, withIntermediateDirectories: true)
            try await runProcess("/usr/bin/tar", args: ["-xzf", localSrcTar.path, "-C", srcExtractDir.path, "--strip-components=1"])

            // 2) Prepare staged CLI directory
            let stageDir = tmpRoot.appendingPathComponent("staged", isDirectory: true)
            let stageBin = stageDir.appendingPathComponent("bin", isDirectory: true)
            let stageLib = stageDir.appendingPathComponent("lib", isDirectory: true)
            try fm.createDirectory(at: stageBin, withIntermediateDirectories: true)
            try fm.createDirectory(at: stageLib, withIntermediateDirectories: true)

            let srcMole = srcExtractDir.appendingPathComponent("mole")
            let dstMole = stageDir.appendingPathComponent("mole")
            try fm.copyItem(at: srcMole, to: dstMole)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dstMole.path)
            try fm.createSymbolicLink(atPath: stageDir.appendingPathComponent("mo").path, withDestinationPath: "mole")

            for sub in ["bin", "lib"] {
                let s = srcExtractDir.appendingPathComponent(sub)
                let d = stageDir.appendingPathComponent(sub)
                if fm.fileExists(atPath: s.path) {
                    let items = try fm.contentsOfDirectory(atPath: s.path)
                    for item in items {
                        let dstItem = d.appendingPathComponent(item)
                        if fm.fileExists(atPath: dstItem.path) { try fm.removeItem(at: dstItem) }
                        try fm.copyItem(at: s.appendingPathComponent(item), to: dstItem)
                    }
                }
            }

            // 3) Download prebuilt Go binaries (analyze-go & status-go)
            state = .downloading(progressText: "正在下载 Darwin \(arch) 加速二进制...")
            let binsTarURL = URL(string: "https://github.com/\(repo)/releases/download/\(tag)/binaries-darwin-\(arch).tar.gz")!
            if let (dlURL, resp) = try? await URLSession.shared.download(from: binsTarURL),
               let httpResp = resp as? HTTPURLResponse, (200...299).contains(httpResp.statusCode) {
                let localBinTar = tmpRoot.appendingPathComponent("binaries.tar.gz")
                try fm.moveItem(at: dlURL, to: localBinTar)
                let binExtractDir = tmpRoot.appendingPathComponent("bins", isDirectory: true)
                try fm.createDirectory(at: binExtractDir, withIntermediateDirectories: true)
                try await runProcess("/usr/bin/tar", args: ["-xzf", localBinTar.path, "-C", binExtractDir.path])

                Self.copyMatchingBinary(in: binExtractDir, candidates: ["analyze-darwin-\(arch)", "analyze-go", "analyze"], to: stageBin.appendingPathComponent("analyze-go"))
                Self.copyMatchingBinary(in: binExtractDir, candidates: ["status-darwin-\(arch)", "status-go", "status"], to: stageBin.appendingPathComponent("status-go"))
            } else {
                // Fallback: individual binaries
                try? await downloadSingleBinary(
                    url: URL(string: "https://github.com/\(repo)/releases/download/\(tag)/analyze-darwin-\(arch)")!,
                    destination: stageBin.appendingPathComponent("analyze-go")
                )
                try? await downloadSingleBinary(
                    url: URL(string: "https://github.com/\(repo)/releases/download/\(tag)/status-darwin-\(arch)")!,
                    destination: stageBin.appendingPathComponent("status-go")
                )
            }

            // Ensure all bin files are executable
            if let binItems = try? fm.contentsOfDirectory(atPath: stageBin.path) {
                for item in binItems {
                    let p = stageBin.appendingPathComponent(item).path
                    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p)
                }
            }

            // Write version marker
            try tag.write(to: stageDir.appendingPathComponent(".bundled_version"), atomically: true, encoding: .utf8)

            // 4) Verify staged CLI runs `--version` cleanly
            state = .downloading(progressText: "正在校验新版本完整性...")
            try await runProcess(dstMole.path, args: ["--version"])

            // 5) Atomically install into ~/Library/Application Support/DustFlick/cli/
            let cliRoot = CLIManager.appSupportCLIURL
            try fm.createDirectory(at: cliRoot, withIntermediateDirectories: true)

            let versionDir = cliRoot.appendingPathComponent(tag, isDirectory: true)
            if fm.fileExists(atPath: versionDir.path) {
                try fm.removeItem(at: versionDir)
            }
            try fm.moveItem(at: stageDir, to: versionDir)

            let currentLink = CLIManager.updatedCurrentDir
            if fm.fileExists(atPath: currentLink.path) || (try? fm.attributesOfItem(atPath: currentLink.path)) != nil {
                try? fm.removeItem(at: currentLink)
            }
            try fm.createSymbolicLink(at: currentLink, withDestinationURL: versionDir)

            cliManager.refreshCLIResolution()
            await cliManager.probeExactVersion()
            state = .installed(version: normalizedVer)
        } catch {
            state = .failed(message: "更新失败：\(error.localizedDescription)")
        }
    }

    func rollbackToBundled(cliManager: CLIManager) {
        let fm = FileManager.default
        try? fm.removeItem(at: CLIManager.updatedCurrentDir)
        cliManager.refreshCLIResolution()
        state = .idle
    }

    // MARK: - Rate-Limit-Proof Version Resolution

    private func fetchLatestRelease(currentVersion: String) async throws -> CLIUpdateInfo {
        // Strategy 1: GitHub Releases REST API (gets rich release notes if not rate-limited)
        var apiReq = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        apiReq.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        apiReq.setValue("DustFlick/\(version)", forHTTPHeaderField: "User-Agent")
        apiReq.timeoutInterval = 10

        if let (data, resp) = try? await URLSession.shared.data(for: apiReq),
           let http = resp as? HTTPURLResponse, http.statusCode == 200,
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let tag = obj["tag_name"] as? String {
            let ver = CLIManager.normalizeVersion(tag)
            let notes = (obj["body"] as? String) ?? ""
            let html = (obj["html_url"] as? String).flatMap(URL.init(string:)) ?? URL(string: "https://github.com/\(repo)/releases/tag/\(tag)")!
            return CLIUpdateInfo(
                latestTag: tag,
                latestVersion: ver,
                releaseNotes: notes,
                releaseURL: html,
                isUpdateAvailable: Self.isVersion(ver, newerThan: currentVersion)
            )
        }

        // Strategy 2: GitHub web redirect (zero API rate limit!)
        var redirectReq = URLRequest(url: URL(string: "https://github.com/\(repo)/releases/latest")!)
        redirectReq.httpMethod = "HEAD"
        redirectReq.timeoutInterval = 10
        if let (_, resp) = try? await URLSession.shared.data(for: redirectReq),
           let finalURL = resp.url,
           let range = finalURL.absoluteString.range(of: "/releases/tag/") {
            let tag = String(finalURL.absoluteString[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !tag.isEmpty {
                let ver = CLIManager.normalizeVersion(tag)
                return CLIUpdateInfo(
                    latestTag: tag,
                    latestVersion: ver,
                    releaseNotes: "来自 GitHub Releases 官方稳定版 \(tag)。",
                    releaseURL: finalURL,
                    isUpdateAvailable: Self.isVersion(ver, newerThan: currentVersion)
                )
            }
        }

        // Strategy 3: Homebrew Formulae JSON fallback
        let brewURL = URL(string: "https://formulae.brew.sh/api/formula/mole.json")!
        let (bData, bResp) = try await URLSession.shared.data(from: brewURL)
        guard let bHttp = bResp as? HTTPURLResponse, bHttp.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: bData) as? [String: Any],
              let versions = json["versions"] as? [String: Any],
              let stable = versions["stable"] as? String else {
            throw NSError(domain: "CLIUpdater", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法连接更新服务器，请检查网络"])
        }
        let tag = "V\(stable)"
        return CLIUpdateInfo(
            latestTag: tag,
            latestVersion: stable,
            releaseNotes: "来自官方稳定通道 \(tag)。",
            releaseURL: URL(string: "https://github.com/\(repo)/releases/tag/\(tag)")!,
            isUpdateAvailable: Self.isVersion(stable, newerThan: currentVersion)
        )
    }

    static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let a = normalizeVersionParts(candidate)
        let b = normalizeVersionParts(current)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }

    private static func normalizeVersionParts(_ raw: String) -> [Int] {
        CLIManager.normalizeVersion(raw)
            .split(separator: ".")
            .map { Int($0.filter(\.isNumber)) ?? 0 }
    }

    private static func currentArch() -> String {
        #if arch(arm64)
        return "arm64"
        #else
        return "amd64"
        #endif
    }

    private static func copyMatchingBinary(in dir: URL, candidates: [String], to destination: URL) {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return }
        for case let fileURL as URL in enumerator {
            if candidates.contains(fileURL.lastPathComponent) {
                try? fm.removeItem(at: destination)
                try? fm.copyItem(at: fileURL, to: destination)
                try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)
                return
            }
        }
    }

    private func downloadSingleBinary(url: URL, destination: URL) async throws {
        let (tmp, resp) = try await URLSession.shared.download(from: url)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return }
        let fm = FileManager.default
        try? fm.removeItem(at: destination)
        try fm.moveItem(at: tmp, to: destination)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)
    }

    private func runProcess(_ path: String, args: [String]) async throws {
        try await Task.detached(priority: .userInitiated) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            if p.terminationStatus != 0 {
                throw NSError(domain: "CLIUpdater", code: Int(p.terminationStatus), userInfo: [
                    NSLocalizedDescriptionKey: "命令 \(URL(fileURLWithPath: path).lastPathComponent) 执行失败（退出码 \(p.terminationStatus)）"
                ])
            }
        }.value
    }
}
