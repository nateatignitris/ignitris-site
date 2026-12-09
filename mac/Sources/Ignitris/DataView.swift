import SwiftUI
import AppKit
import IgnitrisCore
import IgnitrisStore

/// Where the gym's data comes from and where Ignitris sends things. At the top, one drawing: the systems Ignitris
/// reads on the left, Ignitris lit in the middle and what goes out on the right, joined by lines that carry today's
/// counts. Under it hang the readouts for the chosen system (how much it holds, what was read each day, the checks,
/// what is read and never read, how its fields are matched) and, last, the audit trail.
struct DataView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let ws: Workspace
    @State private var selected: String? = DataView.launchSource

    /// `--source <id>` beside `--snapshot` draws the screen with that source chosen (development builds only).
    private static var launchSource: String? {
        #if DEBUG
        let a = CommandLine.arguments
        if AppModel.isSnapshot, let i = a.firstIndex(of: "--source"), i + 1 < a.count { return a[i + 1] }
        #endif
        return nil
    }

    var body: some View {
        let sources = ws.snapshot.sources
        let id = selected.flatMap { s in sources.contains { $0.id == s } ? s : nil } ?? sources.first?.id
        let chosen = sources.first { $0.id == id }
        let words = Wording(site: model.vertical.site, sites: model.vertical.sites, clock: ws.clock, now: ws.asOf)
        GeometryReader { geo in
            // The width Page gives its content. The drawing and the cards are laid out from it, so nothing is
            // squeezed in a small window or left bare in a large one.
            let width = max(420, min(geo.size.width, 1240) - 56)
            Page {
                PageHeader(title: "Data", lede: "Where your gym’s data comes from, what Ignitris reads and never reads, and where its offers go.",
                           eyebrow: "Connected systems") {
                    if !sources.isEmpty {
                        HStack(spacing: 8) {
                            StatChip(value: "\(sources.count)", label: sources.count == 1 ? "system" : "systems")
                            StatChip(value: Format.int(Double(sources.reduce(0) { $0 + $1.records })), label: "records on file")
                        }
                        .centredOnTitleRow()
                    }
                }
                if sources.isEmpty {
                    Card { Text("No systems are connected yet.").textStyle(.body).foregroundStyle(Theme.muted) }
                } else {
                    FlowBoard(ws: ws, sources: sources, chosen: id, width: width, pick: pick).railMark("Systems")
                    SystemTabs(sources: sources, chosen: id, pick: pick)
                }
                if let s = chosen {
                    SourceDetail(ws: ws, source: s, words: words, width: width).railMark("Readouts")
                    if !s.mapping.isEmpty { MatchCard(source: s, words: words, width: width).railMark("Matching") }
                }
                TrustCard(ws: ws).railMark("Safeguards")
            }
        }
    }

    private func pick(_ id: String) {
        // Nothing eases for someone who has asked for less motion, or in a snapshot.
        withAnimation(reduceMotion || AppModel.isSnapshot ? nil : .easeOut(duration: 0.22)) { selected = id }
    }
}

/// The symbol that stands for a source, on its slab and on its tab. Outline at rest; the filled form only marks the
/// tab that is picked (the door and the globe have no filled form, so they stay as they are).
private func feedSymbol(_ source: Source, filled: Bool = false) -> String {
    let base: String = switch source.id {
    case "membership": "person.2"
    case "checkins": "door.left.hand.open"
    case "payments": "creditcard"
    case "web": "globe"
    case "messaging": "envelope"
    default: "externaldrive"
    }
    let hasFill = ["person.2", "creditcard", "envelope", "externaldrive"].contains(base)
    return filled && hasFill ? base + ".fill" : base
}

private extension String {
    /// A hyphen that never ends a line, so "check-ins" is not broken in two.
    var unbroken: String { replacingOccurrences(of: "-", with: "\u{2011}") }
}

/// When a source last updated, as a line that can start a caption: "Today at 9:00 AM".
private func lastUpdate(_ source: Source, _ ws: Workspace) -> String {
    Format.when(ws.clock.at(source.last), now: .now).upperFirst
}

// MARK: Wording

/// Wording put right in the view, because the data cannot be changed: the sample says "clubs" where the app says
/// locations, and it writes times as 24-hour text ("Nightly at 02:00", "2026-11-30 18:42").
private struct Wording {
    let site: String
    let sites: String
    let clock: WallClock
    let now: Date

    func callAsFunction(_ s: String) -> String { times(places(s)) }

    /// "clubs" becomes the gym's own word for its sites. Whole words only, so a field name such as "HomeClub" stays.
    func places(_ s: String) -> String {
        guard s.range(of: "club", options: .caseInsensitive) != nil else { return s }
        var out = s
        for (word, with) in [("clubs", sites), ("Clubs", sites.upperFirst), ("club", site), ("Club", site.upperFirst)] {
            out = out.replacingOccurrences(of: "\\b\(word)\\b", with: with, options: .regularExpression)
        }
        return out
    }

    /// Every time of day in the Mac's own format, and every date as "Nov 30".
    func times(_ s: String) -> String {
        guard s.contains(":") || s.contains("-") else { return s }
        let pattern = #"\b(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{1,2}):(\d{2}))?\b|(?<![\d:])\b(\d{1,2}):(\d{2})\b(?![\d:])(?!\s?[AaPp][Mm])"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return s }
        let ns = s as NSString
        var out = ""
        var at = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: at, length: m.range.location - at))
            at = m.range.location + m.range.length
            func part(_ i: Int) -> Int? { m.range(at: i).location == NSNotFound ? nil : Int(ns.substring(with: m.range(at: i))) }
            if let y = part(1), let month = part(2), let d = part(3) {
                let iso = String(format: "%04d-%02d-%02dT%02d:%02d:00", y, month, d, part(4) ?? 0, part(5) ?? 0)
                if let date = clock.parse(iso) {
                    out += Format.dayMaybeYear(date, now: now)
                    if part(4) != nil { out += " at \(Format.clock(date))" }
                } else {
                    out += ns.substring(with: m.range)
                }
            } else if let h = part(6), let minute = part(7), h < 24, minute < 60 {
                out += Format.clock(hour: h, minute: minute)
            } else {
                out += ns.substring(with: m.range)
            }
        }
        return out + ns.substring(from: at)
    }
}

// MARK: What goes out

/// One place Ignitris sends things today, and how many.
private struct Outlet: Identifiable {
    let id: String
    let name: String
    let count: Int
    /// The line under the name on its plate: when it happens.
    let when: String
    let symbol: String
    /// The whole thing as one sentence, for VoiceOver.
    let spoken: String

    /// Counted from today's offers, the same rows the Approvals screen lists.
    static func today(_ ws: Workspace) -> [Outlet] {
        let rows = ws.actionRows
        func count(_ dests: Set<String>, _ status: ActionStatus) -> Int {
            rows.filter { dests.contains($0.action.dest) && $0.status == status }.count
        }
        func any(_ dests: Set<String>) -> Bool { rows.contains { dests.contains($0.action.dest) } }
        var out: [Outlet] = []
        if any(["text", "email"]) {
            let n = count(["text", "email"], .scheduled)
            out.append(Outlet(id: "send", name: "Text & email", count: n, when: "At \(Format.sendTime)", symbol: "paperplane.fill",
                              spoken: "\(Format.plural(n, "offer goes", "offers go")) out by text and email at \(Format.sendTime)"))
        }
        if any(["desk"]) {
            let n = count(["desk"], .delivered)
            out.append(Outlet(id: "desk", name: "Front desk", count: n, when: "Shown today", symbol: "storefront.fill",
                              spoken: "\(Format.plural(n, "offer", "offers")) shown at the front desk so far today"))
        }
        if any(["call"]) {
            let n = count(["call"], .call)
            out.append(Outlet(id: "calls", name: "Call list", count: n, when: "By \(Format.callBy)", symbol: "phone.fill",
                              spoken: "\(Format.plural(n, "call", "calls")) to make by \(Format.callBy)"))
        }
        return out
    }

    /// The outlet a source feeds when Ignitris writes back to it: the offer field staff see at the desk, and the
    /// sending list for the day's messages.
    static func fed(by source: Source) -> String? {
        guard source.write != nil else { return nil }
        switch source.id {
        case "membership": return "desk"
        case "messaging": return "send"
        default: return nil
        }
    }
}

// MARK: The drawing

/// How wide text will be once drawn, so the drawing can leave it the room it needs.
private enum Measure {
    static func text(_ s: String, size: CGFloat, weight: NSFont.Weight = .regular, wide: Bool = false, kern: CGFloat = 0) -> CGFloat {
        // The plates are set in Geist now (wide capitals are gone); `wide` is kept for the callers.
        _ = wide
        let w: CGFloat = weight == .semibold || weight == .bold ? 500 : weight == .medium ? 500 : 400
        let base = NSFontDescriptor(fontAttributes: [.family: "Geist"])
        let d = base.addingAttributes([NSFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [0x7767_6874: w]])
        let font = (Typeface.available ? NSFont(descriptor: d, size: size) : nil) ?? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        return ceil((s as NSString).size(withAttributes: [.font: font, .kern: kern]).width)
    }

    /// A `SlabPlate` with this title and second line.
    static func plate(_ title: String, _ detail: String, scale: CGFloat) -> CGFloat {
        max(text(title, size: 12.5 * scale, weight: .regular, wide: true, kern: -0.1),
            text(detail, size: 11.5 * scale, weight: .semibold)) + 22
    }

    static func plateHeight(scale: CGFloat) -> CGFloat { ceil(28.5 * scale) + 11 }
}

/// Where everything in the drawing sits, for a given width.
///
/// When there is room the drawing reads left to right: the sources in two staggered columns with their name plates
/// in a strict column in the left margin, a bus into Ignitris, and the outlets with their plates in the right margin.
/// When there is not (a narrow window, or large text) it reads top to bottom: sources, then outlets, sharing one
/// column of plates, with Ignitris at the right.
private struct FlowPlan {
    /// Half the width and half the depth of a slab's top, for a side of 1 (its corners are rounded).
    static let ax: CGFloat = 0.765
    static let by: CGFloat = 0.4415

    var tall = false
    var height: CGFloat = 0
    var side: CGFloat = 60
    var hubSide: CGFloat = 88
    var hubHeight: CGFloat = 30
    var hub = CGPoint.zero
    /// The height of the row a plate has to itself.
    var rowHeight: CGFloat = 48

    var slabs: [CGPoint] = []
    var heights: [CGFloat] = []
    var plateY: [CGFloat] = []
    /// Where each plate's leader meets its slab.
    var pins: [CGPoint] = []
    var ports: [CGPoint] = []
    var joints: [CGPoint] = []
    /// From each source to the bus, and the whole way from each source into Ignitris.
    var stubs: [Path] = []
    var lanes: [Path] = []
    var lengths: [CGFloat] = []
    /// The bottom corner of the number each lane carries.
    var labels: [CGPoint] = []
    /// Source plates end at this x.
    var rule: CGFloat = 0
    var bus = Path()
    var head = CGPoint.zero

    var outSlabs: [CGPoint] = []
    var outHeight: CGFloat = 14
    var outPlateY: [CGFloat] = []
    var outPins: [CGPoint] = []
    var outPorts: [CGPoint] = []
    var outJoints: [CGPoint] = []
    var outStubs: [Path] = []
    var outLanes: [Path] = []
    var outLengths: [CGFloat] = []
    var outLabels: [CGPoint] = []
    /// In the wide drawing the outlet plates start at this x. In the tall one they end at `rule`.
    var outRule: CGFloat = 0
    var outBus = Path()
    var outHead = CGPoint.zero

    /// The top-left corner of the words beside Ignitris, and of the caption over the outlets.
    var caption = CGPoint.zero
    var outCaption = CGPoint.zero
    /// In the wide drawing, the middle of the chip that says how many offers wait for a yes.
    var chipAt = CGPoint.zero

    init(width W: CGFloat, records: [Int], outs m: Int, scale: CGFloat, plateIn: CGFloat, plateOut: CGFloat,
         labelIn: CGFloat, labelOut: CGFloat, caption cap: CGSize, tallCaption capT: CGSize, chip: Bool) {
        let n = records.count
        guard n > 0, W > 240 else { return }
        let ax = Self.ax, by = Self.by
        let pad: CGFloat = 20, lead: CGFloat = 24
        let pH = Measure.plateHeight(scale: scale)
        rowHeight = pH + 8
        let topCap = 18 + 34 * scale
        let headRoom = 5 + 17 * scale + 4

        /// Rows of slabs are this far apart. Slabs stand on one grid, as far apart as they are on the Today drawing,
        /// and never closer than their plates need.
        func pitch(_ s: CGFloat) -> CGFloat { max(0.806 * s, pH + 10) }
        /// How far the second column of slabs stands from the first: on the grid when there is room for that.
        func stagger(_ s: CGFloat, _ r: CGFloat, _ count: Int, tight: Bool = false) -> CGFloat {
            guard count > 1 else { return 0 }
            let grid = min(2 * Iso.cx * r, 2 * ax * s + 8)
            // The least that still lets a slab clear the one in the row above it.
            let least = max(ax * s * 0.9, s * Iso.cx * (2.3 - 2 * (r - s * 0.42) / s))
            return tight ? min(grid, least) : grid
        }
        func trunk(_ k: CGFloat, _ hs: CGFloat) -> CGFloat { max(24 * k, (cap.width + 16 - 2 * ax * hs) / 2) }

        // The wide drawing, as large as the width allows.
        let runIn = 12 + labelIn + 10
        let runOut: CGFloat = m > 0 ? 10 + labelOut + 12 : 0
        func wideNeed(_ k: CGFloat) -> CGFloat {
            let s = 60 * k, hs = 94 * k, t = trunk(k, hs)
            return 2 * pad + plateIn + lead + 2 * ax * s + stagger(s, pitch(s), n) + runIn + t + 2 * ax * hs
                + (m > 0 ? t + runOut + 2 * ax * s + lead + plateOut : 0)
        }
        var k: CGFloat = 1.3
        while k > 0.96, wideNeed(k) > W { k -= 0.02 }
        tall = wideNeed(k) > W

        if !tall {
            let s = 60 * k, hs = 94 * k, r = pitch(s), dx = stagger(s, r, n), t = trunk(k, hs)
            let spare = max(W - wideNeed(k), 0)
            let share = spare / (m > 0 ? 4 : 2)
            side = s; hubSide = hs; hubHeight = hs * 0.34; outHeight = s * 0.24
            rule = pad + plateIn + share
            let xA = rule + lead + ax * s
            let busX = xA + dx + ax * s + runIn + share
            let outBusX = busX + 2 * t + 2 * ax * hs
            let xO = outBusX + runOut + share + ax * s
            outRule = xO + ax * s + lead

            let hmax = s * 0.42
            let spanIn = CGFloat(n - 1) * r
            // The outlets stand on the same rows as the sources where they fit: every other row.
            var ro = 2 * r
            if CGFloat(max(m - 1, 0)) * ro > spanIn + 1 { ro = max(2 * by * s + outHeight + 10, pH + 12) }
            let spanOut = CGFloat(max(m - 1, 0)) * ro
            var yH = max(topCap + 8 + hmax + by * s + spanIn / 2, 18 + cap.height + 14 + hubHeight + by * hs)
            if m > 0 { yH = max(yH, topCap + 8 + max(outHeight + by * s, headRoom + 13 * scale) + spanOut / 2) }
            hub = CGPoint(x: busX + t + ax * hs, y: yH)
            let foot = max(by * s * 1.36, pH / 2) + 16 + 16 * scale
            height = yH + max(spanIn / 2 + foot, spanOut / 2 + foot, by * hs * 1.5 + 10 + (chip ? 31 * scale + 16 : 0))
            height = ceil(height + 4)
            chipAt = CGPoint(x: hub.x, y: height - 16 - 15.5 * scale)

            place(records: records, xs: (xA, xA + dx), top: yH - spanIn / 2, pitch: r, busX: busX, scale: scale)
            let from = CGPoint(x: hub.x + ax * hs - 3, y: yH)
            for j in 0..<m {
                let c = CGPoint(x: xO, y: yH - spanOut / 2 + CGFloat(j) * ro)
                let port = CGPoint(x: c.x - ax * s - 4, y: c.y), joint = CGPoint(x: outBusX, y: c.y)
                outSlabs.append(c)
                outPlateY.append(c.y - outHeight / 2)
                outPins.append(CGPoint(x: c.x + ax * s, y: c.y - outHeight / 2))
                outPorts.append(port)
                outJoints.append(joint)
                outStubs.append(Self.trace([joint, port], radius: 0))
                let pts = abs(c.y - yH) < 1 ? [from, port] : [from, CGPoint(x: outBusX, y: yH), joint, port]
                outLanes.append(Self.trace(pts, radius: 7))
                outLengths.append(Self.length(pts))
                outLabels.append(CGPoint(x: outBusX + 10, y: c.y - 5))
            }
            if m > 0 {
                outBus.move(to: from); outBus.addLine(to: CGPoint(x: outBusX, y: yH))
                if let a = outSlabs.first, a.y < yH - 1 { outBus.move(to: CGPoint(x: outBusX, y: yH)); outBus.addLine(to: CGPoint(x: outBusX, y: a.y)) }
                if let b = outSlabs.last, b.y > yH + 1 { outBus.move(to: CGPoint(x: outBusX, y: yH)); outBus.addLine(to: CGPoint(x: outBusX, y: b.y)) }
                outHead = CGPoint(x: outBusX + 10, y: (outSlabs.first?.y ?? yH) - headRoom)
            }
            caption = CGPoint(x: hub.x - cap.width / 2, y: 18)
            outCaption = CGPoint(x: W - pad, y: 18)
            return
        }

        // The tall drawing. Ignitris stands at the right under its caption; the outlets follow the sources down the
        // left, on the same column of plates.
        let cap = capT
        let plate = max(plateIn, m > 0 ? plateOut : 0)
        let run = 12 + max(labelIn, m > 0 ? labelOut : 0) + 10
        let most = max(n, m)
        func column(_ k: CGFloat) -> CGFloat { max(18 * k + 2 * ax * 88 * k, 14 + cap.width) }
        func tallNeed(_ k: CGFloat) -> CGFloat {
            let s = 60 * k
            return pad + plate + lead + 2 * ax * s + stagger(s, pitch(s), most, tight: true) + run + column(k) + pad
        }
        k = 1.05
        while k > 0.72, tallNeed(k) > W { k -= 0.02 }
        let s = 60 * k, hs = 88 * k, r = pitch(s)
        var spare = max(W - tallNeed(k), 0)
        // Spare width first puts the slabs back on their grid, then opens the drawing out.
        let tight = stagger(s, r, most, tight: true)
        let dx = min(stagger(s, r, most), tight + spare)
        spare -= dx - tight
        side = s; hubSide = hs; hubHeight = hs * 0.34; outHeight = s * 0.24
        rule = pad + plate
        outRule = rule
        let xA = rule + lead + ax * s
        let busX = xA + dx + ax * s + run + min(spare * 0.4, 60)
        // Ignitris sits in the middle of the room to the right of the bus.
        let room = W - pad - busX
        let hubX = busX + max(18 * k + ax * hs, room / 2)
        let hmax = s * 0.42
        let y0 = topCap + 8 + hmax + by * s
        let yLast = y0 + CGFloat(n - 1) * r
        let yH = 18 + cap.height + 16 + hubHeight + by * hs
        let out0 = max(yLast + max(r, 2 * by * s + outHeight + 14) + 24 * scale, yH + by * hs + 18)
        hub = CGPoint(x: hubX, y: yH)
        place(records: records, xs: (xA, xA + dx), top: y0, pitch: r, busX: busX, scale: scale)
        let from = CGPoint(x: hub.x, y: yH + by * hs - 2)
        for j in 0..<m {
            let c = CGPoint(x: j % 2 == 0 ? xA : xA + dx, y: out0 + CGFloat(j) * r)
            let port = CGPoint(x: c.x + ax * s + 4, y: c.y), joint = CGPoint(x: hub.x, y: c.y)
            outSlabs.append(c)
            outPlateY.append(c.y - outHeight / 2)
            outPins.append(CGPoint(x: c.x - ax * s, y: c.y - outHeight / 2))
            outPorts.append(port)
            outJoints.append(joint)
            outStubs.append(Self.trace([joint, port], radius: 0))
            outLanes.append(Self.trace([from, joint, port], radius: 7))
            outLengths.append(Self.length([from, joint, port]))
            outLabels.append(CGPoint(x: busX - 10, y: c.y - 5))
        }
        if let b = outSlabs.last {
            outBus.move(to: from); outBus.addLine(to: CGPoint(x: hub.x, y: b.y))
            outHead = CGPoint(x: busX - 10, y: out0 - headRoom)
            outCaption = CGPoint(x: pad, y: (yLast + out0) / 2 - s * 0.12 - 7 * scale)
        }
        caption = CGPoint(x: min(max(hub.x - cap.width / 2, busX + 14), W - pad - cap.width), y: 18)
        let last = outSlabs.last?.y ?? yLast
        let foot = max(by * s * 1.36, pH / 2) + 16 + 16 * scale
        height = max(last + foot, yH + by * hs * 1.5 + 10 + 16 * scale, chip ? last + 12 + 31 * scale + 14 : 0)
        height = ceil(height + 4)
    }

    /// The sources in two staggered columns, each with a line to the bus at `busX` and on into Ignitris.
    private mutating func place(records: [Int], xs: (CGFloat, CGFloat), top: CGFloat, pitch r: CGFloat, busX: CGFloat, scale: CGFloat) {
        let s = side, ax = Self.ax
        let most = Double(records.max() ?? 1)
        let dock = CGPoint(x: hub.x - ax * hubSide + 3, y: hub.y)
        for (i, count) in records.enumerated() {
            let c = CGPoint(x: i % 2 == 0 ? xs.0 : xs.1, y: top + CGFloat(i) * r)
            // Height follows the square root, so a small source still stands up beside a large one.
            let h = s * 0.24 + CGFloat((Double(max(count, 0)) / max(most, 1)).squareRoot()) * s * 0.18
            let port = CGPoint(x: c.x + ax * s + 4, y: c.y), joint = CGPoint(x: busX, y: c.y)
            slabs.append(c)
            heights.append(h)
            plateY.append(c.y - s * 0.12)
            pins.append(CGPoint(x: c.x - ax * s, y: c.y - s * 0.12))
            ports.append(port)
            joints.append(joint)
            stubs.append(Self.trace([port, joint], radius: 0))
            let pts = abs(c.y - hub.y) < 1 ? [port, dock] : [port, joint, CGPoint(x: busX, y: hub.y), dock]
            lanes.append(Self.trace(pts, radius: 7))
            lengths.append(Self.length(pts))
            labels.append(CGPoint(x: busX - 10, y: c.y - 5))
        }
        let turn = CGPoint(x: busX, y: hub.y)
        if let a = slabs.first, a.y < hub.y - 1 { bus.move(to: CGPoint(x: busX, y: a.y)); bus.addLine(to: turn) }
        if let b = slabs.last, b.y > hub.y + 1 { bus.move(to: CGPoint(x: busX, y: b.y)); bus.addLine(to: turn) }
        bus.move(to: turn); bus.addLine(to: dock)
        head = CGPoint(x: busX - 10, y: top - (5 + 17 * scale + 4))
    }

    /// A line through the points with its corners rounded, like a track on a circuit board.
    static func trace(_ pts: [CGPoint], radius: CGFloat) -> Path {
        var p = Path()
        guard let a = pts.first else { return p }
        p.move(to: a)
        for i in pts.indices.dropFirst() {
            if i < pts.count - 1, radius > 0 { p.addArc(tangent1End: pts[i], tangent2End: pts[i + 1], radius: radius) }
            else { p.addLine(to: pts[i]) }
        }
        return p
    }

    static func length(_ pts: [CGPoint]) -> CGFloat {
        zip(pts, pts.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }
}

/// The drawing of where data comes from and goes. Every source is a slab, taller the more it holds, with its name
/// plate in the margin on a leader. Dashed lines carry what was read today into a bus and on into Ignitris, the one
/// lit slab; from there lines carry today's offers out to where they go. The chosen source's line is solid white.
private struct FlowBoard: View {
    let ws: Workspace
    let sources: [Source]
    let chosen: String?
    /// The width the drawing has.
    let width: CGFloat
    let pick: (String) -> Void
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var windowState
    @State private var hover: String?

    private var still: Bool { reduceMotion || AppModel.isSnapshot }

    /// What each source's line carries: the records read so far today.
    private func today(_ s: Source) -> String? { s.daily.last.map { Format.int($0) } }

    var body: some View {
        let outs = Outlet.today(ws)
        let waiting = ws.pendingApprovals
        let total = sources.compactMap(\.daily.last).reduce(0, +)
        let counted = sources.contains { !$0.daily.isEmpty }
        let plan = self.plan(outs: outs, total: total, chip: waiting > 0 && !outs.isEmpty)
        let back = sources.first { $0.id == chosen }.flatMap(Outlet.fed).flatMap { id in outs.firstIndex { $0.id == id } }
        ZStack(alignment: .topLeading) {
            DrawingGrid(pitch: 44, strength: 0.9)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still || windowState == .inactive)) { timeline in
                Canvas { ctx, _ in
                    draw(&ctx, plan, outs: outs, back: back, time: still ? nil : timeline.date.timeIntervalSinceReferenceDate)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { at in
                if let i = slab(at: at, in: plan) { pick(sources[i].id) }
            }
            .onContinuousHover { phase in
                switch phase {
                case .active(let at):
                    let id = slab(at: at, in: plan).map { sources[$0].id }
                    if id != hover { hover = id }
                case .ended:
                    hover = nil
                }
            }
            .accessibilityHidden(true)

            if plan.slabs.count == sources.count {
                // What the drawing shows, in words.
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 9) {
                        EyebrowTick()
                        Text("Read from \(Format.plural(sources.count, "system", "systems"))").eyebrow(Theme.muted)
                    }
                    Text("Taller means more records.").textStyle(.small).foregroundStyle(Theme.muted)
                }
                .fixedSize()
                .offset(x: 20, y: 16)
                .allowsHitTesting(false)

                // Ignitris: the one lit thing. In the wide drawing its words are centred over its slab, as the chip
                // under the slab is. (They were set from a corner worked out for a wider block, with the bar that
                // used to stand before them, and so sat some 11 points left of the slab.) In the tall drawing they
                // keep their corner.
                VStack(alignment: plan.tall ? .leading : .center, spacing: 2) {
                    Text("Ignitris").eyebrow(Theme.text)
                    if counted {
                        Numeral(Format.int(total), style: .metric, rigid: true)
                        Text(plan.tall ? "records read\nso far today" : "records read so far today")
                            .textStyle(.small).foregroundStyle(Theme.muted)
                    } else {
                        Text("No data yet").textStyle(.heading).foregroundStyle(Theme.text)
                    }
                }
                .fixedSize()
                .alignmentGuide(.leading) { d in plan.tall ? -plan.caption.x : d[HorizontalAlignment.center] - plan.hub.x }
                .offset(y: plan.caption.y)
                .accessibilityElement(children: .combine)
                .allowsHitTesting(false)

                plates(plan)

                if !outs.isEmpty, plan.outSlabs.count == outs.count {
                    HStack(spacing: 9) {
                        EyebrowTick()
                        Text("Goes out today").eyebrow(Theme.muted)
                    }
                    .fixedSize()
                    .frame(width: plan.tall ? nil : max(plan.outCaption.x - 20, 10), alignment: .trailing)
                    .offset(x: 20, y: plan.outCaption.y)
                    .allowsHitTesting(false)

                    ForEach(Array(outs.enumerated()), id: \.element.id) { j, o in
                        SlabPlate(title: o.name, detail: o.when, strong: j == back)
                            .frame(width: plan.tall ? plan.rule : max(width - plan.outRule, 20), height: plan.rowHeight,
                                   alignment: plan.tall ? .trailing : .leading)
                            .offset(x: plan.tall ? 0 : plan.outRule, y: plan.outPlateY[j] - plan.rowHeight / 2)
                            .accessibilityElement()
                            .accessibilityLabel(o.spoken)
                    }
                    if !plan.tall, waiting > 0 { held(waiting).position(plan.chipAt) }
                }
            }
        }
        .frame(height: plan.height)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottomLeading) {
            Text("Choose a system to see its readouts below.").textStyle(.small).foregroundStyle(Theme.muted)
                .padding(.leading, 20).padding(.bottom, 14)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottomTrailing) {
            if plan.tall, waiting > 0, !outs.isEmpty { held(waiting).padding(.trailing, 16).padding(.bottom, 14) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .panel()
    }

    /// Offers held back are part of the picture: they leave only after a yes.
    private func held(_ waiting: Int) -> some View {
        StatChip(value: Format.int(Double(waiting)), label: waiting == 1 ? "more waits for a yes" : "more wait for a yes", tone: Theme.butter)
    }

    private func plan(outs: [Outlet], total: Double, chip: Bool) -> FlowPlan {
        let plateIn = sources.map { Measure.plate($0.name.unbroken, lastUpdate($0, ws), scale: scale) }.max() ?? 120
        let plateOut = outs.map { Measure.plate($0.name, $0.when, scale: scale) }.max() ?? 0
        let number = { (s: String) in Measure.text(s, size: 12.5 * scale, weight: .semibold) + 2 }
        let capital = { (s: String) in Measure.text(s, size: 12.5 * scale, weight: .regular, wide: true, kern: -0.1) + 2 }
        let labelIn = max(sources.compactMap(today).map(number).max() ?? 0, capital("Today"))
        let labelOut = outs.isEmpty ? 0 : max(outs.map { number(Format.int(Double($0.count))) }.max() ?? 0, capital("Offers"))
        // The words beside Ignitris: on one line where there is room, on two in the tall drawing.
        let numeral = CGFloat(Format.int(total).count) * 17.5 * scale
        let named = capital("Ignitris") + 2
        let cap = CGSize(width: max(Measure.text("records read so far today", size: 11.5 * scale) + 4, numeral, named),
                         height: ceil(66 * scale))
        let capT = CGSize(width: max(Measure.text("records read", size: 11.5 * scale) + 4, Measure.text("so far today", size: 11.5 * scale) + 4,
                                     numeral, named),
                          height: ceil(80 * scale))
        return FlowPlan(width: width, records: sources.map(\.records), outs: outs.count, scale: scale, plateIn: plateIn, plateOut: plateOut,
                        labelIn: labelIn, labelOut: labelOut, caption: cap, tallCaption: capT, chip: chip)
    }

    /// The name plates of the sources, in one strict column. Each is a button: it chooses that source.
    private func plates(_ plan: FlowPlan) -> some View {
        ForEach(Array(sources.enumerated()), id: \.element.id) { i, s in
            let on = s.id == chosen
            Button { pick(s.id) } label: {
                SlabPlate(title: s.name.unbroken, detail: lastUpdate(s, ws), strong: on || hover == s.id)
                    .litEdge(on, radius: 9)
                    .frame(width: max(plan.rule, 20), height: plan.rowHeight, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { inside in
                if inside { hover = s.id } else if hover == s.id { hover = nil }
            }
            .offset(x: 0, y: plan.plateY[i] - plan.rowHeight / 2)
            .accessibilityLabel("\(s.name), last update \(Format.when(ws.clock.at(s.last), now: .now)), "
                                + (today(s).map { "\($0) read so far today, " } ?? "")
                                + "\(Format.int(Double(s.records))) \(s.unit) on file")
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    /// The source whose slab is under a point, if any.
    private func slab(at p: CGPoint, in plan: FlowPlan) -> Int? {
        let a = FlowPlan.ax * plan.side, b = FlowPlan.by * plan.side
        var best: (Int, CGFloat)?
        for (i, c) in plan.slabs.enumerated() where i < plan.heights.count {
            let h = plan.heights[i]
            let d = abs(p.x - c.x) / a + abs(p.y - (c.y - h / 2)) / (b + h / 2)
            if d <= 1.08, d < best?.1 ?? .infinity { best = (i, d) }
        }
        return best?.0
    }

    private func number(_ s: String, bright: Bool) -> Text {
        Text(s).font(.ig(12.5 * scale, .medium)).monospacedDigit().foregroundColor(bright ? Theme.text : Theme.muted)
    }

    private func capital(_ s: String) -> Text {
        Text(s).font(.ig(11 * scale, .medium)).tracking(0.55).foregroundColor(Theme.muted)
    }

    private func draw(_ ctx: inout GraphicsContext, _ plan: FlowPlan, outs: [Outlet], back: Int?, time: Double?) {
        guard plan.slabs.count == sources.count, !sources.isEmpty else { return }
        let picked = sources.firstIndex { $0.id == chosen }
        let s = plan.side
        let hasOuts = plan.outSlabs.count == outs.count && !outs.isEmpty

        // The floor: a pad under every slab.
        for (i, c) in plan.slabs.enumerated() {
            ctx.stroke(Iso.footprint(side: s * 1.34, corner: s * 0.3, at: c),
                       with: .color(Color.fg.opacity(i == picked ? 0.26 : 0.075)), lineWidth: 1)
        }
        if hasOuts {
            for (j, c) in plan.outSlabs.enumerated() {
                ctx.stroke(Iso.footprint(side: s * 1.34, corner: s * 0.3, at: c), with: .color(Color.fg.opacity(j == back ? 0.22 : 0.075)), lineWidth: 1)
            }
        }
        ctx.stroke(Iso.footprint(side: plan.hubSide * 1.42, corner: plan.hubSide * 0.32, at: plan.hub), with: .color(Color.fg.opacity(0.11)), lineWidth: 1)

        // The quiet lines: dashes that walk towards Ignitris, join the bus, and walk out again to where offers go.
        let walk = time.map { -CGFloat(($0 * 14).truncatingRemainder(dividingBy: 7)) } ?? 0
        let dashed = StrokeStyle(lineWidth: 1, lineCap: .round, dash: [3, 4], dashPhase: walk)
        for (i, stub) in plan.stubs.enumerated() where i != picked {
            ctx.stroke(stub, with: .color(Color.fg.opacity(sources[i].id == hover ? 0.66 : 0.36)), style: dashed)
        }
        ctx.stroke(plan.bus, with: .color(Color.fg.opacity(0.46)), style: dashed)
        if hasOuts {
            for (j, stub) in plan.outStubs.enumerated() where j != back {
                ctx.stroke(stub, with: .color(Color.fg.opacity(0.36)), style: dashed)
            }
            ctx.stroke(plan.outBus, with: .color(Color.fg.opacity(0.46)), style: dashed)
        }

        // The chosen source's line: solid white, with signals on their way in. Where Ignitris writes one thing
        // back to that source, the line out to it is solid too.
        if let i = picked { light(&ctx, plan.lanes[i], length: plan.lengths[i], time: time, strength: 1) }
        if hasOuts, let j = back { light(&ctx, plan.outLanes[j], length: plan.outLengths[j], time: time, strength: 0.72) }

        // A dot where each line joins the bus, and a small square where it leaves or reaches a slab.
        func dot(_ p: CGPoint, _ lit: Bool) {
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(lit ? .white : Color(hex: 0x9A9BA1)))
        }
        func square(_ p: CGPoint, _ lit: Bool) {
            let box = Path(roundedRect: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6), cornerRadius: 1.2)
            ctx.fill(box, with: .color(Theme.card))
            ctx.stroke(box, with: .color(Color.fg.opacity(lit ? 0.95 : 0.45)), lineWidth: 1)
        }
        for i in plan.joints.indices { dot(plan.joints[i], i == picked) }
        for i in plan.ports.indices { square(plan.ports[i], i == picked) }
        if hasOuts {
            for j in plan.outJoints.indices { dot(plan.outJoints[j], j == back) }
            for j in plan.outPorts.indices { square(plan.outPorts[j], j == back) }
        }

        // An arrowhead where the bus runs into Ignitris and where each line reaches an outlet, so the way things
        // flow is plain even when nothing moves.
        func arrow(_ tip: CGPoint, _ dx: CGFloat, _ lit: Bool) {
            var head = Path()
            head.move(to: tip)
            head.addLine(to: CGPoint(x: tip.x - 6 * dx, y: tip.y - 3.5))
            head.addLine(to: CGPoint(x: tip.x - 6 * dx, y: tip.y + 3.5))
            head.closeSubpath()
            ctx.fill(head, with: .color(Color.fg.opacity(lit ? 1 : 0.6)))
        }
        arrow(CGPoint(x: plan.hub.x - FlowPlan.ax * plan.hubSide - 5, y: plan.hub.y), 1, picked != nil)
        if hasOuts {
            for j in plan.outPorts.indices {
                let p = plan.outPorts[j]
                arrow(CGPoint(x: p.x + (plan.tall ? 6 : -6), y: p.y), plan.tall ? -1 : 1, j == back)
            }
        }

        // Leaders from the name plates to their slabs.
        for i in plan.pins.indices {
            Iso.leader(from: CGPoint(x: plan.rule, y: plan.plateY[i]), to: plan.pins[i], in: &ctx)
        }
        if hasOuts {
            for j in plan.outPins.indices {
                Iso.leader(from: CGPoint(x: plan.outRule, y: plan.outPlateY[j]), to: plan.outPins[j], in: &ctx)
            }
        }

        // The slabs, furthest first, so a nearer one stands in front of the one behind it.
        var order: [(y: CGFloat, kind: Int, index: Int)] = plan.slabs.indices.map { (plan.slabs[$0].y, 0, $0) }
        if hasOuts { order += plan.outSlabs.indices.map { (plan.outSlabs[$0].y, 1, $0) } }
        order.append((plan.hub.y, 2, 0))
        for item in order.sorted(by: { $0.y < $1.y }) {
            switch item.kind {
            case 0:
                let i = item.index, c = plan.slabs[i]
                let on = i == picked, near = sources[i].id == hover
                Iso.draw(IsoSlab(center: c, side: s, height: plan.heights[i], look: .solid,
                                 edge: on ? Color.fg : near ? Color.fg.opacity(0.6) : nil), in: &ctx)
                stamp(&ctx, feedSymbol(sources[i]), at: CGPoint(x: c.x, y: c.y - plan.heights[i]), box: s * 0.3,
                      tint: Color.fg.opacity(on ? 0.95 : near ? 0.82 : 0.62))
            case 1:
                let j = item.index, c = plan.outSlabs[j]
                Iso.draw(IsoSlab(center: c, side: s, height: plan.outHeight, look: .solid, edge: j == back ? Color.fg.opacity(0.75) : nil, vents: false), in: &ctx)
                stamp(&ctx, outs[j].symbol, at: CGPoint(x: c.x, y: c.y - plan.outHeight), box: s * 0.28, tint: Color.fg.opacity(j == back ? 0.9 : 0.62))
            default:
                Iso.draw(IsoSlab(center: plan.hub, side: plan.hubSide, height: plan.hubHeight, look: .lit, glyph: .eyes), in: &ctx)
            }
        }

        // What each line carries: the records read so far today on the way in, today's offers on the way out.
        if sources.contains(where: { today($0) != nil }) {
            ctx.draw(capital("Today"), at: plan.head, anchor: .bottomTrailing)
        }
        for (i, src) in sources.enumerated() {
            guard let n = today(src) else { continue }
            ctx.draw(number(n, bright: i == picked || src.id == hover), at: plan.labels[i], anchor: .bottomTrailing)
        }
        if hasOuts {
            ctx.draw(capital("Offers"), at: plan.outHead, anchor: plan.tall ? .bottomTrailing : .bottomLeading)
            for (j, o) in outs.enumerated() {
                ctx.draw(number(Format.int(Double(o.count)), bright: j == back), at: plan.outLabels[j], anchor: plan.tall ? .bottomTrailing : .bottomLeading)
            }
        }
    }

    /// A line drawn solid in the look's ink (white on dark, near-black on light), with short signals travelling along it.
    private func light(_ ctx: inout GraphicsContext, _ lane: Path, length: CGFloat, time: Double?, strength: Double) {
        var glow = ctx
        glow.addFilter(.blur(radius: 5))
        glow.opacity = 0.42 * strength
        glow.stroke(lane, with: .color(Color.fg), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
        ctx.stroke(lane, with: .color(Theme.text.opacity(0.92 * strength)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        // Signals about 200 points apart, moving at the same pace on a long line as on a short one.
        let length = max(Double(length), 1)
        let count = min(max(Int((length / 200).rounded()), 1), 3)
        for k in 0..<count {
            let rest = (Double(k) + 0.6) / Double(count)
            let f = time.map { ($0 * 46 / length + Double(k) / Double(count)).truncatingRemainder(dividingBy: 1) } ?? rest
            let signal = lane.trimmedPath(from: max(0, f - 16 / length), to: f)
            var halo = ctx
            halo.addFilter(.blur(radius: 3))
            halo.stroke(signal, with: .color(Color.fg.opacity(0.8 * strength)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            ctx.stroke(signal, with: .color(Color.fg), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        }
    }

    /// A symbol lying flat on top of a slab, stretched sideways and squashed as the eye would see it.
    private func stamp(_ ctx: inout GraphicsContext, _ symbol: String, at top: CGPoint, box: CGFloat, tint: Color) {
        var g = ctx
        g.translateBy(x: top.x, y: top.y)
        g.scaleBy(x: 1.2247, y: 0.7071)
        if let ours = IgIcon.ours(for: symbol) {
            IgIcon.stroke(ours, width: box * 0.9, color: tint, in: g)
            return
        }
        let image = g.resolve(Image(systemName: symbol).symbolRenderingMode(.monochrome))
        let k = box / max(image.size.width, image.size.height, 1)
        let w = image.size.width * k, h = image.size.height * k
        g.addFilter(.colorMultiply(tint))
        g.draw(image, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
    }
}

// MARK: Choosing a system

/// The systems as pill tabs. The readouts under them are for the chosen one. They wrap on to a second line when
/// the row runs out of room.
private struct SystemTabs: View {
    let sources: [Source]
    let chosen: String?
    let pick: (String) -> Void
    @Environment(\.textScale) private var scale
    @State private var hover: String?

    var body: some View {
        ChipFlow(spacing: 8) {
            HStack(spacing: 9) {
                EyebrowTick()
                Text("Readouts for").eyebrow(Theme.muted)
            }
            .padding(.vertical, 9).padding(.trailing, 4)
            .fixedSize()
            ForEach(sources) { s in
                let on = s.id == chosen
                Button { pick(s.id) } label: {
                    HStack(spacing: 8) {
                        Glyph(feedSymbol(s, filled: on), size: 11.5 * scale)
                            .accessibilityHidden(true)
                        Text(s.name.unbroken).textStyle(on ? .bodyStrong : .body)
                    }
                    .foregroundStyle(on || hover == s.id ? Theme.text : Theme.muted)
                    .padding(.horizontal, 14).padding(.vertical, 7.5)
                    // The same box and hairline as every other control: white in the light look, not grey.
                    .background(on ? Theme.lift : hover == s.id ? Ov.controlHover : Ov.control, in: Capsule())
                    .overlay(Capsule().strokeBorder(on ? Color.fg.opacity(0.5) : Ov.controlEdge))
                    .contentShape(Capsule())
                    .fixedSize()
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hover = s.id } else if hover == s.id { hover = nil }
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.top, 4)
    }
}

/// A source's symbol in a small sunk square.
private struct SourceGlyph: View {
    let source: Source
    var on = false
    var size: CGFloat = 38
    @Environment(\.textScale) private var scale

    var body: some View {
        let box = size * (1 + (scale - 1) * 0.6)
        Glyph(feedSymbol(source), size: box * 0.37)
            .foregroundStyle(on ? Theme.text : Theme.muted)
            .frame(width: box, height: box)
            .background(on ? Color.fg.opacity(0.09) : Theme.well, in: RoundedRectangle(cornerRadius: box * 0.29, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: box * 0.29, style: .continuous).strokeBorder(on ? Theme.lineStrong : Theme.line))
            .accessibilityHidden(true)
    }
}

// MARK: The chosen source

/// Everything about one source, as a bento: how much it holds beside what was read each day, the checks as colour
/// tiles, and what is read and never read.
private struct SourceDetail: View {
    let ws: Workspace
    let source: Source
    let words: Wording
    /// The width this column has.
    var width: CGFloat = 720
    @Environment(\.textScale) private var scale

    var body: some View {
        // Two cards side by side only where both keep a comfortable width at this text size.
        let roomy = width >= 860 * scale
        let tilesPerRow = max(1, min(source.checks.count, Int((width + 12) / (212 * scale + 12))))
        VStack(alignment: .leading, spacing: 16) {
            if roomy {
                HStack(alignment: .top, spacing: 16) {
                    SourceSummary(ws: ws, source: source, words: words)
                    DailyCard(ws: ws, source: source).id(source.id)
                        .frame(width: max(300, (width - 16) * 0.5))
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                SourceSummary(ws: ws, source: source, words: words).fixedSize(horizontal: false, vertical: true)
                DailyCard(ws: ws, source: source).id(source.id)
            }
            if !source.checks.isEmpty { CheckTiles(checks: source.checks, words: words, perRow: tilesPerRow) }
            ReadingLists(source: source, words: words, stacked: width < 600 * scale)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// What the source is and how much it holds: the number on file set large, then how Ignitris may use it.
private struct SourceSummary: View {
    let ws: Workspace
    let source: Source
    let words: Wording

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(source.name.unbroken).textStyle(.title).foregroundStyle(Theme.text)
                    Text(words(source.role)).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                SourceGlyph(source: source, on: true, size: 34)
            }
            Spacer(minLength: 18)
            // The bars beside this count every record read in a day. This is how many are on file.
            Text("On file").eyebrow()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .lastTextBaseline, spacing: 10) {
                    Numeral(Format.int(Double(source.records)), style: .hero, rigid: true)
                    Text(source.unit.unbroken).textStyle(.title).foregroundStyle(Theme.muted).fixedSize()
                }
                VStack(alignment: .leading, spacing: 0) {
                    Numeral(Format.int(Double(source.records)), style: .bigMetric, rigid: true)
                    Text(source.unit.unbroken).textStyle(.title).foregroundStyle(Theme.muted).fixedSize()
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 14)
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack(alignment: .top, spacing: 14) {
                Metric(label: "Access", value: source.write == nil ? "Reads only" : "Reads, and writes one thing back", words: true)
                Metric(label: "Updates", value: words(source.sync), words: true)
                Metric(label: "Last update", value: lastUpdate(source, ws), words: true)
            }
            .padding(.top, 14)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel()
    }
}

/// What was read on each of the last days, as thin bars. The last bar is only part of a day, so it is hatched.
private struct DailyCard: View {
    let ws: Workspace
    let source: Source
    @State private var hover: Int?

    var body: some View {
        let n = source.daily.count
        let days = (0..<n).map { ws.clock.addDays(ws.asOf, $0 - n + 1) }
        let shown = hover.flatMap { $0 < n ? $0 : nil } ?? n - 1
        VStack(alignment: .leading, spacing: 0) {
            // The same title and line under it as the card beside this one.
            Text(n > 0 ? "Read each day, last \(Format.plural(n, "day", "days"))" : "Read each day").textStyle(.title).foregroundStyle(Theme.text)
            if n > 0 {
                Text("The last bar is \(Format.day(ws.asOf)) up to \(Format.clock(ws.asOf)), when the data was read.")
                    .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Numeral(Format.int(source.daily[shown]), style: .metric)
                    Text(shown == n - 1 ? "\(Format.day(days[shown])) so far" : Format.day(days[shown]))
                        .textStyle(.label).foregroundStyle(Theme.muted)
                }
                .padding(.top, 12)
                .accessibilityElement(children: .combine)
                DailyBars(values: source.daily, days: days, hover: $hover)
                    .frame(minHeight: 116, idealHeight: 116, maxHeight: .infinity)
                    .drawsIn(key: source.id)
                    .padding(.top, 10)
            } else {
                Text("No data yet").textStyle(.label).foregroundStyle(Theme.muted).padding(.top, 6)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel()
    }
}

private struct DailyBars: View {
    let values: [Double]
    let days: [Date]
    @Binding var hover: Int?
    @Environment(\.textScale) private var scale

    /// A round number at or above the tallest bar, for the top of the scale.
    private var top: Double {
        let m = max(values.max() ?? 1, 1)
        let mag = pow(10, floor(log10(m)))
        for f in [1, 1.2, 1.5, 2, 2.5, 3, 3.5, 4, 5, 6, 7, 8, 10] where f * mag >= m { return f * mag }
        return m
    }

    private func label(_ s: String) -> Text {
        Text(s).font(.ig(11.5 * scale)).monospacedDigit().foregroundColor(Theme.muted)
    }

    var body: some View {
        let top = self.top
        Canvas { ctx, size in
            let n = values.count
            guard n > 0 else { return }
            let topLabel = ctx.resolve(label(Format.int(top)))
            let gutter = topLabel.measure(in: size).width + 10
            let foot = 20 * scale
            let plot = CGRect(x: 6, y: 8, width: max(size.width - gutter - 6, 10), height: max(size.height - foot - 8, 10))

            // The scale: a line at the top, half way and the floor, each with its number on the right.
            for (share, text) in [(1.0, Format.int(top)), (0.5, Format.int(top / 2)), (0.0, "0")] {
                let y = plot.maxY - plot.height * share
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y)); line.addLine(to: CGPoint(x: plot.maxX, y: y))
                ctx.stroke(line, with: .color(Color.fg.opacity(share == 0 ? 0.16 : 0.08)),
                           style: StrokeStyle(lineWidth: 1, dash: share == 0 ? [] : [2, 4]))
                ctx.draw(label(text), at: CGPoint(x: size.width, y: y), anchor: .trailing)
            }

            let pitch = plot.width / CGFloat(n)
            let bar = min(max(pitch * 0.42, 4), 11)
            for (i, v) in values.enumerated() {
                let x = plot.minX + pitch * (CGFloat(i) + 0.5)
                let tall = max(plot.height * CGFloat(max(v, 0) / top), 3)
                let rect = CGRect(x: x - bar / 2, y: plot.maxY - tall, width: bar, height: tall)
                let shape = Path(roundedRect: rect, cornerRadius: min(bar / 2, 3), style: .continuous)
                let lit = hover == i
                let dim = hover != nil && !lit
                let blue = ChartInk.color(0)
                if lit {
                    // A soft column behind the day being pointed at.
                    let col = CGRect(x: x - pitch / 2 + 1, y: plot.minY, width: pitch - 2, height: plot.height)
                    ctx.fill(Path(roundedRect: col, cornerRadius: 4, style: .continuous), with: .color(Color.fg.opacity(0.04)))
                }
                if i == n - 1 {
                    // Part of a day: an outline filled with hatching instead of a solid bar.
                    var inside = ctx
                    inside.clip(to: shape)
                    var hatch = Path()
                    var d = rect.minY - bar
                    while d < rect.maxY + bar {
                        hatch.move(to: CGPoint(x: rect.minX - 1, y: d + bar)); hatch.addLine(to: CGPoint(x: rect.maxX + 1, y: d - 2))
                        d += 4
                    }
                    inside.stroke(hatch, with: .color(blue.opacity(lit ? 0.95 : 0.6)), lineWidth: 1)
                    ctx.stroke(shape, with: .color(blue.opacity(lit ? 1 : 0.85)), lineWidth: 1)
                } else {
                    var glow = ctx
                    if lit { glow.addFilter(.shadow(color: blue.opacity(0.55), radius: 6)) }
                    glow.fill(shape, with: .linearGradient(Gradient(colors: [Color(hex: lit ? 0xBFDCFF : 0x8CC2FF).opacity(dim ? 0.5 : 1), blue.opacity(dim ? 0.18 : 0.38)]),
                                                           startPoint: CGPoint(x: x, y: rect.minY), endPoint: CGPoint(x: x, y: plot.maxY)))
                }
            }

            // A few dates along the foot: four when there is room for them, three when there is not.
            let marks = plot.width > 300 * scale ? Set([0, Int((Double(n - 1) / 3).rounded()), Int((Double(n - 1) * 2 / 3).rounded()), n - 1])
                                                 : Set([0, n / 2, n - 1])
            for i in marks.sorted() where i < days.count {
                let x = plot.minX + pitch * (CGFloat(i) + 0.5)
                let text = ctx.resolve(label(Format.day(days[i])))
                let w = text.measure(in: size).width
                ctx.draw(text, at: CGPoint(x: min(max(x, w / 2), size.width - w / 2), y: plot.maxY + 5), anchor: .top)
            }
        }
        .overlay {
            // One strip per day over the bars: pointing at it shows that day's number above the chart.
            GeometryReader { geo in
                let gutter = CGFloat(Format.int(top).count) * 7 * scale + 10
                HStack(spacing: 0) {
                    ForEach(values.indices, id: \.self) { i in
                        Color.clear.contentShape(Rectangle())
                            .onHover { inside in
                                if inside { hover = i } else if hover == i { hover = nil }
                            }
                            .accessibilityElement()
                            .accessibilityLabel(i < days.count ? Format.day(days[i]) : "")
                            .accessibilityValue(Format.int(values[i]))
                    }
                }
                .frame(width: max(geo.size.width - gutter - 6, 10), height: geo.size.height)
                .offset(x: 6)
            }
        }
    }
}

/// The checks on a source, the numbers that matter most here, on colour tiles.
private struct CheckTiles: View {
    let checks: [Check]
    let words: Wording
    let perRow: Int
    private static let tones = [Theme.butter, Theme.sky, Theme.lilac, Theme.lime]

    var body: some View {
        let step = max(perRow, 1)
        let rows = stride(from: 0, to: checks.count, by: step).map { Array($0..<min($0 + step, checks.count)) }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                EyebrowTick()
                Text("Checks").eyebrow()
                Rectangle().fill(Theme.line).frame(height: 1)
            }
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(row, id: \.self) { i in
                        if i < Self.tones.count {
                            StatTile(label: words(checks[i].label), value: words(checks[i].value), tone: Self.tones[i])
                        } else {
                            // Only four numbers on a screen get a colour tile; any more are plain.
                            Card(padding: 16, fill: true) { Metric(label: words(checks[i].label), value: words(checks[i].value)) }
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The Ignitris eyes as a small mark: open for what it looks at, shut for what it never does.
private struct EyesGlyph: View {
    let open: Bool
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let ew = w * 0.2, eh = h * 0.86, gap = w * 0.16
            for x in [w / 2 - gap / 2 - ew, w / 2 + gap / 2] {
                if open {
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: (h - eh) / 2, width: ew, height: eh)), with: .color(Theme.text))
                } else {
                    var lid = Path()
                    lid.move(to: CGPoint(x: x - ew * 0.35, y: h * 0.42))
                    lid.addQuadCurve(to: CGPoint(x: x + ew * 1.35, y: h * 0.42), control: CGPoint(x: x + ew / 2, y: h * 0.92))
                    ctx.stroke(lid, with: .color(Theme.muted), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                }
            }
        }
        .frame(width: 22, height: 13)
        .frame(width: 34, height: 34)
        .background(open ? Color.fg.opacity(0.08) : Theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(open ? Theme.lineStrong : Theme.line))
        .accessibilityHidden(true)
    }
}

/// "What Ignitris reads" beside "What it never reads".
private struct ReadingLists: View {
    let source: Source
    let words: Wording
    /// One under the other, for a narrow window or large text.
    var stacked = false

    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        layout {
            ReadList(title: "What Ignitris reads", items: source.reads.map { words($0) }, open: true)
            VStack(spacing: 16) {
                ReadList(title: "What it never reads", items: source.never.map { words($0) }, open: false)
                if let w = source.write { WriteCard(text: words(w)) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ReadList: View {
    let title: String
    let items: [String]
    let open: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                EyesGlyph(open: open)
                Text(title).textStyle(.heading).foregroundStyle(Theme.text)
                Spacer(minLength: 4)
                Text("\(items.count)").textStyle(.data).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .padding(.bottom, 12)
            ForEach(Array(items.enumerated()), id: \.offset) { i, r in
                if i > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                HStack(alignment: .firstTextBaseline, spacing: 11) {
                    Glyph(open ? "checkmark" : "lock.fill", size: (open ? 10.5 : 10) * scale)
                        .foregroundStyle(open ? Theme.text : Theme.muted)
                        .frame(width: 14 * scale)
                    Text(r).textStyle(.body).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 7)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            // What is never read sits behind hatching, like a part of a drawing that is closed off.
            if !open { Hatching().clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)) }
        }
        .panel(fill: open ? nil : Theme.well)
    }
}

/// The one thing Ignitris writes back to a source, when it writes anything.
private struct WriteCard: View {
    let text: String
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                Glyph("square.and.pencil", size: 13 * scale).foregroundStyle(Theme.text)
                    .frame(width: 34, height: 34)
                    .background(Color.fg.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.lineStrong))
                    .accessibilityHidden(true)
                Text("What it writes back").textStyle(.heading).foregroundStyle(Theme.text)
            }
            .padding(.bottom, 12)
            Text(text).textStyle(.body).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .panel()
    }
}

/// Fine diagonal lines, fading out towards the left so text over them stays clear.
private struct Hatching: View {
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            var x = -size.height
            while x < size.width {
                p.move(to: CGPoint(x: x, y: size.height)); p.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += 7
            }
            ctx.stroke(p, with: .color(Color.fg.opacity(0.085)), lineWidth: 1)
        }
        .mask(LinearGradient(colors: [.clear, Color.fg.opacity(0.35), .white], startPoint: UnitPoint(x: 0.35, y: 0.2), endPoint: .bottomTrailing))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: How fields are matched

/// The hairline from a field in their system to the same thing in Ignitris.
private struct Joint: View {
    var body: some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 1).strokeBorder(Color.fg.opacity(0.6), lineWidth: 1).frame(width: 6, height: 6)
            Rectangle().fill(Color.fg.opacity(0.24)).frame(height: 1)
            Glyph("chevron.right", size: 10).foregroundStyle(Color.fg.opacity(0.6))
                .padding(.leading, -3)
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// A two-sided list: the field as their system names it, what Ignitris calls it, and an example.
private struct MatchCard: View {
    let source: Source
    let words: Wording
    /// The width of the card.
    let width: CGFloat
    @Environment(\.textScale) private var scale

    var body: some View {
        let inner = width - 40
        let theirs = max(150, inner * 0.25)
        let joint = min(max(inner * 0.09, 34), 110)
        let ours = max(130, inner * 0.27)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("How fields are matched").textStyle(.heading).foregroundStyle(Theme.text)
                Spacer(minLength: 4)
                Text(Format.plural(source.mapping.count, "field", "fields")).textStyle(.label).foregroundStyle(Theme.muted)
            }
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("In \(source.name.unbroken)").eyebrow().fixedSize(horizontal: false, vertical: true)
                    .frame(width: theirs + joint + 24, alignment: .leading)
                Text("In Ignitris").eyebrow().frame(width: ours, alignment: .leading)
                Text("Example").eyebrow().frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 16).padding(.bottom, 9)
            ForEach(Array(source.mapping.enumerated()), id: \.offset) { _, m in
                Rectangle().fill(Theme.line).frame(height: 1)
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    // Their name for it, then a hairline that runs from it to ours, however short the name is.
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(m.theirs).textStyle(.data).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Theme.well, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.lineStrong))
                            .layoutPriority(1)
                        Joint().frame(minWidth: joint, maxWidth: .infinity)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                    }
                    .frame(width: theirs + joint + 12, alignment: .leading)
                    .padding(.trailing, 12)
                    Text(words.places(m.ours)).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, 12)
                        .frame(width: ours, alignment: .leading)
                    Text(words(m.example)).textStyle(.label).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .panel()
    }
}

// MARK: The audit trail

/// The audit trail drawn as a chain: a square for the data as it was read, a dot for every change sealed to the
/// one before, and an open ring where the next change will go.
private struct SealChain: View {
    let entries: Int
    let brokenAt: Int?

    var body: some View {
        Canvas { ctx, size in
            let slots = max(Int((size.width - 12) / 24), 4)
            let step = (size.width - 12) / CGFloat(slots)
            let y = size.height / 2
            func x(_ k: Int) -> CGFloat { 6 + step * CGFloat(k) }
            func dot(_ at: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: at - r, y: y - r, width: r * 2, height: r * 2)) }
            // With more changes than places, the oldest are folded into three small dots after the square.
            let folded = entries > slots - 2
            let shown = max(folded ? slots - 3 : entries, 0)
            let firstShown = entries - shown + 1
            let lead = folded ? 1 : 0
            func tone(_ entry: Int) -> Color { (brokenAt.map { entry >= $0 } ?? false) ? Theme.negative : Theme.text }

            // The track every place sits on, then the part of it that is sealed.
            var track = Path()
            track.move(to: CGPoint(x: x(0), y: y)); track.addLine(to: CGPoint(x: x(slots), y: y))
            ctx.stroke(track, with: .color(Color.fg.opacity(0.14)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            var sealed = Path()
            sealed.move(to: CGPoint(x: x(0), y: y)); sealed.addLine(to: CGPoint(x: x(lead + shown), y: y))
            ctx.stroke(sealed, with: .color(Color.fg.opacity(0.5)), lineWidth: 1)

            // The data as it was read.
            ctx.fill(Path(roundedRect: CGRect(x: x(0) - 5, y: y - 5, width: 10, height: 10), cornerRadius: 2), with: .color(Theme.text))
            if folded {
                let hidden = brokenAt.map { $0 < firstShown } ?? false
                ctx.fill(Path(CGRect(x: x(1) - 9, y: y - 3, width: 18, height: 6)), with: .color(Theme.card))
                for d in [-6.0, 0, 6] { ctx.fill(dot(x(1) + d, 1.5), with: .color(hidden ? Theme.negative : Theme.muted)) }
            }
            // Every change, sealed to the one before.
            for j in 0..<shown { ctx.fill(dot(x(lead + 1 + j), 4), with: .color(tone(firstShown + j))) }
            // Where the next one goes, and the empty places after it.
            let ring = x(lead + shown + 1)
            ctx.fill(dot(ring, 5), with: .color(Theme.card))
            ctx.stroke(dot(ring, 4.5), with: .color(Color.fg.opacity(0.7)), style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2]))
            var place = lead + shown + 2
            while place <= slots {
                ctx.fill(dot(x(place), 3.5), with: .color(Theme.card))
                ctx.stroke(dot(x(place), 2.5), with: .color(Color.fg.opacity(0.2)), lineWidth: 1)
                place += 1
            }
        }
        .frame(height: 18)
        .accessibilityHidden(true)
    }
}

/// The audit trail and backups, as a tape along the foot of the page: why every number in Ignitris can be checked.
struct TrustCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 16) {
                    title
                    chain.frame(minWidth: 150, maxWidth: .infinity)
                    buttons
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 16) {
                        title
                        Spacer(minLength: 0)
                        buttons
                    }
                    chain
                }
                VStack(alignment: .leading, spacing: 12) {
                    title
                    chain
                    buttons
                }
            }
            if let l = model.ledger {
                Group {
                    if !l.isIntact {
                        Text("Entry \(l.brokenAt ?? 0) doesn’t match its seal. Something changed the data outside Ignitris.")
                            .foregroundStyle(Theme.negative)
                            .onAppear { model.orb(.suspicious, at: .topBar) }
                    } else if l.entries == 0 {
                        Text("No changes made yet. Each one will be sealed to the one before, so none can be edited or removed without it showing.")
                            .foregroundStyle(Theme.muted)
                    } else {
                        Text("\(Format.plural(l.entries, "change", "changes")) so far, each sealed to the one before, so none can be edited or removed without it showing.")
                            .foregroundStyle(Theme.muted)
                    }
                }
                .textStyle(.label)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .panel()
    }

    private var title: some View {
        HStack(spacing: 9) {
            EyebrowTick()
            Text("Audit trail").eyebrow(Theme.text)
            if let l = model.ledger {
                HStack(spacing: 7) {
                    StatusDot(color: l.isIntact ? Theme.positive : Theme.negative)
                    Text(l.isIntact ? "Intact" : "Seal broken").textStyle(.label).foregroundStyle(Theme.text)
                }
                .padding(.leading, 9)
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize()
    }

    @ViewBuilder private var chain: some View {
        if let l = model.ledger {
            SealChain(entries: l.entries, brokenAt: l.brokenAt)
        } else {
            Color.clear.frame(height: 18)
        }
    }

    private var buttons: some View {
        HStack(spacing: 16) {
            if let rec = model.record {
                // The fingerprint itself is a code only support needs: it shows when the pointer rests here.
                HStack(spacing: 6) {
                    Glyph("lock.doc", size: 11.5 * scale).accessibilityHidden(true)
                    Text("Sealed copy saved").textStyle(.label)
                }
                .foregroundStyle(Theme.muted)
                .help("Data fingerprint: \(rec.snapshotSHA256)")
            }
            Button("Export…") { Exporter.saveLedger(model) }
                .buttonStyle(.secondaryAction)
            Button {
                try? FileManager.default.createDirectory(at: AppModel.backupsDirectory, withIntermediateDirectories: true)
                NSWorkspace.shared.open(AppModel.backupsDirectory)
            } label: {
                HStack(spacing: 5) {
                    Text("Backups")
                    Glyph("arrow.up.right", size: 10 * scale)
                }
            }
            .buttonStyle(.quietAction)
            .help("Show the backups folder in Finder")
        }
        .fixedSize()
    }
}
