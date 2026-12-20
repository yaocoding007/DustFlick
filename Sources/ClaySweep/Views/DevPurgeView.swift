import SwiftUI
import AppKit

struct DevPurgeView: View {
    @EnvironmentObject var appState: AppState

    @ObservedObject var config: MoleConfigStore
    @State private var scanned = false
    @State private var artifacts: [PurgeArtifact] = []
    @State private var isScanning: Bool = false
    @State private var searchText: String = ""
    @State private var showConfirmTrash: Bool = false

    private var selectedArtifacts: [PurgeArtifact] {
        artifacts.selectedVisible(matching: searchText)
    }

    private var totalSelectedBytes: UInt64 {
        selectedArtifacts.reduce(0) { $0 + $1.size }
    }

    private var filteredIndices: [Int] {
        artifacts.visibleIndices(matching: searchText)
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
                        Text("正在扫描开发目录中的 node_modules / target / dist / .build / Pods ...")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if artifacts.isEmpty {
                    EmptyStateView(
                        icon: "hammer.fill",
                        title: scanned ? "未发现可清理的构建目录" : "查找项目构建产物",
                        subtitle: "扫描 node_modules、target、.build、Pods 和 dist 等目录。扫描后自行选择要移除的项目。",
                        accent: MoleTheme.plum,
                        actionTitle: config.purgePaths.isEmpty ? "添加目录" : "开始扫描"
                    ) {
                        if config.purgePaths.isEmpty { addRootDirectory() } else { scanProjects() }
                    }
                } else {
                    quickSelectionBar
                    artifactsListCard
                    footerActionBar
                }
            }
            .padding(18)
        }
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
            Text("仅移除当前列表中勾选的目录。请先确认其中没有需要保留的文件。")
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("开发者产物清理").font(.system(size: 24, weight: .bold))
                Text("仅处理当前筛选结果中的勾选项。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                runCLIPurgeDryRun()
            } label: {
                Label("终端预览", systemImage: "terminal")
                    .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .help("在终端预览扫描结果")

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

    private var quickSelectionBar: some View {
        HStack(spacing: 8) {
            Button("全选当前结果") { setSelection { _ in true } }.buttonStyle(.bordered).controlSize(.small)
            Button("仅选 14 天未修改") { setSelection { $0.daysSinceModified >= 14 } }.buttonStyle(.bordered).controlSize(.small)
            Button("至少 100 MB") { setSelection { $0.size >= 104_857_600 } }.buttonStyle(.bordered).controlSize(.small)
            Button("取消选择") { setSelection { _ in false } }.buttonStyle(.bordered).controlSize(.small)

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 12))
                TextField("过滤项目或类型...", text: $searchText)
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
                ForEach(filteredIndices, id: \.self) { idx in
                    let item = artifacts[idx]
                    HStack(spacing: 12) {
                        Toggle("", isOn: $artifacts[idx].isSelected)
                            .labelsHidden()
                            .toggleStyle(.checkbox)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 7) {
                                Text(item.projectName)
                                    .font(.system(size: 13, weight: .semibold))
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
            .overlay { if filteredIndices.isEmpty { Text("没有匹配的目录").foregroundStyle(.secondary) } }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private var footerActionBar: some View {
        GlassCard(padding: 14, cornerRadius: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已选择 \(selectedArtifacts.count) / \(filteredIndices.count) 个可见目录")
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
                    Label("移到废纸篓", systemImage: "trash.fill")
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
        let roots = config.purgePaths
        Task {
            let found = await NativeScanner.scanPurgeArtifacts(roots: roots)
            withAnimation {
                self.scanned = true
                self.artifacts = found
                self.isScanning = false
            }
            appState.showToast(
                title: "开发产物扫描完成",
                subtitle: "共发现 \(found.count) 处可清理目录，合计 \(ByteFormat.string(found.reduce(0) { $0 + $1.size }))",
                icon: "hammer.fill",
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
        let result = TrashBatch(selectedArtifacts.map { ($0.path, $0.size) })
        artifacts.removeAll { result.moved.contains($0.path) }
        appState.reportTrash(result)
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
