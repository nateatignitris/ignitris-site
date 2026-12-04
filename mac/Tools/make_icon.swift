// Draws the Ignitris app icon (the flat blue mark with its large white eyes) at every size macOS needs and writes an
// .iconset folder. build.sh turns it into Resources/AppIcon.icns with iconutil.
// Usage: swift mac/tools/make_icon.swift <output.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let markURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Resources/Brand/ignitris-mark.png")
let markArt: CGImage? = NSImage(contentsOf: markURL)?.cgImage(forProposedRect: nil, context: nil, hints: nil)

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

    // The icon is the mark itself: the flat blue disc with its two large white eyes, no tile behind it. It sits on
    // the macOS icon grid (824 of 1024, centred) with the system's soft drop shadow. (Core Graphics has y going up.)
    let d = s * 824 / 1024
    let disc = CGRect(x: (s - d) / 2, y: (s - d) / 2, width: d, height: d)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: CGColor(gray: 0, alpha: 0.3))
    ctx.addEllipse(in: disc); ctx.setFillColor(rgb(0x007BFF)); ctx.fillPath()
    ctx.restoreGState()

    // The approved artwork (Resources/Brand/ignitris-mark.png) over a white disc, so its clear eyes are white. If the
    // picture can't be read, the same shape is drawn: a blue disc with two large white eyes.
    if let art = markArt {
        ctx.addEllipse(in: disc.insetBy(dx: d * 0.06, dy: d * 0.06))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillPath()
        ctx.draw(art, in: disc)
    } else {
        let c = CGPoint(x: disc.midX, y: disc.midY)
        let ew = d * 0.335, eh = d * 0.586, centre = d * 0.23
        for dx in [-centre, centre] {
            ctx.addEllipse(in: CGRect(x: c.x + dx - ew / 2, y: c.y - eh / 2, width: ew, height: eh))
        }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillPath()
    }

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
