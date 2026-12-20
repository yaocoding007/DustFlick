import SwiftUI
import AppKit

// MARK: - Installer Cleaner View (`mo installer`)

struct InstallerCleanerView: View {
    @EnvironmentObject var appState: AppState

    @ObservedObject var session: InstallerSession
    private var packages: [InstallerPackage] { session.report?.packages ?? [] }
    private var unread: [String] {
        ScanFolder.allCases.compactMap { folder in
            guard let state = session.report?.access[folder], state != .read else { return nil }
            return folder.title + "（" + state.rawValue + "）"
        }
    }
    @State private var showConfirmTrash: Bool = false

    private var selected: [InstallerPackage] { packages.filter(\.isSelected) }
    private var selectedBytes: UInt64 { selected.reduce(0) { $0 + $1.size } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("遗留安装包清理").font(.system(size: 24, weight: .bold))
                    Text("仅在开始扫描后查找所选目录及其下一层中的安装包。")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    session.scan()
                } label: {
                    Label(session.report == nil ? "开始扫描" : "重新扫描", systemImage: "magnifyingglass")
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(session.scanning || session.folders.isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            HStack(spacing: 18) {
                ForEach(ScanFolder.allCases, id: \.self) { folder in
                    Toggle(folder.title, isOn: Binding(
                        get: { session.folders.contains(folder) },
                        set: { selected in
                            if selected { session.folders.insert(folder) } else { session.folders.remove(folder) }
                        }
                    )).toggleStyle(.checkbox)
                }
                Spacer()
                Text("首次访问时，macOS 可能询问权限。").font(.callout).foregroundStyle(.secondary)
            }
            .disabled(session.scanning)
            .padding(.horizontal, 20).padding(.bottom, 14)
            Divider().opacity(0.5)
            if !unread.isEmpty && !session.scanning {
                HStack {
                    Label(unread.joined(separator: "、"), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(MoleTheme.amber)
                    Spacer()
                    Button("检查文件夹权限") { PrivacySettings.openFolders() }
                }.padding(.horizontal, 20).padding(.top, 12)
            }
            if session.scanning {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.large)
                    Text("正在查找所选文件夹中的安装包…")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if session.report == nil {
                EmptyStateView(icon: "shippingbox", title: "选择要检查的文件夹",
                    subtitle: "勾选位置后点击「开始扫描」，查找 DMG、PKG、MPKG、ISO 和 XIP 文件。", accent: MoleTheme.accent)
            } else if packages.isEmpty {
                EmptyStateView(icon: unread.isEmpty ? "checkmark.seal.fill" : "folder.badge.questionmark",
                    title: unread.isEmpty ? "没有发现遗留安装包" : "部分位置未能扫描",
                    subtitle: unread.isEmpty ? "所选范围内没有匹配的文件。" : "请检查文件夹是否存在、能否访问，然后重新扫描。",
                    accent: unread.isEmpty ? MoleTheme.accent : MoleTheme.amber)
            } else {
                VStack(spacing: 14) {
                    GlassCard(padding: 0, cornerRadius: 14) {
                        List {
                            ForEach(packages.indices, id: \.self) { idx in
                                let pkg = packages[idx]
                                HStack(spacing: 12) {
                                    Toggle("", isOn: Binding(get: { pkg.isSelected }, set: { value in
                                        session.report?.packages[idx].isSelected = value
                                    }))
                                        .labelsHidden()
                                        .toggleStyle(.checkbox)

                                    Image(nsImage: NSWorkspace.shared.icon(forFile: pkg.path))
                                        .resizable()
                                        .frame(width: 28, height: 28)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(pkg.name)
                                                .font(.system(size: 13, weight: .semibold))
                                                .lineLimit(1)
                                            StatusPill(text: pkg.fileExtension, color: MoleTheme.cocoa)
                                        }
                                        Text(pkg.path).help(pkg.path).textSelection(.enabled)
                                            .font(.system(size: 12, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }

                                    Spacer()

                                    Text(ByteFormat.string(pkg.size))
                                        .font(.system(size: 13, weight: .bold, design: .monospaced))

                                    Button {
                                        NativeScanner.revealInFinder(pkg.path)
                                    } label: {
                                        Image(systemName: "folder")
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                    }

                    GlassCard(padding: 14, cornerRadius: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("已勾选 \(selected.count) / \(packages.count) 个安装包")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                Text("合计 \(ByteFormat.string(selectedBytes))")
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                    .foregroundStyle(MoleTheme.cocoa)
                            }
                            Spacer()
                            Button(selected.count == packages.count ? "取消全选" : "全选") {
                                let check = selected.count != packages.count
                                for i in packages.indices { session.report?.packages[i].isSelected = check }
                            }
                            Button {
                                showConfirmTrash = true
                            } label: {
                                Label("移到废纸篓", systemImage: "trash.fill")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .buttonStyle(ActionButtonStyle(destructive: true))
                            .disabled(selected.isEmpty)
                        }
                    }
                }
                .padding(18)
            }
        }
        .confirmationDialog("将选中的 \(selected.count) 个安装包移到废纸篓？", isPresented: $showConfirmTrash, titleVisibility: .visible) {
            Button("移到废纸篓（\(ByteFormat.string(selectedBytes))）", role: .destructive) {
                trashSelected()
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func trashSelected() {
        let result = TrashBatch(selected.map { ($0.path, $0.size) })
        session.report?.packages.removeAll { result.moved.contains($0.path) }
        appState.reportTrash(result)
    }
}

// MARK: - Universal App Architecture Slimming (`mo slim`)

struct AppSlimView: View {
    @EnvironmentObject var appState: AppState

    @State private var scanned = false
    @State private var universalApps: [UniversalAppInfo] = []
    @State private var isScanning: Bool = false
    @State private var cliLines: [String] = []
    @State private var isRunningCLI: Bool = false

    private var totalEstSavings: UInt64 {
        universalApps.reduce(0) { $0 + $1.estimatedSavings }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("应用架构瘦身").font(.system(size: 24, weight: .bold))
                    Text("检测 Apple Silicon Mac 上仍包含 Intel (x86_64) 代码切片的通用应用，评估可瘦身释放空间。")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    runSlimDryRun()
                } label: {
                    Label("终端预览", systemImage: "terminal")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .disabled(isRunningCLI)

                Button {
                    scan()
                } label: {
                    Label("扫描通用应用", systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(ActionButtonStyle())
                .disabled(isScanning)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider().opacity(0.5)

            if isScanning {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.large)
                    Text("正在通过 lipo 检查 /Applications 中每个应用的二进制架构切片...")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !scanned && cliLines.isEmpty && !isRunningCLI {
                EmptyStateView(icon: "cpu", title: "检查通用应用", subtitle: "点击「扫描通用应用」检查应用程序目录，扫描不会修改文件。", accent: MoleTheme.accent)
            } else {
                VStack(spacing: 14) {
                    GlassCard(padding: 15, cornerRadius: 12) {
                        HStack(spacing: 16) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(MoleTheme.amber)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("发现 \(universalApps.count) 个 Universal (arm64 + x86_64) 应用，预估潜在可节省 \(ByteFormat.string(totalEstSavings))")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("提示：架构瘦身会修改应用二进制签名，建议先运行 `终端预览` 查看 Mole 官方白名单过滤后的安全候选列表。")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }

                    if !cliLines.isEmpty {
                        GlassCard(padding: 12, cornerRadius: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Label("终端预览报告", systemImage: "terminal")
                                        .font(.system(size: 12, weight: .semibold))
                                    Spacer()
                                    Button("收起") { cliLines = [] }.buttonStyle(.borderless).font(.system(size: 12))
                                }
                                ScrollView {
                                    LazyVStack(alignment: .leading, spacing: 3) {
                                        ForEach(Array(cliLines.enumerated()), id: \.offset) { _, line in
                                            Text(line).font(.system(size: 12, design: .monospaced))
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(maxHeight: 150)
                            }
                        }
                    }

                    GlassCard(padding: 0, cornerRadius: 14) {
                        List(universalApps) { app in
                            HStack(spacing: 12) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.bundlePath))
                                    .resizable()
                                    .frame(width: 30, height: 30)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(app.name)
                                        .font(.system(size: 13, weight: .semibold))
                                    HStack(spacing: 6) {
                                        ForEach(app.architectures, id: \.self) { arch in
                                            StatusPill(text: arch, color: arch == "arm64" ? MoleTheme.accent : MoleTheme.amber)
                                        }
                                    }
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("总大小 \(ByteFormat.string(app.totalSize))")
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    Text("预估可省 ~\(ByteFormat.string(app.estimatedSavings))")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(MoleTheme.accent)
                                }

                                Button {
                                    NativeScanner.revealInFinder(app.bundlePath)
                                } label: {
                                    Image(systemName: "folder")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 4)
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                    }
                }
                .padding(18)
            }
        }
    }

    private func scan() {
        isScanning = true
        Task {
            let found = await NativeScanner.scanUniversalApps()
            scanned = true
            universalApps = found
            isScanning = false
        }
    }

    private func runSlimDryRun() {
        isRunningCLI = true
        cliLines = []
        Task {
            await appState.previewCommand("slim") { line, _ in
                cliLines.append(line)
            }
            isRunningCLI = false
        }
    }
}
