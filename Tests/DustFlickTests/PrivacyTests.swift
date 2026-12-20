import XCTest
@testable import DustFlick

final class PrivacyTests: XCTestCase {
    private var home: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        home = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try fm.removeItem(at: home)
    }

    private func fixture(_ path: String) throws {
        let file = home.appendingPathComponent(path)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 2, count: 8192).write(to: file)
    }

    @MainActor func testNoScanUntilRequestedAndChangingSelectionClearsResults() async throws {
        try fixture("Downloads/test.dmg")
        let model = InstallerSession()
        XCTAssertNil(model.report)
        XCTAssertTrue(model.lastAccess.isEmpty)
        XCTAssertEqual(model.folders, [.downloads])
        model.scan(home: home)
        for _ in 0..<200 where model.scanning { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(model.report?.packages.first?.name, "test.dmg")
        model.folders = [.documents]
        XCTAssertNil(model.report)
        XCTAssertEqual(model.lastAccess[.downloads], .read)
        XCTAssertNil(model.lastAccess[.documents])
    }

    func testInstallerScopeDepthSymlinksAndFailedFolder() async throws {
        for file in ["Downloads/one.DMG", "Downloads/sub/two.pkg", "Downloads/sub/nested/three.xip",
                     "Downloads/Library.musiclibrary/private.dmg", "Desktop/four.dmg"] { try fixture(file) }
        try fm.createSymbolicLink(atPath: home.path + "/Downloads/link", withDestinationPath: home.path + "/Desktop")
        let report = await NativeScanner.scanInstallers(in: [.downloads, .documents], home: home)
        XCTAssertEqual(report.packages.map(\.name).sorted(), ["one.DMG", "two.pkg"])
        XCTAssertEqual(report.access[.downloads], .read)
        XCTAssertNil(report.access[.desktop])
        XCTAssertEqual(report.access[.documents], .failed)
    }

    func testHomeScopeAndPartialResults() async throws {
        for file in ["Downloads/package.dmg", "Desktop/a", "Documents/b", "Library/Caches/foo", "Music/track",
                     "Projects/Contacts/people", "Projects/Test.photoslibrary/image", "Projects/visible",
                     "Projects/com.apple.AMPArtworkAgent/cache", "Projects/Calendars/data", ".Trash/item"] {
            try fixture(file)
        }
        try fm.createSymbolicLink(atPath: home.path + "/shortcut", withDestinationPath: home.path + "/Downloads")
        let result = try await NativeScanner.analyzeFolder(home.path, home: home)
        XCTAssertEqual(result.entries.map(\.name), ["Projects"])
        XCTAssertEqual(result.entries.first?.scanStatus, "partial")
        XCTAssertEqual(result.totalFiles, 1)
        XCTAssertEqual(result.scanStatus, "partial")
        let selected = try await NativeScanner.analyzeFolder(home.path + "/Downloads", home: home)
        XCTAssertEqual(selected.entries.first?.name, "package.dmg")
        XCTAssertNil(selected.scanStatus)
    }

    func testDiskAnalysisTracksFileCountsForDirectoryRemoval() async throws {
        for path in ["Projects/a", "Projects/sub/b", "Other/c"] { try fixture(path) }
        var result = try await NativeScanner.analyzeFolder(home.path, home: home)
        let projects = try XCTUnwrap(result.entries.first { $0.name == "Projects" })
        XCTAssertEqual(projects.fileCount, 2)
        result.removeTrashedItem(at: projects.path)
        XCTAssertEqual(result.totalFiles, 1)
        XCTAssertEqual(result.totalSize, result.entries.first?.size)
        result.removeTrashedItem(at: try XCTUnwrap(result.entries.first?.path))
        XCTAssertTrue(result.entries.isEmpty)
        XCTAssertEqual(result.totalFiles, 0)
        XCTAssertEqual(result.totalSize, 0)
    }

    func testDirectAndLinkedMediaRootAreSkipped() async throws {
        try fixture("Music/track")
        try fm.createSymbolicLink(atPath: home.path + "/alias", withDestinationPath: home.path + "/Music")
        for path in ["Music", "alias"] {
            do {
                _ = try await NativeScanner.analyzeFolder(home.path + "/" + path, home: home)
                XCTFail("Unexpected media scan")
            } catch { XCTAssertEqual((error as NSError).domain, "MoleScan") }
        }
    }

    @MainActor func testMissingScopedCleanerDoesNotRunFullCLI() async throws {
        let cli = CLIManager(executable: URL(fileURLWithPath: "/usr/bin/true"), cleanerDirectory: home)
        do {
            _ = try await cli.runStreaming(arguments: ["clean", "--dry-run"], userClean: .regular)
            XCTFail("Must not fall back to the full engine")
        } catch {
            XCTAssertEqual((error as NSError).code, 2)
        }
        XCTAssertFalse(cli.isRunningTask)
    }

    @MainActor func testSwitchingScopeInvalidatesPreviewAndResetsAdmin() async throws {
        let scoped = home.appendingPathComponent("clean-scoped.sh")
        try """
        #!/bin/sh
        [ "$*" = "--dry-run" ] || exit 42
        echo "/tmp/Test  # 1MB" > "$(dirname "$0")/clean-list.txt"
        """.write(to: scoped, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scoped.path)
        let app = AppState(cliManager: CLIManager(executable: URL(fileURLWithPath: "/usr/bin/false"), cleanerDirectory: home),
                           configStore: MoleConfigStore(directory: home))
        let session = app.cleanSession
        XCTAssertFalse(session.expanded)
        session.scan(app)
        for _ in 0..<200 where session.busy { try await Task.sleep(for: .milliseconds(5)) }
        guard case .review = session.phase else { return XCTFail("Expected a limited preview") }
        session.expanded = true
        guard case .result(_, _, false) = session.phase else { return XCTFail("Preview must be discarded") }
        session.requestAdmin = true
        session.expanded = false
        XCTAssertFalse(session.requestAdmin)
    }
}
