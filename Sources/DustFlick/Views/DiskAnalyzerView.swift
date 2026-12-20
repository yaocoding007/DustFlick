import SwiftUI
import AppKit

struct DiskAnalyzerView: View {
    @EnvironmentObject var appState: AppState

    @ObservedObject var session: DiskSession
    @State private var searchText: String = ""
    @State private var hoveredEntryID: String?
    @State private var pendingTrashTarget: DiskTrashTarget?

    private let palette = MoleTheme.diskPalette

    private var quickLocations: [(String, String, String)] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            ("主目录", "house.fill", home),
            ("下载", "arrow.down.circle.fill", "\(home)/Downloads"),
            ("文稿", "doc.fill", "\(home)/Documents"),
            ("资源库", "books.vertical.fill", "\(home)/Library"),
            ("应用程序", "square.grid.2x2.fill", "/Applications")
        ]
    }

    private var filteredEntries: [MoleAnalyzeResult.AnalyzeEntry] {
        guard let entries = session.result?.entries else { return [] }
        let sorted = entries.sorted { $0.size > $1.size }
        if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            return sorted
        }
        return sorted.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        VStack(spacing: 0) {
            topControls.disabled(session.isScanning)
            Divider().opacity(0.5)

            if session.isScanning {
                VStack(spacing: 14) {
                    ProgressView()
                        .controlSize(.large)
                    Text("正在扫描 \(URL(fileURLWithPath: session.currentPath).lastPathComponent) ...")
                        .font(.system(size: 13.5, weight: .medium))
                    Text("正在统计文件和目录大小")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage = session.errorMessage {
                EmptyStateView(
                    icon: "externaldrive.badge.exclamationmark",
                    title: "扫描目录失败",
                    subtitle: errorMessage,
                    accent: MoleTheme.amber,
                    actionTitle: "重新扫描"
                ) {
                    scan(path: session.currentPath, pushHistory: false)
                }
            } else if let result = session.result {
                VStack(spacing: 14) {
                    storageBarCard(result)

                    HSplitView {
                        entriesListPane(result)
                            .frame(minWidth: 420)
                        largeFilesInspector(result)
                            .frame(minWidth: 260, idealWidth: 300, maxWidth: 360)
                    }
                }
                .padding(18)
            } else {
                EmptyStateView(
                    icon: "chart.pie.fill",
                    title: "探索磁盘空间占用",
                    subtitle: "点击上方位置或选择文件夹开始扫描。主目录扫描跳过下载、桌面、文稿、资源库和个人媒体库。",
                    accent: MoleTheme.cocoa,
                    actionTitle: "选择文件夹…"
                ) {
                    pickFolder()
                }
            }
        }
        .sheet(item: $pendingTrashTarget) { target in
            DiskTrashConfirmation(target: target) {
                trashItem(path: target.path, name: target.name)
            }
        }
    }

    // MARK: - Top Controls

    private var topControls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    navigateBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.bordered)
                .disabled(session.historyStack.isEmpty)
                .help("返回上一目录")

                Button {
                    navigateUp()
                } label: {
                    Image(systemName: "arrow.up")
                }
                .buttonStyle(.bordered)
                .disabled(session.currentPath == "/")
                .help("上一级目录")

                breadcrumbBar

                Spacer()

                Button {
                    pickFolder()
                } label: {
                    Label("选择目录...", systemImage: "folder.badge.plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)

                Button {
                    scan(path: session.currentPath, pushHistory: false)
                } label: {
                    Label(session.result == nil ? "扫描当前目录" : "重新扫描", systemImage: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(session.isScanning)
            }

            HStack(spacing: 8) {
                ForEach(quickLocations, id: \.2) { item in
                    let isActive = session.result != nil && session.currentPath == item.2
                    Button {
                        scan(path: item.2, pushHistory: true)
                    } label: {
                        Label(item.0, systemImage: item.1)
                            .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isActive ? MoleTheme.accent.opacity(0.18) : Color.primary.opacity(0.05))
                            )
                            .foregroundStyle(isActive ? MoleTheme.accent : .primary)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12))
                    TextField("过滤当前目录...", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .frame(width: 150)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var breadcrumbBar: some View {
        let components = pathBreadcrumbs(session.currentPath)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(components.enumerated()), id: \.offset) { idx, part in
                    if idx > 0 {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    Button {
                        if part.path != session.currentPath {
                            scan(path: part.path, pushHistory: true)
                        }
                    } label: {
                        Text(part.name)
                            .font(.system(size: 12, weight: idx == components.count - 1 ? .semibold : .regular))
                            .foregroundStyle(idx == components.count - 1 ? .primary : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(idx == components.count - 1 ? Color.primary.opacity(0.08) : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Segmented Visual Bar

    private func storageBarCard(_ res: MoleAnalyzeResult) -> some View {
        let topEntries = Array(res.entries.sorted { $0.size > $1.size }.prefix(8))
        let total = max(1, res.totalSize)

        return GlassCard(padding: 15, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(URL(fileURLWithPath: res.path).lastPathComponent)
                            .font(.system(size: 15, weight: .bold))
                        Text(res.path)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    HStack(spacing: 14) {
                        StatusPill(text: "总大小 \(ByteFormat.string(res.totalSize))", color: MoleTheme.cocoa, icon: "internaldrive")
                        if let files = res.totalFiles {
                            StatusPill(text: "\(files) 个文件", color: .secondary, icon: "doc.on.doc")
                        }
                        if let ms = res.durationMs {
                            StatusPill(text: "\(ms) ms", color: MoleTheme.accent, icon: "bolt.fill")
                        }
                    }
                }

                if res.scanStatus == "partial" {
                    Label("已跳过隐私目录或无法读取的项目，仅统计已读取的文件。", systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }
                // Segmented Proportional Bar
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(Array(topEntries.enumerated()), id: \.element.id) { idx, entry in
                            let ratio = Double(entry.size) / Double(total)
                            let width = max(4, geo.size.width * CGFloat(ratio))
                            let color = palette[idx % palette.count]
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(color.opacity(hoveredEntryID == entry.id ? 1.0 : 0.85))
                                .frame(width: width)
                                .onHover { hovering in
                                    hoveredEntryID = hovering ? entry.id : nil
                                }
                                .onTapGesture {
                                    if entry.isDir {
                                        scan(path: entry.path, pushHistory: true)
                                    } else {
                                        NativeScanner.revealInFinder(entry.path)
                                    }
                                }
                                .help("\(entry.name): \(ByteFormat.string(entry.size)) (\(String(format: "%.1f%%", ratio * 100)))")
                        }
                    }
                }
                .frame(height: 16)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                // Legend
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(topEntries.prefix(6).enumerated()), id: \.element.id) { idx, entry in
                            let pct = Double(entry.size) / Double(total) * 100.0
                            HStack(spacing: 5) {
                                Circle().fill(palette[idx % palette.count]).frame(width: 8, height: 8)
                                Text(entry.name)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                                Text(String(format: "%.1f%%", pct))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Directory Entries List

    private func entriesListPane(_ res: MoleAnalyzeResult) -> some View {
        let total = max(1, res.totalSize)
        return GlassCard(padding: 0, cornerRadius: 14) {
            VStack(spacing: 0) {
                HStack {
                    Text("目录与文件明细（点击文件夹可继续下钻）")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(filteredEntries.count) 项")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().opacity(0.5)

                List {
                    ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { idx, entry in
                        let ratio = Double(entry.size) / Double(total)
                        let color = palette[idx % palette.count]

                        HStack(spacing: 10) {
                            entryDetails(entry, ratio: ratio, color: color)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if entry.isDir { scan(path: entry.path, pushHistory: true) }
                                }

                            entryActions(DiskTrashTarget(name: entry.name, path: entry.path, size: entry.size,
                                                         partial: entry.scanStatus == "partial"))
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    private func entryDetails(_ entry: MoleAnalyzeResult.AnalyzeEntry, ratio: Double, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: entry.isDir ? "folder.fill" : "doc.fill")
                .font(.system(size: 15))
                .foregroundStyle(entry.isDir ? color : .secondary)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if entry.scanStatus == "partial" {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(MoleTheme.amber)
                            .help("未完整扫描，仅显示已统计的大小")
                    }
                    if entry.isDir {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.06))
                        Capsule()
                            .fill(color.opacity(0.8))
                            .frame(width: max(3, geo.size.width * CGFloat(min(1, ratio))))
                    }
                }
                .frame(height: 4)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(ByteFormat.string(entry.size))
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                Text(String(format: "%.1f%%", ratio * 100))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 82, alignment: .trailing)
        }
        .padding(.vertical, 4)
    }

    private func entryActions(_ target: DiskTrashTarget, finderIcon: String = "folder") -> some View {
        HStack(spacing: 2) {
            Button {
                NativeScanner.revealInFinder(target.path)
            } label: {
                Image(systemName: finderIcon)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .help("在 Finder 中显示")
            .accessibilityLabel("在 Finder 中显示「\(target.name)」")

            Button {
                pendingTrashTarget = target
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(MoleTheme.coral)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .help(target.partial ? "未完整扫描，移除整个目录前需确认" : "移到废纸篓")
            .accessibilityLabel("将「\(target.name)」移到废纸篓")
        }
        .buttonStyle(.borderless)
    }

    // MARK: - Top Large Files Inspector

    private func largeFilesInspector(_ res: MoleAnalyzeResult) -> some View {
        let large = (res.largeFiles ?? []).prefix(100)
        return GlassCard(padding: 0, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Label("大文件榜单", systemImage: "flame.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MoleTheme.amber)
                    Spacer()
                    Text("\(large.count) 个")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider().opacity(0.5)

                if large.isEmpty {
                    EmptyStateView(
                        icon: "checkmark.seal",
                        title: "没有超大单文件",
                        subtitle: "已读取的文件均小于 100 MB",
                        accent: MoleTheme.accent
                    )
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(large) { file in
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(file.name)
                                            .font(.system(size: 12, weight: .semibold))
                                            .lineLimit(1)
                                        Text(file.path)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    Text(ByteFormat.string(file.size))
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(MoleTheme.amber)

                                    entryActions(DiskTrashTarget(name: file.name, path: file.path,
                                                                 size: file.size, partial: false),
                                                 finderIcon: "magnifyingglass")
                                }
                                .padding(9)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Color.primary.opacity(0.04))
                                )
                            }
                        }
                        .padding(12)
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func scan(path: String, pushHistory: Bool) {
        guard !session.isScanning else { return }
        if pushHistory && session.result != nil && path != session.currentPath {
            session.historyStack.append(session.currentPath)
        }
        session.result = nil
        session.currentPath = path
        session.isScanning = true
        session.errorMessage = nil
        searchText = ""

        Task {
            do {
                let res = try await NativeScanner.analyzeFolder(path)
                withAnimation(.easeInOut(duration: 0.25)) {
                    session.result = res
                    session.isScanning = false
                }
            } catch {
                session.errorMessage = error.localizedDescription
                session.isScanning = false
            }
        }
    }

    private func navigateBack() {
        guard let prev = session.historyStack.popLast() else { return }
        scan(path: prev, pushHistory: false)
    }

    private func navigateUp() {
        let parent = URL(fileURLWithPath: session.currentPath).deletingLastPathComponent().path
        if parent != session.currentPath {
            scan(path: parent, pushHistory: true)
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "分析此目录"
        if panel.runModal() == .OK, let url = panel.url {
            scan(path: url.path, pushHistory: true)
        }
    }

    private func trashItem(path: String, name: String) {
        do {
            try session.trashItem(at: path)
            appState.showToast(title: "已移到废纸篓", subtitle: name, icon: "trash.fill", tint: MoleTheme.accent)
        } catch {
            appState.showToast(title: "移到废纸篓失败", subtitle: error.localizedDescription, icon: "xmark.circle.fill", tint: MoleTheme.coral)
        }
    }

    private func pathBreadcrumbs(_ path: String) -> [(name: String, path: String)] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var items: [(String, String)] = []
        if path.hasPrefix(home) {
            items.append(("~", home))
            let suffix = String(path.dropFirst(home.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            var running = home
            if !suffix.isEmpty {
                for comp in suffix.split(separator: "/") {
                    running += "/\(comp)"
                    items.append((String(comp), running))
                }
            }
        } else {
            items.append(("/", "/"))
            var running = ""
            for comp in path.split(separator: "/") {
                running += "/\(comp)"
                items.append((String(comp), running))
            }
        }
        return items
    }
}

private struct DiskTrashTarget: Identifiable {
    var id: String { path }
    let name: String
    let path: String
    let size: UInt64
    let partial: Bool
}

private struct DiskTrashConfirmation: View {
    @Environment(\.dismiss) private var dismiss
    @State private var acknowledged = false
    let target: DiskTrashTarget
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(target.partial ? "此文件夹未完整扫描" : "移到废纸篓？",
                  systemImage: target.partial ? "exclamationmark.triangle.fill" : "trash")
                .font(.headline)
                .foregroundStyle(target.partial ? MoleTheme.amber : .primary)

            VStack(alignment: .leading, spacing: 5) {
                Text(target.name).fontWeight(.semibold).lineLimit(2).truncationMode(.middle)
                Text(target.path)
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(8)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(target.path)
                Text("\(target.partial ? "已统计" : "大小") \(ByteFormat.string(target.size))")
                    .foregroundStyle(.secondary)
            }

            if target.partial {
                Text("扫描时跳过了隐私目录或无法读取的项目。移走整个文件夹也会移走这些内容，实际大小可能更大。")
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("我已确认要移走整个文件夹，包括未扫描的内容", isOn: $acknowledged)
                    .toggleStyle(.checkbox)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("移到废纸篓", role: .destructive) {
                    dismiss()
                    onConfirm()
                }
                .buttonStyle(ActionButtonStyle(destructive: true))
                .disabled(target.partial && !acknowledged)
            }
        }
        .padding(22)
        .frame(width: 450)
        .fixedSize(horizontal: false, vertical: true)
    }
}
