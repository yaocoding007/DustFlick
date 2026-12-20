import SwiftUI
import AppKit

struct DevPurgeView: View {
    @EnvironmentObject var appState: AppState

    @ObservedObject var config: MoleConfigStore
    var formulaOnly = false
    @State private var scanned = false
    @State private var artifacts: [PurgeArtifact] = []
    @State private var isScanning: Bool = false
    @State private var searchText: String = ""
    @State private var showConfirmTrash: Bool = false
    @State private var isMoving = false
    @State private var buildMode: FormulaCache.BuildMode?

    private var section: NavSection { formulaOnly ? .formula : .purge }

    private var selectedArtifacts: [PurgeArtifact] {
        artifacts.selectedVisible(matching: searchText, type: buildMode?.title)
    }

    private var totalSelectedBytes: UInt64 {
        selectedArtifacts.reduce(0) { $0 + $1.size }
    }

    private var filteredIndices: [Int] {
        artifacts.visibleIndices(matching: searchText, type: buildMode?.title)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.5)

            VStack(spacing: 14) {
                scanRootsCard.disabled(isScanning)

                if isScanning {
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large)
                        Text(formulaOnly ? "正在查找 .cache/formula 中的缓存文件…" : "正在扫描开发目录中的 node_modules / target / dist / .build / Pods ...")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if artifacts.isEmpty {
                    EmptyStateView(
                        icon: section.icon,
                        title: formulaOnly
                            ? (scanned ? "列表中没有 \(section.rawValue)" : "查找 \(section.rawValue)文件")
                            : (scanned ? "未发现可清理的构建目录" : "查找项目构建产物"),
                        subtitle: formulaOnly
                            ? "在项目和 node_modules 的 .cache/formula 下查找开发、生产环境的 .pack 和 .pack.old 文件。保留依赖目录和 Git 数据。"
                            : "扫描 node_modules、target、.build、Pods 和 dist 等目录。扫描后自行选择要移除的项目。",
                        accent: MoleTheme.plum,
                        actionTitle: config.purgePaths.isEmpty ? "添加目录" : "开始扫描"
                    ) {
                        if config.purgePaths.isEmpty { addRootDirectory() } else { scanProjects() }
                    }
                } else {
                    if formulaOnly { formulaSummary }
                    quickSelectionBar
                    artifactsListCard
                    footerActionBar
                }
            }
            .padding(18)
        }
        .disabled(isMoving)
        .onChange(of: config.purgePaths) { artifacts = []; searchText = ""; scanned = false }
        .confirmationDialog(
            "移到废纸篓（共 \(selectedArtifacts.count) 项，\(ByteFormat.string(totalSelectedBytes))）？",
            isPresented: $showConfirmTrash,
            titleVisibility: .visible
        ) {
            Button("移到废纸篓", role: .destructive) {
                purgeSelected()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(formulaOnly
                 ? "仅移走当前筛选中勾选的缓存文件。请先停止相关构建，下次构建可能会重新生成缓存。"
                 : "仅移除当前列表中勾选的目录。请先确认其中没有需要保留的文件。")
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(formulaOnly ? section.rawValue : "开发者产物清理").font(.system(size: 24, weight: .bold))
                Text(formulaOnly ? "与开发产物共用扫描目录。清理前请先停止相关构建。" : "仅处理当前筛选结果中的勾选项。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !formulaOnly {
                Button {
                    runCLIPurgeDryRun()
                } label: {
                    Label("终端预览", systemImage: "terminal")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .help("在终端预览扫描结果")
            }

            if !artifacts.isEmpty {
                Button {
                    scanProjects()
                } label: {
                    Label("重新扫描", systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(isScanning || config.purgePaths.isEmpty)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Scan Roots

    private var scanRootsCard: some View {
        GlassCard(padding: 13, cornerRadius: 12) {
            HStack(spacing: 10) {
                Label("扫描目录", systemImage: "folder.badge.gearshape")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(config.purgePaths, id: \.self) { root in
                            HStack(spacing: 5) {
                                Text(abbreviateHome(root))
                                    .font(.system(size: 12, design: .monospaced))
                                Button {
                                    config.removePurgePath(root)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.primary.opacity(0.07)))
                        }
                    }
                }

                Spacer()

                Button {
                    addRootDirectory()
                } label: {
                    Label("添加目录", systemImage: "plus")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private var formulaSummary: some View {
        HStack {
            Picker("构建环境", selection: $buildMode) {
                Text("全部").tag(FormulaCache.BuildMode?.none)
                ForEach(FormulaCache.BuildMode.allCases, id: \.self) { mode in
                    Text(mode.title + "环境").tag(Optional(mode))
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 260)
            Spacer()
            Text("\(filteredIndices.count) 个文件，共 \(ByteFormat.string(filteredIndices.reduce(0) { $0 + artifacts[$1].size }))")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private var quickSelectionBar: some View {
        let total = filteredIndices.count
        let selected = selectedArtifacts.count
        let allSelected = total > 0 && selected == total
        return HStack(spacing: 8) {
            if formulaOnly {
                Button {
                    setSelection { _ in !allSelected }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: allSelected ? "checkmark.square.fill" : (selected == 0 ? "square" : "minus.square.fill"))
                            .font(.system(size: 16, weight: .semibold))
                        Text(allSelected ? "取消全选" : "全选当前结果")
                            .font(.system(size: 13, weight: .semibold))
                        Text("\(selected)/\(total)")
                            .font(.system(size: 12))
                            .monospacedDigit()
                    }
                    .frame(minHeight: 32)
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(total == 0)
                .accessibilityValue("已选 \(selected) 个，共 \(total) 个")
            } else {
                Button("全选当前结果") { setSelection { _ in true } }.buttonStyle(.bordered).controlSize(.small)
            }
            Button("仅选 14 天未修改") { setSelection { $0.daysSinceModified >= 14 } }.buttonStyle(.bordered).controlSize(.small)
            Button("至少 100 MB") { setSelection { $0.size >= 104_857_600 } }.buttonStyle(.bordered).controlSize(.small)
            if !formulaOnly || (selected > 0 && !allSelected) {
                Button("取消选择") { setSelection { _ in false } }.buttonStyle(.bordered).controlSize(.small)
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 12))
                TextField(formulaOnly ? "搜索项目、文件或环境" : "过滤项目或类型...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(width: 170)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
        }
    }

    private var artifactsListCard: some View {
        GlassCard(padding: 0, cornerRadius: 14) {
            List {
                ForEach(filteredIndices.map { artifacts[$0] }) { item in
                    HStack(spacing: 12) {
                        Toggle("", isOn: Binding(get: { item.isSelected }, set: { value in
                            if let index = artifacts.firstIndex(where: { $0.id == item.id }) {
                                artifacts[index].isSelected = value
                            }
                        }))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                            .accessibilityLabel(item.path)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 7) {
                                if formulaOnly {
                                    Text((item.path as NSString).lastPathComponent)
                                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Text(item.projectName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)
                                StatusPill(text: item.artifactType, color: MoleTheme.plum)
                                Text(item.daysSinceModified == 0 ? "今天活跃" : "\(item.daysSinceModified) 天前修改")
                                    .font(.system(size: 12))
                                    .foregroundStyle(item.daysSinceModified >= 14 ? MoleTheme.amber : .secondary)
                            }
                            Text(abbreviateHome(item.path)).help(item.path).textSelection(.enabled)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer()

                        Text(ByteFormat.string(item.size))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(item.size >= 500_000_000 ? MoleTheme.coral : .primary)

                        Button {
                            NativeScanner.revealInFinder(item.path)
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 4)
                }
            }
            .overlay { if filteredIndices.isEmpty { Text(formulaOnly ? "没有匹配的缓存文件" : "没有匹配的目录").foregroundStyle(.secondary) } }
            .id(buildMode)
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private var footerActionBar: some View {
        GlassCard(padding: 14, cornerRadius: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已选择 \(selectedArtifacts.count) / \(filteredIndices.count) \(formulaOnly ? "个文件" : "个目录")")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text("合计 \(ByteFormat.string(totalSelectedBytes))")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(MoleTheme.plum)
                }
                Spacer()
                Button {
                    showConfirmTrash = true
                } label: {
                    Label(isMoving ? "正在移到废纸篓…" : "移到废纸篓", systemImage: "trash.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
                .buttonStyle(ActionButtonStyle(destructive: true))
                .disabled(selectedArtifacts.isEmpty)
            }
        }
    }

    // MARK: - Actions

    private func scanProjects() {
        isScanning = true
        searchText = ""
        buildMode = nil
        let roots = config.purgePaths
        Task {
            let found = formulaOnly
                ? await FormulaCache.scan(roots: roots)
                : await NativeScanner.scanPurgeArtifacts(roots: roots)
            guard roots == config.purgePaths else { isScanning = false; return }
            withAnimation {
                self.scanned = true
                self.artifacts = found
                self.isScanning = false
            }
            appState.showToast(
                title: "\(section.rawValue)扫描完成",
                subtitle: "共发现 \(found.count) \(formulaOnly ? "个缓存文件" : "处可清理目录")，合计 \(ByteFormat.string(found.reduce(0) { $0 + $1.size }))",
                icon: section.icon,
                tint: MoleTheme.plum
            )
        }
    }

    private func setSelection(_ predicate: (PurgeArtifact) -> Bool) {
        for i in filteredIndices {
            artifacts[i].isSelected = predicate(artifacts[i])
        }
    }

    private func purgeSelected() {
        let items = selectedArtifacts
        guard !items.isEmpty, !isMoving else { return }
        isMoving = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { [formulaOnly] in
                formulaOnly ? FormulaCache.trash(items) : TrashBatch(items.map { ($0.path, $0.size) })
            }.value
            artifacts.removeAll { result.moved.contains($0.path) }
            isMoving = false
            appState.reportTrash(result)
        }
    }

    private func runCLIPurgeDryRun() {
        appState.cliManager.showConsoleDrawer = true
        Task {
            await appState.previewCommand("purge")
        }
    }

    private func addRootDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "添加至扫描列表"
        if panel.runModal() == .OK, let url = panel.url {
            config.addPurgePath(url.path)
        }
    }

    private func abbreviateHome(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}
