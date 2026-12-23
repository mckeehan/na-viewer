// Draws the app icon: swift scripts/icon.swift <output.iconset>
import AppKit

let out = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let u = CGFloat(px) / 100
        NSColor(red: 0.98, green: 0.97, blue: 0.94, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 10 * u, y: 10 * u, width: 80 * u, height: 80 * u), xRadius: 18 * u, yRadius: 18 * u).fill()
        func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ color: NSColor) {
            color.setFill()
            NSBezierPath(roundedRect: NSRect(x: x * u, y: y * u, width: w * u, height: 6 * u), xRadius: 3 * u, yRadius: 3 * u).fill()
        }
        let ink = NSColor(red: 0.2, green: 0.24, blue: 0.3, alpha: 1), accent = NSColor(red: 0.85, green: 0.4, blue: 0.2, alpha: 1)
        bar(24, 68, 34, ink)
        for y in [CGFloat(53), 39, 25] { bar(32, y, 6, accent); bar(43, y, y == 39 ? 24 : 33, ink.withAlphaComponent(0.55)) }
        try rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
    }
}
