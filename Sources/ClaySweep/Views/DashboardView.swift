import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var appState: AppState

    @State private var memorySort = false
    @State private var expanded = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerBar

                    if let status = appState.status {
                        if let error = appState.statusError {
                            Label("刷新失败，正在显示上次结果。点击刷新重试。", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(MoleTheme.amber).help(error)
                        }
                        heroHealthCard(status, proxy: proxy)
                        telemetryGrid(status)
                        topProcessesCard(status).id("processes")
                        DisclosureGroup("设备详情", isExpanded: $expanded) {
                            hardwareStrip(status).padding(.top, 10)
                        }.font(.headline)
                    } else if let error = appState.statusError {
                        EmptyStateView(
                            icon: "exclamationmark.triangle.fill",
                            title: "无法读取系统状态",
                            subtitle: error,
                            accent: MoleTheme.amber,
                            actionTitle: "重试采集"
                        ) {
                            Task { await appState.refreshStatusOnce() }
                        }
                        .frame(minHeight: 360)
                    } else {
                        VStack(spacing: 14) {
                            ProgressView()
                                .controlSize(.large)
                            Text("正在采集系统状态…")
                                .font(.system(size: 13))
                                .foregroundStyle(MoleTheme.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 340)
                    }
                }
                .padding(22)
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("系统健康概览").foregroundStyle(MoleTheme.ink)
                    .font(.system(size: 24, weight: .bold))
                if let hw = appState.status?.hardware {
                    Text("\(hw.model ?? "Mac") · \(hw.cpuModel ?? "") · \(hw.totalRam ?? "") · \(hw.osVersion ?? "")")
                        .font(.system(size: 13))
                        .foregroundStyle(MoleTheme.muted)
                } else {
                    Text("处理器、内存与磁盘")
                        .font(.system(size: 13))
                        .foregroundStyle(MoleTheme.muted)
                }
            }

            Spacer()

            HStack(spacing: 10) {
                if let updated = appState.lastUpdated {
                    Text(updated, format: .dateTime.hour().minute().second()).monospacedDigit()
                        .font(.callout).foregroundStyle(MoleTheme.muted).help("上次成功刷新时间")
                }
                Toggle(isOn: $appState.autoRefreshEnabled) {
                    Text("实时监控")
                        .font(.system(size: 12, weight: .medium))
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Button {
                    Task { await appState.refreshStatusOnce() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(.bordered)
                .disabled(appState.isLoadingStatus)
            }
        }
    }

    // MARK: - Hero Health Ring Card

    private func heroHealthCard(_ status: MoleStatusSnapshot, proxy: ScrollViewProxy) -> some View {
        let score = status.healthScore ?? 0
        let ringColor = MoleTheme.healthColor(score: score)
        let disk = status.disks?.first
        let full = (disk?.usedPercent ?? 0) >= 85
        let cpu = (status.cpu?.usage ?? 0) >= 80
        let memory = ["warn", "critical", "warning"].contains(status.memory?.pressure?.lowercased() ?? "")
        let title = full ? "磁盘空间紧张" : cpu ? "处理器负载较高" : memory ? "内存压力偏高" : MoleTheme.healthLabel(score: score)
        let message = full ? "查看大文件和目录占用，决定哪些文件可以移除。" :
            cpu ? "先查看高占用进程，确认是否有任务仍在运行。" :
            memory ? "检查正在运行的应用，保存工作后退出闲置应用。" :
            "查看磁盘使用情况，或扫描可以清理的缓存和日志。"


        return GlassCard(padding: 20, cornerRadius: 16, highlighted: true) {
            HStack(spacing: 24) {
                // Animated Score Ring
                ZStack {
                    Circle()
                        .stroke(ringColor.opacity(0.16), lineWidth: 9)
                    Circle()
                        .trim(from: 0, to: CGFloat(max(0, min(100, score))) / 100.0)
                        .stroke(
                            AngularGradient(
                                colors: [ringColor, score >= 80 ? MoleTheme.apricot : ringColor.opacity(0.68), ringColor],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.7, dampingFraction: 0.8), value: score)

                    VStack(spacing: 1) {
                        Text("\(score)")
                            .font(.system(size: 29, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Text("健康分")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(MoleTheme.muted)
                    }
                }
                .frame(width: 94, height: 94)

                VStack(alignment: .leading, spacing: 7) {
                    Text(title).font(.system(size: 20, weight: .bold)).foregroundStyle(MoleTheme.ink)
                    Text(message).font(.system(size: 13)).foregroundStyle(MoleTheme.muted)
                    HStack(spacing: 14) {
                        if let disk {
                            Label("可用 \(ByteFormat.compactGB(disk.free))", systemImage: "internaldrive")
                        }
                        if let uptime = status.uptime {
                            Label("已运行 \(uptime)", systemImage: "clock")
                        }
                    }
                    .font(.callout).foregroundStyle(MoleTheme.muted)
                }
                Spacer(minLength: 0)
                VStack(spacing: 10) {
                    Button {
                        if full {
                            appState.navigate(to: .analyze)
                        } else if cpu || memory {
                            memorySort = !cpu
                            withAnimation { proxy.scrollTo("processes", anchor: .center) }
                        } else {
                            appState.navigate(to: .clean)
                        }
                    } label: {
                        Text(full ? "分析磁盘空间" : cpu ? "查看 CPU 占用" : memory ? "查看内存占用" : "前往深度清理")
                            .frame(width: 110)
                    }
                    .buttonStyle(ActionButtonStyle()).controlSize(.large)
                    Button(full ? "前往深度清理" : "分析磁盘空间") {
                        appState.navigate(to: full ? .clean : .analyze)
                    }.buttonStyle(.link).foregroundStyle(MoleTheme.accent)
                }
            }
            .padding(.horizontal, 6)
        }
    }

    // MARK: - Telemetry Grid (CPU / Memory / Storage)

    private func telemetryGrid(_ status: MoleStatusSnapshot) -> some View {
        HStack(alignment: .top, spacing: 12) {
            cpuCard(status.cpu)
            memoryCard(status.memory)
            diskCard(status.disks?.first, diskIO: status.diskIO)
        }
    }

    private func cpuCard(_ cpu: MoleStatusSnapshot.CPUInfo?) -> some View {
        let usage = cpu?.usage ?? 0
        let accent = MoleTheme.usageColor(percent: usage)
        return GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("处理器", systemImage: "cpu")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MoleTheme.muted)
                    Spacer()
                    if let c = cpu?.logicalCPU ?? cpu?.coreCount {
                        Text("\(c) 核心").font(.callout).foregroundStyle(MoleTheme.muted)
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(String(format: "%.1f%%", usage))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                        .contentTransition(.numericText())
                    Spacer()
                    if let load = cpu?.load1 {
                        Text(String(format: "负载 %.2f", load)).font(.callout).foregroundStyle(MoleTheme.muted)
                            .help("最近一分钟的平均负载")
                    }
                }
                SparklineView(values: appState.cpuHistory, color: accent).frame(height: 44)
                if let cores = cpu?.perCore, !cores.isEmpty {
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(Array(cores.enumerated()), id: \.offset) { index, val in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(MoleTheme.usageColor(percent: val).opacity(0.85))
                                .frame(height: max(3, 16 * CGFloat(min(100, max(0, val)) / 100)))
                                .help("核心 \(index + 1) · \(Int(val))%")
                        }
                    }
                    .frame(height: 16, alignment: .bottom)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 144, alignment: .top)
        }
    }

    private func memoryCard(_ mem: MoleStatusSnapshot.MemoryInfo?) -> some View {
        let pct = mem?.usedPercent ?? 0
        let pressure = mem?.pressure?.lowercased() ?? "unknown"
        let elevated = pressure == "warn" || pressure == "warning"
        let accent = pressure == "critical" ? MoleTheme.coral : (elevated ? MoleTheme.amber : MoleTheme.sage)

        return GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("内存", systemImage: "memorychip")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MoleTheme.muted)
                    Spacer()
                    Text(pressure == "critical" ? "压力过高" : elevated ? "压力偏高" : pressure == "unknown" ? "压力未知" : "压力正常").font(.callout).foregroundStyle(MoleTheme.muted)
                }

                HStack(alignment: .firstTextBaseline) {
                    Text(String(format: "%.1f%%", pct))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                        .contentTransition(.numericText())
                    Spacer()
                    Text("\(ByteFormat.compactGB(mem?.used ?? 0)) / \(ByteFormat.compactGB(mem?.total ?? 0))")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(MoleTheme.muted)
                }

                SparklineView(values: appState.memHistory, color: accent)
                    .frame(height: 44)

                HStack {
                    Text("可用 \(ByteFormat.compactGB(mem?.available ?? 0))")
                    Spacer()
                    if let swap = mem?.swapUsed, swap > 0 {
                        Text("Swap \(ByteFormat.compactGB(swap))")
                    } else {
                        Text("缓存 \(ByteFormat.compactGB(mem?.cached ?? 0))")
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(MoleTheme.muted)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 144, alignment: .top)
        }
    }

    private func diskCard(_ disk: MoleStatusSnapshot.DiskInfo?, diskIO: MoleStatusSnapshot.DiskIOInfo?) -> some View {
        let pct = disk?.usedPercent ?? 0
        let accent = pct >= 95 ? MoleTheme.coral : (pct >= 85 ? MoleTheme.amber : MoleTheme.cocoa)

        return GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("主磁盘", systemImage: "internaldrive.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MoleTheme.muted)
                    Spacer()
                    if let smart = disk?.smartStatus {
                        Text(smart.lowercased() == "verified" ? "状态正常" : smart).font(.callout).foregroundStyle(MoleTheme.muted)
                    }
                }

                HStack(alignment: .firstTextBaseline) {
                    Text(String(format: "%.1f%%", pct))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                        .contentTransition(.numericText())
                    Spacer()
                    Text("剩余 \(ByteFormat.compactGB(disk?.free ?? 0))")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MoleTheme.muted)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(accent)
                            .frame(width: max(8, geo.size.width * CGFloat(min(100, max(0, pct)) / 100.0)))
                    }
                }
                .frame(height: 10)
                .padding(.top, 5)
                if let purgeable = disk?.purgeable {
                    Text("系统可清除 \(ByteFormat.compactGB(purgeable))").font(.callout).foregroundStyle(MoleTheme.muted).help("系统估算，与 Mole 扫描结果不同")
                }

                HStack {
                    Text("共 \(ByteFormat.compactGB(disk?.total ?? 0))")
                    Spacer()
                    if let r = diskIO?.readRate, let w = diskIO?.writeRate {
                        Text(String(format: "↓%.1f ↑%.1f MB/s", r, w)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(MoleTheme.muted)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 144, alignment: .top)
        }
    }

    // MARK: - Secondary Hardware Strip (Battery, Power, Network)

    private func hardwareStrip(_ status: MoleStatusSnapshot) -> some View {
        let battery = status.batteries?.first
        let thermal = status.thermal
        let activeNet = status.network?.first(where: { !($0.ip ?? "").isEmpty }) ?? status.network?.first

        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
            if let battery {
                GlassCard(padding: 14, cornerRadius: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: battery.status == "charging" ? "battery.100.bolt" : "battery.100")
                            .font(.system(size: 22))
                            .foregroundStyle(MoleTheme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("电池 \(Int(battery.percent ?? 0))% · \(battery.health ?? "Good")")
                                .font(.system(size: 13, weight: .semibold))
                            Text("循环 \(battery.cycleCount ?? 0) 次 · 健康容量 \(Int(battery.capacity ?? 100))%")
                                .font(.system(size: 12))
                                .foregroundStyle(MoleTheme.muted)
                        }
                        Spacer()
                    }
                }
            }

            if let thermal {
                GlassCard(padding: 14, cornerRadius: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "thermometer.medium")
                            .font(.system(size: 22))
                            .foregroundStyle(MoleTheme.amber)
                        VStack(alignment: .leading, spacing: 2) {
                            let sysW = thermal.systemPower ?? 0
                            let bTemp = thermal.batteryTemp ?? 0
                            Text(String(format: "功耗 %.1fW · 温度 %.1f°C", sysW, bTemp))
                                .font(.system(size: 13, weight: .semibold))
                            Text(String(format: "电源适配器 %.0fW · 风扇 %d RPM", thermal.adapterPower ?? 0, thermal.fanSpeed ?? 0))
                                .font(.system(size: 12))
                                .foregroundStyle(MoleTheme.muted)
                        }
                        Spacer()
                    }
                }
            }

            if let net = activeNet {
                GlassCard(padding: 14, cornerRadius: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "network")
                            .font(.system(size: 20))
                            .foregroundStyle(MoleTheme.cocoa)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("\(net.name ?? "en0") · \(net.ip ?? "未连接")")
                                    .font(.system(size: 13, weight: .semibold))
                                if status.proxy?.enabled == true {
                                    StatusPill(text: status.proxy?.type ?? "Proxy", color: MoleTheme.plum)
                                }
                            }
                            Text(String(format: "↓ %.2f MB/s   ↑ %.2f MB/s", net.rxRateMBs ?? 0, net.txRateMBs ?? 0))
                                .font(.system(size: 12))
                                .foregroundStyle(MoleTheme.muted)
                        }
                        Spacer()
                    }
                }
            }
        }
    }

    // MARK: - Top Processes

    private func topProcessesCard(_ status: MoleStatusSnapshot) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("高占用进程", systemImage: "waveform.path.ecg")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Text("当前采样").font(.callout).foregroundStyle(MoleTheme.muted)
                    Picker("排序", selection: $memorySort) {
                        Text("CPU").tag(false)
                        Text("内存").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 138)
                }

                if let procs = status.topProcesses, !procs.isEmpty {
                    VStack(spacing: 6) {
                        let peak = max(1, procs.compactMap(\.memoryBytes).max() ?? 0)
                        ForEach(procs.sorted { memorySort ? ($0.memoryBytes ?? 0) > ($1.memoryBytes ?? 0) : $0.cpu > $1.cpu }) { proc in
                            let percent = memorySort ? 100 * Double(proc.memoryBytes ?? 0) / Double(peak) : min(100, proc.cpu)
                            HStack(spacing: 12) {
                                Text(proc.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .frame(width: 180, alignment: .leading)
                                    .lineLimit(1)

                                Text("PID " + String(proc.pid)).lineLimit(1)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(MoleTheme.muted)
                                    .frame(width: 92, alignment: .leading)

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.primary.opacity(0.07))
                                        Capsule()
                                            .fill(MoleTheme.accent.opacity(0.75))
                                            .frame(width: max(4, geo.size.width * CGFloat(percent / 100.0)))
                                    }
                                }
                                .frame(height: 6)

                                Text(String(format: "%.1f%% CPU", proc.cpu))
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .frame(width: 102, alignment: .trailing)

                                Text(ByteFormat.string(proc.memoryBytes ?? 0))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(MoleTheme.muted)
                                    .frame(width: 94, alignment: .trailing)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                } else {
                    Text("暂无进程数据")
                        .font(.system(size: 12))
                        .foregroundStyle(MoleTheme.muted)
                }
            }
        }
    }
}

// MARK: - Smooth Native Canvas Sparkline

struct SparklineView: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let pts = values.isEmpty ? [0, 0] : (values.count == 1 ? [values[0], values[0]] : values)
            let maxVal = max(100.0, pts.max() ?? 100.0)
            let stepX = geo.size.width / CGFloat(max(1, pts.count - 1))

            ZStack {
                Path { path in
                    for (idx, v) in pts.enumerated() {
                        let x = CGFloat(idx) * stepX
                        let y = geo.size.height * (1.0 - CGFloat(min(maxVal, max(0, v)) / maxVal))
                        if idx == 0 {
                            path.move(to: CGPoint(x: x, y: geo.size.height))
                            path.addLine(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                    path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.28), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))

                Path { path in
                    for (idx, v) in pts.enumerated() {
                        let x = CGFloat(idx) * stepX
                        let y = geo.size.height * (1.0 - CGFloat(min(maxVal, max(0, v)) / maxVal))
                        if idx == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
