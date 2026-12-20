import SwiftUI
import Combine

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let subtitle: String?
    let icon: String
    let tint: Color
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedSection: NavSection = .dashboard
    @Published var showCommandPalette: Bool = false
    @Published var trashFailure: String?
    @Published var toast: ToastMessage?

    // Live system status (shared between Dashboard & Menu Bar)
    @Published var status: MoleStatusSnapshot?
    @Published var lastUpdated: Date?
    @Published var statusError: String?
    @Published var isLoadingStatus: Bool = false
    @Published var cpuHistory: [Double] = []
    @Published var memHistory: [Double] = []
    @Published var autoRefreshEnabled: Bool = true
    @Published var refreshIntervalSeconds: Double = 3.0

    let installerSession = InstallerSession()
    let diskSession = DiskSession()
    let cleanSession = CleanSession()
    let optimizeSession = OptimizeSession()
    let cliManager: CLIManager
    let cliUpdater = CLIUpdater()
    let configStore: MoleConfigStore

    private var pollingTask: Task<Void, Never>?
    private var toastDismissTask: Task<Void, Never>?

    init(cliManager: CLIManager, configStore: MoleConfigStore) {
        self.cliManager = cliManager
        self.configStore = configStore
    }

    convenience init() {
        self.init(cliManager: CLIManager(), configStore: MoleConfigStore())
        startStatusPolling()
        Task {
            // Silently check for Mole CLI updates on launch
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await self.cliUpdater.checkForUpdates(currentVersion: self.cliManager.activeVersion)
        }
    }

    func startStatusPolling() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                if self.autoRefreshEnabled || self.status == nil {
                    await self.refreshStatusOnce()
                }
                let ns = UInt64(max(1.5, self.refreshIntervalSeconds) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: ns)
            }
        }
    }

    func refreshStatusOnce() async {
        guard !isLoadingStatus else { return }
        isLoadingStatus = true
        defer { isLoadingStatus = false }

        do {
            let snap = try await cliManager.fetchStatus()
            self.lastUpdated = Date()
            self.status = snap
            self.statusError = nil
            if let cpu = snap.cpu?.usage {
                self.cpuHistory.append(cpu)
                if self.cpuHistory.count > 36 { self.cpuHistory.removeFirst() }
            }
            if let mem = snap.memory?.usedPercent {
                self.memHistory.append(mem)
                if self.memHistory.count > 36 { self.memHistory.removeFirst() }
            }
        } catch {
            self.statusError = error.localizedDescription
        }
    }

    func showToast(title: String, subtitle: String? = nil, icon: String = "checkmark.circle.fill", tint: Color = MoleTheme.accent) {
        toastDismissTask?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            toast = ToastMessage(title: title, subtitle: subtitle, icon: icon, tint: tint)
        }
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self?.toast = nil
            }
        }
    }

    func reportTrash(_ result: TrashBatch) {
        if result.failures.isEmpty {
            showToast(title: result.title, subtitle: result.summary, icon: "trash")
        } else {
            trashFailure = ([result.summary, result.title] + result.failures).joined(separator: "\n\n")
        }
        Task { await refreshStatusOnce() }
    }

    func previewCommand(_ name: String, onLine: (@MainActor @Sendable (String, Bool) -> Void)? = nil) async {
        do {
            _ = try await cliManager.runStreaming(arguments: [name, "--dry-run"], onLine: onLine)
        } catch is CancellationError {
            showToast(title: "预览已取消", icon: "stop.circle", tint: MoleTheme.amber)
        } catch {
            showToast(title: "预览失败", subtitle: error.localizedDescription, icon: "exclamationmark.triangle", tint: MoleTheme.coral)
        }
    }

    func navigate(to section: NavSection) {
        withAnimation(.snappy(duration: 0.22)) {
            selectedSection = section
        }
    }
}
