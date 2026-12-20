import SwiftUI
import AppKit

struct MenuBarPopoverView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                HStack(spacing: 7) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(MoleTheme.accent)
                        .font(.system(size: 14, weight: .bold))
                    Text("DustFlick")
                        .font(.system(size: 14, weight: .bold))
                    Text("v\(appState.cliManager.activeVersion)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let score = appState.status?.healthScore {
                    StatusPill(text: "健康 \(score)", color: MoleTheme.healthColor(score: score))
                }
            }

            Divider().opacity(0.5)

            if let s = appState.status {
                VStack(spacing: 8) {
                    miniGauge(
                        icon: "cpu",
                        label: "CPU",
                        valueText: String(format: "%.1f%%", s.cpu?.usage ?? 0),
                        percent: s.cpu?.usage ?? 0
                    )
                    miniGauge(
                        icon: "memorychip",
                        label: "内存",
                        valueText: "\(ByteFormat.compactGB(s.memory?.used ?? 0)) / \(ByteFormat.compactGB(s.memory?.total ?? 0))",
                        percent: s.memory?.usedPercent ?? 0
                    )
                    if let disk = s.disks?.first {
                        miniGauge(
                            icon: "internaldrive.fill",
                            label: "磁盘",
                            valueText: "剩余 \(ByteFormat.compactGB(disk.free))",
                            percent: disk.usedPercent ?? 0
                        )
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在采集系统状态...")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }

            Divider().opacity(0.5)

            VStack(spacing: 4) {
                popoverButton(icon: "macwindow", title: "打开 DustFlick 主窗口") {
                    openMainWindow(section: appState.selectedSection)
                }
                popoverButton(icon: "sparkles", title: "深度清理预览") {
                    openMainWindow(section: .clean)
                }
                popoverButton(icon: "chart.pie.fill", title: "磁盘空间分析") {
                    openMainWindow(section: .analyze)
                }
                popoverButton(icon: "hammer.fill", title: "清理开发产物") {
                    openMainWindow(section: .purge)
                }
            }

            Divider().opacity(0.5)

            HStack {
                Button {
                    Task { await appState.refreshStatusOnce() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)

                Spacer()

                Button("退出 DustFlick") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.borderless)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 280)
        .background(MoleTheme.canvas)
        .tint(MoleTheme.accent)
    }

    private func miniGauge(icon: String, label: String, valueText: String, percent: Double) -> some View {
        let color = MoleTheme.usageColor(percent: percent)
        return VStack(spacing: 4) {
            HStack {
                Label(label, systemImage: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule()
                        .fill(color)
                        .frame(width: max(4, geo.size.width * CGFloat(min(100, max(0, percent)) / 100.0)))
                }
            }
            .frame(height: 5)
        }
    }

    private func popoverButton(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .frame(width: 18)
                    .foregroundStyle(MoleTheme.accent)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func openMainWindow(section: NavSection) {
        appState.selectedSection = section
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
