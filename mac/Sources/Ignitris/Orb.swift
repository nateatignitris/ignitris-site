import SwiftUI
import AppKit

// The Ignitris character, drawn. At rest it is the logo: a blue disc with two tall oval eyes cut out of it, so
// whatever is behind shows through. While it moves it gains detail (outlines, shading, a mouth) and returns to
// the plain logo when it stops.
//
// Two ways of drawing, which meet exactly at rest:
//  • Live: the logo, looking where it is told and blinking, worked out every frame from a few numbers.
//  • Acts: the approved animations (Wake up, Worried…), drawn frame by frame in Tools/orb and packed into
//    Resources/Brand/orb.bin. Every frame is the exact shapes from the approved videos, so they look the same here
//    at any size.

/// One of the approved animations.
enum OrbClip: String, CaseIterable, Sendable {
    /// The opening: a ring fills round it while the app loads.
    case charges
    /// Coming back to the Mac: quick and bright, no yawn.
    case wake
    case lookAround = "look-around", delighted, worried, surprised
    case fallsAsleep = "falls-asleep", asleep, launch
    /// Signing in: leans toward the Touch ID key and waits.
    case touchID = "touch-id"
    /// A member file being read: the eyes hop along the lines.
    case reading
    /// Members found in the file: a little gasp of pleasure.
    case found
    /// Setup finished: hops, happy arches, confetti.
    case celebrate
    /// An offer approved: a small nod.
    case gotIt = "got-it"
    /// Approve all, or a report saved: chin up, eyes shut, a half smile.
    case proud
    /// An offer declined: softly sympathetic.
    case understand
    /// A change saved: one firm blink.
    case noted
    /// The first click animation, a quick shake. Kept for the sheet; clicks now play `laugh`.
    case giggle
    /// Clicked: squints shut, bounces with a laugh, sparkles, and settles back.
    case laugh
    /// The audit trail doesn't add up: a slow side-eye.
    case suspicious
    /// Locking: a wink.
    case goodbye
}

/// An animation playing since `start`. `from` skips into it; `then` follows it, round and round.
struct OrbAct: Equatable {
    var clip: OrbClip
    var start: Date = .now
    var from: Double = 0
    var then: OrbClip? = nil
}

/// A request to play an animation once, for views that are handed one (a failed sign in, say).
struct OrbCue: Equatable {
    let clip: OrbClip
    /// Seconds into the clip to start from.
    var from: Double = 0
    /// Played once after it.
    var next: OrbClip? = nil
    /// Which character plays it; any that is showing when nil.
    var spot: BrandSpot? = nil
    var at = Date.now
    let id = UUID()
}

// MARK: The packed frames

struct OrbLayer {
    let path: CGPath
    let color: Color
    /// The face: the blue, then the shading, faded in by the frame's detail.
    let face: Bool
}

struct OrbFrame {
    /// 0 the plain logo … 1 full detail.
    let detail: Double
    /// The disc's bounds, in the drawing's units, for the shading.
    let disc: CGRect
    let layers: [OrbLayer]
}

enum OrbLibrary {
    /// Drawings a second (120: one for every refresh of a ProMotion screen).
    static var fps: Double { packed.fps }

    /// Every clip's frames. Read once, the first time the character moves.
    static var clips: [OrbClip: [OrbFrame]] { packed.clips }

    nonisolated(unsafe) private static let packed: (fps: Double, clips: [OrbClip: [OrbFrame]]) = {
        guard let data = file(), let raw = try? (data as NSData).decompressed(using: .zlib) as Data else { return (120, [:]) }
        return decode([UInt8](raw)) ?? (120, [:])
    }()

    static func frames(_ c: OrbClip) -> [OrbFrame] { clips[c] ?? [] }
    static func duration(_ c: OrbClip) -> Double { Double(frames(c).count) / fps }

    private static func file() -> Data? {
        if let u = Bundle.main.url(forResource: "orb", withExtension: "bin", subdirectory: "Brand"), let d = try? Data(contentsOf: u) {
            return d
        }
        #if DEBUG
        // A development build runs from .build, beside the sources.
        let mac = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try? Data(contentsOf: mac.appendingPathComponent("Resources/Brand/orb.bin"))
        #else
        return nil
        #endif
    }

    /// The format is written up in Tools/orb/bake.py.
    private static func decode(_ b: [UInt8]) -> (fps: Double, clips: [OrbClip: [OrbFrame]])? {
        var r = Reader(b: b)
        guard b.count > 7, b[0] == 0x4F, b[1] == 0x52, b[2] == 0x42, b[3] == 0x32 else { return nil }
        r.i = 4
        let fps = Double(r.u8())
        var out: [OrbClip: [OrbFrame]] = [:]
        let unit = 1 / 64.0
        for _ in 0..<r.u16() {
            let name = String(decoding: r.bytes(r.u8()), as: UTF8.self)
            let n = r.u16()
            var frames: [OrbFrame] = []
            frames.reserveCapacity(n)
            for _ in 0..<n {
                let det = Double(r.u8()) / 255
                let x0 = Double(r.i16()) * unit, y0 = Double(r.i16()) * unit
                let x1 = Double(r.i16()) * unit, y1 = Double(r.i16()) * unit
                var layers: [OrbLayer] = []
                for _ in 0..<r.u8() {
                    let red = Double(r.u8()) / 255, green = Double(r.u8()) / 255, blue = Double(r.u8()) / 255
                    let alpha = Double(r.u8()) / 255
                    let kind = r.u8()
                    let path = CGMutablePath()
                    for _ in 0..<r.u16() {
                        for _ in 0..<r.u8() {
                            let count = r.u16()
                            var x = 0, y = 0
                            var pts: [CGPoint] = []
                            pts.reserveCapacity(count)
                            for _ in 0..<count {
                                x += r.i16(); y += r.i16()
                                pts.append(CGPoint(x: Double(x) * unit, y: Double(y) * unit))
                            }
                            path.addLines(between: pts)
                            path.closeSubpath()
                        }
                    }
                    // White ink drawn round the disc (the opening's ring and its track, a sparkle, a Z) is the page's
                    // ink: white in the dark look, near-black in the light one, where white on white could not be seen.
                    // White inside the disc stays white.
                    let disc = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).insetBy(dx: -1, dy: -1)
                    let pageInk = kind != 0 && red > 0.9 && green > 0.9 && blue > 0.9 && !disc.contains(path.boundingBoxOfPath)
                    layers.append(OrbLayer(path: path, color: pageInk ? Color.fg.opacity(alpha) : Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha), face: kind == 0))
                }
                frames.append(OrbFrame(detail: det, disc: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), layers: layers))
            }
            if let c = OrbClip(rawValue: name) { out[c] = frames }
        }
        return r.bad || fps <= 0 ? nil : (fps, out)
    }

    private struct Reader {
        let b: [UInt8]
        var i = 0
        var bad = false
        mutating func u8() -> Int {
            guard i < b.count else { bad = true; return 0 }
            defer { i += 1 }
            return Int(b[i])
        }
        mutating func u16() -> Int { u8() | u8() << 8 }
        mutating func i16() -> Int { Int(Int16(truncatingIfNeeded: u16())) }
        mutating func bytes(_ n: Int) -> [UInt8] {
            guard i + n <= b.count else { bad = true; return [] }
            defer { i += n }
            return Array(b[i..<i + n])
        }
    }
}

// MARK: Drawing

/// The character at `size` (the disc's width). Its drawings reach past the disc (a Z, a speed line), so nothing
/// clips them. `gaze` is where it looks, each axis −1…1; `blinkAt` starts a blink; `act` plays an animation.
struct OrbView: View {
    var size: CGFloat
    var gaze: CGSize = .zero
    var glow: Double = 0
    var act: OrbAct? = nil
    var blinkAt: Date? = nil

    var body: some View {
        // Drawn to fill whatever square it is given, not a fixed size, so when it flies from one page to the next
        // (the opening's big character to the sign-in page's smaller one) it is one character shrinking on the way,
        // not a big one fading out as a small one fades in.
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            ZStack {
                if glow > 0 {
                    // A halo round the disc only. Inside the disc it is cut away, so the eyes, which are holes,
                    // show the page behind and not a blue haze (pale blue eyes, in the light look).
                    Circle().fill(MarkShape.blue).frame(width: side, height: side).blur(radius: side * 0.28).opacity(glow * 0.5)
                        .mask {
                            Rectangle().padding(-side)
                                .overlay { Circle().frame(width: side * 0.98, height: side * 0.98).blendMode(.destinationOut) }
                                .compositingGroup()
                        }
                }
                OrbCanvas(size: side, gx: gaze.width, gy: gaze.height, act: act, blinkAt: blinkAt)
                    .animation(.spring(response: 0.3, dampingFraction: 0.78), value: gaze)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .frame(idealWidth: size, idealHeight: size)
        .accessibilityHidden(true)
    }
}

private struct OrbCanvas: View, Animatable {
    var size: CGFloat
    var gx: Double
    var gy: Double
    var act: OrbAct?
    var blinkAt: Date?

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(gx, gy) }
        set { gx = newValue.first; gy = newValue.second }
    }

    var body: some View {
        TimelineView(.animation(paused: act == nil && blinkAt == nil)) { tl in
            Canvas { ctx, canvas in
                var c = ctx
                // The drawing's units: the disc is centred at 80, 80 with a radius of 50.
                c.translateBy(x: canvas.width / 2, y: canvas.height / 2)
                c.scaleBy(x: size / 100, y: size / 100)
                c.translateBy(x: -80, y: -80)
                if let f = Orb.frame(act, at: tl.date) {
                    Orb.draw(f, in: c)
                } else {
                    Orb.drawLive(gx: gx, gy: gy, blink: blinkAt.map { tl.date.timeIntervalSince($0) }, in: c)
                }
            }
        }
        .frame(width: size * 1.8, height: size * 1.8)
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

enum Orb {
    static let blue = Color(red: 0, green: 123 / 255, blue: 1)
    static let ink = Color(red: 0, green: 0x46 / 255, blue: 0xB0 / 255)
    private static let shading = Gradient(stops: [
        .init(color: Color(red: 0x2E / 255, green: 0x93 / 255, blue: 1), location: 0),
        .init(color: Color(red: 0, green: 0x7B / 255, blue: 1), location: 0.6),
        .init(color: Color(red: 0, green: 0x62 / 255, blue: 0xD8 / 255), location: 1),
    ])

    /// The packed frame showing at `date`, or nil when nothing is playing (or it has finished).
    static func frame(_ act: OrbAct?, at date: Date) -> OrbFrame? {
        guard let act else { return nil }
        var t = date.timeIntervalSince(act.start) + act.from
        let first = OrbLibrary.frames(act.clip)
        if t < 0 { t = 0 }
        let i = Int(t * OrbLibrary.fps)
        if i < first.count { return first[i] }
        guard let then = act.then else { return nil }
        let loop = OrbLibrary.frames(then)
        guard !loop.isEmpty else { return nil }
        return loop[(i - first.count) % loop.count]
    }

    static func draw(_ f: OrbFrame, in ctx: GraphicsContext) {
        for l in f.layers {
            if l.face {
                ctx.fill(Path(l.path), with: .color(blue), style: FillStyle(eoFill: true))
                if f.detail > 0.004 {
                    var c = ctx
                    c.opacity = f.detail
                    let d = f.disc
                    c.fill(Path(l.path), with: .radialGradient(shading, center: CGPoint(x: d.minX + d.width * 0.36, y: d.minY + d.height * 0.30),
                                                                startRadius: 0, endRadius: d.width * 0.78),
                           style: FillStyle(eoFill: true))
                }
            } else {
                ctx.fill(Path(l.path), with: .color(l.color), style: FillStyle(eoFill: true))
            }
        }
    }

    // MARK: Live

    /// Lids, as heights across the eye in units of its half-height: left end, middle, right end. Open, they are
    /// parked as arches just outside the eye, so a closing lid comes down already shaped like the eye's top.
    private struct Lids {
        var ul = -0.35, uc = -1.15, ur = -0.35, ll = 0.35, lc = 1.15, lr = 0.35
        var wf = 0.95, ct = 2.6
        /// How softly a lid meets the oval, in the eye's half-heights: none while the lids are parked, so the logo
        /// stays a true oval, and rounder as they close, as in the animations.
        var soft = 0.0
    }

    private struct Eye {
        var cx: Double, cy: Double, rx: Double, ry: Double, rot: Double
    }

    /// The logo, looking at `gx`, `gy`, and `blink` seconds into a blink (nil for none). This matches the first
    /// and last frame of every packed animation exactly.
    static func drawLive(gx: Double, gy: Double, blink: Double?, in ctx: GraphicsContext) {
        let (l, r) = eyes(gx: max(-1, min(1, gx)), gy: max(-1, min(1, gy)))
        var face = Path(ellipseIn: CGRect(x: 30, y: 30, width: 100, height: 100))
        var lines = Path()
        for e in [l, r] {
            let (hole, line) = eye(e, blink.map { blinkLids($0, ry: e.ry) } ?? Lids())
            if let hole { face.addPath(hole) }
            if let line { lines.addPath(line) }
        }
        ctx.fill(face, with: .color(blue), style: FillStyle(eoFill: true))
        if !lines.isEmpty { ctx.fill(lines, with: .color(ink)) }
    }

    /// The eyes at rest are 16.75 wide and 29.3 tall (half-widths), 23 either side of the middle. Looking aside,
    /// they roll round the sphere: the far eye narrows and tilts, the near one narrows a little.
    private static func eyes(gx: Double, gy: Double) -> (Eye, Eye) {
        func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
        var l = Eye(cx: 57, cy: 80, rx: 16.75, ry: 29.3, rot: 0)
        var r = Eye(cx: 103, cy: 80, rx: 16.75, ry: 29.3, rot: 0)
        let t = abs(gx)
        if gx < 0 {
            l = Eye(cx: mix(57, 49, t), cy: mix(80, 79, t), rx: mix(16.75, 11.6, t), ry: mix(29.3, 27.6, t), rot: mix(0, 4, t))
            r = Eye(cx: mix(103, 90, t), cy: mix(80, 79, t), rx: mix(16.75, 15.4, t), ry: mix(29.3, 29, t), rot: 0)
        } else if gx > 0 {
            l = Eye(cx: mix(57, 70, t), cy: mix(80, 79, t), rx: mix(16.75, 15.4, t), ry: mix(29.3, 29, t), rot: 0)
            r = Eye(cx: mix(103, 111, t), cy: mix(80, 79, t), rx: mix(16.75, 11.6, t), ry: mix(29.3, 27.6, t), rot: mix(0, -4, t))
        }
        for i in 0..<2 {
            var e = i == 0 ? l : r
            e.cy += gy * 6
            e.ry *= 1 - abs(gy) * 0.05
            if i == 0 { l = e } else { r = e }
        }
        return (l, r)
    }

    private static func cubicIn(_ t: Double) -> Double { t * t * t }
    private static func cubicOut(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    private static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = max(0, min(1, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    /// A blink, as in the animations: the lids meet a little below the middle in 6 frames, stay 2, and open in 9,
    /// the ends trailing so the eye opens from its middle, as an almond.
    private static func blinkLids(_ s: Double, ry: Double) -> Lids {
        // In sixtieths of a second, as the animations' timings are written.
        let f = s * 60
        let open = Lids()
        var shut = Lids()
        let y = 0.1, c = 0.1 + 2.5 / ry
        (shut.ul, shut.uc, shut.ur, shut.ll, shut.lc, shut.lr, shut.wf, shut.ct) = (y, c, y, y, c, y, 0.92, 2.5)
        shut.soft = 0.2
        func blend(_ a: Lids, _ b: Lids, _ mid: Double, _ ends: Double) -> Lids {
            func m(_ x: Double, _ y: Double, _ t: Double) -> Double { x + (y - x) * t }
            return Lids(ul: m(a.ul, b.ul, ends), uc: m(a.uc, b.uc, mid), ur: m(a.ur, b.ur, ends),
                        ll: m(a.ll, b.ll, ends), lc: m(a.lc, b.lc, mid), lr: m(a.lr, b.lr, ends),
                        wf: m(a.wf, b.wf, mid), ct: m(a.ct, b.ct, mid), soft: m(a.soft, b.soft, mid))
        }
        if f < 6 { let e = cubicIn(max(0, f) / 6); return blend(open, shut, e, e) }
        if f < 8 { return shut }
        if f < 17 {
            let t = (f - 8) / 9
            return blend(shut, open, cubicOut(t), cubicOut(pow(t, 1.9)))
        }
        return open
    }

    /// The larger of two heights, with the corner where they cross rounded over a width of `k`.
    private static func smoothMax(_ a: Double, _ b: Double, _ k: Double) -> Double {
        guard k > 1e-6 else { return max(a, b) }
        let h = max(k - abs(a - b), 0) / k
        return max(a, b) + h * h * k / 4
    }

    private static func lidY(_ l: Double, _ c: Double, _ r: Double, _ u: Double) -> Double {
        let t = (u + 1) / 2
        let k = 2 * c - (l + r) / 2
        return (1 - t) * (1 - t) * l + 2 * t * (1 - t) * k + t * t * r
    }

    nonisolated(unsafe) private static let inner = Path(ellipseIn: CGRect(x: 80 - 46.6, y: 80 - 46.6, width: 93.2, height: 93.2)).cgPath

    /// One eye: the hole between its lids (inside the oval, and inside the disc's rim), and, while it is nearly
    /// shut, the line where the lids meet.
    private static func eye(_ e: Eye, _ k: Lids) -> (Path?, Path?) {
        let place = CGAffineTransform(translationX: e.cx, y: e.cy).rotated(by: e.rot * .pi / 180)
        let n = 120
        var top: [CGPoint] = [], bottom: [CGPoint] = []
        var gmax = 0.0
        for i in 0...n {
            // Closer together towards the ends, where the oval turns fastest.
            let u = -cos(Double.pi * Double(i) / Double(n))
            let half = sqrt(max(0, 1 - u * u))
            let a = smoothMax(lidY(k.ul, k.uc, k.ur, u), -half, k.soft)
            let b = -smoothMax(-lidY(k.ll, k.lc, k.lr, u), -half, k.soft)
            let gap = (b - a) * e.ry
            gmax = max(gmax, gap)
            if gap > 0 {
                top.append(CGPoint(x: u * e.rx, y: a * e.ry))
                bottom.append(CGPoint(x: u * e.rx, y: b * e.ry))
            }
        }
        var hole: Path?
        if gmax > 0.05, top.count > 1 {
            let p = CGMutablePath()
            p.addLines(between: top + bottom.reversed(), transform: place)
            p.closeSubpath()
            hole = Path(p.intersection(inner))
        }
        let shut = 1 - smooth(0, 4.6, gmax)
        var line: Path?
        if shut > 0.004 {
            let w = e.rx * k.wf
            let ml = (k.ul + k.ll) / 2, mc = (k.uc + k.lc) / 2, mr = (k.ur + k.lr) / 2
            let ctrl = 2 * mc - (ml + mr) / 2
            line = brush(from: CGPoint(x: -w, y: ml * e.ry), via: CGPoint(x: 0, y: ctrl * e.ry), to: CGPoint(x: w, y: mr * e.ry),
                         width: max(0.2, k.ct * 2 * cubicOut(shut)), ends: max(0.15, 1.1 * shut))
                .applying(place)
        }
        return (hole, line)
    }

    /// A brush stroke along a curve: full width in the middle, narrowing to round tips.
    private static func brush(from a: CGPoint, via c: CGPoint, to b: CGPoint, width: Double, ends: Double) -> Path {
        let n = 48
        var pts: [CGPoint] = []
        for i in 0...n {
            let t = Double(i) / Double(n)
            pts.append(CGPoint(x: (1 - t) * (1 - t) * a.x + 2 * t * (1 - t) * c.x + t * t * b.x,
                               y: (1 - t) * (1 - t) * a.y + 2 * t * (1 - t) * c.y + t * t * b.y))
        }
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in 0...n {
            let p = pts[i], q = pts[max(0, i - 1)], s = pts[min(n, i + 1)]
            let dx = s.x - q.x, dy = s.y - q.y
            let len = max(1e-9, (dx * dx + dy * dy).squareRoot())
            let nx = -dy / len, ny = dx / len
            let w = ends + (width - ends) * pow(sin(Double.pi * Double(i) / Double(n)), 0.75)
            left.append(CGPoint(x: p.x + nx * w / 2, y: p.y + ny * w / 2))
            right.append(CGPoint(x: p.x - nx * w / 2, y: p.y - ny * w / 2))
        }
        var path = Path()
        path.addLines(left + right.reversed())
        path.closeSubpath()
        for p in [pts[0], pts[n]] {
            path.addEllipse(in: CGRect(x: p.x - ends / 2, y: p.y - ends / 2, width: ends, height: ends))
        }
        return path
    }
}
