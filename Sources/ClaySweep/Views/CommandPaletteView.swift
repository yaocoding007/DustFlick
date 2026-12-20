import SwiftUI

struct PaletteAction: Identifiable {
    enum ID: Hashable {
        case navigate(NavSection), refresh, update, console, config
    }
    let id: ID
    let title: String
    let subtitle: String
    let icon: String
    let shortcut: String?
    let color: Color
    let run: @MainActor () -> Void
}

struct CommandPaletteView: View {
    @EnvironmentObject var appState: AppState
    @Binding var isPresented: Bool

    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var isSearchFocused: Bool

    private var allActions: [PaletteAction] {
        var list: [PaletteAction] = NavSection.allCases.map { section in
            PaletteAction(
                id: .navigate(section), title: section.rawValue,
                subtitle: "\(section.subtitle) · \(section.cliCommand)",
                icon: section.icon,
                shortcut: "⌘\(section.shortcutIndex)",
                color: MoleTheme.accent
            ) {
                appState.navigate(to: section)
            }
        }

        list.append(contentsOf: [
            PaletteAction(
                id: .refresh, title: "刷新系统健康状态",
                subtitle: "立即执行 mo status --json 更新 CPU / 内存 / 磁盘数据",
                icon: "arrow.clockwise",
                shortcut: "⌘R",
                color: MoleTheme.cocoa
            ) {
                Task { await appState.refreshStatusOnce() }
            },
            PaletteAction(
                id: .update, title: "检查 Mole CLI 最新版本",
                subtitle: "联网检查 tw93/Mole 官方最新 Release 并支持一键热更新",
                icon: "arrow.down.circle.fill",
                shortcut: nil,
                color: MoleTheme.plum
            ) {
                appState.navigate(to: .settings)
                Task { await appState.cliUpdater.checkForUpdates(currentVersion: appState.cliManager.activeVersion) }
            },
            PaletteAction(
                id: .console, title: appState.cliManager.showConsoleDrawer ? "隐藏实时 CLI 终端抽屉" : "显示实时 CLI 终端抽屉",
                subtitle: "查看内置 Mole CLI 执行的真实命令与实时流式日志",
                icon: "terminal.fill",
                shortcut: "⌘L",
                color: MoleTheme.amber
            ) {
                withAnimation(.snappy) {
                    appState.cliManager.showConsoleDrawer.toggle()
                }
            },
            PaletteAction(
                id: .config, title: "在 Finder 中打开 Mole 配置目录",
                subtitle: "~/.config/mole（白名单、扫描目录与预检清单）",
                icon: "folder.fill",
                shortcut: nil,
                color: .secondary
            ) {
                try? FileManager.default.createDirectory(at: MoleConfigStore.configDir, withIntermediateDirectories: true)
                NativeScanner.revealInFinder(MoleConfigStore.configDir.path)
            }
        ])
        return list
    }

    private var filtered: [PaletteAction] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return allActions }
        return allActions.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.subtitle.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture { isPresented = false }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(MoleTheme.accent)
                    TextField("快速跳转模块或执行命令...（输入关键词，回车直达）", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .focused($isSearchFocused)
                        .onSubmit { triggerSelected() }
                    Text("ESC")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                Divider().opacity(0.5)

                ScrollViewReader { proxy in
                    ScrollView {
                        if filtered.isEmpty {
                            Text("没有匹配的指令，试试其他关键词").foregroundStyle(.secondary).padding(28)
                        }
                        VStack(spacing: 4) {
                            ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, item in
                                let isSelected = idx == selectedIndex
                                Button {
                                    item.run()
                                    isPresented = false
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: item.icon)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(isSelected ? .white : item.color)
                                            .frame(width: 28, height: 28)
                                            .background(
                                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                    .fill(isSelected ? MoleTheme.action : item.color.opacity(0.14))
                                            )

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(.system(size: 13.5, weight: .semibold))
                                                .foregroundStyle(.primary)
                                            Text(item.subtitle)
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }

                                        Spacer()

                                        if let sc = item.shortcut {
                                            Text(sc)
                                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.07)))
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(isSelected ? MoleTheme.selection : Color.clear)
                                    )
                                }
                                .buttonStyle(.plain)
                                .id(idx)
                                .onHover { hovering in
                                    if hovering { selectedIndex = idx }
                                }
                            }
                        }
                        .padding(10)
                    }
                    .onChange(of: selectedIndex) { _, index in proxy.scrollTo(index) }
                    .onChange(of: query) { _, _ in proxy.scrollTo(0, anchor: .top) }
                }
                .frame(maxHeight: 360)
            }
            .frame(width: 560)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(MoleTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                    )
            )
            .shadow(color: Color.black.opacity(0.28), radius: 30, x: 0, y: 12)
            .onAppear {
                isSearchFocused = true
                selectedIndex = 0
            }
            .onChange(of: query) { _, _ in
                selectedIndex = 0
            }
            .onKeyPress(.upArrow) {
                if !filtered.isEmpty {
                    selectedIndex = (selectedIndex - 1 + filtered.count) % filtered.count
                }
                return .handled
            }
            .onKeyPress(.downArrow) {
                if !filtered.isEmpty {
                    selectedIndex = (selectedIndex + 1) % filtered.count
                }
                return .handled
            }
            .onKeyPress(.escape) {
                isPresented = false
                return .handled
            }
        }
    }

    private func triggerSelected() {
        guard !filtered.isEmpty else { return }
        let idx = min(selectedIndex, filtered.count - 1)
        filtered[idx].run()
        isPresented = false
    }
}
