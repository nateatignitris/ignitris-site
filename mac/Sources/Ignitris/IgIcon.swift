import SwiftUI

// Ignitris's own icons, drawn by hand for gym owners (the board's "Our icons" sheet): one 24-point grid, one stroke,
// round ends and joins, 2-point corners. The outlines live in IgIconPaths.swift as SVG path data, read once here.
// A selected icon fills in softly behind its outline; everything else is the outline alone, in the text colour.

struct IgIcon: View {
    let name: String
    /// The icon's box, in points. The drawing sits in the middle 18 of its 24-point grid.
    var size: CGFloat = 20
    /// Selected: the soft fill behind the outline.
    var on = false
    /// Stroke width in points; by default it follows the size so a small icon keeps the weight of the text beside it.
    var weight: CGFloat? = nil

    var body: some View {
        let icon = IgIcon.parsed[name] ?? IgIcon.parsed["plus"]!
        let lw = weight ?? min(1.75, max(1.2, size * 0.072))
        ZStack {
            if on, let f = icon.fill { IgShape(path: f).fill(.foreground.opacity(0.16)) }
            IgShape(path: icon.outline).stroke(style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
            if let dot = icon.dot { IgShape(path: dot).fill(.foreground) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    struct Parsed: Sendable {
        let outline: Path
        let fill: Path?
        let dot: Path?
    }

    nonisolated static let parsed: [String: Parsed] = paths.mapValues { p in
        Parsed(outline: SVGPath.parse(p.d), fill: p.f.map(SVGPath.parse),
               dot: p.dot.map { Path(ellipseIn: CGRect(x: $0.0 - $0.2, y: $0.1 - $0.2, width: $0.2 * 2, height: $0.2 * 2)) })
    }

    /// The system symbols the app used before, and the drawing of ours that replaces each.
    nonisolated static let replacing: [String: String] = [
        "square.grid.2x2": "overview", "square.3.layers.3d": "programs", "person.2": "people", "checkmark.rectangle": "approvals",
        "cylinder": "data", "chart.bar.doc.horizontal": "report", "slider.horizontal.3": "settings", "gearshape": "settings",
        "building.2": "club", "magnifyingglass": "search", "calendar": "calendar", "clock": "clock",
        "mappin.and.ellipse": "pin", "mappin": "pin", "lock": "lock", "lock.fill": "lock", "square.and.arrow.up": "share",
        "printer": "print", "plus": "plus", "plus.square": "plus", "checkmark": "check", "xmark": "close",
        "chevron.down": "down", "chevron.right": "right", "chevron.up.chevron.down": "updown", "arrow.right": "next",
        "arrow.left": "back", "arrow.up.right": "up", "person": "person", "person.badge.plus": "intro",
        "paperplane": "send", "phone": "call", "arrow.counterclockwise": "winback",
        "flag.checkered": "start", "list.bullet.rectangle": "setup", "person.crop.circle.badge.checkmark": "approvals",
        "checkmark.circle": "check", "message": "message", "envelope": "mail", "storefront": "desk",
        "person.crop.square": "desk", "phone.arrow.up.right": "call", "info.circle": "info", "exclamationmark.circle": "info", "checkmark.seal": "approvals", "doc.text": "report", "doc.richtext": "report",
        // Round 2: the last ones that were Apple's.
        "dice": "dice", "creditcard": "card", "gift": "gift", "sparkles": "sparkle", "scope": "target", "testtube.2": "test",
        "door.left.hand.open": "door", "globe": "globe", "globe.americas": "globe", "externaldrive": "system",
        "cylinder.split.1x2": "system", "tablecells": "table", "doc.text.fill": "file", "doc.badge.plus": "addfile",
        "lock.doc": "lockedfile", "doc.on.doc": "copy", "arrow.down.to.line": "download", "arrow.down.doc": "download",
        "square.and.pencil": "edit", "pencil.circle": "edit", "xmark.circle": "declined", "hourglass": "wait", "tray": "tray",
        "hand.raised": "hand", "link": "link", "lock.open": "unlock", "touchid": "touchid", "map": "map", "view.3d": "cube",
        "line.3.horizontal.decrease": "filter", "textformat.size.larger": "textbig", "textformat.size.smaller": "textsmall",
        "return": "enter", "minus": "minus", "arrow.up": "arrowup", "arrow.down": "arrowdown", "arrow.down.right": "downright",
        "chevron.left": "left", "chevron.up": "upward",
    ]

    /// Ours for a system symbol name, if we have drawn one. A ".fill" form takes the same drawing: ours mark the
    /// selected state with the soft fill instead.
    nonisolated static func ours(for symbol: String) -> String? {
        replacing[symbol] ?? (symbol.hasSuffix(".fill") ? replacing[String(symbol.dropLast(5))] : nil)
    }

    /// Draws one of ours into a canvas, `width` points across its drawing, centred on the context's origin.
    /// Used where an icon lies flat on a 3D slab, so it takes whatever squash the context already has.
    nonisolated static func stroke(_ name: String, width: CGFloat, color: Color, in ctx: GraphicsContext) {
        guard let icon = parsed[name] else { return }
        let k = width / 18
        let t = CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: -12 * k, ty: -12 * k)
        ctx.stroke(icon.outline.applying(t), with: .color(color),
                   style: StrokeStyle(lineWidth: 1.6 * k, lineCap: .round, lineJoin: .round))
        if let dot = icon.dot { ctx.fill(dot.applying(t), with: .color(color)) }
    }
}

/// An icon by the name of the system symbol it stands in for: ours where we have drawn one, the system's otherwise.
/// `size` is the point size the symbol was set at; ours is drawn a little larger so the two read the same.
struct Glyph: View {
    let symbol: String
    let size: CGFloat
    init(_ symbol: String, size: CGFloat) { self.symbol = symbol; self.size = size }

    var body: some View {
        if let ours = IgIcon.ours(for: symbol) {
            IgIcon(name: ours, size: (size * 1.32).rounded())
        } else {
            Image(systemName: symbol).font(.system(size: size, weight: .regular))
        }
    }
}

/// A 24-point path stretched to whatever box it is given.
private struct IgShape: Shape {
    let path: Path
    func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / 24
        return path.applying(CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: rect.midX - 12 * k, ty: rect.midY - 12 * k))
    }
}

/// Reads SVG path data (M L H V C S Q A Z, absolute and relative) into a Path.
enum SVGPath {
    static func parse(_ d: String) -> Path {
        var path = Path()
        let tokens = tokenize(d)
        var i = 0
        var cmd: Character = "M"
        var cur = CGPoint.zero, start = CGPoint.zero, lastCtrl: CGPoint? = nil
        func num() -> CGFloat {
            guard i < tokens.count, case .n(let v) = tokens[i] else { return 0 }
            i += 1; return v
        }
        while i < tokens.count {
            if case .c(let c) = tokens[i] { cmd = c; i += 1 }
            let rel = cmd.isLowercase
            func pt() -> CGPoint { let x = num(), y = num(); return rel ? CGPoint(x: cur.x + x, y: cur.y + y) : CGPoint(x: x, y: y) }
            switch cmd.uppercased().first! {
            case "M":
                cur = pt(); start = cur; path.move(to: cur); lastCtrl = nil
                cmd = rel ? "l" : "L"   // further pairs are lines
            case "L":
                cur = pt(); path.addLine(to: cur); lastCtrl = nil
            case "H":
                let x = num(); cur.x = rel ? cur.x + x : x; path.addLine(to: cur); lastCtrl = nil
            case "V":
                let y = num(); cur.y = rel ? cur.y + y : y; path.addLine(to: cur); lastCtrl = nil
            case "C":
                let c1 = pt(), c2 = pt(), e = pt()
                path.addCurve(to: e, control1: c1, control2: c2); lastCtrl = c2; cur = e
            case "S":
                let c1 = lastCtrl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                let c2 = pt(), e = pt()
                path.addCurve(to: e, control1: c1, control2: c2); lastCtrl = c2; cur = e
            case "Q":
                let c = pt(), e = pt()
                path.addQuadCurve(to: e, control: c); lastCtrl = nil; cur = e
            case "A":
                let rx = num(), _ = num(), _ = num(), large = num() != 0, sweep = num() != 0
                let e = pt()
                arc(&path, from: cur, to: e, r: rx, large: large, sweep: sweep)
                cur = e; lastCtrl = nil
            case "Z":
                path.closeSubpath(); cur = start; lastCtrl = nil
                // A number straight after Z would be a malformed path; skip it rather than loop.
                if i < tokens.count, case .n = tokens[i] { i += 1 }
            default:
                i += 1
            }
        }
        return path
    }

    /// An SVG circular arc (rx = ry, no rotation), the way the SVG spec turns endpoints into a centre and angles.
    private static func arc(_ path: inout Path, from p1: CGPoint, to p2: CGPoint, r rIn: CGFloat, large: Bool, sweep: Bool) {
        guard p1 != p2, rIn > 0 else { path.addLine(to: p2); return }
        let x1 = (p1.x - p2.x) / 2, y1 = (p1.y - p2.y) / 2
        var r = abs(rIn)
        let lambda = (x1 * x1 + y1 * y1) / (r * r)
        if lambda > 1 { r *= lambda.squareRoot() }
        let num = r * r * r * r - r * r * y1 * y1 - r * r * x1 * x1
        let den = r * r * y1 * y1 + r * r * x1 * x1
        let coef = (large != sweep ? 1 : -1) * max(0, num / den).squareRoot()
        let cxp = coef * y1, cyp = -coef * x1
        let center = CGPoint(x: cxp + (p1.x + p2.x) / 2, y: cyp + (p1.y + p2.y) / 2)
        let t1 = atan2((y1 - cyp) / r, (x1 - cxp) / r)
        var dt = atan2((-y1 - cyp) / r, (-x1 - cxp) / r) - t1
        if !sweep && dt > 0 { dt -= 2 * .pi }
        if sweep && dt < 0 { dt += 2 * .pi }
        path.addRelativeArc(center: center, radius: r, startAngle: .radians(t1), delta: .radians(dt))
    }

    private enum Token { case c(Character), n(CGFloat) }

    private static func tokenize(_ d: String) -> [Token] {
        var out: [Token] = []
        let chars = Array(d)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch.isLetter && ch != "e" && ch != "E" { out.append(.c(ch)); i += 1; continue }
            if ch == " " || ch == "," || ch == "\n" { i += 1; continue }
            // A number: sign, digits, one point, digits, exponent. A second point starts the next number.
            var s = ""
            if ch == "-" || ch == "+" { s.append(ch); i += 1 }
            var seenDot = false
            while i < chars.count {
                let c = chars[i]
                if c.isNumber { s.append(c); i += 1 }
                else if c == "." && !seenDot { seenDot = true; s.append(c); i += 1 }
                else if (c == "e" || c == "E"), i + 1 < chars.count, chars[i + 1].isNumber || chars[i + 1] == "-" {
                    s.append(c); i += 1; s.append(chars[i]); i += 1
                } else { break }
            }
            if let v = Double(s) { out.append(.n(CGFloat(v))) } else { i += 1 }
        }
        return out
    }
}
