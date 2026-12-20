import SwiftUI

struct MainContentView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var cliManager: CLIManager
    @ObservedObject var cliUpdater: CLIUpdater

    @State private var hoveredSection: NavSection?
    @FocusState private var focusedSection: NavSection?

    var body: some View {
        ZStack {
            NavigationSplitView {
                sidebar
                    .navigationSplitViewColumnWidth(min: 205, ideal: 222, max: 255)
            } detail: {
                VStack(spacing: 0) {
                    detailContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if cliManager.showConsoleDrawer {
                        Divider().opacity(0.6)
                        ConsoleDrawerView(cliManager: cliManager)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .background(MoleTheme.canvas.ignoresSafeArea())
            }
            .toolbar {
                ToolbarItemGroup(placement: .automatic) {
                    Button {
                        appState.showCommandPalette = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12))
                            Text("快捷指令")
                                .font(.system(size: 12))
                            Text("⌘K")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
                        }
                        .padding(.horizontal, 6)
                    }
                    .help("打开快捷指令面板 (⌘K)")

                    Button {
                        withAnimation(.snappy) {
                            cliManager.showConsoleDrawer.toggle()
                        }
                    } label: {
                        Label("终端", systemImage: cliManager.isRunningTask ? "terminal.fill" : "terminal")
                            .foregroundStyle(cliManager.showConsoleDrawer ? MoleTheme.accent : .primary)
                    }
                    .help("显示或隐藏 Mole CLI 实时输出 (⌘L)")
                }
            }

            // Floating Command Palette (`⌘K`)
            if appState.showCommandPalette {
                CommandPaletteView(isPresented: $appState.showCommandPalette)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    .zIndex(50)
            }

            // Floating Toast Notification
            if let toast = appState.toast {
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        Image(systemName: toast.icon)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(toast.tint)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(toast.title)
                                .font(.system(size: 13, weight: .semibold))
                            if let sub = toast.subtitle, !sub.isEmpty {
                                Text(sub)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        Capsule(style: .continuous)
                            .fill(.ultraThickMaterial)
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(toast.tint.opacity(0.35), lineWidth: 1)
                            )
                    )
                    .shadow(color: Color.black.opacity(0.22), radius: 16, x: 0, y: 6)
                    .padding(.bottom, 22)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(60)
            }
        }
        .tint(MoleTheme.accent)
        .sheet(isPresented: Binding(get: { appState.trashFailure != nil }, set: { if !$0 { appState.trashFailure = nil } })) {
            VStack(alignment: .leading, spacing: 18) {
                Label("部分项目未处理", systemImage: "exclamationmark.triangle").font(.title2.bold())
                ScrollView {
                    Text(appState.trashFailure ?? "").textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("返回列表") { appState.trashFailure = nil }.keyboardShortcut(.defaultAction)
            }.padding(24).frame(width: 510, height: 350)
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(LinearGradient(colors: [MoleTheme.apricot, MoleTheme.action],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("DustFlick").font(.system(size: 16, weight: .bold))
                    Text("基于 Mole CLI").font(.system(size: 11.5)).foregroundStyle(MoleTheme.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 14)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        sidebarGroup("核心功能", [.dashboard, .clean, .analyze, .uninstall])
                        sidebarGroup("进阶维护", [.purge, .formula, .optimize, .installer, .slim])
                        sidebarGroup("系统", [.settings])
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .onChange(of: appState.selectedSection) { _, section in
                    proxy.scrollTo(section)
                }
                .onMoveCommand { direction in
                    guard direction == .up || direction == .down,
                          let index = NavSection.allCases.firstIndex(of: focusedSection ?? appState.selectedSection) else { return }
                    let next = index + (direction == .up ? -1 : 1)
                    guard NavSection.allCases.indices.contains(next) else { return }
                    focusedSection = NavSection.allCases[next]
                    appState.navigate(to: NavSection.allCases[next])
                }
            }

            VStack(spacing: 0) {
                Divider()
                Button { appState.navigate(to: .settings) } label: {
                    HStack(spacing: 7) {
                        Circle().fill(cliManager.activeExecutableURL == nil ? MoleTheme.coral : MoleTheme.sage)
                            .frame(width: 7, height: 7)
                        Text("CLI v\(cliManager.activeVersion)").font(.system(size: 12, weight: .medium, design: .monospaced))
                        Spacer(minLength: 2)
                        if case .available = cliUpdater.state {
                            Text("可更新").foregroundStyle(MoleTheme.accent)
                        } else {
                            Text(cliManager.source.rawValue).foregroundStyle(MoleTheme.muted)
                        }
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                    }
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("管理 CLI 版本与更新")
                Divider()
                Link(destination: URL(string: "https://github.com/tw93/Mole")!) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text("来源").foregroundStyle(MoleTheme.muted)
                            Text("tw93/Mole").fontWeight(.semibold)
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .medium))
                        }
                        .font(.system(size: 12.5))
                        .foregroundStyle(MoleTheme.accent)
                        HStack(spacing: 5) {
                            Image(systemName: "heart.fill").font(.system(size: 10)).foregroundStyle(MoleTheme.accent)
                            Text("感谢原作者 Tw93 和贡献者").font(.system(size: 11.5)).foregroundStyle(MoleTheme.muted)
                        }
                    }
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("在 GitHub 上查看 Tw93 的开源项目 Mole")
                .accessibilityLabel("来源 tw93/Mole，感谢原作者 Tw93 和贡献者。在 GitHub 打开项目")
            }
            .padding(.horizontal, 16)
        }
        .foregroundStyle(MoleTheme.ink)
        .background(MoleTheme.sidebar.ignoresSafeArea())
    }

    private func sidebarGroup(_ title: String, _ sections: [NavSection]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(MoleTheme.muted)
                .padding(.leading, 11)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            ForEach(sections) { section in
                sidebarRow(section)
            }
        }
    }

    private func sidebarRow(_ section: NavSection) -> some View {
        let selected = appState.selectedSection == section
        return Button { appState.navigate(to: section) } label: {
            HStack(spacing: 10) {
                Image(systemName: section.icon)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(selected ? MoleTheme.accent : MoleTheme.muted)
                Text(section.rawValue)
                    .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? MoleTheme.accent : MoleTheme.ink)
                Spacer(minLength: 0)
                if cliManager.runningSection == section {
                    ProgressView().controlSize(.small)
                } else if section == .dashboard, !selected, let score = appState.status?.healthScore {
                    Text("\(score)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(MoleTheme.healthColor(score: score))
                } else if section == .settings, case .available = cliUpdater.state {
                    Circle().fill(MoleTheme.accent).frame(width: 7, height: 7)
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 34)
            .background(selected ? MoleTheme.selection : (hoveredSection == section ? MoleTheme.ink.opacity(0.055) : .clear),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focusedSection, equals: section)
        .onHover { over in
            if over { hoveredSection = section } else if hoveredSection == section { hoveredSection = nil }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .id(section)
    }

    // MARK: - Detail Router

    @ViewBuilder
    private var detailContent: some View {
        switch appState.selectedSection {
        case .dashboard:
            DashboardView()
        case .clean:
            DeepCleanView(session: appState.cleanSession, config: appState.configStore, cli: cliManager)
        case .analyze:
            DiskAnalyzerView(session: appState.diskSession)
        case .uninstall:
            AppUninstallerView()
        case .purge:
            DevPurgeView(config: appState.configStore)
        case .formula:
            DevPurgeView(config: appState.configStore, formulaOnly: true)
        case .optimize:
            OptimizeView(session: appState.optimizeSession, cli: cliManager)
        case .installer:
            InstallerCleanerView(session: appState.installerSession)
        case .slim:
            AppSlimView()
        case .settings:
            SettingsAndEngineView(
                installer: appState.installerSession,
                cliManager: appState.cliManager,
                cliUpdater: appState.cliUpdater,
                configStore: appState.configStore
            )
        }
    }
}
