import SwiftUI
import AppKit

@main
struct DustFlickApp: App {
    @StateObject private var appState = AppState()

    init() {
        // Ensure app activates cleanly as a regular macOS GUI app even when launched from SwiftPM CLI
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("DustFlick", id: "main") {
            MainContentView(
                cliManager: appState.cliManager,
                cliUpdater: appState.cliUpdater
            )
            .environmentObject(appState)
            .frame(minWidth: 980, minHeight: 650)
            .onAppear {
                NSApp.activate(ignoringOtherApps: true)
            }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1160, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandMenu("导航与指令") {
                Button("快捷指令面板...") {
                    appState.showCommandPalette.toggle()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("显示/隐藏 CLI 终端") {
                    withAnimation(.snappy) {
                        appState.cliManager.showConsoleDrawer.toggle()
                    }
                }
                .keyboardShortcut("l", modifiers: .command)

                Button("刷新系统状态") {
                    Task { await appState.refreshStatusOnce() }
                }
                .keyboardShortcut("r", modifiers: .command)

                Divider()

                ForEach(NavSection.allCases) { section in
                    Button(section.rawValue) {
                        appState.navigate(to: section)
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(section.shortcutIndex)")), modifiers: .command)
                }
            }
        }

        // Persistent Native macOS Menu Bar Status Monitor
        MenuBarExtra {
            MenuBarPopoverView()
                .environmentObject(appState)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                if let score = appState.status?.healthScore {
                    Text("\(score)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
