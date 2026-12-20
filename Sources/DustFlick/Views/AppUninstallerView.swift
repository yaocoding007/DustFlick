import SwiftUI
import AppKit

struct AppUninstallerView: View {
    @EnvironmentObject var appState: AppState

    @State private var scanned = false
    @State private var apps: [InstalledAppInfo] = []
    @State private var selectedAppID: String?
    @State private var isLoadingApps: Bool = false
    @State private var loadingID: String?
    @State private var scanToken = UUID()
    private var isLoadingRemnants: Bool { loadingID != nil && loadingID == selectedAppID }
    @State private var searchText: String = ""
    @State private var sortBySize: Bool = true
    @State private var showConfirmUninstall: Bool = false
    @State private var showConfirmResetRemnants: Bool = false

    private var filteredApps: [InstalledAppInfo] {
        let base = searchText.trimmingCharacters(in: .whitespaces).isEmpty
            ? apps
            : apps.filter {
                $0.name.localizedCaseInsensitiveContains(searchText)
                    || $0.bundleID.localizedCaseInsensitiveContains(searchText)
            }
        return sortBySize
            ? base.sorted { $0.appSize > $1.appSize }
            : base.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var selectedAppIndex: Int? {
        guard let id = selectedAppID else { return nil }
        guard filteredApps.contains(where: { $0.id == id }) else { return nil }
        return apps.firstIndex(where: { $0.id == id })
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.5)

            if isLoadingApps && apps.isEmpty {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.large)
                    Text("正在扫描 /Applications 与应用元数据...")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !scanned {
                EmptyStateView(icon: "square.grid.2x2", title: "查看已安装应用", subtitle: "点击「扫描应用」获取列表。选中应用后才会查找关联文件。", accent: MoleTheme.cocoa)
            } else {
                HSplitView {
                    appListPane
                        .frame(minWidth: 290, idealWidth: 330, maxWidth: 420)
                    detailPane
                        .frame(minWidth: 420)
                }
            }
        }
        .confirmationDialog(
            "确认卸载「\(selectedAppIndex.map { apps[$0].name } ?? "")」？",
            isPresented: $showConfirmUninstall,
            titleVisibility: .visible
        ) {
            Button("移到废纸篓（应用本体 + 选中残留）", role: .destructive) {
                performUninstall(includeAppBundle: true)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("应用本体及 \(selectedAppIndex.map { apps[$0].remnants.filter(\.isSelected).count } ?? 0) 项关联文件将移到废纸篓。共享容器可能影响其他应用。")
        }
        .confirmationDialog(
            "仅清理「\(selectedAppIndex.map { apps[$0].name } ?? "")」的缓存与配置？",
            isPresented: $showConfirmResetRemnants,
            titleVisibility: .visible
        ) {
            Button("清理选中残留项（保留应用本体）", role: .destructive) {
                performUninstall(includeAppBundle: false)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("应用本体将保留，仅移除勾选的 ~/Library 关联文件，可用于重置应用状态。")
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("智能应用卸载")
                        .font(.system(size: 22, weight: .bold))
                    StatusPill(text: scanned ? "\(apps.count) 个已安装应用" : "未扫描", color: MoleTheme.cocoa, icon: "app.badge.checkmark")
                }
                Text("仅默认勾选精确匹配的应用缓存。共享容器和配置可能包含个人数据。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Picker("", selection: $sortBySize) {
                Text("按体积").tag(true)
                Text("按名称").tag(false)
            }
            .pickerStyle(.segmented)
            .frame(width: 150)

            Button {
                reloadApps()
            } label: {
                Label(scanned ? "重新扫描" : "扫描应用", systemImage: "arrow.clockwise")
                    .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .disabled(isLoadingApps)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Left App List

    private var appListPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 12))
                TextField("搜索应用名或 Bundle ID...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
            .padding(12)

            Divider().opacity(0.4)

            List(filteredApps, selection: $selectedAppID) { app in
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.bundlePath))
                        .resizable()
                        .frame(width: 34, height: 34)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Text(app.bundleID.isEmpty ? "v\(app.version)" : "\(app.bundleID)")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Text(ByteFormat.string(app.appSize))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .tag(app.id)
            }
            .listStyle(.inset)
            .onChange(of: selectedAppID) { _, newID in
                if let newID { loadRemnants(for: newID) }
            }
        }
    }

    // MARK: - Right Inspector

    @ViewBuilder
    private var detailPane: some View {
        if let idx = selectedAppIndex {
            let app = apps[idx]
            let selectedRemnantBytes = app.remnants.filter(\.isSelected).reduce(0 as UInt64) { $0 + $1.size }
            let totalUninstallBytes = app.appSize + selectedRemnantBytes

            VStack(spacing: 14) {
                GlassCard(padding: 18, cornerRadius: 14) {
                    HStack(spacing: 16) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.bundlePath))
                            .resizable()
                            .frame(width: 58, height: 58)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(app.name)
                                    .font(.system(size: 20, weight: .bold))
                                StatusPill(text: "v\(app.version)", color: .secondary)
                            }
                            Text(app.bundleID.isEmpty ? app.bundlePath : app.bundleID)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 14) {
                                Text("应用本体：\(ByteFormat.string(app.appSize))")
                                Text("已选 \(app.remnants.filter(\.isSelected).count) / \(app.remnants.count) 项（\(ByteFormat.string(selectedRemnantBytes))）")
                                    .foregroundStyle(app.remnants.isEmpty ? .secondary : MoleTheme.amber)
                            }
                            .font(.system(size: 12, weight: .medium))
                        }

                        Spacer()

                        Button {
                            NativeScanner.revealInFinder(app.bundlePath)
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.bordered)
                        .help("在 Finder 中显示应用本体")
                    }
                }

                // Remnants list
                GlassCard(padding: 0, cornerRadius: 14) {
                    VStack(spacing: 0) {
                        HStack {
                            Label("关联残留文件与偏好设置", systemImage: "doc.on.doc.fill")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            if isLoadingRemnants {
                                ProgressView().controlSize(.small)
                            } else if !app.remnants.isEmpty {
                                Button("全选") {
                                    for i in apps[idx].remnants.indices { apps[idx].remnants[i].isSelected = true }
                                }.buttonStyle(.borderless).font(.system(size: 12))
                                Button("全不选") {
                                    for i in apps[idx].remnants.indices { apps[idx].remnants[i].isSelected = false }
                                }.buttonStyle(.borderless).font(.system(size: 12))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        Divider().opacity(0.5)

                        if isLoadingRemnants {
                            VStack(spacing: 10) {
                                ProgressView()
                                Text("正在深度搜索 ~/Library 关联残留...")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else if app.remnants.isEmpty {
                            EmptyStateView(
                                icon: "checkmark.circle",
                                title: "未发现关联残留",
                                subtitle: "该应用目前非常干净，未在 ~/Library 中找到对应的配置或缓存目录。",
                                accent: MoleTheme.accent
                            )
                        } else {
                            List {
                                ForEach(apps[idx].remnants.indices, id: \.self) { rIdx in
                                    let remnant = apps[idx].remnants[rIdx]
                                    HStack(spacing: 10) {
                                        Toggle("", isOn: $apps[idx].remnants[rIdx].isSelected)
                                            .labelsHidden()
                                            .toggleStyle(.checkbox)

                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                StatusPill(text: remnant.kind, color: MoleTheme.cocoa)
                                                Text(URL(fileURLWithPath: remnant.path).lastPathComponent)
                                                    .font(.system(size: 13, weight: .medium))
                                                    .lineLimit(1)
                                            }
                                            Text(remnant.path).help(remnant.path).textSelection(.enabled)
                                                .font(.system(size: 12, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }

                                        Spacer()

                                        Text(ByteFormat.string(remnant.size))
                                            .font(.system(size: 12, weight: .semibold, design: .monospaced))

                                        Button {
                                            NativeScanner.revealInFinder(remnant.path)
                                        } label: {
                                            Image(systemName: "folder")
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    .padding(.vertical, 3)
                                }
                            }
                            .listStyle(.plain)
                            .scrollContentBackground(.hidden)
                        }
                    }
                }

                // Bottom action bar
                GlassCard(padding: 14, cornerRadius: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("移入废纸篓合计")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Text(ByteFormat.string(totalUninstallBytes))
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .foregroundStyle(MoleTheme.coral)
                        }
                        Spacer()

                        if !app.remnants.filter(\.isSelected).isEmpty {
                            Button {
                                showConfirmResetRemnants = true
                            } label: {
                                Label("仅移除勾选项…", systemImage: "arrow.counterclockwise")
                                    .font(.system(size: 13))
                            }
                            .buttonStyle(.bordered)
                        }

                        Button {
                            showConfirmUninstall = true
                        } label: {
                            Label("卸载应用…", systemImage: "trash.fill")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .buttonStyle(ActionButtonStyle(destructive: true))
                    }
                }
                .disabled(isLoadingRemnants || isLoadingApps)
            }
            .padding(18)
        } else {
            EmptyStateView(
                icon: "app.badge.checkmark",
                title: "选择左侧任意应用",
                subtitle: "点击任意应用程序即可自动透视其所有关联缓存、偏好设置、沙盒容器与启动代理。",
                accent: MoleTheme.cocoa
            )
        }
    }

    // MARK: - Logic

    private func reloadApps() {
        isLoadingApps = true
        Task {
            let scanned = await NativeScanner.scanInstalledApps()
            self.scanned = true
            self.apps = scanned
            self.isLoadingApps = false
            if let id = selectedAppID, scanned.contains(where: { $0.id == id }) {
                loadRemnants(for: id)
            } else {
                selectedAppID = nil
            }
        }
    }

    private func loadRemnants(for appID: String) {
        guard let idx = apps.firstIndex(where: { $0.id == appID }) else { return }
        let app = apps[idx]
        loadingID = appID
        scanToken = UUID()
        let token = scanToken
        Task {
            let found = await NativeScanner.findRemnants(for: app)
            guard scanToken == token else { return }
            if let currentIdx = apps.firstIndex(where: { $0.id == appID }) {
                apps[currentIdx].remnants = found
            }
            loadingID = nil
        }
    }

    private func performUninstall(includeAppBundle: Bool) {
        guard let idx = selectedAppIndex else { return }
        let app = apps[idx]
        let selectedRemnants = app.remnants.filter(\.isSelected)
        guard !isLoadingApps, !isLoadingRemnants else { return }
        var targets = selectedRemnants.map { ($0.path, $0.size) }
        if includeAppBundle { targets.append((app.bundlePath, app.appSize)) }
        let result = TrashBatch(targets)
        if result.moved.contains(app.bundlePath) {
            apps.remove(at: idx)
            selectedAppID = nil
        } else {
            apps[idx].remnants.removeAll { result.moved.contains($0.path) }
        }
        appState.reportTrash(result)
    }
}
