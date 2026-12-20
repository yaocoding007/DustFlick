import Foundation
import AppKit

/// Fast native macOS filesystem helpers that give instant interactive UI
/// for App Uninstaller, Developer Purge, Installer Cleanup, and Universal Slimming.
enum NativeScanner {

    // MARK: - Reveal & Trash Helpers

    @MainActor
    static func revealInFinder(_ path: String) {
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Protects the running ClaySweep.app bundle (its ancestors and descendants) and
    /// ClaySweep's managed CLI storage from ever being scanned or trashed.
    static func isProtectedSelfPath(_ path: String) -> Bool {
        let target = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
        let appBundle = Bundle.main.bundleURL.standardizedFileURL.resolvingSymlinksInPath().path
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ClaySweep").standardizedFileURL.resolvingSymlinksInPath().path ?? ""

        // Target is an ancestor of (or inside) the currently running app bundle
        if appBundle == target || appBundle.hasPrefix(target + "/") || target.hasPrefix(appBundle + "/") {
            return true
        }
        // Target is an ancestor of (or inside) ~/Library/Application Support/ClaySweep
        if !appSupport.isEmpty && (appSupport == target || appSupport.hasPrefix(target + "/") || target.hasPrefix(appSupport + "/")) {
            return true
        }
        return false
    }

    static func moveToTrash(_ path: String) throws {
        if isProtectedSelfPath(path) {
            throw NSError(domain: "MoleSafety", code: 403, userInfo: [
                NSLocalizedDescriptionKey: "已自动阻止删除正在运行的 ClaySweep 应用或核心组件所在目录：\(path)"
            ])
        }
        let url = URL(fileURLWithPath: path)
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    static func directorySize(at url: URL, maxDepth: Int = 10) -> UInt64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
            return UInt64(values?.totalFileAllocatedSize ?? values?.fileSize ?? 0)
        }

        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: UInt64 = 0
        for case let fileURL as URL in enumerator {
            if enumerator.level > maxDepth || ScanScope.privateName(fileURL.lastPathComponent) {
                enumerator.skipDescendants()
                continue
            }
            guard let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey]),
                  vals.isRegularFile == true, vals.isSymbolicLink != true else { continue }
            total += UInt64(vals.totalFileAllocatedSize ?? vals.fileSize ?? 0)
        }
        return total
    }

    // MARK: - Installed Applications + Remnants Discovery

    static func scanInstalledApps() async -> [InstalledAppInfo] {
        await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let home = fm.homeDirectoryForCurrentUser.path
            let appDirs = [
                URL(fileURLWithPath: "/Applications"),
                URL(fileURLWithPath: "\(home)/Applications")
            ]

            var results: [InstalledAppInfo] = []
            for dir in appDirs {
                guard let contents = try? fm.contentsOfDirectory(
                    at: dir,
                    includingPropertiesForKeys: [.contentModificationDateKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }

                for url in contents where url.pathExtension == "app" {
                    let bundle = Bundle(url: url)
                    let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                        ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                        ?? url.deletingPathExtension().lastPathComponent
                    let bundleID = bundle?.bundleIdentifier ?? ""
                    let version = (bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "—"
                    let modDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    let appSize = directorySize(at: url, maxDepth: 6)

                    results.append(InstalledAppInfo(
                        name: name,
                        bundleID: bundleID,
                        version: version,
                        bundlePath: url.path,
                        appSize: appSize,
                        lastModified: modDate,
                        remnants: []
                    ))
                }
            }
            return results.sorted { $0.appSize > $1.appSize }
        }.value
    }

    static func findRemnants(for app: InstalledAppInfo) async -> [AppRemnant] {
        await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let lib = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library")
            let nameLower = app.name.lowercased()
            let bundleLower = app.bundleID.lowercased()
            let bundleParts = bundleLower.split(separator: ".").map(String.init)
            let shortToken = bundleParts.last ?? nameLower

            let locations: [(String, String)] = [
                ("Application Support", "应用支持数据"),
                ("Caches", "应用缓存"),
                ("Preferences", "偏好设置"),
                ("Containers", "沙盒容器"),
                ("Group Containers", "共享容器"),
                ("Saved Application State", "窗口状态"),
                ("Logs", "日志文件"),
                ("WebKit", "WebKit 缓存"),
                ("HTTPStorages", "网络存储"),
                ("LaunchAgents", "启动代理")
            ]

            var remnants: [AppRemnant] = []
            var seen = Set<String>()

            for (sub, label) in locations {
                let dir = lib.appendingPathComponent(sub)
                guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: []) else { continue }
                for entry in entries {
                    let entryName = entry.lastPathComponent.lowercased()
                    let matchesBundle = !bundleLower.isEmpty && entryName.contains(bundleLower)
                    let matchesName = nameLower.count >= 3 && (entryName == nameLower || entryName == "\(nameLower).plist" || entryName.hasPrefix("\(nameLower)."))
                    let matchesShort = shortToken.count >= 5 && entryName == shortToken

                    if matchesBundle || matchesName || matchesShort {
                        guard !ScanScope.privateName(entryName), (try? entry.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == false else { continue }
                        guard !seen.contains(entry.path) else { continue }
                        seen.insert(entry.path)
                        let size = directorySize(at: entry, maxDepth: 5)
                        remnants.append(AppRemnant(kind: label, path: entry.path, size: size,
                                                    isSelected: sub == "Caches" && !bundleLower.isEmpty && entryName == bundleLower))
                    }
                }
            }

            return remnants.sorted { $0.size > $1.size }
        }.value
    }

    // MARK: - Developer Artifacts Scanner (`mo purge` companion)

    static let purgeTargetNames: [String: String] = [
        "node_modules": "Node.js",
        "target": "Rust / Cargo",
        "dist": "构建产物",
        ".next": "Next.js",
        ".nuxt": "Nuxt",
        ".build": "SwiftPM",
        "Pods": "CocoaPods",
        ".gradle": "Gradle",
        "build": "构建缓存",
        ".venv": "Python venv",
        "__pycache__": "Python 缓存",
        ".turbo": "Turborepo"
    ]

    static func scanPurgeArtifacts(roots: [String], maxDepth: Int = 4) async -> [PurgeArtifact] {
        await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            var found: [PurgeArtifact] = []
            var seen = Set<String>()

            for root in roots {
                let rootURL = URL(fileURLWithPath: (root as NSString).expandingTildeInPath)
                guard ScanScope.permitsRoot(rootURL), ScanScope.permitsRoot(rootURL.resolvingSymlinksInPath()), fm.fileExists(atPath: rootURL.path),
                      let enumerator = fm.enumerator(
                        at: rootURL,
                        includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                        options: [.skipsPackageDescendants]
                      ) else { continue }

                while let url = enumerator.nextObject() as? URL {
                    let depth = enumerator.level
                    let name = url.lastPathComponent
                    if name == ".git" || name == ".hg" || name == "Library" ||
                        ScanScope.skipChild(name, parent: url.deletingLastPathComponent().path, home: fm.homeDirectoryForCurrentUser.path) {
                        enumerator.skipDescendants()
                        continue
                    }
                    guard let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey]),
                          vals.isDirectory == true else { continue }

                    if let artifactType = purgeTargetNames[name] {
                        enumerator.skipDescendants()
                        // Never purge the running ClaySweep.app or any ancestor directory containing it
                        if isProtectedSelfPath(url.path) { continue }
                        // Verify "build", "target", or "dist" belongs to an actual project directory
                        // and never treat a dist/ folder containing macOS .app bundles as disposable cache
                        if name == "build" || name == "target" || name == "dist" {
                            let parent = url.deletingLastPathComponent()
                            let markers = name == "dist"
                                ? ["package.json", "vite.config.ts", "vite.config.js", "tsconfig.json", "pyproject.toml"]
                                : ["Cargo.toml", "package.json", "pom.xml", "build.gradle", "Package.swift", "CMakeLists.txt"]
                            let isProject = markers.contains { fm.fileExists(atPath: parent.appendingPathComponent($0).path) }
                            if !isProject { continue }
                            if name == "dist",
                               let children = try? fm.contentsOfDirectory(atPath: url.path),
                               children.contains(where: { $0.hasSuffix(".app") || $0.hasSuffix(".dmg") }) {
                                continue
                            }
                        }
                        guard !seen.contains(url.path) else { continue }
                        seen.insert(url.path)
                        let size = directorySize(at: url, maxDepth: 6)
                        guard size >= 1_048_576 else { continue } // >= 1 MB
                        let projectName = url.deletingLastPathComponent().lastPathComponent
                        found.append(PurgeArtifact(
                            projectName: projectName,
                            artifactType: artifactType,
                            path: url.path,
                            size: size,
                            modifiedDate: vals.contentModificationDate ?? Date(),
                            isSelected: false
                        ))
                    } else if depth >= maxDepth {
                        enumerator.skipDescendants()
                    }
                }
            }
            return found.sorted { $0.size > $1.size }
        }.value
    }

    // MARK: - Universal App Architecture Scanner (`mo slim` companion)

    static func scanUniversalApps() async -> [UniversalAppInfo] {
        await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let appsDir = URL(fileURLWithPath: "/Applications")
            guard let contents = try? fm.contentsOfDirectory(at: appsDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                return []
            }
            var result: [UniversalAppInfo] = []
            for url in contents where url.pathExtension == "app" {
                guard let bundle = Bundle(url: url),
                      let execURL = bundle.executableURL,
                      fm.fileExists(atPath: execURL.path) else { continue }

                let archs = probeArchitectures(executablePath: execURL.path)
                if archs.contains("arm64") && archs.contains("x86_64") {
                    let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                        ?? url.deletingPathExtension().lastPathComponent
                    let total = directorySize(at: url, maxDepth: 4)
                    // Typical universal app binary + frameworks save ~35-45%
                    let estSave = UInt64(Double(total) * 0.36)
                    result.append(UniversalAppInfo(
                        name: name,
                        bundlePath: url.path,
                        architectures: archs,
                        totalSize: total,
                        estimatedSavings: estSave,
                        isSelected: false
                    ))
                }
            }
            return result.sorted { $0.estimatedSavings > $1.estimatedSavings }
        }.value
    }

    private static func probeArchitectures(executablePath: String) -> [String] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/lipo")
        p.arguments = ["-archs", executablePath]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let str = String(data: data, encoding: .utf8) ?? ""
            return str.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: " ")
                .map(String.init)
        } catch {
            return []
        }
    }
}
