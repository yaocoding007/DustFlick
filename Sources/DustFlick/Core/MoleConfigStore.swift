import Foundation

/// Synchronizes Mole's standard configuration files (~/.config/mole/*)
/// and operation logs (~/Library/Logs/mole/*) with the native GUI.
@MainActor
final class MoleConfigStore: ObservableObject {
    @Published var whitelistPaths: [String] = []
    @Published var purgePaths: [String] = []
    @Published var recentOperations: [String] = []

    static var configDir: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/mole", isDirectory: true)
    }

    let directory: URL
    var whitelistURL: URL {
        directory.appendingPathComponent("whitelist")
    }

    var purgePathsURL: URL {
        directory.appendingPathComponent("purge_paths")
    }

    var cleanPreviewFileURL: URL {
        directory.appendingPathComponent("clean-list.txt")
    }

    static var operationsLogURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/mole/operations.log")
    }

    init(directory: URL? = nil) {
        self.directory = directory ?? Self.configDir
        reloadAll()
    }

    func reloadAll() {
        whitelistPaths = loadLines(from: whitelistURL)
        purgePaths = loadLines(from: purgePathsURL)
        if purgePaths.isEmpty {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let defaults = ["Developer", "Projects", "Code", "Workspace"]
                .map { "\(home)/\($0)" }
                .filter { FileManager.default.fileExists(atPath: $0) }
            purgePaths = defaults
        }
        reloadOperationLogs()
    }

    func reloadOperationLogs() {
        guard let text = try? String(contentsOf: Self.operationsLogURL, encoding: .utf8) else {
            recentOperations = []
            return
        }
        recentOperations = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .suffix(200)
            .reversed()
    }

    func addWhitelistPath(_ path: String) throws {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isNewline), !trimmed.hasPrefix("#") else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let paths = try currentWhitelist()
        if paths.contains(trimmed) { whitelistPaths = paths; return }
        try saveWhitelist(paths + [trimmed])
    }

    func currentWhitelist() throws -> [String] {
        do {
            return try String(contentsOf: whitelistURL, encoding: .utf8)
                .components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    func removeWhitelistPath(_ path: String) throws {
        try saveWhitelist(currentWhitelist().filter { $0 != path })
    }

    func addPurgePath(_ path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !purgePaths.contains(trimmed) else { return }
        purgePaths.append(trimmed)
        savePurgePaths()
    }

    func removePurgePath(_ path: String) {
        purgePaths.removeAll { $0 == path }
        savePurgePaths()
    }

    private func loadLines(from url: URL) -> [String] {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    private func saveWhitelist(_ paths: [String]) throws {
        ensureConfigDir()
        var header = "# mole_whitelist_format=2\n# Managed by DustFlick GUI & Mole CLI\n"
        header += paths.joined(separator: "\n") + "\n"
        try header.write(to: whitelistURL, atomically: true, encoding: .utf8)
        whitelistPaths = paths
    }

    private func savePurgePaths() {
        ensureConfigDir()
        var content = "# Project scan directories for mo purge\n"
        content += purgePaths.joined(separator: "\n") + "\n"
        try? content.write(to: purgePathsURL, atomically: true, encoding: .utf8)
    }

    private func ensureConfigDir() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}
