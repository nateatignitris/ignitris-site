import SwiftUI
import IgnitrisCore

// Drawings in the style of a schematic: rounded slabs seen from above and to the side, in hairlines on graphite.
// One slab at a time is "lit" and carries the sheen. Used for the three steps (spot, offer, prove) and for the
// picture of a gym group's clubs.

/// What is drawn on top of a slab.
enum IsoGlyph: Equatable {
    case none
    /// The Ignitris eyes, lying flat.
    case eyes
    case symbol(String)
}

enum IsoLook { case wire, solid, lit }

/// One slab: where its base is centred, how wide and tall it is, and how it is drawn.
struct IsoSlab {
    var center: CGPoint
    var side: CGFloat
    var height: CGFloat
    var corner: CGFloat? = nil
    var look: IsoLook = .solid
    var glyph: IsoGlyph = .none
    /// For a solid slab: a colour for the edge of its top, such as red for a loss.
    var edge: Color? = nil
    var vents = true
}

enum Iso {
    static let cx: CGFloat = 0.8660254
    static let cy: CGFloat = 0.5

    /// A point on the ground plane (u to the right and towards the viewer, v to the left and towards the viewer)
    /// raised by z, as seen on screen.
    static func point(_ u: CGFloat, _ v: CGFloat, _ z: CGFloat = 0, origin: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + (u - v) * cx, y: origin.y + (u + v) * cy - z)
    }

    static func footprint(side s: CGFloat, corner r: CGFloat, at c: CGPoint) -> Path {
        Path(roundedRect: CGRect(x: -s / 2, y: -s / 2, width: s, height: s), cornerRadius: r, style: .continuous)
            .applying(CGAffineTransform(a: cx, b: cy, c: -cx, d: cy, tx: c.x, ty: c.y))
    }

    static func draw(_ m: IsoSlab, in ctx: inout GraphicsContext) {
        let s = m.side, h = max(m.height, 0), r = m.corner ?? s * 0.2
        let c = m.center
        let topC = CGPoint(x: c.x, y: c.y - h)
        let bottom = footprint(side: s, corner: r, at: c)
        let top = footprint(side: s, corner: r, at: topC)
        let bb = bottom.cgPath.boundingBoxOfPath
        let band = CGRect(x: bb.minX, y: topC.y, width: bb.width, height: h)
        let left = CGPoint(x: bb.minX, y: 0), right = CGPoint(x: bb.maxX, y: 0)

        // Walls.
        let wall: GraphicsContext.Shading
        switch m.look {
        case .wire:
            // Opaque, so the lines of whatever stands behind stay hidden.
            wall = .linearGradient(Gradient(stops: [.init(color: Color(hex: 0x131416), location: 0), .init(color: Color(hex: 0x18191B), location: 0.5),
                                                    .init(color: Color(hex: 0x0E0F10), location: 0.56), .init(color: Color(hex: 0x0B0C0D), location: 1)]),
                                   startPoint: left, endPoint: right)
        case .solid:
            wall = .linearGradient(Gradient(stops: [.init(color: Color(hex: 0x1D1E20), location: 0), .init(color: Color(hex: 0x2A2B2E), location: 0.5),
                                                    .init(color: Color(hex: 0x121314), location: 0.56), .init(color: Color(hex: 0x0D0E0F), location: 1)]),
                                   startPoint: left, endPoint: right)
        case .lit:
            wall = .linearGradient(Gradient(colors: Theme.sheenColors), startPoint: left, endPoint: right)
        }
        // One shape for both walls, so nothing see-through is laid down twice where the foot and the band overlap.
        let walls = h > 0 ? bottom.union(Path(band)) : bottom
        if m.look == .lit {
            // The lit slab is the light in the drawing: its sheen pools on the floor around it. Laid down as rings
            // that grow fainter outwards rather than with a blur, so the pool has no hard edge where a blur would be cut.
            var pool = ctx
            pool.opacity = 0.016
            let shade = GraphicsContext.Shading.linearGradient(Gradient(colors: Theme.sheenColors), startPoint: left, endPoint: right)
            let at = CGPoint(x: c.x, y: c.y + s * 0.06)
            for k in 0..<28 {
                // Closer together near the slab, further apart at the rim, so the light dies away softly.
                let t = CGFloat(k) / 27
                let grow = 1.0 + 0.46 * t * t
                pool.fill(footprint(side: s * grow, corner: r * grow * 1.3, at: at), with: shade)
            }
        }
        ctx.fill(walls, with: wall)
        if m.look == .lit {
            // The sheen deepens towards the foot of the slab.
            let shade = GraphicsContext.Shading.linearGradient(Gradient(colors: [.black.opacity(0), .black.opacity(0.28)]),
                                                                startPoint: CGPoint(x: 0, y: topC.y), endPoint: CGPoint(x: 0, y: bb.maxY))
            ctx.fill(walls, with: shade)
        }

        // Vents: short slots near the far ends of the two walls.
        if m.vents, h >= 16, s >= 44 {
            var slots = Path()
            let z0 = h * 0.3, z1 = h * 0.72
            let n = s >= 120 ? 12 : s >= 90 ? 9 : s >= 60 ? 6 : 5
            for i in 0..<n {
                let d = r * 0.9 + 5 + CGFloat(i) * 3
                // Left wall (v = +s/2), from its left end.
                let a = point(-s / 2 + d, s / 2, 0, origin: c)
                slots.move(to: CGPoint(x: a.x, y: a.y - z0)); slots.addLine(to: CGPoint(x: a.x, y: a.y - z1))
                // Right wall (u = +s/2), from its right end.
                let b = point(s / 2, -s / 2 + d, 0, origin: c)
                slots.move(to: CGPoint(x: b.x, y: b.y - z0)); slots.addLine(to: CGPoint(x: b.x, y: b.y - z1))
            }
            ctx.stroke(slots, with: .color(m.look == .lit ? Color.black.opacity(0.55) : Color.white.opacity(m.look == .wire ? 0.2 : 0.28)), lineWidth: 1)
        }

        // The top.
        let lineAlpha: Double = m.look == .wire ? 0.3 : m.look == .solid ? 0.36 : 0.95
        switch m.look {
        case .wire:
            ctx.fill(top, with: .color(Color(hex: 0x111213)))
        case .solid:
            ctx.fill(top, with: .linearGradient(Gradient(colors: [Color(hex: 0x232427), Color(hex: 0x17181A)]),
                                                startPoint: CGPoint(x: bb.minX, y: topC.y - bb.height / 2), endPoint: CGPoint(x: bb.maxX, y: topC.y + bb.height / 2)))
        case .lit:
            ctx.fill(top, with: .color(Color(hex: 0x050506)))
        }

        // Edges: the top all round, the foot along the front, and the two outer uprights.
        var front = ctx
        front.clip(to: Path(CGRect(x: bb.minX - 2, y: c.y, width: bb.width + 4, height: bb.height)))
        front.stroke(bottom, with: .color(.white.opacity(lineAlpha * (m.look == .lit ? 0.5 : 0.8))), lineWidth: 1)
        var ups = Path()
        ups.move(to: CGPoint(x: bb.minX + 0.5, y: topC.y)); ups.addLine(to: CGPoint(x: bb.minX + 0.5, y: c.y))
        ups.move(to: CGPoint(x: bb.maxX - 0.5, y: topC.y)); ups.addLine(to: CGPoint(x: bb.maxX - 0.5, y: c.y))
        ctx.stroke(ups, with: .color(.white.opacity(lineAlpha * (m.look == .lit ? 0.5 : 0.8))), lineWidth: 1)
        ctx.stroke(top, with: .color((m.edge ?? .white).opacity(m.edge == nil ? lineAlpha : 0.9)), lineWidth: m.look == .lit ? 1.4 : 1)

        // A second line set in from the edge, with a dot at each corner, as on a machined part.
        if s >= 60 {
            let inset = footprint(side: s * 0.72, corner: r * 0.66, at: topC)
            ctx.stroke(inset, with: .color(.white.opacity(m.look == .lit ? 0.5 : lineAlpha * 0.55)), lineWidth: 1)
            let k = s * 0.36 - r * 0.2
            for (u, v) in [(-k, -k), (k, -k), (k, k), (-k, k)] {
                let p = point(u * 0.82, v * 0.82, 0, origin: topC)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1.6, y: p.y - 1.1, width: 3.2, height: 2.2)),
                         with: .color(.white.opacity(m.look == .lit ? 0.9 : lineAlpha)))
            }
        }

        // What lies on top. Anything flat on the slab is stretched sideways and squashed, as the eye would see it.
        switch m.glyph {
        case .none:
            break
        case .eyes:
            let d = s * 0.44
            var g = ctx
            g.translateBy(x: topC.x, y: topC.y)
            g.scaleBy(x: 1.2247, y: 0.7071)
            let disc = CGRect(x: -d / 2, y: -d / 2, width: d, height: d)
            if m.look == .lit {
                g.fill(Path(ellipseIn: disc.insetBy(dx: -d * 0.16, dy: -d * 0.16)), with: .color(Theme.brand.opacity(0.28)))
            }
            g.fill(Path(ellipseIn: disc), with: .linearGradient(Gradient(colors: [Color(hex: 0x3593FF), Color(hex: 0x1877F7), Color(hex: 0x0E63E6)]),
                                                                 startPoint: CGPoint(x: -d / 2, y: -d / 2), endPoint: CGPoint(x: d / 2, y: d / 2)))
            let ew = d * 0.195, eh = d * 0.335, gap = d * 0.065
            for x in [-(gap / 2 + ew), gap / 2] {
                g.fill(Path(ellipseIn: CGRect(x: x, y: -eh / 2, width: ew, height: eh)), with: .color(.white))
            }
        case .symbol(let name):
            var g = ctx
            g.translateBy(x: topC.x, y: topC.y)
            g.scaleBy(x: 1.2247, y: 0.7071)
            if m.look == .lit {
                let d = s * 0.4
                g.fill(Path(roundedRect: CGRect(x: -d / 2, y: -d / 2, width: d, height: d), cornerRadius: d * 0.26, style: .continuous),
                       with: .linearGradient(Gradient(colors: Theme.sheenColors), startPoint: CGPoint(x: -d / 2, y: -d / 2), endPoint: CGPoint(x: d / 2, y: d / 2)))
            }
            let image = g.resolve(Image(systemName: name).symbolRenderingMode(.monochrome))
            var tinted = g
            tinted.addFilter(.colorMultiply(m.look == .lit ? Theme.ink : .white.opacity(m.look == .wire ? 0.5 : 0.75)))
            let w = s * (m.look == .lit ? 0.2 : 0.24)
            let ratio = image.size.height / max(image.size.width, 1)
            tinted.draw(image, in: CGRect(x: -w / 2, y: -w * ratio / 2, width: w, height: w * ratio))
        }
    }

    /// A hairline from a name plate to its slab, ending in a small square on the slab, as on a wiring drawing.
    static func leader(from plate: CGPoint, to slab: CGPoint, tone: Color = .white, in ctx: inout GraphicsContext) {
        var line = Path()
        line.move(to: plate); line.addLine(to: slab)
        ctx.stroke(line, with: .color(tone.opacity(0.5)), lineWidth: 1)
        let dot = CGRect(x: slab.x - 2.5, y: slab.y - 2.5, width: 5, height: 5)
        ctx.fill(Path(dot), with: .color(Color(hex: 0x0B0C0D)))
        ctx.stroke(Path(dot), with: .color(tone.opacity(0.9)), lineWidth: 1)
    }

    /// Dashed uprights joining the corners of two slabs, one above the other.
    static func connect(_ upper: IsoSlab, _ lower: IsoSlab, in ctx: inout GraphicsContext) {
        let s = min(upper.side, lower.side)
        var p = Path()
        for (u, v) in [(-s / 2, s / 2), (s / 2, -s / 2), (s / 2, s / 2), (-s / 2, -s / 2)] {
            let k: CGFloat = 0.78
            let a = point(u * k, v * k, 0, origin: upper.center)
            let b = point(u * k, v * k, lower.height, origin: lower.center)
            p.move(to: a); p.addLine(to: b)
        }
        ctx.stroke(p, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
    }
}

// MARK: Name plates

/// The name plate of a slab: wide capitals with an optional second line, on a small dark pane. It always stands
/// clear of the slab it names (above it, or out in the margin), joined to it by `Iso.leader`; it never lies on the
/// slab's top.
struct SlabPlate: View {
    let title: String
    var detail: String? = nil
    /// The colour of the second line and of the edge, such as red for a loss. nil is plain.
    var tone: Color? = nil
    /// A brighter plate, for the one that is marked.
    var strong = false

    var body: some View {
        VStack(spacing: 1) {
            Text(title).textStyle(.eyebrow).textCase(.uppercase).foregroundStyle(strong ? Theme.text : Theme.text.opacity(0.86))
                .lineLimit(1)
            if let detail {
                Text(detail).textStyle(.small).fontWeight(.semibold).monospacedDigit()
                    .foregroundStyle(tone ?? Theme.muted).lineLimit(1)
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(Color(hex: 0x0C0D0E, opacity: 0.9), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .strokeBorder((tone ?? .white).opacity(tone == nil ? (strong ? 0.42 : 0.2) : 0.6)))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

// MARK: The three steps

/// Spot, Offer, Prove as three machined slabs, one above the other, joined by dashed uprights. One is lit.
struct IsoStack: View {
    /// 0 spot, 1 offer, 2 prove. The lit slab carries the sheen.
    var lit: Int = 1
    var side: CGFloat = 150
    /// Lift between slabs, in points.
    var gap: CGFloat = 92

    static let glyphs: [IsoGlyph] = [.symbol("scope"), .symbol("gift"), .symbol("checkmark.seal")]

    /// The height the stack needs.
    var height: CGFloat { side * Iso.cy * 2 + gap * 2 + thick + 24 }
    private var thick: CGFloat { side * 0.2 }

    /// Where the right-hand corner of slab `i` is, in the stack's own space of the given size.
    func corner(_ i: Int, in size: CGSize) -> CGPoint {
        let c = centre(i, in: size)
        return CGPoint(x: c.x + side * Iso.cx * 0.97, y: c.y - thick / 2)
    }

    private func centre(_ i: Int, in size: CGSize) -> CGPoint {
        // Slab 0 is the top one.
        CGPoint(x: size.width / 2, y: 12 + side * Iso.cy + thick + CGFloat(i) * gap)
    }

    var body: some View {
        Canvas { ctx, size in
            let slabs = (0..<3).map { i in
                IsoSlab(center: centre(i, in: size), side: side, height: thick, look: i == lit ? .lit : .wire, glyph: Self.glyphs[i])
            }
            // Furthest first: the lowest slab is drawn first so the ones above overlap it.
            for i in stride(from: 2, through: 0, by: -1) {
                Iso.draw(slabs[i], in: &ctx)
                if i > 0 { Iso.connect(IsoSlab(center: slabs[i - 1].center, side: side, height: 0), slabs[i], in: &ctx) }
            }
        }
        .frame(height: height)
        // Wider than the stack itself, so the lit slab's pool of light is never cut off at the side.
        .padding(.horizontal, -side * 0.5)
        .accessibilityHidden(true)
    }
}

// MARK: The clubs

/// A gym group seen from above: one slab per location around the Ignitris slab in the middle. A slab is as tall as
/// the extra value proven there; a location where the result leans the wrong way lies flat with a red edge. The
/// best and the worst carry a name plate on a leader; point at any other slab to read its plate.
struct ClubField: View {
    struct Club: Identifiable, Equatable {
        let name: String
        /// Extra value so far, in dollars. Sets the height.
        let value: Double
        /// A line for the tag, such as "+$6,120".
        let caption: String
        var id: String { name }
    }

    let clubs: [Club]
    /// The club to mark, such as the one furthest ahead.
    var marked: String? = nil
    /// Where the middle of the field sits in the space it is given.
    var anchor = UnitPoint(x: 0.5, y: 0.5)
    /// Room kept clear at the top, for a caption that lies over the field.
    var topInset: CGFloat = 0
    @Environment(\.textScale) private var scale
    @State private var pointed: String? = nil

    private struct Spot { let club: Club?; let center: CGPoint; let height: CGFloat; let depth: CGFloat }

    /// Three rows of five, with Ignitris in the middle cell. The tallest clubs stand at the back so nothing hides
    /// behind them.
    private func layout(_ size: CGSize) -> (spots: [Spot], side: CGFloat) {
        let cols = 5, rows = 3
        // With p between cells, the field is (cols + rows − 2)·p·cx wide between its end slabs and half that tall.
        let span = CGFloat(cols + rows - 2)
        // The room either side of the anchor, so the field never runs off an edge.
        let half = min(anchor.x, 1 - anchor.x) * size.width - 16
        // Up and down the field needs 4.38·p for its slabs (the back one at full height), plus a name plate above
        // the tallest and, when a location is losing, one below the nearest.
        let plate = 40 * scale + 14
        let losing = clubs.contains { $0.value < 0 }
        let p = max(20, min(half / (span * Iso.cx / 2 + 0.55), (size.height - 20 - topInset - plate * (losing ? 2 : 1)) / 4.38))
        let side = p * 0.6
        let highest = 8 + topInset + plate + 4 + 2.58 * p
        let lowest = size.height - 8 - (losing ? plate : 0) - 1.8 * p
        let origin = CGPoint(x: size.width * anchor.x, y: min(max(size.height * anchor.y + p * 0.3, highest), max(highest, lowest)))
        let top = clubs.map(\.value).max() ?? 1
        var cells: [(u: CGFloat, v: CGFloat)] = []
        for j in 0..<rows {
            for i in 0..<cols where !(i == cols / 2 && j == rows / 2) {
                cells.append(((CGFloat(i) - CGFloat(cols - 1) / 2) * p, (CGFloat(j) - CGFloat(rows - 1) / 2) * p))
            }
        }
        cells.sort { ($0.u + $0.v, $0.u) < ($1.u + $1.v, $1.u) }
        let ranked = clubs.sorted { $0.value > $1.value }
        var out: [Spot] = []
        for (k, club) in ranked.enumerated() where k < cells.count {
            // Straight in proportion: a location with a quarter of the value stands a quarter as tall.
            let share = top > 0 ? max(club.value, 0) / top : 0
            out.append(Spot(club: club, center: Iso.point(cells[k].u, cells[k].v, origin: origin),
                            height: club.value < 0 ? 4 : 4 + CGFloat(share) * p * 0.78, depth: cells[k].u + cells[k].v))
        }
        out.append(Spot(club: nil, center: origin, height: p * 0.3, depth: 0.001))
        return (out.sorted { $0.depth < $1.depth }, side)
    }

    var body: some View {
        GeometryReader { geo in
            let (spots, side) = layout(geo.size)
            let hub = spots.first { $0.club == nil }
            let worst = clubs.min { $0.value < $1.value }.flatMap { $0.value < 0 ? $0.name : nil }
            let named = Set([marked, worst, pointed].compactMap { $0 })
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    guard let hub else { return }
                    // The floor: a pad under every slab, and a dashed line from Ignitris to each club.
                    var links = Path()
                    for s in spots where s.club != nil { links.move(to: hub.center); links.addLine(to: s.center) }
                    ctx.stroke(links, with: .color(.white.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [2, 5]))
                    for s in spots {
                        let pad = Iso.footprint(side: side * 1.36, corner: side * 0.32, at: s.center)
                        ctx.stroke(pad, with: .color(.white.opacity(s.club == nil ? 0.22 : s.club?.name == pointed ? 0.3 : 0.08)), lineWidth: 1)
                    }
                    for s in spots {
                        if let club = s.club {
                            let on = club.name == marked
                            Iso.draw(IsoSlab(center: s.center, side: side, height: s.height, look: .solid,
                                             edge: club.value < 0 ? Theme.negative : on ? Theme.lime : club.name == pointed ? .white : nil),
                                     in: &ctx)
                        } else {
                            Iso.draw(IsoSlab(center: s.center, side: side * 1.18, height: s.height, look: .lit, glyph: .eyes, vents: false), in: &ctx)
                        }
                    }
                    // Leaders from the name plates down to their slabs.
                    for s in spots {
                        guard let club = s.club, named.contains(club.name) else { continue }
                        let tone: Color = club.value < 0 ? Theme.negative : club.name == marked ? Theme.lime : .white
                        Iso.leader(from: plate(for: s, side: side, worst: club.name == worst, in: size).leaderEnd,
                                   to: CGPoint(x: s.center.x, y: s.center.y - s.height), tone: tone, in: &ctx)
                    }
                }
                ForEach(spots.filter { $0.club.map { named.contains($0.name) } ?? false }, id: \.club!.id) { s in
                    let club = s.club!
                    let place = plate(for: s, side: side, worst: club.name == worst, in: geo.size)
                    SlabPlate(title: club.name, detail: club.caption,
                            tone: club.value < 0 ? Theme.negative : club.name == marked ? Theme.lime : nil,
                            strong: club.name == pointed || club.name == marked)
                        .position(place.centre)
                        .zIndex(club.name == pointed ? 2 : 1)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let at):
                    let near = spots.filter { $0.club != nil }.min { a, b in
                        hypot(a.center.x - at.x, a.center.y - a.height / 2 - at.y) < hypot(b.center.x - at.x, b.center.y - b.height / 2 - at.y)
                    }
                    let hit = near.flatMap { s in hypot(s.center.x - at.x, s.center.y - s.height / 2 - at.y) < side * 0.95 ? s.club?.name : nil }
                    if hit != pointed { pointed = hit }
                case .ended:
                    pointed = nil
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(clubs.map { "\($0.name): \($0.caption)" }.joined(separator: ". "))
    }

    /// Where a slab's name plate stands, and where its leader leaves it. The plate of the worst location hangs
    /// below its slab (it lies at the front, with nothing under it); every other plate stands above.
    private func plate(for s: Spot, side: CGFloat, worst: Bool, in size: CGSize) -> (centre: CGPoint, leaderEnd: CGPoint) {
        let half: CGFloat = 20 * scale
        if worst {
            let y = min(s.center.y + side * Iso.cy + 14 + half, size.height - half - 2)
            return (CGPoint(x: clampX(s.center.x, in: size), y: y), CGPoint(x: s.center.x, y: y - half))
        }
        let y = max(s.center.y - s.height - side * Iso.cy - 12 - half, half + 2 + topInset)
        return (CGPoint(x: clampX(s.center.x, in: size), y: y), CGPoint(x: s.center.x, y: y + half))
    }

    private func clampX(_ x: CGFloat, in size: CGSize) -> CGFloat { min(max(x, 70 * scale), size.width - 70 * scale) }
}

// MARK: Offers as steps

/// A program's offers as a row of slabs, each as tall as what it costs. The offers that cost more than the limit
/// are edged in yellow under a bracket that says they wait for a yes. One step can be lit: the offer a person gets,
/// or the one most people get today.
struct OfferSteps: View {
    struct Step {
        var label: String
        var cost: Double
        /// A short line under the name, such as "Best value" or "31% chance".
        var note: String? = nil
    }
    let steps: [Step]
    var lit: Int? = nil
    /// Offers that are not allowed, drawn as outlines only.
    var off: Set<Int> = []
    /// Offers that cost more than this wait for a yes.
    var limit: Double? = nil
    var limitLabel: String? = nil
    /// Height of the drawing, without the names under it.
    var height: CGFloat = 132
    var labels = true
    /// The cost that stands at full height. Give every row on a screen the same one (the dearest offer on the
    /// screen), so a dollar is as tall in one row as in the next. nil scales the row to its own dearest offer.
    var scaleTop: Double? = nil
    /// Keep room for the bracket even when this row has none, so rows drawn together line up.
    var reserveHead = false
    @Environment(\.textScale) private var scale

    private func waits(_ i: Int) -> Bool { limit.map { steps[i].cost > $0 } ?? false }

    var body: some View {
        VStack(spacing: 8) {
            Canvas { ctx, size in draw(&ctx, size) }
                .frame(height: height)
                .accessibilityHidden(true)
            if labels {
                HStack(alignment: .top, spacing: 6) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                        VStack(spacing: 2) {
                            Numeral(Format.price(s.cost), style: .bodyStrong, tone: off.contains(i) ? Theme.faint : Theme.text)
                            Text(s.label).textStyle(.small)
                                .foregroundStyle(i == lit ? Theme.text : off.contains(i) ? Theme.faint : Theme.muted)
                                .multilineTextAlignment(.center).lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                            if let n = s.note {
                                Text(n).textStyle(.small).foregroundStyle(i == lit ? Theme.lime : Theme.muted)
                                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let n = steps.count
        guard n > 0 else { return }
        let w = size.width / CGFloat(n)
        let side = min(w * 0.52, 60, size.height * 0.46)
        let waiting = (0..<n).filter(waits)
        let head: CGFloat = waiting.isEmpty && !reserveHead ? 6 : 26
        let base = size.height - side * Iso.cy - 4
        let room = max(10, base - side * Iso.cy - head)
        let top = max(scaleTop ?? steps.map(\.cost).max() ?? 1, 1)
        func tall(_ cost: Double) -> CGFloat { 5 + CGFloat(min(max(cost, 0) / top, 1)) * (room - 5) }
        func centre(_ i: Int) -> CGPoint { CGPoint(x: w * (CGFloat(i) + 0.5), y: base) }

        // The floor: a pad under each step and a dashed line joining them.
        var pads = Path(), link = Path()
        for i in 0..<n {
            pads.addPath(Iso.footprint(side: side * 1.24, corner: side * 0.26, at: centre(i)))
            if i > 0 { link.move(to: centre(i - 1)); link.addLine(to: centre(i)) }
        }
        ctx.stroke(pads, with: .color(.white.opacity(0.07)), lineWidth: 1)
        ctx.stroke(link, with: .color(.white.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))

        for i in 0..<n {
            let look: IsoLook = i == lit ? .lit : off.contains(i) ? .wire : .solid
            Iso.draw(IsoSlab(center: centre(i), side: side, height: tall(steps[i].cost), look: look,
                             edge: look == .solid && waits(i) ? Theme.butter : nil, vents: side >= 44), in: &ctx)
        }

        // The bracket over the offers that wait for a yes.
        if let a = waiting.first, let b = waiting.last {
            let x0 = centre(a).x - side * Iso.cx, x1 = centre(b).x + side * Iso.cx, y: CGFloat = 19
            var br = Path()
            br.move(to: CGPoint(x: x0, y: y + 5)); br.addLine(to: CGPoint(x: x0, y: y))
            br.addLine(to: CGPoint(x: x1, y: y)); br.addLine(to: CGPoint(x: x1, y: y + 5))
            ctx.stroke(br, with: .color(Theme.butter.opacity(0.85)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            if let limitLabel {
                let t = Text(limitLabel).font(.system(size: 11 * scale, weight: .semibold)).foregroundColor(Theme.butter)
                // Kept inside the drawing however far right the bracket sits.
                let resolved = ctx.resolve(t)
                let tw = resolved.measure(in: size).width
                let x = min(max((x0 + x1) / 2, tw / 2 + 2), size.width - tw / 2 - 2)
                ctx.draw(resolved, at: CGPoint(x: x, y: y - 3), anchor: .bottom)
            }
        }
    }
}
