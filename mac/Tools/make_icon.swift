// Draws the Ignitris app icon (the blue eyes on a night-sky tile) at every size macOS needs and writes an
// .iconset folder. build.sh turns it into Resources/AppIcon.icns with iconutil.
// Usage: swift mac/tools/make_icon.swift <output.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)

    // macOS icon grid: an 824/1024 tile, centred, with a soft shadow. (Core Graphics has y going up.)
    let inset = s * 100 / 1024
    let tile = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let radius = tile.width * 0.2237
    let shape = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: CGColor(gray: 0, alpha: 0.4))
    ctx.addPath(shape); ctx.setFillColor(rgb(0x05070C)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    // Night sky.
    let sky = CGGradient(colorsSpace: cs, colors: [rgb(0x0C1424), rgb(0x05070C)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    // Aurora from the top left.
    let aurora = CGGradient(colorsSpace: cs, colors: [rgb(0x1F7BFF, 0.45), rgb(0x1F7BFF, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(aurora, startCenter: CGPoint(x: tile.minX, y: tile.maxY), startRadius: 0,
                           endCenter: CGPoint(x: tile.minX, y: tile.maxY), endRadius: tile.width * 0.95, options: [])
    // The lit rim of a planet low in the tile.
    let planetR = tile.width * 1.25
    let planetC = CGPoint(x: tile.midX + tile.width * 0.1, y: tile.minY - planetR + tile.height * 0.2)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: s * 0.06, color: rgb(0x1F7BFF, 0.9))
    ctx.addEllipse(in: CGRect(x: planetC.x - planetR, y: planetC.y - planetR, width: planetR * 2, height: planetR * 2))
    ctx.setFillColor(rgb(0x03050A)); ctx.fillPath()
    ctx.restoreGState()
    ctx.addEllipse(in: CGRect(x: planetC.x - planetR, y: planetC.y - planetR, width: planetR * 2, height: planetR * 2))
    ctx.setStrokeColor(rgb(0x6CB2FF, 0.8)); ctx.setLineWidth(max(1, s * 0.004)); ctx.strokePath()

    // The eyes: a blue disc with two white ovals, a little above centre.
    let d = tile.width * 0.56
    let c = CGPoint(x: tile.midX, y: tile.midY + tile.height * 0.04)
    let disc = CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: s * 0.09, color: rgb(0x1F7BFF, 0.85))
    ctx.addEllipse(in: disc); ctx.setFillColor(rgb(0x1877F7)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addEllipse(in: disc); ctx.clip()
    let body = CGGradient(colorsSpace: cs, colors: [rgb(0x3593FF), rgb(0x1877F7), rgb(0x0E63E6)] as CFArray, locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(body, start: CGPoint(x: disc.minX, y: disc.maxY), end: CGPoint(x: disc.maxX, y: disc.minY), options: [])
    let shine = CGGradient(colorsSpace: cs, colors: [CGColor(gray: 1, alpha: 0.25), CGColor(gray: 1, alpha: 0)] as CFArray, locations: [0, 1])!
    let shineC = CGPoint(x: disc.minX + d * 0.32, y: disc.maxY - d * 0.2)
    ctx.drawRadialGradient(shine, startCenter: shineC, startRadius: 0, endCenter: shineC, endRadius: d * 0.6, options: [])
    ctx.restoreGState()
    ctx.addEllipse(in: disc.insetBy(dx: s * 0.003, dy: s * 0.003))
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.2)); ctx.setLineWidth(max(0.5, s * 0.004)); ctx.strokePath()

    let ew = d * 0.195, eh = d * 0.335, gap = d * 0.065
    for dx in [-(gap / 2 + ew / 2), gap / 2 + ew / 2] {
        let e = CGRect(x: c.x + dx - ew / 2, y: c.y + d * 0.015 - eh / 2, width: ew, height: eh)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -d * 0.012), blur: d * 0.03, color: rgb(0x00205F, 0.35))
        ctx.addEllipse(in: e); ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillPath()
        ctx.restoreGState()
    }

    // Hairline highlight on the tile's top edge.
    ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: s * 0.002, dy: s * 0.002), cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.1)); ctx.setLineWidth(max(1, s * 0.004)); ctx.strokePath()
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
