import XCTest
@testable import DustFlick

final class InteractionTests: XCTestCase {
    @MainActor func testDiskTrashUpdatesBothListsWithoutRescanning() throws {
        let session = DiskSession()
        session.currentPath = "/work"
        session.historyStack = ["/"]
        session.result = MoleAnalyzeResult(scanStatus: "partial", path: "/work", overview: false, entries: [
            .init(scanStatus: nil, name: "app", path: "/work/app", size: 90, isDir: true, lastAccess: nil, fileCount: 3),
            .init(scanStatus: nil, name: "app2", path: "/work/app2", size: 50, isDir: true, lastAccess: nil, fileCount: 1),
            .init(scanStatus: nil, name: "log", path: "/work/log", size: 30, isDir: false, lastAccess: nil)
        ], largeFiles: [
            .init(name: "a", path: "/work/app/sub/a", size: 60),
            .init(name: "a", path: "/work/app2/a", size: 50),
            .init(name: "log", path: "/work/log", size: 30),
            .init(name: "b", path: "/work/app/b", size: 20)
        ], totalSize: 170, totalFiles: 5, durationMs: 12)

        XCTAssertThrowsError(try session.trashItem(at: "/work/log") { _ in throw CocoaError(.fileWriteNoPermission) })
        XCTAssertEqual(session.result?.entries.count, 3)
        XCTAssertEqual(session.result?.largeFiles?.count, 4)
        XCTAssertEqual(session.result?.totalSize, 170)

        try session.trashItem(at: "/work/app/sub/a") { _ in }
        XCTAssertEqual(session.result?.entries.first?.size, 30)
        XCTAssertEqual(session.result?.totalFiles, 4)
        XCTAssertEqual(session.result?.totalSize, 110)

        try session.trashItem(at: "/work/app") { _ in }
        XCTAssertEqual(session.result?.largeFiles?.map(\.path), ["/work/app2/a", "/work/log"])
        XCTAssertEqual(session.result?.totalFiles, 2)
        XCTAssertEqual(session.result?.totalSize, 80)

        try session.trashItem(at: "/work/log") { _ in }
        XCTAssertEqual(session.result?.entries.map(\.path), ["/work/app2"])
        XCTAssertEqual(session.result?.largeFiles?.map(\.path), ["/work/app2/a"])
        XCTAssertEqual(session.result?.totalFiles, 1)
        XCTAssertEqual(session.result?.totalSize, 50)
        XCTAssertEqual(session.result?.scanStatus, "partial")
        XCTAssertFalse(session.isScanning)
        XCTAssertEqual(session.currentPath, "/work")
        XCTAssertEqual(session.historyStack, ["/"])
    }

    func testPreviewPreservesPathsCategoriesAndCountsOnlyRoots() throws {
        let preview = try CleanPreview(text: """
        # Mole Cleanup Preview
        === Browser ===
        /tmp/Example App/Cache  # 5.0MB
        === System ===
        /tmp/Other  # 50.0MB
        /tmp/Other/log  # 10.0MB, counted under /tmp/Other
        """, includesSystem: true)
        XCTAssertEqual(preview.items.map(\.category), ["Browser", "System", "System"])
        XCTAssertEqual(preview.items.first?.path, "/tmp/Example App/Cache")
        XCTAssertEqual(preview.items.first?.sizeBytes, 5_000_000)
        XCTAssertEqual(preview.estimate, ByteFormat.string(UInt64(55_000_000)))
        XCTAssertTrue(preview.includesSystem)
    }

    func testPartialSizeAndEngineSummary() throws {
        let preview = try CleanPreview(text: """
        /tmp/name #1/file  # size unknown
        /tmp/second  # 1.20GB, 2 items
        # Potential cleanup: 1.20GB+
        """, includesSystem: false)
        XCTAssertEqual(preview.estimate, "1.20GB+")
        XCTAssertEqual(preview.items.first?.sizeText, "大小未知")
        XCTAssertEqual(preview.items.last?.sizeBytes, 1_200_000_000)
    }

    func testRejectsUnrecognizedPreview() {
        XCTAssertThrowsError(try CleanPreview(text: "error /tmp/not-a-path", includesSystem: false))
    }

    func testFilteredSelectionExcludesHiddenRows() {
        var rows = ["first", "second"].map {
            PurgeArtifact(projectName: $0, artifactType: "dist", path: "/tmp/" + $0, size: 10, modifiedDate: Date())
        }
        XCTAssertTrue(rows.selectedVisible(matching: "").isEmpty)
        for i in rows.indices { rows[i].isSelected = true }
        XCTAssertEqual(rows.selectedVisible(matching: "FIRST").map(\.projectName), ["first"])
        XCTAssertTrue(rows.selectedVisible(matching: "missing").isEmpty)
    }

    func testTrashUsesOnlySuccessfulMoves() {
        let result = TrashBatch([("ok", 10), ("failed", 20)]) { path in
            if path == "failed" { throw CocoaError(.fileWriteNoPermission) }
        }
        XCTAssertEqual(result.moved, ["ok"])
        XCTAssertEqual(result.bytes, 10)
        XCTAssertEqual(result.failures.count, 1)
        XCTAssertTrue(result.failures[0].contains("failed"))
    }

    @MainActor func testCleanWorkflowAndRuleInvalidation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = root.appendingPathComponent("clean-scoped.sh")
        try """
        #!/bin/sh
        cd "$(dirname "$0")"
        if [ "$*" = "--dry-run" ]; then
            echo "/tmp/Fixture Cache  # 1.0MB" > clean-list.txt
            echo "System caches need sudo"
            exit 0
        fi
        touch unexpected-execution
        exit 42
        """.write(to: fixture, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.path)
        let config = MoleConfigStore(directory: root)
        let app = AppState(cliManager: CLIManager(executable: URL(fileURLWithPath: "/usr/bin/false"), cleanerDirectory: root), configStore: config)
        let session = app.cleanSession
        session.execute(app)
        guard case .idle = session.phase else { return XCTFail("Execution requires a preview") }
        session.scan(app)
        app.navigate(to: .dashboard)
        try await waitForCompletion(session)
        guard case .review(let preview) = session.phase else { return XCTFail("Missing preview") }
        XCTAssertEqual(preview.items.first?.path, "/tmp/Fixture Cache")
        try config.addWhitelistPath("/tmp/Fixture Cache")
        XCTAssertEqual(try config.currentWhitelist(), ["/tmp/Fixture Cache"])
        session.execute(app)
        try await waitForCompletion(session)
        guard case .result(_, _, false) = session.phase else { return XCTFail("Expected invalidation") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("unexpected-execution").path))
    }

    @MainActor private func waitForCompletion(_ session: CleanSession) async throws {
        for _ in 0..<250 where session.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(session.busy)
    }

    @MainActor func testStreamingFailureCancellationAndOverlap() async throws {
        let cli = CLIManager(executable: URL(fileURLWithPath: "/bin/sh"))
        do {
            _ = try await cli.runStreaming(arguments: ["-c", "exit 42"])
            XCTFail("Nonzero exit should throw")
        } catch {
            XCTAssertEqual((error as NSError).code, 42)
        }
        let task = Task { try await cli.runStreaming(arguments: ["-c", "exec /bin/sleep 3"]) }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(cli.isRunningTask)
        do {
            _ = try await cli.runStreaming(arguments: ["-c", "exit 0"])
            XCTFail("Overlapping command should not start")
        } catch { XCTAssertEqual((error as NSError).code, 16) }
        cli.cancelActiveProcess()
        do {
            _ = try await task.value
            XCTFail("Cancelled task should throw")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertFalse(cli.isRunningTask)
        XCTAssertNil(cli.runningSection)
    }
}
