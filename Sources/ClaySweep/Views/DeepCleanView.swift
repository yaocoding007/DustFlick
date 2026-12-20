import SwiftUI

struct DeepCleanView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var session: CleanSession
    @ObservedObject var config: MoleConfigStore
    @ObservedObject var cli: CLIManager
    @State private var category = "全部"
    @State private var query = ""
    @State private var confirm = false
    @State private var saveError: String?

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text("深度清理").font(.system(size: 24, weight: .bold))
                Spacer()
                Button("保护规则（\(config.whitelistPaths.count)）") { appState.navigate(to: .settings) }
                    .disabled(session.busy)
                Button("查看终端") { cli.showConsoleDrawer = true }
            }
            switch session.phase {
            case .idle:
                landing
            case .scanning, .cleaning:
                progress
            case .review(let preview):
                review(preview)
            case .result(let title, let detail, let success):
                ScrollView {
                    EmptyStateView(icon: success ? "checkmark.circle" : "exclamationmark.circle",
                                   title: title, subtitle: detail, accent: success ? MoleTheme.accent : MoleTheme.amber)
                    adminOption
                    scanButton("重新扫描")
                }
            }
        }
        .padding(22)
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: config.whitelistPaths) { session.invalidate() }
        .onChange(of: cli.activeVersion) { session.invalidate() }
        .onChange(of: cli.activeExecutableURL) { session.invalidate() }
        .alert("保护规则未保存", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(saveError ?? "") }
    }

    private var adminOption: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("扩展扫描", isOn: $session.expanded)
            if session.expanded {
                Text("会检查更多应用和个人目录，可能请求文件夹及媒体访问权限。")
                    .font(.callout).foregroundStyle(MoleTheme.amber).fixedSize(horizontal: false, vertical: true)
                Toggle("包含系统缓存（需要管理员授权）", isOn: $session.requestAdmin)
            }
        }
        .toggleStyle(.checkbox).disabled(session.busy)
    }

    private func scanButton(_ label: String) -> some View {
        Button {
            category = "全部"
            query = ""
            session.scan(appState)
        } label: {
            Label(label, systemImage: "magnifyingglass")
        }
        .buttonStyle(ActionButtonStyle()).controlSize(.large)
        .disabled(session.busy || cli.isRunningTask)
    }

    private var landing: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image(systemName: "sparkles").font(.system(size: 34))
                    .foregroundStyle(MoleTheme.accent)
                    .frame(width: 80, height: 80).background(MoleTheme.accent.opacity(0.09), in: Circle())
                VStack(spacing: 7) {
                    Text("查看可以清理的文件").font(.title2.bold())
                    Text("扫描不会删除文件。核对清单后，再决定是否清理。").foregroundStyle(.secondary)
                }
                scanButton("扫描可清理项")
                GlassCard(padding: 20) {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("Chrome 浏览器缓存", systemImage: "globe")
                        Label("Clang 编译缓存", systemImage: "hammer")
                        Label("用户日志和诊断报告", systemImage: "doc.text")
                        Divider()
                        adminOption
                        if !session.expanded {
                            Text("常规扫描跳过下载、桌面、文稿和个人媒体库。").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: 450)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 28)
        }
    }

    private var progress: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text(progressTitle).font(.title3.bold())
            Text(session.lastLine).lineLimit(2).truncationMode(.middle).foregroundStyle(.secondary)
            Button("停止") { cli.cancelActiveProcess() }.disabled(cli.runningSection != .clean)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var progressTitle: String {
        if case .scanning = session.phase { return "正在扫描，不会删除文件" }
        return "正在清理文件"
    }

    private func review(_ preview: CleanPreview) -> some View {
        let filtered = preview.items.filter {
            (category == "全部" || $0.category == category) && (query.isEmpty || $0.path.localizedCaseInsensitiveContains(query))
        }
        let scope = preview.includesSystem ? "扩展扫描含系统缓存" : (session.expanded ? "扩展扫描" : "常规扫描")
        return VStack(spacing: 14) {
            GlassCard {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("预计可清理 \(preview.estimate)").font(.title2.bold())
                        Text("\(scope) · 共 \(preview.items.count) 条路径 · \(config.whitelistPaths.count) 条自定义保护规则")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    adminOption
                    Button("重新扫描") { category = "全部"; query = ""; session.scan(appState) }
                        .disabled(cli.isRunningTask)
                }
            }
            HStack {
                Picker("分类", selection: $category) {
                    Text("全部").tag("全部")
                    ForEach(Set(preview.items.map(\.category)).sorted(), id: \.self) { Text($0) }
                }.frame(maxWidth: 245)
                Text("显示 \(filtered.count) 条").foregroundStyle(.secondary)
                Spacer()
                TextField("搜索路径", text: $query).textFieldStyle(.roundedBorder).frame(width: 190)
            }
            List(filtered) { item in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).fontWeight(.medium).lineLimit(1)
                        Text(item.path).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle).help(item.path).textSelection(.enabled)
                    }
                    Spacer()
                    Text(item.countedInParent ? "已计入上级" : item.sizeText).monospacedDigit().fixedSize()
                    Button { NativeScanner.revealInFinder(item.path) } label: { Image(systemName: "folder") }
                        .help("在 Finder 中显示")
                    Button("保护") {
                        do {
                            try config.addWhitelistPath(item.path)
                            session.invalidate()
                            appState.showToast(title: "已保存规则，请重新扫描核对", icon: "shield.fill")
                        } catch { saveError = error.localizedDescription }
                    }.disabled(cli.isRunningTask)
                }.padding(.vertical, 4).buttonStyle(.borderless)
            }
            .listStyle(.plain).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay { if filtered.isEmpty { Text("没有匹配的路径").foregroundStyle(.secondary) } }
            HStack(spacing: 16) {
                Text("筛选仅影响显示。清理时会重新扫描全部范围，文件可能变化。\n保护规则变更后需要重新扫描。")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("确认清理范围…") { confirm = true }
                    .buttonStyle(ActionButtonStyle()).controlSize(.large)
                    .disabled(cli.isRunningTask)
            }
        }
        .confirmationDialog("清理全部扫描范围？", isPresented: $confirm, titleVisibility: .visible) {
            Button("执行清理", role: .destructive) { session.execute(appState) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("\(scope)，预览共 \(preview.items.count) 条路径，预计 \(preview.estimate)。\n引擎会重新扫描并应用保护规则，实际处理范围可能变化，也包括筛选隐藏的项目。文件可能被永久删除，无法从废纸篓恢复。")
        }
    }
}
