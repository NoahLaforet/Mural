// Generates the Mural app icon at all macOS sizes into an .appiconset directory.
// Usage: xcrun swift make_icon.swift <appiconset_dir>
import Cocoa

func drawIcon(_ size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // Rounded-rect mask (macOS-style continuous-ish corner).
    let margin = size * 0.055
    let rect = CGRect(x: margin, y: margin, width: size - 2 * margin, height: size - 2 * margin)
    let path = CGPath(roundedRect: rect, cornerWidth: size * 0.225, cornerHeight: size * 0.225, transform: nil)
    ctx.addPath(path)
    ctx.clip()

    // Diagonal indigo -> deep purple background.
    let bg = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [NSColor(srgbRed: 0.38, green: 0.31, blue: 0.92, alpha: 1).cgColor,
                 NSColor(srgbRed: 0.15, green: 0.10, blue: 0.42, alpha: 1).cgColor] as CFArray,
        locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: rect.minX, y: rect.maxY),
                           end: CGPoint(x: rect.maxX, y: rect.minY), options: [])

    // Soft bokeh blobs that evoke a living wallpaper.
    func blob(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ color: NSColor) {
        let g = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [color.withAlphaComponent(0.6).cgColor, color.withAlphaComponent(0).cgColor] as CFArray,
            locations: [0, 1])!
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: 0,
                               endCenter: CGPoint(x: cx, y: cy), endRadius: r, options: [])
    }
    blob(size * 0.34, size * 0.64, size * 0.30, .systemTeal)
    blob(size * 0.70, size * 0.36, size * 0.32, .systemPink)
    blob(size * 0.62, size * 0.72, size * 0.26, .systemOrange)

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let sizes: [(String, CGFloat)] = [
    ("16", 16), ("16@2x", 32), ("32", 32), ("32@2x", 64),
    ("128", 128), ("128@2x", 256), ("256", 256), ("256@2x", 512),
    ("512", 512), ("512@2x", 1024),
]
for (name, px) in sizes {
    let data = drawIcon(px).representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: "\(outDir)/icon_\(name).png"))
}
print("wrote \(sizes.count) icon sizes to \(outDir)")
