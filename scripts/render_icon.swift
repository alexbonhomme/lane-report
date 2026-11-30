import AppKit
import Foundation

// Renders the Lane Report app icon: a dark squircle "board" with three
// status rows (colored dot + bar), like the menu-bar popover itself.

let outDir = CommandLine.arguments[1]
let fm = FileManager.default

let green = NSColor(srgbRed: 0x30/255, green: 0xD1/255, blue: 0x58/255, alpha: 1)
let amber = NSColor(srgbRed: 0xFF/255, green: 0x9F/255, blue: 0x0A/255, alpha: 1)
let red   = NSColor(srgbRed: 0xFF/255, green: 0x45/255, blue: 0x3A/255, alpha: 1)
let rowColors: [NSColor] = [green, amber, red]

func render(size: CGFloat) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size), pixelsHigh: Int(size),
        bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0),
        let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else {
        return nil
    }
    NSGraphicsContext.saveGraphicsState()
    let gc = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = gc
    defer { NSGraphicsContext.restoreGraphicsState() }

    // Bitmap contexts are flipped (origin top-left) — flip so the
    // coordinates below behave as bottom-left origin.
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: 1, y: -1)
    let s = size / 1024.0

    // Squircle approx: rounded rect, ~82% of canvas, radius ~22.5%.
    let margin = 100.0 * s
    let box = CGRect(x: margin, y: margin,
                     width: size - 2 * margin, height: size - 2 * margin)
    let radius = box.width * 0.225
    let bgPath = NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius)

    // Dark vertical gradient panel.
    let grad = NSGradient(colors: [
        NSColor(srgbRed: 0x2B/255, green: 0x2B/255, blue: 0x30/255, alpha: 1),
        NSColor(srgbRed: 0x16/255, green: 0x16/255, blue: 0x1A/255, alpha: 1),
    ])!
    ctx.saveGState()
    bgPath.addClip()
    grad.draw(in: bgPath, angle: -90)

    // Subtle top edge light.
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
    ctx.setLineWidth(max(1, 4 * s))
    let inner = box.insetBy(dx: 2 * s, dy: 2 * s)
    NSBezierPath(roundedRect: inner, xRadius: radius - 2 * s,
                 yRadius: radius - 2 * s).stroke()
    ctx.restoreGState()

    // Three board rows: colored dot + light bar.
    let rowH = box.height * 0.15
    let gap = box.height * 0.10
    let total = 3 * rowH + 2 * gap
    let startY = box.midY + total / 2 - rowH / 2
    let dotD = rowH * 0.62
    let barH = rowH * 0.52
    let left = box.minX + box.width * 0.14

    for (i, color) in rowColors.enumerated() {
        let cy = startY - CGFloat(i) * (rowH + gap)

        // Status dot with soft glow.
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 24 * s,
                      color: color.withAlphaComponent(0.55).cgColor)
        color.setFill()
        NSBezierPath(ovalIn: CGRect(x: left, y: cy - dotD / 2,
                                    width: dotD, height: dotD)).fill()
        ctx.restoreGState()

        // Bar — slight width variance reads as text line.
        let barW = box.width * (i == 1 ? 0.50 : 0.58)
        let barRect = CGRect(x: left + dotD + box.width * 0.055,
                             y: cy - barH / 2, width: barW, height: barH)
        NSColor.white.withAlphaComponent(0.30).setFill()
        NSBezierPath(roundedRect: barRect, xRadius: barH / 2,
                     yRadius: barH / 2).fill()
    }

    return rep.representation(using: .png, properties: [:])
}

// macOS appiconset slots.
let slots: [(String, CGFloat)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]

try fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)
for (name, px) in slots {
    guard let png = render(size: px) else {
        FileHandle.standardError.write("render failed \(name)\n".data(using: .utf8)!)
        continue
    }
    try png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
}
print("wrote \(slots.count) icons to \(outDir)")
