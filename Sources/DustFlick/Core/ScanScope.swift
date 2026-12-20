import Foundation
import Combine

enum ScanFolder: String, CaseIterable {
    case downloads = "Downloads", desktop = "Desktop", documents = "Documents"
    var title: String {
        switch self {
        case .downloads: return "下载"
        case .desktop: return "桌面"
        case .documents: return "文稿"
        }
    }
    func url(in home: URL) -> URL { home.appendingPathComponent(rawValue, isDirectory: true) }
}

struct InstallerReport {
    enum Access: String { case read = "可读取", partial = "部分未读取", failed = "无法读取" }
    var access: [ScanFolder: Access] = [:]
    var packages: [InstallerPackage] = []
}

@MainActor
final class InstallerSession: ObservableObject {
    @Published var folders: Set<ScanFolder> = [.downloads] {
        didSet { if oldValue != folders { report = nil } }
    }
    @Published var report: InstallerReport?
    @Published private(set) var lastAccess: [ScanFolder: InstallerReport.Access] = [:]
    @Published private(set) var scanning = false

    func scan(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        guard !scanning, !folders.isEmpty else { return }
        scanning = true
        let selected = folders
        Task {
            let found = await NativeScanner.scanInstallers(in: selected, home: home)
            lastAccess.merge(found.access) { _, new in new }
            if selected == folders { report = found }
            scanning = false
        }
    }
}

@MainActor
final class DiskSession: ObservableObject {
    @Published var currentPath = FileManager.default.homeDirectoryForCurrentUser.path
    @Published var historyStack: [String] = []
    @Published var result: MoleAnalyzeResult?
    @Published var isScanning = false
    @Published var errorMessage: String?

    func trashItem(at path: String, move: (String) throws -> Void = NativeScanner.moveToTrash) throws {
        try move(path)
        result?.removeTrashedItem(at: path)
    }
}

enum ScanScope {
    private static let privateNames: Set<String> = [
        ".trash", ".trashes", ".spotlight-v100", ".fseventsd", "backups.backupdb",
        "music", "itunes", "pictures", "movies", "photos", "photobooth", "photo booth",
        "calendars", "calendar", "contacts", "addressbook", "address book", "media library",
        "mail", "messages", "safari", "mobile documents", "cloudstorage", "group containers", "containers"
    ]
    private static let identifiers = ["com.apple.music", "com.apple.itunes", "ampartworkagent", "com.apple.media",
        "com.apple.photo", "com.apple.icloudphotos", "com.apple.addressbook", "com.apple.contacts",
        "com.apple.calendar", "com.apple.ical", "com.apple.mobilecal"]
    private static let libraries = [".musiclibrary", ".photoslibrary", ".photolibrary", ".medialibrary", ".aplibrary", ".itlibrary"]

    static func privateName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return privateNames.contains(lower) || libraries.contains(where: lower.hasSuffix)
            || identifiers.contains(where: lower.contains)
    }

    static func permitsRoot(_ root: URL) -> Bool {
        !root.pathComponents.contains(where: privateName)
    }

    static func skipChild(_ name: String, parent: String, home: String) -> Bool {
        if privateName(name) { return true }
        if parent == home && (name == "Library" || ScanFolder(rawValue: name) != nil) { return true }
        if parent == "/" && ["Users", "System", "Volumes", "private", "Network"].contains(name) { return true }
        return parent == "/Users" || parent == "/Volumes" || (parent == "/System" && name == "Volumes")
    }
}

extension NativeScanner {
    static func scanInstallers(in folders: Set<ScanFolder>, home: URL) async -> InstallerReport {
        await Task.detached(priority: .userInitiated) {
            var report = InstallerReport()
            let extensions: Set<String> = ["dmg", "pkg", "mpkg", "iso", "xip"]
            for folder in ScanFolder.allCases where folders.contains(folder) {
                let root = folder.url(in: home)
                var partial = false
                func collect(_ directory: URL, depth: Int) throws {
                    for name in try FileManager.default.contentsOfDirectory(atPath: directory.path)
                        where !name.hasPrefix(".") && !ScanScope.privateName(name) {
                        let url = directory.appendingPathComponent(name, isDirectory: false)
                        do {
                            let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey,
                                .isRegularFileKey, .isPackageKey, .totalFileAllocatedSizeKey, .fileSizeKey, .contentModificationDateKey])
                            if values.isSymbolicLink == true { continue }
                            if values.isDirectory == true {
                                if depth == 0 && values.isPackage != true { try collect(url, depth: 1) }
                                continue
                            }
                            let ext = url.pathExtension.lowercased()
                            guard values.isRegularFile == true, extensions.contains(ext) else { continue }
                            let size = UInt64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                            guard size > 0 else { continue }
                            report.packages.append(InstallerPackage(name: name, path: url.path, fileExtension: ext.uppercased(),
                                size: size, modifiedDate: values.contentModificationDate ?? Date(), isSelected: false))
                        } catch { partial = true }
                    }
                }
                do {
                    guard try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                        throw CocoaError(.fileReadNoPermission)
                    }
                    try collect(root, depth: 0)
                    report.access[folder] = partial ? .partial : .read
                } catch { report.access[folder] = .failed }
            }
            report.packages.sort { $0.size > $1.size }
            return report
        }.value
    }

    // Filter names before stat or descent. The CLI analyzer cannot exclude subtrees.
    static func analyzeFolder(_ path: String, home: URL = FileManager.default.homeDirectoryForCurrentUser) async throws -> MoleAnalyzeResult {
        try await Task.detached(priority: .userInitiated) {
            let start = Date()
            let selected = URL(fileURLWithPath: path, isDirectory: true)
            let root = selected.resolvingSymlinksInPath()
            let homePath = home.resolvingSymlinksInPath().path
            guard ScanScope.permitsRoot(selected), ScanScope.permitsRoot(root) else {
                throw NSError(domain: "MoleScan", code: 1, userInfo: [NSLocalizedDescriptionKey: "为保护隐私，已跳过此目录。请选择其他文件夹。"])
            }
            var entries = [MoleAnalyzeResult.AnalyzeEntry]()
            var large = [MoleAnalyzeResult.LargeFileEntry]()
            var files = 0, skipped = 0
            func measure(_ directory: String, top: Bool) throws -> UInt64 {
                var total: UInt64 = 0
                for name in try FileManager.default.contentsOfDirectory(atPath: directory) {
                    if ScanScope.skipChild(name, parent: directory, home: homePath) {
                        skipped += 1
                        continue
                    }
                    let child = (directory == "/" ? "" : directory) + "/" + name
                    var info = stat()
                    guard lstat(child, &info) == 0 else { skipped += 1; continue }
                    let kind = info.st_mode & S_IFMT
                    let isDir = kind == S_IFDIR
                    let before = skipped
                    let filesBefore = files
                    let size: UInt64
                    if isDir {
                        do { size = try measure(child, top: false) }
                        catch { skipped += 1; continue }
                    } else if kind == S_IFREG {
                        size = UInt64(max(0, info.st_blocks)) * 512
                        files += 1
                        if size >= 100 * 1024 * 1024 {
                            large.append(.init(name: name, path: child, size: size))
                        }
                    } else { continue }
                    total += size
                    if top {
                        entries.append(.init(scanStatus: skipped > before ? "partial" : nil, name: name,
                                             path: child, size: size, isDir: isDir, lastAccess: nil,
                                             fileCount: files - filesBefore))
                    }
                }
                return total
            }
            let total = try measure(root.path, top: true)
            return MoleAnalyzeResult(scanStatus: skipped > 0 ? "partial" : nil, path: root.path, overview: false,
                entries: entries.sorted { $0.size > $1.size }, largeFiles: large.sorted { $0.size > $1.size },
                totalSize: total, totalFiles: files, durationMs: Int(Date().timeIntervalSince(start) * 1000))
        }.value
    }
}
