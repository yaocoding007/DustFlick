import SwiftUI
import AppKit

enum MoleTheme {
    // Terra cotta on parchment in light mode, peach on warm charcoal in dark mode.
    static let canvas = adaptive(0xFAF7F2, 0x211D1B)
    static let sidebar = adaptive(0xF3EDE5, 0x292320)
    static let surface = adaptive(0xFFFEFB, 0x302A26)
    static let border = adaptive(0xE9E0D6, 0x463C36)
    static let ink = adaptive(0x352720, 0xFAF0E6)
    static let muted = adaptive(0x77665A, 0xC5B4A7)
    static let selection = adaptive(0xF5D7C4, 0x583728)
    static let highlight = adaptive(0xFCEBDD, 0x463024)
    static let action = adaptive(0xB54924, 0xBC5029)
    static let destructive = adaptive(0xAA2836, 0xB92F43)
    static let accent = adaptive(0xA83F19, 0xFFA87D)
    static let apricot = adaptive(0xE8864F, 0xFFCEA1)
    static let cocoa = adaptive(0x815338, 0xE7BD99)
    static let sage = adaptive(0x50694D, 0xB2CE9D)
    static let amber = adaptive(0x895800, 0xFFD07E)
    static let coral = adaptive(0xA72135, 0xFF8F9D)
    static let plum = adaptive(0x805066, 0xEDB0CB)
    static let diskPalette = [accent, sage, plum, apricot, cocoa,
                              adaptive(0x61758A, 0xA2C2DA), adaptive(0xB79542, 0xE5C671), coral]

    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static func healthColor(score: Int) -> Color {
        switch score {
        case 80...100: return accent
        case 60..<80: return amber
        default: return coral
        }
    }

    static func usageColor(percent: Double) -> Color {
        switch percent {
        case ..<65: return accent
        case 65..<85: return amber
        default: return coral
        }
    }

    static func healthLabel(score: Int) -> String {
        switch score {
        case 90...100: return "极佳状态"
        case 80..<90: return "健康运行"
        case 60..<80: return "建议优化"
        default: return "建议检查"
        }
    }
}

enum ByteFormat {
    private static let formatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        f.includesUnit = true
        f.isAdaptive = true
        return f
    }()

    static func string(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 B" }
        return formatter.string(fromByteCount: bytes)
    }

    static func string(_ bytes: UInt64) -> String {
        if bytes == 0 { return "0 B" }
        return formatter.string(fromByteCount: Int64(min(bytes, UInt64(Int64.max))))
    }

    static func compactGB(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 100 {
            return String(format: "%.0f GB", gb)
        } else if gb >= 1 {
            return String(format: "%.1f GB", gb)
        } else {
            let mb = Double(bytes) / 1_048_576.0
            return String(format: "%.0f MB", mb)
        }
    }
}

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 16
    var cornerRadius: CGFloat = 14
    var highlighted = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(LinearGradient(colors: [highlighted ? MoleTheme.highlight : MoleTheme.surface, MoleTheme.surface],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(MoleTheme.border, lineWidth: 1)
                    )
            )
    }
}

struct StatusPill: View {
    let text: String
    let color: Color
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(color.opacity(0.085))
        )
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let subtitle: String
    var accent: Color = MoleTheme.accent
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.12))
                    .frame(width: 64, height: 64)
                Image(systemName: icon)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(accent)
            }

            VStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }

            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                }
                .buttonStyle(ActionButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}

/// Preserve title contrast when the window loses key status.
struct ActionButtonStyle: ButtonStyle {
    var destructive = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var size

    func makeBody(configuration: Configuration) -> some View {
        let color = destructive ? MoleTheme.destructive : MoleTheme.action
        configuration.label
            .fontWeight(.medium)
            .padding(.horizontal, size == .large ? 16 : 12)
            .frame(minHeight: size == .large ? 34 : 26)
            .foregroundStyle(enabled ? Color.white : Color.secondary)
            .background(enabled ? color : MoleTheme.border, in: RoundedRectangle(cornerRadius: size == .large ? 10 : 8, style: .continuous))
            .contentShape(Rectangle())
            .brightness(configuration.isPressed ? -0.09 : 0)
    }
}
