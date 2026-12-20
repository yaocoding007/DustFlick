import Foundation

// MARK: - Navigation

enum NavSection: String, CaseIterable, Identifiable {
    case dashboard = "概览监控"
    case clean = "深度清理"
    case analyze = "磁盘分析"
    case uninstall = "智能卸载"
    case purge = "开发产物"
    case formula = "pack 缓存"
    case optimize = "系统优化"
    case installer = "安装包清理"
    case slim = "架构瘦身"
    case settings = "引擎与设置"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.67percent"
        case .clean: return "sparkles"
        case .analyze: return "chart.pie.fill"
        case .uninstall: return "app.badge.checkmark"
        case .purge: return "hammer.fill"
        case .formula: return "archivebox.fill"
        case .optimize: return "bolt.shield.fill"
        case .installer: return "shippingbox.fill"
        case .slim: return "cpu"
        case .settings: return "gearshape.2.fill"
        }
    }

    var subtitle: String {
        switch self {
        case .dashboard: return "实时健康评分、硬件与进程监控"
        case .clean: return "缓存、日志与无用残留安全预览清理"
        case .analyze: return "交互式目录树与大文件定位"
        case .uninstall: return "完整移除应用及其全部隐藏残留"
        case .purge: return "清理 node_modules / target / dist 等"
        case .formula: return "批量清理开发和生产环境的 .pack 缓存"
        case .optimize: return "DNS、QuickLook、系统服务维护"
        case .installer: return "扫描遗留 .dmg / .pkg 安装包"
        case .slim: return "移除通用应用中的非本机架构代码"
        case .settings: return "内置 CLI 更新、白名单、Touch ID 与日志"
        }
    }

    var shortcutIndex: Int {
        switch self {
        case .dashboard: return 1
        case .clean: return 2
        case .analyze: return 3
        case .uninstall: return 4
        case .purge: return 5
        case .formula: return 0
        case .optimize: return 6
        case .installer: return 7
        case .slim: return 8
        case .settings: return 9
        }
    }

    var cliCommand: String {
        switch self {
        case .dashboard: return "mo status --json"
        case .clean: return "mo clean"
        case .analyze: return "mo analyze --json"
        case .uninstall: return "mo uninstall"
        case .purge: return "mo purge"
        case .formula: return ".cache/formula"
        case .optimize: return "mo optimize"
        case .installer: return "mo installer"
        case .slim: return "mo slim"
        case .settings: return "mo --version"
        }
    }
}

// MARK: - `mo status --json` Models

struct MoleStatusSnapshot: Codable, Sendable {
    let collectedAt: String?
    let host: String?
    let platform: String?
    let uptime: String?
    let uptimeSeconds: Int64?
    let procs: Int?
    let hardware: HardwareInfo?
    let healthScore: Int?
    let healthScoreMsg: String?
    let cpu: CPUInfo?
    let gpu: [GPUInfo]?
    let memory: MemoryInfo?
    let disks: [DiskInfo]?
    let trashSize: UInt64?
    let diskIO: DiskIOInfo?
    let network: [NetworkInterfaceInfo]?
    let proxy: ProxyInfo?
    let batteries: [BatteryInfo]?
    let thermal: ThermalInfo?
    let topProcesses: [ProcessMetric]?
    let zombieCount: Int?

    enum CodingKeys: String, CodingKey {
        case collectedAt = "collected_at"
        case host, platform, uptime, procs, hardware, cpu, gpu, memory, disks, network, proxy, batteries, thermal
        case uptimeSeconds = "uptime_seconds"
        case healthScore = "health_score"
        case healthScoreMsg = "health_score_msg"
        case trashSize = "trash_size"
        case diskIO = "disk_io"
        case topProcesses = "top_processes"
        case zombieCount = "zombie_count"
    }

    struct HardwareInfo: Codable, Sendable {
        let model: String?
        let cpuModel: String?
        let totalRam: String?
        let diskSize: String?
        let osVersion: String?
        let refreshRate: String?

        enum CodingKeys: String, CodingKey {
            case model
            case cpuModel = "cpu_model"
            case totalRam = "total_ram"
            case diskSize = "disk_size"
            case osVersion = "os_version"
            case refreshRate = "refresh_rate"
        }
    }

    struct CPUInfo: Codable, Sendable {
        let usage: Double?
        let perCore: [Double]?
        let load1: Double?
        let load5: Double?
        let load15: Double?
        let coreCount: Int?
        let logicalCPU: Int?
        let pCoreCount: Int?
        let eCoreCount: Int?

        enum CodingKeys: String, CodingKey {
            case usage, load1, load5, load15
            case perCore = "per_core"
            case coreCount = "core_count"
            case logicalCPU = "logical_cpu"
            case pCoreCount = "p_core_count"
            case eCoreCount = "e_core_count"
        }
    }

    struct GPUInfo: Codable, Sendable, Identifiable {
        var id: String { name ?? UUID().uuidString }
        let name: String?
        let usage: Double?
        let coreCount: Int?

        enum CodingKeys: String, CodingKey {
            case name, usage
            case coreCount = "core_count"
        }
    }

    struct MemoryInfo: Codable, Sendable {
        let used: UInt64?
        let total: UInt64?
        let available: UInt64?
        let usedPercent: Double?
        let swapUsed: UInt64?
        let swapTotal: UInt64?
        let cached: UInt64?
        let pressure: String?

        enum CodingKeys: String, CodingKey {
            case used, total, available, cached, pressure
            case usedPercent = "used_percent"
            case swapUsed = "swap_used"
            case swapTotal = "swap_total"
        }
    }

    struct DiskInfo: Codable, Sendable, Identifiable {
        var id: String { mount ?? device ?? UUID().uuidString }
        let mount: String?
        let device: String?
        let used: UInt64?
        let total: UInt64?
        let usedPercent: Double?
        let fstype: String?
        let external: Bool?
        let smartStatus: String?
        let purgeable: UInt64?

        enum CodingKeys: String, CodingKey {
            case mount, device, used, total, fstype, external, purgeable
            case usedPercent = "used_percent"
            case smartStatus = "smart_status"
        }

        var free: UInt64 {
            guard let total, let used, total >= used else { return 0 }
            return total - used
        }
    }

    struct DiskIOInfo: Codable, Sendable {
        let readRate: Double?
        let writeRate: Double?

        enum CodingKeys: String, CodingKey {
            case readRate = "read_rate"
            case writeRate = "write_rate"
        }
    }

    struct NetworkInterfaceInfo: Codable, Sendable, Identifiable {
        var id: String { name ?? UUID().uuidString }
        let name: String?
        let rxRateMBs: Double?
        let txRateMBs: Double?
        let ip: String?

        enum CodingKeys: String, CodingKey {
            case name, ip
            case rxRateMBs = "rx_rate_mbs"
            case txRateMBs = "tx_rate_mbs"
        }
    }

    struct ProxyInfo: Codable, Sendable {
        let enabled: Bool?
        let type: String?
        let host: String?
    }

    struct BatteryInfo: Codable, Sendable, Identifiable {
        var id: Int { cycleCount ?? 0 }
        let percent: Double?
        let status: String?
        let timeLeft: String?
        let health: String?
        let cycleCount: Int?
        let capacity: Double?

        enum CodingKeys: String, CodingKey {
            case percent, status, health, capacity
            case timeLeft = "time_left"
            case cycleCount = "cycle_count"
        }
    }

    struct ThermalInfo: Codable, Sendable {
        let cpuTemp: Double?
        let gpuTemp: Double?
        let batteryTemp: Double?
        let fanSpeed: Int?
        let fanCount: Int?
        let systemPower: Double?
        let adapterPower: Double?
        let batteryPower: Double?

        enum CodingKeys: String, CodingKey {
            case cpuTemp = "cpu_temp"
            case gpuTemp = "gpu_temp"
            case batteryTemp = "battery_temp"
            case fanSpeed = "fan_speed"
            case fanCount = "fan_count"
            case systemPower = "system_power"
            case adapterPower = "adapter_power"
            case batteryPower = "battery_power"
        }
    }

    struct ProcessMetric: Codable, Sendable, Identifiable {
        var id: Int { pid }
        let pid: Int
        let ppid: Int?
        let name: String
        let command: String?
        let cpu: Double
        let memory: Double
        let memoryBytes: UInt64?

        enum CodingKeys: String, CodingKey {
            case pid, ppid, name, command, cpu, memory
            case memoryBytes = "memory_bytes"
        }
    }
}

// MARK: - `mo analyze --json` Models

struct MoleAnalyzeResult: Codable, Sendable {
    let scanStatus: String?
    let path: String
    let overview: Bool?
    private(set) var entries: [AnalyzeEntry]
    private(set) var largeFiles: [LargeFileEntry]?
    private(set) var totalSize: UInt64
    private(set) var totalFiles: Int?
    let durationMs: Int?

    enum CodingKeys: String, CodingKey {
        case path, overview, entries
        case scanStatus = "scan_status"
        case largeFiles = "large_files"
        case totalSize = "total_size"
        case totalFiles = "total_files"
        case durationMs = "duration_ms"
    }

    struct AnalyzeEntry: Codable, Sendable, Identifiable, Hashable {
        var id: String { path }
        let scanStatus: String?
        let name: String
        let path: String
        var size: UInt64
        let isDir: Bool
        let lastAccess: String?
        var fileCount: Int? = nil

        enum CodingKeys: String, CodingKey {
            case name, path, size
            case scanStatus = "scan_status"
            case isDir = "is_dir"
            case lastAccess = "last_access"
            case fileCount = "file_count"
        }
    }

    struct LargeFileEntry: Codable, Sendable, Identifiable, Hashable {
        var id: String { path }
        let name: String
        let path: String
        let size: UInt64
    }

    mutating func removeTrashedItem(at target: String) {
        let bytes: UInt64
        let count: Int?
        if let index = entries.firstIndex(where: { $0.path == target }) {
            let entry = entries.remove(at: index)
            bytes = entry.size
            count = entry.isDir ? entry.fileCount : 1
        } else {
            // The large-file list can also point inside a top-level directory.
            guard let file = largeFiles?.first(where: { $0.path == target }),
                  let index = entries.firstIndex(where: { $0.isDir && target.hasPrefix($0.path + "/") })
            else { return }
            bytes = file.size
            count = 1
            entries[index].size -= min(entries[index].size, bytes)
            entries[index].fileCount = entries[index].fileCount.map { max(0, $0 - 1) }
        }
        largeFiles?.removeAll { $0.path == target || $0.path.hasPrefix(target + "/") }
        totalSize -= min(totalSize, bytes)
        totalFiles = totalFiles.flatMap { total in count.map { max(0, total - $0) } }
    }
}

// MARK: - `mo history --json` Models

struct MoleHistoryResult: Codable, Sendable {
    let logs: LogPaths?
    let limit: Int?
    let sessions: [HistorySession]?
    let deletions: [HistoryDeletion]?

    struct LogPaths: Codable, Sendable {
        let operations: String?
        let deletions: String?
    }

    struct HistorySession: Codable, Sendable, Identifiable {
        var id: String { (timestamp ?? "") + (command ?? UUID().uuidString) }
        let timestamp: String?
        let command: String?
        let summary: String?
        let freed: String?
        let status: String?
    }

    struct HistoryDeletion: Codable, Sendable, Identifiable {
        var id: String { (timestamp ?? "") + (path ?? UUID().uuidString) }
        let timestamp: String?
        let path: String?
        let size: String?
        let command: String?
    }
}

// MARK: - Structured Scan & Cleanup Models

struct CleanPreviewItem: Identifiable, Hashable, Sendable {
    let id = UUID()
    let category: String
    let name: String
    let path: String
    let sizeText: String
    let sizeBytes: UInt64
    let countedInParent: Bool
}

struct InstalledAppInfo: Identifiable, Hashable, Sendable {
    var id: String { bundlePath }
    let name: String
    let bundleID: String
    let version: String
    let bundlePath: String
    let appSize: UInt64
    let lastModified: Date?
    var remnants: [AppRemnant]

    var totalSize: UInt64 {
        appSize + remnants.reduce(0) { $0 + $1.size }
    }
}

struct AppRemnant: Identifiable, Hashable, Sendable {
    var id: String { path }
    let kind: String
    let path: String
    let size: UInt64
    var isSelected: Bool = false
}

struct PurgeArtifact: Identifiable, Hashable, Sendable {
    var id: String { path }
    let projectName: String
    let artifactType: String
    let path: String
    let size: UInt64
    let modifiedDate: Date
    var isSelected: Bool = false

    var fileID: UInt64? = nil

    var daysSinceModified: Int {
        max(0, Calendar.current.dateComponents([.day], from: modifiedDate, to: Date()).day ?? 0)
    }
}

struct InstallerPackage: Identifiable, Hashable, Sendable {
    var id: String { path }
    let name: String
    let path: String
    let fileExtension: String
    let size: UInt64
    let modifiedDate: Date
    var isSelected: Bool = false
}

struct UniversalAppInfo: Identifiable, Hashable, Sendable {
    var id: String { bundlePath }
    let name: String
    let bundlePath: String
    let architectures: [String]
    let totalSize: UInt64
    let estimatedSavings: UInt64
    var isSelected: Bool = false
}

struct ConsoleLogEntry: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let command: String
    let line: String
    let isError: Bool
}

enum CLISource: String, Sendable {
    case updated = "已更新至独立版本"
    case bundled = "内置于 App"
    case workspaceDev = "本地开发内置"
    case system = "系统 PATH"
    case missing = "未检测到"
}
