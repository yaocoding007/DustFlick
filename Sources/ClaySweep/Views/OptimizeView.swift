import SwiftUI

@MainActor
final class OptimizeSession: ObservableObject {
    @Published var isRunning = false
    @Published var useAdmin = false
    @Published var outputLines: [String] = []
    @Published var lastModeLabel: String?
    @Published var previewReady = false
}

struct OptimizeView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var session: OptimizeSession
    @ObservedObject var cli: CLIManager
    @State private var showConfirmExecute = false

    private let maintenanceTasks: [(icon: String, title: String, detail: String)] = [
        ("network.badge.shield.half.filled", "刷新 DNS 缓存", "重置 mDNSResponder 与系统解析缓存，解决域名解析滞后与网络异常。"),
        ("eye.fill", "重建 QuickLook 缩略图", "清理损坏的快速查看缓存，修复预览空白或图标错乱。"),
        ("macwindow.on.rectangle", "刷新 Finder 与 Dock 服务", "重置图标服务与桌面渲染缓存，恢复界面响应流畅度。"),
        ("cylinder.split.1x2.fill", "维护 LaunchServices 数据库", "清理重复的「打开方式」菜单项与过期应用注册表。"),
        ("stethoscope", "系统安全与健康体检", "核查系统服务、磁盘状态与异常登录项，输出清晰报告。")
    ]

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("维护范围").font(.headline)
                            ForEach(maintenanceTasks, id: \.title) { task in
                                Divider()
                                HStack(spacing: 12) {
                                    Image(systemName: task.icon).frame(width: 24).foregroundStyle(MoleTheme.accent)
                                    Text(task.title).fontWeight(.medium).frame(width: 200, alignment: .leading)
                                    Text(task.detail).foregroundStyle(.secondary)
                                    Spacer()
                                }
                            }
                        }
                    }
                    if session.lastModeLabel != nil {
                        GlassCard(padding: 16, cornerRadius: 14) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Label(session.lastModeLabel ?? "执行报告与实时输出", systemImage: "terminal.fill")
                                        .font(.system(size: 13.5, weight: .semibold))
                                    Spacer()
                                    if session.isRunning {
                                        HStack(spacing: 8) {
                                            ProgressView().controlSize(.small)
                                            Button("停止") { cli.cancelActiveProcess() }.disabled(cli.runningSection != .optimize)
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)
                                        }
                                    } else if !session.outputLines.isEmpty {
                                        Button("关闭报告") {
                                            session.outputLines = []
                                            session.lastModeLabel = nil
                                            session.previewReady = false
                                        }
                                            .buttonStyle(.borderless)
                                            .font(.system(size: 12))
                                    }
                                }

                                Divider().opacity(0.4)

                                if session.outputLines.isEmpty {
                                    Text(session.isRunning ? "等待引擎输出…" : "没有更多输出")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                        .padding(.vertical, 16)
                                } else {
                                    ScrollView {
                                        LazyVStack(alignment: .leading, spacing: 4) {
                                            ForEach(Array(session.outputLines.enumerated()), id: \.offset) { _, line in
                                                Text(line)
                                                    .font(.system(size: 12, design: .monospaced))
                                                    .foregroundStyle(lineColor(line))
                                                    .textSelection(.enabled)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .frame(minHeight: 220, maxHeight: 340)
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
        }
        .confirmationDialog("确认执行系统维护优化？", isPresented: $showConfirmExecute, titleVisibility: .visible) {
            Button(session.useAdmin ? "授权并执行优化" : "执行优化") {
                runOptimize(dryRun: false)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("ClaySweep 将刷新系统缓存与桌面服务，期间 Finder 或 Dock 可能会短暂闪烁重启。")
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("系统优化").font(.system(size: 24, weight: .bold))
                Text("先预览维护任务。执行时 Finder 和 Dock 可能短暂重启。").foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("管理员模式", isOn: $session.useAdmin).toggleStyle(.checkbox)
            if session.previewReady {
                Button("重新预览") { runOptimize(dryRun: true) }
                Button("执行优化…") { showConfirmExecute = true }
                    .buttonStyle(ActionButtonStyle())
            } else {
                Button("预览任务") { runOptimize(dryRun: true) }
                    .buttonStyle(ActionButtonStyle())
            }
        }
        .disabled(session.isRunning || cli.isRunningTask)
        .onChange(of: session.useAdmin) { session.previewReady = false; session.lastModeLabel = nil }
        .onChange(of: cli.activeVersion) { session.previewReady = false }
        .padding(20)
    }

    private func runOptimize(dryRun: Bool) {
        guard dryRun || session.previewReady else { return }
        session.previewReady = false
        session.isRunning = true
        session.outputLines = []
        session.lastModeLabel = dryRun ? "正在预览" : "正在优化"

        Task {
            do {
                let args = dryRun ? ["optimize", "--dry-run"] : ["optimize"]
                let res: CLIExecutionResult
                if !dryRun && session.useAdmin {
                    res = try await appState.cliManager.runPrivileged(arguments: args) { line, _ in
                        session.outputLines.append(line)
                    }
                } else {
                    res = try await appState.cliManager.runStreaming(arguments: args) { line, _ in
                        session.outputLines.append(line)
                    }
                }
                session.isRunning = false
                session.previewReady = dryRun
                session.lastModeLabel = dryRun ? "预览结果" : "执行报告"
                appState.showToast(
                    title: dryRun ? "优化预览完成" : "系统优化完成",
                    subtitle: "耗时 \(String(format: "%.1fs", res.duration))",
                    icon: "bolt.shield.fill",
                    tint: MoleTheme.accent
                )
                if !dryRun {
                    await appState.refreshStatusOnce()
                }
            } catch is CancellationError {
                session.isRunning = false
                session.lastModeLabel = "已取消，请核对已执行的步骤"
            } catch {
                session.isRunning = false
                session.lastModeLabel = "执行失败"
                session.outputLines.append(error.localizedDescription)
                appState.showToast(title: "执行失败", subtitle: error.localizedDescription, icon: "xmark.circle.fill", tint: MoleTheme.coral)
            }
        }
    }

    private func lineColor(_ line: String) -> Color {
        if line.contains("✓") || line.lowercased().contains("ok") || line.lowercased().contains("healthy") {
            return MoleTheme.accent
        }
        if line.contains("⚠") || line.lowercased().contains("warn") {
            return MoleTheme.amber
        }
        if line.contains("✗") || line.lowercased().contains("error") || line.lowercased().contains("fail") {
            return MoleTheme.coral
        }
        return .primary.opacity(0.85)
    }
}
