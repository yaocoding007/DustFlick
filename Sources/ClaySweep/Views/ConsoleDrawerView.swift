import SwiftUI
import AppKit

struct ConsoleDrawerView: View {
    @ObservedObject var cliManager: CLIManager

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "terminal.fill")
                    .foregroundStyle(MoleTheme.accent)
                    .font(.system(size: 12))
                Text("Mole CLI 实时终端输出")
                    .font(.system(size: 12, weight: .semibold))
                if cliManager.isRunningTask {
                    ProgressView().controlSize(.mini)
                    Text(cliManager.currentCommandDisplay)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(MoleTheme.cocoa)
                }
                Spacer()

                if cliManager.isRunningTask {
                    Button("中断") {
                        cliManager.cancelActiveProcess()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                Button("复制全部") {
                    let all = cliManager.consoleLogs.map(\.line).joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(all, forType: .string)
                }
                .buttonStyle(.borderless)
                .font(.system(size: 12))

                Button("清空") {
                    cliManager.clearLogs()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 12))

                Button {
                    withAnimation(.snappy) {
                        cliManager.showConsoleDrawer = false
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(MoleTheme.surface)

            Divider().opacity(0.5)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        if cliManager.consoleLogs.isEmpty {
                            Text("暂无 CLI 执行日志。运行任何 Mole 扫描或清理任务时，真实命令行输出将实时显示在此处。")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 8)
                        } else {
                            ForEach(cliManager.consoleLogs) { entry in
                                Text(entry.line)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(entry.isError ? MoleTheme.coral : (entry.line.hasPrefix("$ ") ? MoleTheme.cocoa : .primary.opacity(0.88)))
                                    .textSelection(.enabled)
                                    .id(entry.id)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
                .background(MoleTheme.sidebar)
                .onChange(of: cliManager.consoleLogs.count) { _, _ in
                    if let last = cliManager.consoleLogs.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
            .frame(height: 175)
        }
    }
}
