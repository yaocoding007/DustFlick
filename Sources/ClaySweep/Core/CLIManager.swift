import Foundation
import AppKit

/// Result of a Mole CLI command execution.
struct CLIExecutionResult: Sendable {
    let command: String
    let exitCode: Int32
    let stdout: String
    let stderr: String
    let duration: TimeInterval
}

/// Manages resolution and execution of the bundled (or in-app updated) Mole CLI.
@MainActor
final class CLIManager: ObservableObject {
    @Published private(set) var activeExecutableURL: URL?
    @Published private(set) var activeVersion: String = "检测中..."
    @Published private(set) var bundledVersion: String?
    @Published private(set) var updatedVersion: String?
    @Published private(set) var source: CLISource = .missing
    @Published private(set) var hasStatusBinary: Bool = false
    @Published private(set) var hasAnalyzeBinary: Bool = false

    @Published var isRunningTask: Bool = false
    @Published var currentCommandDisplay: String = ""
    @Published var consoleLogs: [ConsoleLogEntry] = []
    @Published var showConsoleDrawer: Bool = false

    @Published private(set) var runningSection: NavSection?
    private var cancelRequested = false
    private var activeProcess: Process?

    static let appSupportCLIURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("ClaySweep/cli", isDirectory: true)
    }()

    static var updatedCurrentDir: URL {
        appSupportCLIURL.appendingPathComponent("current", isDirectory: true)
    }

    static var mirroredBundledDir: URL {
        appSupportCLIURL.appendingPathComponent("bundled", isDirectory: true)
    }

    enum UserClean: String {
        case regular = "clean-scoped.sh"
        case expanded = "clean-user.sh"
    }
    private let cleanerDirectory: URL

    init(executable: URL, cleanerDirectory: URL? = nil) {
        self.cleanerDirectory = cleanerDirectory ?? executable.deletingLastPathComponent().appendingPathComponent("bin", isDirectory: true)
        activeExecutableURL = executable
    }

    init() {
        // Only use the reviewed package for non-admin cleanup. A hot update
        // must never silently substitute the full clean command.
        let root = Bundle.main.bundleURL.pathExtension == "app"
            ? Bundle.main.bundleURL.appendingPathComponent("Contents/Resources", isDirectory: true)
            : URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources", isDirectory: true)
        cleanerDirectory = root.appendingPathComponent("MoleCLI/bin", isDirectory: true)
        syncBundledCLIToAppSupport()
        refreshCLIResolution()
    }

    /// Mirrors the CLI embedded in ClaySweep.app/Contents/Resources/MoleCLI into
    /// ~/Library/Application Support/ClaySweep/cli/bundled so relocating or
    /// moving ClaySweep.app while running never breaks active CLI calls.
    private func syncBundledCLIToAppSupport() {
        let fm = FileManager.default
        let sourceDir: URL?
        if let resDir = Bundle.main.resourceURL?.appendingPathComponent("MoleCLI", isDirectory: true),
           fm.isExecutableFile(atPath: resDir.appendingPathComponent("mole").path) {
            sourceDir = resDir
        } else {
            let devDir = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/MoleCLI", isDirectory: true)
            sourceDir = fm.isExecutableFile(atPath: devDir.appendingPathComponent("mole").path) ? devDir : nil
        }
        guard let src = sourceDir else { return }

        let srcVer = readVersionTag(near: src.appendingPathComponent("mole")) ?? "unknown"
        let dst = Self.mirroredBundledDir
        let dstMole = dst.appendingPathComponent("mole")
        let dstVer = readVersionTag(near: dstMole)

        if fm.isExecutableFile(atPath: dstMole.path), dstVer == srcVer {
            return
        }

        do {
            try fm.createDirectory(at: Self.appSupportCLIURL, withIntermediateDirectories: true)
            let tmp = Self.appSupportCLIURL.appendingPathComponent("bundled-tmp-\(UUID().uuidString)", isDirectory: true)
            try fm.copyItem(at: src, to: tmp)
            if fm.fileExists(atPath: dst.path) {
                try fm.removeItem(at: dst)
            }
            try fm.moveItem(at: tmp, to: dst)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dstMole.path)
        } catch {
            // Non-fatal: app will still fall back to Bundle.main.resourceURL directly
        }
    }

    func refreshCLIResolution() {
        let fm = FileManager.default

        // Check bundled CLI inside ClaySweep.app/Contents/Resources/MoleCLI
        let bundleCLI = Bundle.main.resourceURL?.appendingPathComponent("MoleCLI/mole")
        let mirroredCLI = Self.mirroredBundledDir.appendingPathComponent("mole")
        if let bundleCLI, fm.isExecutableFile(atPath: bundleCLI.path) {
            bundledVersion = readVersionTag(near: bundleCLI)
        } else if fm.isExecutableFile(atPath: mirroredCLI.path) {
            bundledVersion = readVersionTag(near: mirroredCLI)
        } else {
            // Dev mode fallback when running via `swift run`
            let devCLI = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/MoleCLI/mole")
            if fm.isExecutableFile(atPath: devCLI.path) {
                bundledVersion = readVersionTag(near: devCLI)
            } else {
                bundledVersion = nil
            }
        }

        // Check in-app updated CLI in ~/Library/Application Support/ClaySweep/cli/current/mole
        let updatedCLI = Self.updatedCurrentDir.appendingPathComponent("mole")
        if fm.isExecutableFile(atPath: updatedCLI.path) {
            updatedVersion = readVersionTag(near: updatedCLI)
        } else {
            updatedVersion = nil
        }

        // Priority 1: Updated CLI in Application Support
        if fm.isExecutableFile(atPath: updatedCLI.path) {
            setActive(url: updatedCLI, source: .updated)
            return
        }

        // Priority 2: Bundled inside .app/Contents/Resources/MoleCLI
        if let bundleCLI, fm.isExecutableFile(atPath: bundleCLI.path) {
            setActive(url: bundleCLI, source: .bundled)
            return
        }

        // Priority 3: Mirrored bundled copy in Application Support (survives moving .app)
        if fm.isExecutableFile(atPath: mirroredCLI.path) {
            setActive(url: mirroredCLI, source: .bundled)
            return
        }

        // Priority 4: Workspace Resources/MoleCLI (swift run dev mode)
        let devCLI = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/MoleCLI/mole")
        if fm.isExecutableFile(atPath: devCLI.path) {
            setActive(url: devCLI, source: .workspaceDev)
            return
        }

        // Priority 5: Installed /Applications/ClaySweep.app or system PATH
        for candidate in [
            "/Applications/ClaySweep.app/Contents/Resources/MoleCLI/mole",
            "/opt/homebrew/bin/mo",
            "/usr/local/bin/mo",
            "/opt/homebrew/bin/mole"
        ] {
            if fm.isExecutableFile(atPath: candidate) {
                setActive(url: URL(fileURLWithPath: candidate), source: candidate.contains("ClaySweep.app") ? .bundled : .system)
                return
            }
        }

        activeExecutableURL = nil
        source = .missing
        activeVersion = "未找到 CLI"
        hasStatusBinary = false
        hasAnalyzeBinary = false
    }

    private func resolveExecutableForRun() throws -> URL {
        if let exe = activeExecutableURL, FileManager.default.isExecutableFile(atPath: exe.path) {
            return exe
        }
        refreshCLIResolution()
        if let exe = activeExecutableURL, FileManager.default.isExecutableFile(atPath: exe.path) {
            return exe
        }
        throw NSError(domain: "MoleCLI", code: -1, userInfo: [
            NSLocalizedDescriptionKey: "未找到可用的内置 Mole CLI，请在「引擎与设置」中重新下载或重启应用。"
        ])
    }

    private func setActive(url: URL, source: CLISource) {
        self.activeExecutableURL = url
        self.source = source
        let dir = url.resolvingSymlinksInPath().deletingLastPathComponent()
        let fm = FileManager.default
        self.hasStatusBinary = fm.isExecutableFile(atPath: dir.appendingPathComponent("bin/status-go").path)
        self.hasAnalyzeBinary = fm.isExecutableFile(atPath: dir.appendingPathComponent("bin/analyze-go").path)

        if let tag = readVersionTag(near: url) {
            self.activeVersion = Self.normalizeVersion(tag)
        }

        Task {
            await probeExactVersion()
        }
    }

    private func readVersionTag(near executableURL: URL) -> String? {
        let dir = executableURL.resolvingSymlinksInPath().deletingLastPathComponent()
        let marker = dir.appendingPathComponent(".bundled_version")
        if let raw = try? String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            return raw
        }
        return nil
    }

    func probeExactVersion() async {
        guard let result = try? await runQuiet(arguments: ["--version"]) else { return }
        let clean = Self.stripANSI(result.stdout)
        for line in clean.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("mole version") {
                let ver = trimmed.replacingOccurrences(of: "Mole version", with: "", options: .caseInsensitive)
                    .trimmingCharacters(in: .whitespaces)
                if !ver.isEmpty {
                    self.activeVersion = Self.normalizeVersion(ver)
                    return
                }
            }
        }
    }

    static func normalizeVersion(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("V") || trimmed.hasPrefix("v") {
            return String(trimmed.dropFirst())
        }
        return trimmed
    }

    // MARK: - Quiet JSON / Data Runners

    func fetchStatus() async throws -> MoleStatusSnapshot {
        let res = try await runQuiet(arguments: ["status", "--json"])
        guard let data = extractJSONData(from: res.stdout) else {
            throw NSError(domain: "MoleCLI", code: Int(res.exitCode), userInfo: [
                NSLocalizedDescriptionKey: res.stderr.isEmpty ? "无法解析 mo status --json 输出" : Self.stripANSI(res.stderr)
            ])
        }
        return try JSONDecoder().decode(MoleStatusSnapshot.self, from: data)
    }

    func analyze(path: String) async throws -> MoleAnalyzeResult {
        let res = try await runQuiet(arguments: ["analyze", "--json", path])
        guard let data = extractJSONData(from: res.stdout) else {
            throw NSError(domain: "MoleCLI", code: Int(res.exitCode), userInfo: [
                NSLocalizedDescriptionKey: res.stderr.isEmpty ? "无法解析 mo analyze --json 输出" : Self.stripANSI(res.stderr)
            ])
        }
        return try JSONDecoder().decode(MoleAnalyzeResult.self, from: data)
    }

    func fetchHistory() async throws -> MoleHistoryResult {
        let res = try await runQuiet(arguments: ["history", "--json"])
        guard let data = extractJSONData(from: res.stdout) else {
            throw NSError(domain: "MoleCLI", code: Int(res.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "无法解析历史记录"
            ])
        }
        return try JSONDecoder().decode(MoleHistoryResult.self, from: data)
    }

    func runQuiet(arguments: [String], extraEnv: [String: String] = [:]) async throws -> CLIExecutionResult {
        let exe = try resolveExecutableForRun()
        let start = Date()
        return try await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = exe
            proc.arguments = arguments
            proc.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
            proc.environment = Self.buildEnvironment(executableURL: exe, extra: extraEnv)

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe
            proc.standardInput = FileHandle.nullDevice

            try proc.run()

            // Read concurrently to avoid pipe deadlocks on large JSON output
            async let outData = Task.detached { outPipe.fileHandleForReading.readDataToEndOfFile() }.value
            async let errData = Task.detached { errPipe.fileHandleForReading.readDataToEndOfFile() }.value

            proc.waitUntilExit()
            let stdoutStr = String(data: await outData, encoding: .utf8) ?? ""
            let stderrStr = String(data: await errData, encoding: .utf8) ?? ""

            return CLIExecutionResult(
                command: "mo " + arguments.joined(separator: " "),
                exitCode: proc.terminationStatus,
                stdout: stdoutStr,
                stderr: stderrStr,
                duration: Date().timeIntervalSince(start)
            )
        }.value
    }

    // MARK: - Streaming Interactive Runner (for Clean / Optimize / Purge / Installer / Slim)

    func runStreaming(
        arguments: [String],
        userClean: UserClean? = nil,
        extraEnv: [String: String] = [:],
        onLine: (@MainActor @Sendable (String, Bool) -> Void)? = nil
    ) async throws -> CLIExecutionResult {
        let exe: URL
        if let userClean {
            exe = cleanerDirectory.appendingPathComponent(userClean.rawValue)
            guard arguments == ["clean"] || arguments == ["clean", "--dry-run"],
                  FileManager.default.isExecutableFile(atPath: exe.path) else {
                throw NSError(domain: "MoleCLI", code: 2, userInfo: [NSLocalizedDescriptionKey: "缺少内置清理组件，已停止扫描。请重新打包或安装 ClaySweep。"])
            }
        } else {
            exe = try resolveExecutableForRun()
        }

        guard !isRunningTask else {
            throw NSError(domain: "MoleCLI", code: 16, userInfo: [NSLocalizedDescriptionKey: "已有任务运行中，请等待完成或在终端中停止任务。"])
        }
        cancelRequested = false
        runningSection = NavSection.allCases.first { $0.cliCommand == "mo " + (arguments.first ?? "") } ?? .settings
        let cmdLabel = "mo " + arguments.joined(separator: " ") + (userClean == .regular ? "（常规）" : "")
        self.isRunningTask = true
        self.currentCommandDisplay = cmdLabel
        appendLog(command: cmdLabel, line: "$ \(cmdLabel)", isError: false)

        defer {
            self.isRunningTask = false
            self.activeProcess = nil
            self.runningSection = nil
        }

        let start = Date()
        let proc = Process()
        proc.executableURL = exe
        proc.arguments = userClean == nil ? arguments : Array(arguments.dropFirst())
        proc.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        var env = Self.buildEnvironment(executableURL: exe, extra: extraEnv)
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"
        env["COLUMNS"] = "120"
        proc.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        proc.standardInput = FileHandle.nullDevice
        self.activeProcess = proc

        let stdoutBuffer = LineAccumulator()
        let stderrBuffer = LineAccumulator()

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            let lines = stdoutBuffer.append(chunk)
            if !lines.isEmpty {
                Task { @MainActor [weak self] in
                    for line in lines {
                        let cleaned = Self.stripANSI(line)
                        guard !cleaned.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                        self?.appendLog(command: cmdLabel, line: cleaned, isError: false)
                        onLine?(cleaned, false)
                    }
                }
            }
        }

        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            let lines = stderrBuffer.append(chunk)
            if !lines.isEmpty {
                Task { @MainActor [weak self] in
                    for line in lines {
                        let cleaned = Self.stripANSI(line)
                        guard !cleaned.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                        self?.appendLog(command: cmdLabel, line: cleaned, isError: true)
                        onLine?(cleaned, true)
                    }
                }
            }
        }

        try proc.run()

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            proc.terminationHandler = { _ in
                continuation.resume()
            }
        }

        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil

        // Flush remaining partial lines
        for rem in stdoutBuffer.flush() {
            let cleaned = Self.stripANSI(rem)
            if !cleaned.trimmingCharacters(in: .whitespaces).isEmpty {
                appendLog(command: cmdLabel, line: cleaned, isError: false)
                onLine?(cleaned, false)
            }
        }
        for rem in stderrBuffer.flush() {
            let cleaned = Self.stripANSI(rem)
            if !cleaned.trimmingCharacters(in: .whitespaces).isEmpty {
                appendLog(command: cmdLabel, line: cleaned, isError: true)
                onLine?(cleaned, true)
            }
        }

        if cancelRequested || proc.terminationStatus == 130 { throw CancellationError() }
        let duration = Date().timeIntervalSince(start)
        appendLog(
            command: cmdLabel,
            line: proc.terminationStatus == 0
                ? "✓ 完成（耗时 \(String(format: "%.1fs", duration))）"
                : "✗ 退出码 \(proc.terminationStatus)",
            isError: proc.terminationStatus != 0
        )

        if proc.terminationStatus != 0 {
            let reason = Self.stripANSI(stderrBuffer.fullText).split(whereSeparator: \.isNewline).last.map(String.init)
            throw NSError(domain: "MoleCLI", code: Int(proc.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: reason ?? "命令退出码 \(proc.terminationStatus)，请查看终端输出。"
            ])
        }
        return CLIExecutionResult(
            command: cmdLabel,
            exitCode: proc.terminationStatus,
            stdout: Self.stripANSI(stdoutBuffer.fullText),
            stderr: Self.stripANSI(stderrBuffer.fullText),
            duration: duration
        )
    }

    /// Primes the user's sudo credential cache via a native macOS password sheet
    /// and then runs Mole CLI normally (Mole refuses EUID==0 and uses `sudo -n true` internally).
    func runPrivileged(arguments: [String], onLine: (@MainActor @Sendable (String, Bool) -> Void)? = nil) async throws -> CLIExecutionResult {
        guard !isRunningTask else {
            throw NSError(domain: "MoleCLI", code: 16, userInfo: [NSLocalizedDescriptionKey: "已有任务运行中"])
        }
        _ = try resolveExecutableForRun()

        isRunningTask = true
        currentCommandDisplay = "等待管理员授权"
        defer { isRunningTask = false }

        if !(await hasCachedAdminAccess()) {
            guard let password = promptForAdminPassword(command: "mo " + arguments.joined(separator: " ")) else {
                throw CancellationError()
            }
            let authOK = await Task.detached {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
                p.arguments = ["-S", "-p", "", "-v"]
                let inPipe = Pipe()
                p.standardInput = inPipe
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                do {
                    try p.run()
                    if let data = (password + "\n").data(using: .utf8) {
                        inPipe.fileHandleForWriting.write(data)
                    }
                    inPipe.fileHandleForWriting.closeFile()
                    p.waitUntilExit()
                    return p.terminationStatus == 0
                } catch {
                    return false
                }
            }.value

            guard authOK else {
                throw NSError(domain: "MoleCLI", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "管理员密码验证失败，请重试"
                ])
            }
        }

        isRunningTask = false
        return try await runStreaming(arguments: arguments, onLine: onLine)
    }

    func hasCachedAdminAccess(validating: Bool = false) async -> Bool {
        // Check if sudo timestamp is already valid
        await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            p.arguments = validating ? ["-n", "-v"] : ["-n", "true"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            do {
                try p.run()
                p.waitUntilExit()
                return p.terminationStatus == 0
            } catch {
                return false
            }
        }.value
    }

    private func promptForAdminPassword(command: String) -> String? {
        let alert = NSAlert()
        alert.messageText = "需要管理员权限"
        alert.informativeText = "请输入您的 macOS 登录密码，以授权 ClaySweep 执行：\(command)"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "授权并执行")
        alert.addButton(withTitle: "取消")

        let input = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        input.placeholderString = "macOS 账户密码"
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return nil }
        return input.stringValue
    }

    func cancelActiveProcess() {
        if let proc = activeProcess, proc.isRunning {
            cancelRequested = true
            proc.terminate()
            appendLog(command: currentCommandDisplay, line: "⚠ 已由用户取消执行", isError: true)
        }
    }

    func clearLogs() {
        consoleLogs.removeAll()
    }

    func appendLog(command: String, line: String, isError: Bool) {
        consoleLogs.append(ConsoleLogEntry(timestamp: Date(), command: command, line: line, isError: isError))
        if consoleLogs.count > 1200 {
            consoleLogs.removeFirst(consoleLogs.count - 1000)
        }
    }

    // MARK: - Helpers

    nonisolated static func buildEnvironment(executableURL: URL, extra: [String: String]) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let cliDir = executableURL.resolvingSymlinksInPath().deletingLastPathComponent().path
        let basePath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = "\(cliDir):/opt/homebrew/bin:/usr/local/bin:\(basePath)"
        env["HOME"] = FileManager.default.homeDirectoryForCurrentUser.path
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        for (k, v) in extra {
            env[k] = v
        }
        return env
    }

    nonisolated static func stripANSI(_ text: String) -> String {
        // Remove ANSI CSI / OSC escape sequences and carriage-return spinner artifacts
        let pattern = "\u{001B}\\[[0-9;?]*[ -/]*[@-~]|\u{001B}\\][^\\u{0007}]*\u{0007}"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        let stripped = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
        return stripped.replacingOccurrences(of: "\r", with: "")
    }

    nonisolated static func shellEscape(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func extractJSONData(from raw: String) -> Data? {
        let clean = Self.stripANSI(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = clean.firstIndex(of: "{"), let end = clean.lastIndex(of: "}") else { return nil }
        let slice = String(clean[start...end])
        return slice.data(using: .utf8)
    }
}

/// Thread-safe line accumulator for Process pipe streaming.
private final class LineAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = ""
    private var all = ""

    var fullText: String {
        lock.lock()
        defer { lock.unlock() }
        return all
    }

    func append(_ chunk: String) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        all += chunk
        pending += chunk.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var result: [String] = []
        while let nl = pending.firstIndex(of: "\n") {
            let line = String(pending[..<nl])
            result.append(line)
            pending = String(pending[pending.index(after: nl)...])
        }
        return result
    }

    func flush() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        guard !pending.isEmpty else { return [] }
        let last = pending
        pending = ""
        return [last]
    }
}
