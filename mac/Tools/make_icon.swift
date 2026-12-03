// Draws the Ignitris app icon (the "I" mark from favicon.svg on a graphite tile) at every size macOS
// needs and writes an .iconset folder. build.sh turns it into Resources/AppIcon.icns with iconutil.
// Usage: swift mac/Tools/make_icon.swift <output.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

/// The mark from favicon.svg, in its own coordinates (y down).
func markPath() -> CGMutablePath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 852.788, y: 0))
    p.addLine(to: CGPoint(x: 828.043, y: 114.951))
    p.addCurve(to: CGPoint(x: 1053.84, y: 167.767), control1: CGPoint(x: 1013.63, y: 149.126), control2: CGPoint(x: 1013.63, y: 133.592))
    p.addCurve(to: CGPoint(x: 1072.4, y: 375.922), control1: CGPoint(x: 1103.93, y: 210.338), control2: CGPoint(x: 1084.77, y: 314.822))
    p.addLine(to: CGPoint(x: 806.391, y: 1749.13))
    p.addCurve(to: CGPoint(x: 484.711, y: 2003.88), control1: CGPoint(x: 763.088, y: 2003.88), control2: CGPoint(x: 645.551, y: 1985.24))
    p.addLine(to: CGPoint(x: 459.967, y: 2121.94))
    p.addLine(to: CGPoint(x: 1418.82, y: 2121.94))
    p.addLine(to: CGPoint(x: 1443.57, y: 2010.1))
    p.addCurve(to: CGPoint(x: 1174.47, y: 1848.54), control1: CGPoint(x: 1275.3, y: 1992.7), control2: CGPoint(x: 1155.91, y: 1988.35))
    p.addLine(to: CGPoint(x: 1452.84, y: 363.495))
    p.addCurve(to: CGPoint(x: 1774.52, y: 118.058), control1: CGPoint(x: 1493.05, y: 164.66), control2: CGPoint(x: 1542.54, y: 130.485))
    p.addLine(to: CGPoint(x: 1799.27, y: 0))
    p.closeSubpath()
    return p
}

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)

    // macOS icon grid: an 824/1024 tile, centred, with a soft shadow.
    let inset = s * 100 / 1024
    let tile = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let radius = tile.width * 0.2237
    let shape = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(shape); ctx.setFillColor(CGColor(gray: 0.08, alpha: 1)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    let g = CGGradient(colorsSpace: cs, colors: [CGColor(srgbRed: 0.16, green: 0.165, blue: 0.18, alpha: 1),
                                                CGColor(srgbRed: 0.045, green: 0.047, blue: 0.055, alpha: 1)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    // A low ember glow, the brand's one colour.
    let glow = CGGradient(colorsSpace: cs, colors: [CGColor(srgbRed: 1, green: 0.42, blue: 0.17, alpha: 0.38),
                                                   CGColor(srgbRed: 1, green: 0.42, blue: 0.17, alpha: 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: tile.midX, y: tile.minY), startRadius: 0,
                           endCenter: CGPoint(x: tile.midX, y: tile.minY), endRadius: tile.width * 0.62, options: [])
    // Hairline highlight on the top edge.
    ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: s * 0.002, dy: s * 0.002), cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.09)); ctx.setLineWidth(max(1, s * 0.004)); ctx.strokePath()

    // The mark, centred, 56% of the tile's height.
    let mark = markPath()
    let bb = mark.boundingBoxOfPath
    let scale = tile.height * 0.56 / bb.height
    var t = CGAffineTransform.identity
        .translatedBy(x: tile.midX, y: tile.midY)
        .scaledBy(x: scale, y: -scale)
        .translatedBy(x: -bb.midX, y: -bb.midY)
    if let placed = mark.copy(using: &t) {
        ctx.addPath(placed); ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillPath()
    }
    ctx.restoreGState()

    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32), ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256), ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
for (name, px) in sizes { try render(px).write(to: out.appendingPathComponent(name)) }
print("wrote \(sizes.count) images to \(out.path)")
