import SwiftUI
import AppKit

enum PrivacySettings {
    static func openFolders() { open("Privacy_FilesAndFolders") }
    static func open(_ section: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + section) {
            NSWorkspace.shared.open(url)
        }
    }
}

struct SettingsAndEngineView: View {
    @ObservedObject var installer: InstallerSession
    @EnvironmentObject var appState: AppState
    @ObservedObject var cliManager: CLIManager
    @ObservedObject var cliUpdater: CLIUpdater
    @ObservedObject var configStore: MoleConfigStore

    @State private var newWhitelistText: String = ""
    @State private var touchIDStatus: String = "点击检测"
    @State private var isCheckingTouchID: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("引擎与设置")
                        .font(.system(size: 24, weight: .bold))
                    Text("管理引擎版本、授权、保护规则与操作记录。")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }

                privacyCard
                cliEngineCard.disabled(cliManager.isRunningTask)
                touchIDAndRefreshCard
                whitelistCard.disabled(appState.cleanSession.busy)
                operationLogsCard
            }
            .padding(22)
        }
        .onAppear {
            configStore.reloadAll()
        }
    }

    private var privacyCard: some View {
        GlassCard(padding: 18, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Label("隐私与访问权限", systemImage: "hand.raised.fill").font(.headline)
                Text("以下为本次启动后安装包扫描的读取结果。打开设置不会申请权限。")
                    .font(.callout).foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    ForEach(ScanFolder.allCases, id: \.self) { folder in
                        Text(folder.title + " · " + (installer.lastAccess[folder]?.rawValue ?? "未扫描"))
                    }
                    Spacer()
                    Button("文件与文件夹…") { PrivacySettings.openFolders() }
                }
                Divider()
                HStack {
                    Text("常规清理跳过个人媒体库。扩展扫描可能请求额外权限。")
                    Spacer()
                    Button("媒体与 Apple Music…") { PrivacySettings.open("Privacy_Media") }
                }
                DisclosureGroup("高级权限") {
                    HStack {
                        Text("常规使用无需完全磁盘访问权限。仅在需要处理受限目录时考虑开启。")
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("完全磁盘访问权限…") { PrivacySettings.open("Privacy_AllFiles") }
                    }.padding(.top, 6)
                }
            }
        }
    }

    // MARK: - 1. Bundled CLI Engine & Auto-Updater

    private var cliEngineCard: some View {
        GlassCard(padding: 18, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Label("Mole CLI 核心引擎", systemImage: "cpu.fill")
                                .font(.system(size: 16, weight: .bold))
                            StatusPill(text: "v\(cliManager.activeVersion)", color: MoleTheme.sage, icon: "checkmark.seal.fill")
                            StatusPill(text: cliManager.source.rawValue, color: cliManager.source == .updated ? MoleTheme.cocoa : MoleTheme.plum)
                        }
                        if let path = cliManager.activeExecutableURL?.path {
                            Text(path)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        if cliManager.source == .updated, let bundled = cliManager.bundledVersion {
                            Button("恢复内置 (\(bundled))") {
                                cliUpdater.rollbackToBundled(cliManager: cliManager)
                                appState.showToast(title: "已切换回应用内置版本", subtitle: bundled, icon: "arrow.uturn.backward")
                            }
                            .buttonStyle(.bordered)
                        }

                        Button {
                            Task {
                                await cliUpdater.checkForUpdates(currentVersion: cliManager.activeVersion)
                            }
                        } label: {
                            Label("检查最新版", systemImage: "arrow.triangle.2.circlepath")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .buttonStyle(ActionButtonStyle())
                        .disabled(isUpdatingNow)
                    }
                }

                // Engine component health pills
                HStack(spacing: 12) {
                    engineBadge(name: "mole 核心脚本", ok: cliManager.activeExecutableURL != nil)
                    engineBadge(name: "status-go 监控引擎", ok: cliManager.hasStatusBinary)
                    engineBadge(name: "analyze-go 磁盘引擎", ok: cliManager.hasAnalyzeBinary)
                    if let bundled = cliManager.bundledVersion {
                        Text("App 内置基线：\(bundled)")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }

                // Updater interactive status box
                updaterStatusBox
            }
        }
    }

    private var isUpdatingNow: Bool {
        if case .checking = cliUpdater.state { return true }
        if case .downloading = cliUpdater.state { return true }
        return false
    }

    @ViewBuilder
    private var updaterStatusBox: some View {
        switch cliUpdater.state {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("正在查询 tw93/Mole 官方最新 Release...")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.05)))

        case .upToDate(let version):
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(MoleTheme.sage)
                Text("当前已是官方最新版本 (v\(version))。")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Button("强制重新下载安装") {
                    Task { await cliUpdater.installLatest(tag: "V\(version)", cliManager: cliManager) }
                }
                .buttonStyle(.borderless)
                .font(.system(size: 12))
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 9).fill(MoleTheme.sage.opacity(0.10)))

        case .available(let tag, let version, let notes):
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "sparkles").foregroundStyle(MoleTheme.cocoa)
                    Text("发现新版本 Mole CLI \(tag)（当前 v\(cliManager.activeVersion) → 最新 v\(version)）")
                        .font(.system(size: 13, weight: .bold))
                    Spacer()
                    Button {
                        Task { await cliUpdater.installLatest(tag: tag, cliManager: cliManager) }
                    } label: {
                        Label("立即更新并热切换", systemImage: "arrow.down.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(ActionButtonStyle())
                }
                if !notes.isEmpty {
                    Text(notes.prefix(380))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(5)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(MoleTheme.cocoa.opacity(0.11)))

        case .downloading(let progressText):
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(progressText)
                    .font(.system(size: 13, weight: .medium))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9).fill(MoleTheme.cocoa.opacity(0.10)))

        case .installed(let version):
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(MoleTheme.sage)
                Text("已成功热更新至 Mole CLI v\(version)，所有功能已立即生效，无需重启应用！")
                    .font(.system(size: 13, weight: .semibold))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9).fill(MoleTheme.sage.opacity(0.12)))

        case .failed(let message):
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(MoleTheme.coral)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(MoleTheme.coral)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9).fill(MoleTheme.coral.opacity(0.10)))
        }
    }

    private func engineBadge(name: String, ok: Bool) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(ok ? MoleTheme.sage : MoleTheme.coral)
                .frame(width: 7, height: 7)
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.primary.opacity(0.05)))
    }

    // MARK: - 2. Touch ID & Polling

    private var touchIDAndRefreshCard: some View {
        HStack(spacing: 14) {
            GlassCard(padding: 16, cornerRadius: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Touch ID 授权", systemImage: "touchid")
                            .font(.system(size: 14, weight: .semibold))
                        Spacer()
                        StatusPill(text: touchIDStatus, color: touchIDStatus.contains("已启用") ? MoleTheme.sage : .secondary)
                    }
                    Text("允许在支持的终端中使用指纹授权 sudo 操作。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        if touchIDStatus == "已启用" || touchIDStatus == "未启用" {
                            Button(touchIDStatus == "已启用" ? "关闭 Touch ID" : "启用 Touch ID") {
                                runTouchID(action: touchIDStatus == "已启用" ? "disable" : "enable")
                            }
                            .disabled(isCheckingTouchID || cliManager.isRunningTask)
                        }
                        Button("刷新状态") { probeTouchIDStatus() }
                            .buttonStyle(.borderless)
                            .controlSize(.small)
                            .disabled(isCheckingTouchID)
                    }
                }
            }

            GlassCard(padding: 16, cornerRadius: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Label("实时监控刷新频率", systemImage: "timer")
                        .font(.system(size: 14, weight: .semibold))
                    Text("调节概览仪表盘与菜单栏的 `mo status --json` 轮询间隔。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    HStack {
                        Slider(value: $appState.refreshIntervalSeconds, in: 2...10, step: 1) {
                            Text("刷新间隔")
                        }
                        Text("\(Int(appState.refreshIntervalSeconds)) 秒")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }
        }
    }

    // MARK: - 3. Whitelist Manager

    private var whitelistCard: some View {
        GlassCard(padding: 16, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("安全清理白名单 (`~/.config/mole/whitelist`)", systemImage: "shield.lefthalf.filled")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Button {
                        pickWhitelistFolder()
                    } label: {
                        Label("选择保护目录...", systemImage: "folder.badge.plus")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 8) {
                    TextField("输入要保护的路径或匹配模式，例如 ~/Library/Caches/com.my.app", text: $newWhitelistText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .onSubmit {
                            addWhitelistInput()
                        }
                    Button("添加规则") { addWhitelistInput() }
                        .buttonStyle(ActionButtonStyle())
                        .disabled(newWhitelistText.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                if configStore.whitelistPaths.isEmpty {
                    Text("当前无自定义白名单规则（Mole 默认内置系统安全保护）。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: 6) {
                        ForEach(configStore.whitelistPaths, id: \.self) { path in
                            HStack {
                                Image(systemName: "shield.fill")
                                    .foregroundStyle(MoleTheme.sage)
                                    .font(.system(size: 12))
                                Text(path)
                                    .font(.system(size: 12, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button {
                                    changeRules { try configStore.removeWhitelistPath(path) }
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(MoleTheme.coral)
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Operation Logs

    private var operationLogsCard: some View {
        GlassCard(padding: 16, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("历史操作审计日志 (`operations.log`)", systemImage: "clock.arrow.circlepath")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    Button("在 Finder 中打开日志") {
                        NativeScanner.revealInFinder(MoleConfigStore.operationsLogURL.path)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button("刷新") {
                        configStore.reloadOperationLogs()
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }

                if configStore.recentOperations.isEmpty {
                    Text("暂无清理历史记录。执行清理或优化后将自动记录在此处。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(configStore.recentOperations.prefix(80).enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 200)
                }
            }
        }
    }

    // MARK: - Helpers

    private func changeRules(_ change: () throws -> Void) {
        do {
            try change()
            appState.cleanSession.invalidate()
        } catch {
            appState.showToast(title: "规则保存失败", subtitle: error.localizedDescription, icon: "exclamationmark.triangle", tint: MoleTheme.coral)
        }
    }

    private func addWhitelistInput() {
        let trimmed = newWhitelistText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        changeRules {
            try configStore.addWhitelistPath(trimmed)
            newWhitelistText = ""
            appState.showToast(title: "已保存保护规则", subtitle: trimmed, icon: "shield.fill")
        }
    }

    private func pickWhitelistFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "加入白名单"
        if panel.runModal() == .OK, let url = panel.url {
            changeRules {
                try configStore.addWhitelistPath(url.path)
                appState.showToast(title: "已保存保护规则", subtitle: url.lastPathComponent, icon: "shield.fill")
            }
        }
    }

    private func probeTouchIDStatus() {
        isCheckingTouchID = true
        Task {
            if let res = try? await cliManager.runQuiet(arguments: ["touchid", "status"]) {
                let low = CLIManager.stripANSI(res.stdout).lowercased()
                if low.contains("enabled") || low.contains("active") {
                    touchIDStatus = "已启用"
                } else if low.contains("disabled") || low.contains("not") {
                    touchIDStatus = "未启用"
                } else {
                    touchIDStatus = "未知"
                }
            }
            isCheckingTouchID = false
        }
    }

    private func runTouchID(action: String) {
        Task {
            do {
                _ = try await cliManager.runPrivileged(arguments: ["touchid", action])
                probeTouchIDStatus()
                appState.showToast(
                    title: action == "enable" ? "已请求启用 Touch ID" : "已请求关闭 Touch ID",
                    subtitle: "可通过 `sudo -v` 验证",
                    icon: "touchid"
                )
            } catch {
                appState.showToast(title: "操作失败", subtitle: error.localizedDescription, icon: "xmark.circle.fill", tint: MoleTheme.coral)
            }
        }
    }
}
