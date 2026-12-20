import Foundation

struct TrashBatch {
    var moved = Set<String>()
    var bytes: UInt64 = 0
    var failures = [String]()

    init(_ targets: [(path: String, size: UInt64)], move: (String) throws -> Void = NativeScanner.moveToTrash) {
        for target in targets {
            do {
                try move(target.path)
                moved.insert(target.path)
                bytes += target.size
            } catch {
                failures.append("\(target.path)\n\(error.localizedDescription)")
            }
        }
    }

    var title: String {
        failures.isEmpty ? "已移到废纸篓" : "\(failures.count) 项未能移到废纸篓"
    }
    var summary: String { "已移入 \(moved.count) 项，共 \(ByteFormat.string(bytes))" }
}

extension Array where Element == PurgeArtifact {
    func visibleIndices(matching text: String) -> [Int] {
        indices.filter { i in
            let a = self[i]
            return text.isEmpty || a.projectName.localizedCaseInsensitiveContains(text)
                || a.artifactType.localizedCaseInsensitiveContains(text)
                || a.path.localizedCaseInsensitiveContains(text)
        }
    }

    func selectedVisible(matching text: String) -> [PurgeArtifact] {
        visibleIndices(matching: text).map { self[$0] }.filter(\.isSelected)
    }
}
