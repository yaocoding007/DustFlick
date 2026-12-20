import XCTest
@testable import DustFlick

final class FormulaCacheTests: XCTestCase {
    private let fm = FileManager.default
    private let root = URL(fileURLWithPath: "/tmp", isDirectory: true).appendingPathComponent(UUID().uuidString)
    private let dev = ".cache/formula/default-development"
    private let prod = ".cache/formula/default-production"

    override func tearDownWithError() throws {
        try fm.removeItem(at: root)
    }

    @discardableResult private func fixture(_ name: String, bytes: Int = 10) throws -> URL {
        let file = root.appendingPathComponent(name)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: bytes).write(to: file)
        return file
    }

    func testNestedProjectsAndOverlappingRoots() async throws {
        let project = "teams/web/client/packages/pages/editor"
        let cache = "\(project)/node_modules/\(dev)"
        let file = try fixture("\(cache)/2.pack", bytes: 100)
        try fixture("\(cache)/index.pack.old", bytes: 1)
        try fixture("site/\(prod)/index.pack")
        let roots = [root.path, root.appendingPathComponent(project).path, file.deletingLastPathComponent().path]
        let items = await FormulaCache.scan(roots: roots)
        XCTAssertEqual(items.map(\.size), [100, 10, 1])
        XCTAssertEqual(items.map(\.projectName), ["editor", "site", "editor"])
        XCTAssertEqual(items.map(\.artifactType), ["开发", "生产", "开发"])
        XCTAssertEqual(items.first?.path, file.path)
        XCTAssertTrue(items.selectedVisible(matching: "").isEmpty)
    }

    func testExcludesUnrelatedPacksLinksAndIncompleteWrites() async throws {
        for path in [".git/objects/pack/2.pack", ".git/\(dev)/2.pack", "assets/2.pack", "Pictures/\(dev)/2.pack",
                     ".cache/other/default-development/2.pack", "node_modules/pkg/\(dev)/2.pack",
                     ".cache/formula/unrelated/2.pack", "\(dev)/index.pack_", "\(dev)/notes.txt", "\(dev)/nested/1.pack",
                     "\(dev)/directory.pack/child", "Test.app/\(dev)/0.pack", "other/1.pack"] {
            try fixture(path)
        }
        try fm.createSymbolicLink(at: root.appendingPathComponent("\(dev)/2.pack"), withDestinationURL: root.appendingPathComponent("other/1.pack"))
        try fm.createSymbolicLink(at: root.appendingPathComponent(prod), withDestinationURL: root.appendingPathComponent("other"))
        let items = await FormulaCache.scan(roots: [root.path, root.appendingPathComponent(".git").path, root.appendingPathComponent(prod).path])
        XCTAssertTrue(items.isEmpty)
    }

    func testFilteredBatchMovesOnlyUnchangedFilesAndReportsFailures() async throws {
        let good = try fixture("\(dev)/1.pack")
        let old = try fixture("\(dev)/index.pack.old")
        let changed = try fixture("\(dev)/2.pack")
        let link = try fixture("\(dev)/3.pack")
        let failed = try fixture("\(dev)/4.pack")
        let hidden = try fixture("\(prod)/1.pack")
        var items = await FormulaCache.scan(roots: [root.path])
        XCTAssertEqual(items.count, 6)
        for i in items.indices { items[i].isSelected = true }
        try Data([2]).write(to: changed)
        try fm.removeItem(at: link)
        try fm.createSymbolicLink(at: link, withDestinationURL: hidden)
        let selected = items.selectedVisible(matching: ".pack", type: FormulaCache.BuildMode.development.title)
        XCTAssertEqual(selected.count, 5)
        let result = FormulaCache.trash(selected + selected) { path in
            if path == failed.path { throw CocoaError(.fileWriteNoPermission) }
            let url = URL(fileURLWithPath: path)
            try self.fm.moveItem(at: url, to: self.root.appendingPathComponent(url.lastPathComponent))
        }
        XCTAssertEqual(result.moved, [good.path, old.path])
        XCTAssertEqual(result.bytes, 20)
        XCTAssertEqual(result.failures.count, 3)
        for untouched in [changed, hidden, link, failed] {
            XCTAssertTrue(fm.fileExists(atPath: untouched.path))
        }
    }
}
