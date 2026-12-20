import Foundation
import Combine

struct CleanPreview {
    let items: [CleanPreviewItem]
    let estimate: String
    let includesSystem: Bool

    // The bundled CLI exports "path  # size, notes". Whitespace is valid inside paths.
    init(text: String, includesSystem: Bool) throws {
        var rows = [CleanPreviewItem]()
        var section = "其他"
        var summary: String?
        var unknown = false
        let units: [String: Double] = ["B": 1, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12]
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            if line.hasPrefix("# Potential cleanup: ") {
                summary = String(line.dropFirst("# Potential cleanup: ".count))
            }
            if line.hasPrefix("#") || line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            if line.hasPrefix("=== "), line.hasSuffix(" ===") {
                section = String(line.dropFirst(4).dropLast(4))
                continue
            }
            guard let split = line.range(of: "  # ", options: .backwards),
                  line.hasPrefix("/") || line.hasPrefix("~/") else { throw CocoaError(.fileReadCorruptFile) }
            let path = (String(line[..<split.lowerBound]) as NSString).expandingTildeInPath
            let note = String(line[split.upperBound...])
            let nested = note.contains(", counted under ")
            let size = String(note.prefix { $0 != "," }).replacingOccurrences(of: " ", with: "")
            let number = size.prefix { $0.isNumber || $0 == "." }
            let multiplier = units[String(size.dropFirst(number.count)).uppercased()]
            var bytes: UInt64 = 0
            if let value = Double(number), let multiplier, value * multiplier < Double(Int64.max) {
                bytes = UInt64((value * multiplier).rounded())
            } else {
                unknown = true
            }
            rows.append(CleanPreviewItem(category: section, name: URL(fileURLWithPath: path).lastPathComponent,
                                         path: path, sizeText: multiplier == nil ? "大小未知" : size,
                                         sizeBytes: bytes, countedInParent: nested))
        }
        self.items = rows
        self.includesSystem = includesSystem
        let total = rows.filter { !$0.countedInParent }.reduce(0.0) { $0 + Double($1.sizeBytes) }
        let measured = ByteFormat.string(UInt64(min(total, Double(Int64.max))))
        estimate = summary ?? (unknown ? (total > 0 ? measured + "+" : "大小未知") : measured)
    }
}

@MainActor
final class CleanSession: ObservableObject {
    enum Phase {
        case idle, scanning, review(CleanPreview), cleaning
        case result(title: String, detail: String, success: Bool)
    }
    @Published private(set) var phase: Phase = .idle
    @Published var expanded = false {
        didSet {
            if !expanded { requestAdmin = false }
            if expanded != oldValue { invalidate() }
        }
    }
    private var scope: CLIManager.UserClean? {
        expanded ? (requestAdmin ? nil : .expanded) : .regular
    }
    private var previewScope: CLIManager.UserClean?
    @Published var requestAdmin = false {
        didSet { if oldValue != requestAdmin { invalidate() } }
    }
    @Published private(set) var lastLine = ""
    private var rules = [String]()
    private var engine = ""
    private var cliVersion = ""

    var busy: Bool {
        switch phase {
        case .cleaning, .scanning: return true
        default: return false
        }
    }

    func invalidate() {
        if case .review = phase {
            phase = .result(title: "需要重新扫描", detail: "清理范围、授权或引擎已改变。请再次核对清单。", success: false)
        }
    }

    private func matches(_ app: AppState) throws -> Bool {
        let cli = app.cliManager
        return try previewScope == scope && rules == app.configStore.currentWhitelist() && engine == cli.activeExecutableURL?.path && cliVersion == cli.activeVersion
    }

    func scan(_ app: AppState) {
        guard !busy, !app.cliManager.isRunningTask else { return }
        phase = .scanning
        lastLine = ""
        Task {
            do {
                let cli = app.cliManager
                previewScope = scope
                rules = try app.configStore.currentWhitelist()
                app.configStore.whitelistPaths = rules
                engine = cli.activeExecutableURL?.path ?? ""
                cliVersion = cli.activeVersion
                let url = app.configStore.cleanPreviewFileURL
                let previous = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                let args = ["clean", "--dry-run"]
                let line: @MainActor @Sendable (String, Bool) -> Void = { [weak self] text, _ in self?.lastLine = text }
                let res = previewScope == nil ? try await cli.runPrivileged(arguments: args, onLine: line)
                                                 : try await cli.runStreaming(arguments: args, userClean: previewScope, onLine: line)
                guard try matches(app),
                      let modified = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      modified != previous else { throw CocoaError(.fileReadCorruptFile) }
                let data = try String(contentsOf: url, encoding: .utf8)
                let system = res.stdout.contains("system preview included")
                if system != (previewScope == nil) {
                    phase = .result(title: "系统缓存未纳入预览", detail: "请检查授权或关闭管理员选项后重新扫描。", success: false)
                    return
                }
                let preview = try await Task.detached { try CleanPreview(text: data, includesSystem: system) }.value
                if preview.items.isEmpty {
                    guard res.stdout.contains("reclaimable space detected") else { throw CocoaError(.fileReadCorruptFile) }
                    phase = .result(title: "未发现可清理项", detail: "本次扫描没有需要处理的文件。", success: true)
                } else {
                    phase = .review(preview)
                }
            } catch {
                finishError(error, executing: false)
            }
        }
    }

    func execute(_ app: AppState) {
        let cli = app.cliManager
        guard case .review(let preview) = phase, !preview.items.isEmpty, !cli.isRunningTask else { return }
        phase = .cleaning
        lastLine = ""
        Task {
            do {
                let valid = try matches(app)
                let authorized = valid && previewScope == nil ? await cli.hasCachedAdminAccess(validating: true) : false
                guard valid, authorized == preview.includesSystem, try matches(app) else {
                    phase = .result(title: "清理范围已变化", detail: "本次没有执行清理，请重新扫描。", success: false)
                    return
                }
                let res = try await cli.runStreaming(arguments: ["clean"], userClean: previewScope) { [weak self] text, _ in self?.lastLine = text }
                app.configStore.reloadOperationLogs()
                let removed = res.stdout.split(whereSeparator: \.isNewline).first { $0.contains("Removed:") }
                let detail = removed.map { String($0).replacingOccurrences(of: "Removed:", with: "已移除").replacingOccurrences(of: "items", with: "项") }
                phase = .result(title: "清理任务已结束", detail: detail ?? "请在终端查看实际处理和跳过的项目。", success: true)
                await app.refreshStatusOnce()
            } catch {
                finishError(error, executing: true)
            }
        }
    }

    private func finishError(_ error: Error, executing: Bool) {
        let cancelled = error is CancellationError
        let note = executing ? "部分文件可能已处理。请查看终端后重新扫描。" : "未执行清理。"
        phase = .result(title: cancelled ? "任务已取消" : (executing ? "清理未完成" : "预览未完成"),
                        detail: cancelled ? note : error.localizedDescription + "\n" + note, success: false)
    }
}
