import Foundation

/// Formula stores individual cache files both in projects and under node_modules.
/// Never offer the enclosing cache or dependency directory as a deletion target.
enum FormulaCache {
    enum BuildMode: String, CaseIterable {
        case development = "default-development"
        case production = "default-production"

        var title: String { self == .development ? "开发" : "生产" }
    }
    private static let excluded: Set<String> = [".git", ".hg", ".svn", "library"]
    private static let buildDirectories: Set<String> = [
        ".build", ".gradle", ".venv", ".next", ".pnpm", ".yarn", ".turbo", "Pods", "target"
    ]

    private static func allowed(_ url: URL) -> Bool {
        ScanScope.permitsRoot(url) && !url.pathComponents.contains {
            excluded.contains($0.lowercased()) || $0.lowercased().hasSuffix(".app")
        } && url.resolvingSymlinksInPath().path == url.standardizedFileURL.path
    }

    private static func artifact(at file: URL) -> PurgeArtifact? {
        let name = file.lastPathComponent
        let folder = file.deletingLastPathComponent()
        let formula = folder.deletingLastPathComponent()
        let cache = formula.deletingLastPathComponent()
        guard name.hasSuffix(".pack") || name.hasSuffix(".pack.old"),
              let environment = BuildMode(rawValue: folder.lastPathComponent),
              formula.lastPathComponent == "formula", cache.lastPathComponent == ".cache",
              allowed(file), !NativeScanner.isProtectedSelfPath(file.path) else { return nil }
        var info = stat()
        guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        var project = cache.deletingLastPathComponent()
        if project.lastPathComponent == "node_modules" { project.deleteLastPathComponent() }
        let modified = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9)
        return PurgeArtifact(projectName: project.lastPathComponent, artifactType: environment.title,
                             path: file.standardizedFileURL.path, size: UInt64(info.st_size), modifiedDate: modified,
                             fileID: info.st_ino)
    }

    static func scan(roots: [String]) async -> [PurgeArtifact] {
        await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            var visited = Set<String>()
            var results = [PurgeArtifact]()

            func collect(_ folder: URL) {
                guard visited.insert(folder.standardizedFileURL.path).inserted, allowed(folder),
                      !NativeScanner.isProtectedSelfPath(folder.path),
                      let children = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
                results.append(contentsOf: children.compactMap(artifact))
            }

            // Probe only known paths inside dependency trees, even for deeply nested workspaces.
            func inspect(_ url: URL) -> Bool {
                let formula: URL
                switch url.lastPathComponent {
                case "node_modules": formula = url.appendingPathComponent(".cache/formula", isDirectory: true)
                case ".cache": formula = url.appendingPathComponent("formula", isDirectory: true)
                case "formula" where url.deletingLastPathComponent().lastPathComponent == ".cache":
                    formula = url
                default: return false
                }
                for mode in BuildMode.allCases {
                    collect(formula.appendingPathComponent(mode.rawValue, isDirectory: true))
                }
                return true
            }

            let home = fm.homeDirectoryForCurrentUser.path
            for path in roots {
                let root = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
                guard allowed(root) else { continue }
                if BuildMode(rawValue: root.lastPathComponent) != nil && root.deletingLastPathComponent().lastPathComponent == "formula" {
                    collect(root)
                    continue
                }
                if inspect(root) { continue }
                guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: [],
                                               options: [.skipsPackageDescendants]) else { continue }
                while let url = walk.nextObject() as? URL {
                    guard url.hasDirectoryPath else { continue }
                    let name = url.lastPathComponent
                    if excluded.contains(name.lowercased()) || buildDirectories.contains(name) ||
                        ScanScope.skipChild(name, parent: url.deletingLastPathComponent().path, home: home) ||
                        inspect(url) || walk.level >= 10 {
                        walk.skipDescendants()
                    }
                }
            }
            return results.sorted { $0.size > $1.size }
        }.value
    }

    static func trash(_ items: [PurgeArtifact], move: (String) throws -> Void = NativeScanner.moveToTrash) -> TrashBatch {
        let snapshots = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        return TrashBatch(snapshots.values.map { ($0.path, $0.size) }) { path in
            guard let original = snapshots[path], let current = artifact(at: URL(fileURLWithPath: path)),
                  original.fileID == current.fileID, original.modifiedDate == current.modifiedDate,
                  original.size == current.size else {
                throw NSError(domain: "FormulaCache", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "缓存已变化或无法核实，已跳过。请停止构建后重新扫描。"
                ])
            }
            try move(path)
        }
    }
}
