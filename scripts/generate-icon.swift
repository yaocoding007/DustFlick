#!/usr/bin/env swift
import AppKit
import Foundation

// Generates a crisp, native macOS-style ClaySweep.app iconset -> AppIcon.icns

let args = CommandLine.arguments
let outputIcns = args.count > 1 ? args[1] : "Resources/AppIcon.icns"

let fileManager = FileManager.default
let tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ClaySweepIcon-\(UUID().uuidString)")
let iconsetDir = tempDir.appendingPathComponent("AppIcon.iconset")
try fileManager.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

func renderIcon(size: Int) -> NSImage {
    let s = CGFloat(size)
    let image = NSImage(size: NSSize(width: s, height: s))
    image.lockFocus()

    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS Big Sur / Sequoia / Tahoe squircle padding (~10% inset)
    let inset = s * 0.095
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.225
    let bgPath = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Outer drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.022), blur: s * 0.045, color: NSColor(white: 0, alpha: 0.35).cgColor)
    ctx.addPath(bgPath)
    ctx.setFillColor(NSColor(red: 0.37, green: 0.15, blue: 0.08, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Clipped background gradient (burnished orange to dark terracotta)
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(red: 0.89, green: 0.44, blue: 0.22, alpha: 1.0).cgColor,
        NSColor(red: 0.73, green: 0.28, blue: 0.12, alpha: 1.0).cgColor,
        NSColor(red: 0.52, green: 0.16, blue: 0.08, alpha: 1.0).cgColor
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.58, 1.0]) {
        ctx.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
    }

    // Subtle radial apricot glow behind emblem
    let glowColors = [
        NSColor(red: 1.0, green: 0.70, blue: 0.41, alpha: 0.34).cgColor,
        NSColor(red: 1.0, green: 0.57, blue: 0.27, alpha: 0.10).cgColor,
        NSColor(red: 1.0, green: 0.57, blue: 0.27, alpha: 0.0).cgColor
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.5, 1.0]) {
        let center = CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.04)
        ctx.drawRadialGradient(
            glow,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: rect.width * 0.52,
            options: []
        )
    }

    // Concentric precision radar rings
    for factor in [0.35, 0.25] as [CGFloat] {
        let r = rect.width * factor
        let ringRect = CGRect(x: rect.midX - r, y: rect.midY - r, width: r * 2, height: r * 2)
        ctx.setStrokeColor(NSColor(red: 1.0, green: 0.96, blue: 0.80, alpha: 0.12).cgColor)
        ctx.setLineWidth(max(1, s * 0.004))
        ctx.strokeEllipse(in: ringRect)
    }

    // Stylized geometric Mole silhouette + sparkling clean shield
    let cx = rect.midX
    let cy = rect.midY

    // Outer luminous gauge arc (270 degrees)
    let arcRadius = rect.width * 0.31
    let arcPath = CGMutablePath()
    arcPath.addArc(center: CGPoint(x: cx, y: cy), radius: arcRadius, startAngle: CGFloat.pi * 0.80, endAngle: -CGFloat.pi * 0.30, clockwise: true)
    ctx.saveGState()
    ctx.addPath(arcPath)
    ctx.setLineCap(.round)
    ctx.setLineWidth(s * 0.052)
    ctx.replacePathWithStrokedPath()
    ctx.clip()

    let arcColors = [
        NSColor(red: 1.0, green: 0.97, blue: 0.89, alpha: 1.0).cgColor,
        NSColor(red: 1.0, green: 0.86, blue: 0.65, alpha: 1.0).cgColor,
        NSColor(red: 1.0, green: 0.68, blue: 0.40, alpha: 1.0).cgColor
    ] as CFArray
    if let arcGrad = CGGradient(colorsSpace: colorSpace, colors: arcColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            arcGrad,
            start: CGPoint(x: cx - arcRadius, y: cy + arcRadius),
            end: CGPoint(x: cx + arcRadius, y: cy - arcRadius),
            options: []
        )
    }
    ctx.restoreGState()

    // Remaining track arc
    let trackPath = CGMutablePath()
    trackPath.addArc(center: CGPoint(x: cx, y: cy), radius: arcRadius, startAngle: -CGFloat.pi * 0.30, endAngle: CGFloat.pi * 0.80, clockwise: true)
    ctx.addPath(trackPath)
    ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.12).cgColor)
    ctx.setLineWidth(s * 0.052)
    ctx.setLineCap(.round)
    ctx.strokePath()

    // Central 4-point sparkle star ("clean & optimize")
    let starR = rect.width * 0.175
    let innerR = starR * 0.28
    let starPath = CGMutablePath()
    starPath.move(to: CGPoint(x: cx, y: cy + starR))
    starPath.addQuadCurve(to: CGPoint(x: cx + starR, y: cy), control: CGPoint(x: cx + innerR, y: cy + innerR))
    starPath.addQuadCurve(to: CGPoint(x: cx, y: cy - starR), control: CGPoint(x: cx + innerR, y: cy - innerR))
    starPath.addQuadCurve(to: CGPoint(x: cx - starR, y: cy), control: CGPoint(x: cx - innerR, y: cy - innerR))
    starPath.addQuadCurve(to: CGPoint(x: cx, y: cy + starR), control: CGPoint(x: cx - innerR, y: cy + innerR))
    starPath.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: s * 0.035, color: NSColor(red: 1.0, green: 0.77, blue: 0.49, alpha: 0.55).cgColor)
    ctx.addPath(starPath)
    ctx.setFillColor(NSColor(red: 1.0, green: 0.98, blue: 0.91, alpha: 0.98).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Small companion sparkle top-right
    let s2x = cx + rect.width * 0.145
    let s2y = cy + rect.width * 0.145
    let s2r = rect.width * 0.052
    let s2i = s2r * 0.30
    let s2Path = CGMutablePath()
    s2Path.move(to: CGPoint(x: s2x, y: s2y + s2r))
    s2Path.addQuadCurve(to: CGPoint(x: s2x + s2r, y: s2y), control: CGPoint(x: s2x + s2i, y: s2y + s2i))
    s2Path.addQuadCurve(to: CGPoint(x: s2x, y: s2y - s2r), control: CGPoint(x: s2x + s2i, y: s2y - s2i))
    s2Path.addQuadCurve(to: CGPoint(x: s2x - s2r, y: s2y), control: CGPoint(x: s2x - s2i, y: s2y - s2i))
    s2Path.addQuadCurve(to: CGPoint(x: s2x, y: s2y + s2r), control: CGPoint(x: s2x - s2i, y: s2y + s2i))
    s2Path.closeSubpath()
    ctx.addPath(s2Path)
    ctx.setFillColor(NSColor(red: 1.0, green: 0.88, blue: 0.65, alpha: 0.92).cgColor)
    ctx.fillPath()

    // Subtle specular glass border
    ctx.addPath(bgPath)
    ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.16).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()

    ctx.restoreGState()
    image.unlockFocus()
    return image
}

func savePNG(_ image: NSImage, to url: URL, pixelSize: Int) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return }
    rep.size = NSSize(width: pixelSize, height: pixelSize)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    NSGraphicsContext.restoreGraphicsState()
    if let data = rep.representation(using: .png, properties: [:]) {
        try data.write(to: url)
    }
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, px) in sizes {
    let img = renderIcon(size: px)
    try savePNG(img, to: iconsetDir.appendingPathComponent(name), pixelSize: px)
}

let outputURL = URL(fileURLWithPath: outputIcns)
try fileManager.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconsetDir.path, "-o", outputURL.path]
try process.run()
process.waitUntilExit()

try? fileManager.removeItem(at: tempDir)

if process.terminationStatus == 0 {
    print("Generated icon -> \(outputURL.path)")
} else {
    fputs("iconutil failed with status \(process.terminationStatus)\n", stderr)
    exit(1)
}
