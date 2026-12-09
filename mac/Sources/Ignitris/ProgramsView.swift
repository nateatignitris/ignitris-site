import SwiftUI
import Charts
import IgnitrisCore

// Programs. The programs are pill tabs beside the title; the chosen one is laid out below as an instrument panel
// that reads from top to bottom: where it stands and what it earned (on one screen), what went out and what was
// accepted, the limits it works within and what they are projected to do, why the result can be trusted, and
// everything that was decided about it. A measure is shown once; the room is spent on facts, drawn small.

struct ProgramsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace

    var body: some View {
        // The reader has no smallest size of its own, so nothing on the page can set the window's.
        GeometryReader { geo in
            let inner = max(min(geo.size.width, PageSize.widest) - 56, 280)
            Page {
                if let prog = ws.programs[model.programID] ?? ws.snapshot.programs.first {
                    // A new gym or a new program starts with clean settings: nothing typed for the last one stays.
                    ProgramDetail(ws: ws, prog: prog, pane: geo.size.height)
                        .id("\(model.record?.id ?? "")/\(prog.id)")
                } else {
                    PageHeader(title: "Programs", lede: "No program is set up for this gym yet.", eyebrow: "Program")
                }
            }
            .environment(\.roomy, inner / scale >= 940)
            .environment(\.room, inner / scale)
        }
    }
}

private struct ProgramDetail: View {
    @Environment(\.roomy) private var roomy
    @Environment(\.room) private var room
    let ws: Workspace
    let prog: Program
    /// Height of the pane the page scrolls in.
    let pane: CGFloat
    /// True while the settings have changes that are not saved. Saving is then the one thing to do next.
    @State private var unsaved = false
    @State private var headHeight: CGFloat = 148
    @State private var tilesHeight: CGFloat = 150

    var body: some View {
        let e = ws.estimate(prog)
        VStack(alignment: .leading, spacing: 16) {
            ProgramHeader(ws: ws, prog: prog)
            ProgramChips(ws: ws, prog: prog)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headHeight = $0 }
        if let e {
            // The result, the stage and the four tiles are one screen: the row takes the height that is left.
            if roomy {
                Bento(weights: Side.weights, limits: Side.limits, minHeight: hero(tiles: true)) {
                    ResultCard(ws: ws, prog: prog, e: e, index: index("result", e))
                    VStack(spacing: 16) {
                        StageCard(ws: ws, prog: prog, stepsBack: unsaved).fixedSize(horizontal: false, vertical: true)
                        StepsCard(ws: ws, prog: prog)
                    }
                }
                .railMark("Result")
            } else {
                ResultCard(ws: ws, prog: prog, e: e, index: index("result", e)).railMark("Result")
                Bento(stackBelow: room >= 640 ? 0 : .infinity) {
                    StageCard(ws: ws, prog: prog, stepsBack: unsaved)
                    StepsCard(ws: ws, prog: prog)
                }
            }
            ResultTiles(ws: ws, prog: prog, e: e, columns: roomy ? 4 : 2)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tilesHeight = $0 }
                .railMark("Numbers")
            // Every row on the page that is a wide card beside a narrow one splits at the same place, so the narrow
            // cards make one column down the right. (The rows used to split at three different places.)
            Bento(weights: Side.weights, stackBelow: roomy ? 0 : .infinity, limits: Side.limits) {
                OffersCard(ws: ws, prog: prog, index: index("offers", e))
                NetValueCard(prog: prog, e: e)
            }
            .railMark("Offers")
            if prog.daily?.isEmpty == false {
                Bento(weights: Side.weights, stackBelow: roomy ? 0 : .infinity, limits: Side.limits) {
                    ActivityCard(ws: ws, prog: prog)
                    OfferMixCard(prog: prog)
                }
                .railMark("Activity")
            }
        } else if roomy {
            // A draft has nothing measured yet: its offers are the picture.
            Bento(weights: Side.weights, limits: Side.limits, minHeight: hero(tiles: false)) {
                OffersCard(ws: ws, prog: prog, index: index("offers", e))
                VStack(spacing: 16) {
                    StageCard(ws: ws, prog: prog, stepsBack: unsaved).fixedSize(horizontal: false, vertical: true)
                    ReachCard(ws: ws, prog: prog)
                }
            }
            .railMark("Offers")
        } else {
            OffersCard(ws: ws, prog: prog, index: index("offers", e)).railMark("Offers")
            Bento(stackBelow: room >= 640 ? 0 : .infinity) {
                StageCard(ws: ws, prog: prog, stepsBack: unsaved)
                ReachCard(ws: ws, prog: prog)
            }
        }
        SettingsCard(ws: ws, prog: prog, e: e, index: index("settings", e)) { unsaved = $0 }.railMark("Settings")
        if e != nil { TrustSection(ws: ws, prog: prog, index: index("trust", e)).railMark("Checks") }
        HistoryCard(ws: ws, prog: prog, index: index("history", e)).railMark("History")
    }

    /// The height left for the first row once the header above it and the tiles below it have theirs, so the tiles
    /// end just above the foot of the window.
    private func hero(tiles: Bool) -> CGFloat {
        guard pane > 0 else { return 420 }
        let rest = 24 + headHeight + 16 + (tiles ? 16 + tilesHeight + 16 : 44)
        return min(max(pane - rest, 392), tiles ? 620 : 452)
    }

    /// The cards are numbered in the order they are read. A draft has no result and no checks yet.
    private func index(_ name: String, _ e: Estimate?) -> String {
        let order = e != nil ? ["result", "offers", "settings", "trust", "history"] : ["offers", "settings", "history"]
        let n = (order.firstIndex(of: name) ?? 0) + 1
        return n < 10 ? "0\(n)" : "\(n)"
    }
}

// MARK: Shared pieces

private struct RoomyKey: EnvironmentKey { static let defaultValue = true }
private struct RoomKey: EnvironmentKey { static let defaultValue: CGFloat = 1068 }
private extension EnvironmentValues {
    /// How wide the page is, counted in points of standard-size text.
    var room: CGFloat {
        get { self[RoomKey.self] }
        set { self[RoomKey.self] = newValue }
    }
    /// True when the page is wide enough for a card to put its parts side by side.
    var roomy: Bool {
        get { self[RoomyKey.self] }
        set { self[RoomyKey.self] = newValue }
    }
}

/// The page's one split: a wide card and, down the right, a narrow one between 340 and 440 points.
private enum Side {
    static let weights: [CGFloat] = [1.6, 1]
    static let limits: [Int: ClosedRange<CGFloat>] = [1: 340...440]
}

/// One row of the bento: pieces side by side, each as wide as its weight and all as tall as the tallest. Narrower
/// than `stackBelow`, the pieces stack instead.
private struct Bento: Layout {
    var weights: [CGFloat] = []
    var spacing: CGFloat = 16
    var stackBelow: CGFloat = 0
    /// Keeps a piece within a width range; the others share what is left.
    var limits: [Int: ClosedRange<CGFloat>] = [:]
    /// The row is at least this tall, however little its pieces need.
    var minHeight: CGFloat = 0
    /// Take all the height that is offered, so the pieces stretch to the foot of the card they are in.
    var fills = false

    private func columns(_ total: CGFloat, _ n: Int) -> [CGFloat] {
        guard n > 0 else { return [] }
        let w = (0..<n).map { $0 < weights.count ? weights[$0] : 1 }
        let free = max(0, total - spacing * CGFloat(n - 1))
        let sum = max(w.reduce(0, +), 0.001)
        var out = w.map { free * $0 / sum }
        var held: CGFloat = 0, loose: CGFloat = 0
        for i in 0..<n {
            if let r = limits[i] { out[i] = min(max(out[i], r.lowerBound), r.upperBound); held += out[i] } else { loose += w[i] }
        }
        if loose > 0 { for i in 0..<n where limits[i] == nil { out[i] = max(0, (free - held) * w[i] / loose) } }
        return out
    }

    private func width(_ proposal: ProposedViewSize) -> CGFloat {
        guard let w = proposal.width, w.isFinite else { return 1068 }
        return w
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = width(proposal)
        if total < stackBelow {
            let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: total, height: nil)).height }
            return CGSize(width: total, height: heights.reduce(0, +) + spacing * CGFloat(max(subviews.count - 1, 0)))
        }
        let cols = columns(total, subviews.count)
        let tallest = zip(subviews, cols).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        var height = max(tallest, minHeight)
        if fills, let h = proposal.height, h.isFinite { height = max(height, h) }
        return CGSize(width: total, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if bounds.width < stackBelow {
            var y = bounds.minY
            for s in subviews {
                let h = s.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
                s.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: h))
                y += h + spacing
            }
            return
        }
        let cols = columns(bounds.width, subviews.count)
        var x = bounds.minX
        for (s, w) in zip(subviews, cols) {
            s.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w + spacing
        }
    }
}

/// A graphite card that fills the cell the bento gives it.
struct Tile<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .panel()
    }
}

/// The caption of a card: its place in the story and its name, in wide capitals.
struct Caption: View {
    let title: String
    var index: String? = nil
    init(_ title: String, index: String? = nil) { self.title = title; self.index = index }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            // The number is a mark on the drawing, not something to read.
            if let index { Text(index).eyebrow(Theme.faint).accessibilityHidden(true) }
            Text(title).eyebrow(Theme.muted)
        }
    }
}

private struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1) }
}

/// A small square of the key beside a drawing: solid, outlined or dim, the same marks the drawing uses.
private struct Swatch: View {
    enum Kind { case solid, ring, dim }
    let kind: Kind
    var tone: Color = Theme.text
    @Environment(\.textScale) private var scale
    var body: some View {
        let side = 9 * min(scale, 1.25)
        Group {
            switch kind {
            case .solid: RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(tone == Theme.text ? Color(hex: 0x8CC2FF) : tone)
            case .ring: RoundedRectangle(cornerRadius: 2.5, style: .continuous).strokeBorder(tone.opacity(0.7), lineWidth: 1.2)
            case .dim: RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(tone.opacity(0.2))
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// Whole percentages that always add up to 100, however the halves fall.
private func wholeShares(_ counts: [Double]) -> [Int] {
    let total = counts.reduce(0, +)
    guard total > 0 else { return counts.map { _ in 0 } }
    let exact = counts.map { max($0, 0) / total * 100 }
    var out = exact.map { Int($0.rounded(.down)) }
    let left = 100 - out.reduce(0, +)
    let order = exact.indices.sorted { exact[$0] - exact[$0].rounded(.down) > exact[$1] - exact[$1].rounded(.down) }
    for i in order.prefix(max(left, 0)) { out[i] += 1 }
    return out
}

/// The difference between two rates, worked out from the two percentages as they are shown, so "34.6%" beside
/// "32.1%" always reads "+2.5 pts".
private func shownPoints(_ a: Double, _ b: Double) -> String {
    let ra = (a * 1000).rounded() / 1000, rb = (b * 1000).rounded() / 1000
    return Format.pts(ra - rb)
}

private func twoDigits(_ k: Int) -> String { k < 9 ? "0\(k + 1)" : "\(k + 1)" }

private extension String {
    /// Notes and older entries in a gym's data still use earlier words for a few things. They are shown in the
    /// words the rest of the app uses.
    var inPlainWords: String {
        var s = self
        for (old, new) in [("Result clear: the 95% range", "Result proven: the whole likely range"),
                           ("The current offer", "Today’s offer"), ("the current offer", "today’s offer"),
                           ("The current ", "Today’s "), ("the current rule", "today’s offer"),
                           ("today’s rule", "today’s offer"), ("today's rule", "today’s offer"),
                           ("control group", "comparison group"), ("95% range", "likely range"),
                           ("within noise", "too close to call"), ("manager's approval", "manager’s yes"),
                           ("manager’s approval", "manager’s yes")] {
            s = s.replacingOccurrences(of: old, with: new)
        }
        return s
    }
}

private extension Program {
    /// "A new member is worth", from the data's "Value of a new member".
    var worthLabel: String {
        for lead in ["Value of a ", "Value of an "] where valueLabel.hasPrefix(lead) {
            return "A\(lead.hasSuffix("an ") ? "n" : "") \(valueLabel.dropFirst(lead.count)) is worth"
        }
        return valueLabel
    }
    /// "in the next 30 days", "on the next quarterly email".
    var volumePhrase: String { "\(isPerSend ? "on" : "in") the \(volumeLabel)" }
}

// MARK: Header, tabs and chips

/// The page's title is the program's name, and the programs themselves are the pill tabs beside it.
private struct ProgramHeader: View {
    let ws: Workspace
    let prog: Program

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                EyebrowTick()
                Text("Program").eyebrow(Theme.muted)
            }
            .padding(.bottom, 2)
            // Beside the title when there is room, under it when there isn't.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 24) {
                    title
                    Spacer(minLength: 0)
                    ProgramTabs(ws: ws, current: prog.id)
                }
                VStack(alignment: .leading, spacing: 12) {
                    title
                    ProgramTabs(ws: ws, current: prog.id)
                }
            }
            // Wide enough for the three sentences on one line in a window of the usual width: at 720 the last one
            // broke after "Counted as a".
            Text("\(prog.who). Decided \(prog.decides.lowerFirst). Counted as a success: \(prog.success.lowerFirst).")
                .textStyle(.body).foregroundStyle(Theme.muted)
                .frame(maxWidth: 1000, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var title: some View {
        Text(prog.name).textStyle(.pageTitle).foregroundStyle(Theme.text).lineLimit(1).fixedSize()
            .accessibilityAddTraits(.isHeader)
    }
}

/// The programs as pill tabs: each with the dot of its stage. The open one is a raised pill with a white hairline.
private struct ProgramTabs: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let current: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) { tabs(outlined: false) }
                .padding(4)
                .background(Color.fg.opacity(0.055), in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.line))
                .fixedSize()
            // No room for one row: each tab is its own pill and they wrap.
            ChipFlow(spacing: 6) { tabs(outlined: true) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Programs")
    }

    @ViewBuilder private func tabs(outlined: Bool) -> some View {
        ForEach(ws.snapshot.programs) { p in
            ProgramTab(name: p.name, stage: ws.stage(p), on: p.id == current, outlined: outlined) { model.programID = p.id }
        }
    }
}

private struct ProgramTab: View {
    let name: String
    let stage: Stage
    let on: Bool
    let outlined: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                StatusDot(color: Theme.stageColor(stage), size: 6)
                Text(name).textStyle(on ? .bodyStrong : .body).foregroundStyle(on || hover ? Theme.text : Theme.muted)
                Text(stage.label).textStyle(.small).foregroundStyle(Theme.muted)
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14).padding(.vertical, 7.5)
            .background {
                if on {
                    Capsule().fill(Theme.lift).shadow(color: Color.shade.opacity(0.35), radius: 5, y: 2)
                } else if outlined {
                    Capsule().fill(Color.fg.opacity(0.045))
                }
            }
            .overlay {
                // What the reader chose is edged in plain white. The sheen is kept for what Ignitris chose.
                if on {
                    Capsule().strokeBorder(LinearGradient(colors: [Color.fg.opacity(0.62), Color.fg.opacity(0.3)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                } else if outlined {
                    Capsule().strokeBorder(Theme.line)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("\(name): \(stage.label.lowerFirst)")
        .accessibilityLabel("\(name), \(stage.label)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A row of counts under the title: how long the program has run and how it is split.
private struct ProgramChips: View {
    let ws: Workspace
    let prog: Program

    var body: some View {
        let s = ws.settings(prog)
        let measured = ws.start(prog) != nil
        ChipFlow(spacing: 8) {
            if let start = ws.start(prog) {
                StatChip(value: Format.plural(ws.pilotDays(prog), "day", "days"), label: "since \(Format.day(start))",
                         tone: Theme.stageColor(ws.stage(prog)))
            } else {
                StatChip(value: Format.day(ws.nextSend), label: prog.isPerSend ? "first email, if approved" : "first day, if approved",
                         tone: Theme.stageColor(ws.stage(prog)))
            }
            StatChip(value: Format.int(prog.volume), label: "\(prog.people) \(measured ? "expected " : "")\(prog.volumePhrase)")
            StatChip(value: Format.pct(1 - s.control / 100, 0), label: measured ? "decided by Ignitris" : "for Ignitris to decide")
            StatChip(value: Format.pct(s.control / 100, 0), label: measured ? "kept on today’s offer" : "to stay on today’s offer")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Stage

/// Labels under a row of slabs: each centred under its own slab. When two would touch, every other one drops to a
/// second line, so a name is never broken inside a word.
private struct SlabLabels: Layout {
    var gap: CGFloat = 6
    var lineGap: CGFloat = 3

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], height: CGFloat) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        guard !sizes.isEmpty else { return ([], 0) }
        let col = width / CGFloat(sizes.count)
        let line = sizes.map(\.height).max() ?? 0
        var ends: [CGFloat] = [-.infinity, -.infinity]
        var frames: [CGRect] = []
        var rows = 1
        for (i, s) in sizes.enumerated() {
            let x = min(max(col * (CGFloat(i) + 0.5) - s.width / 2, 0), max(width - s.width, 0))
            let row = x >= ends[0] + gap ? 0 : 1
            ends[row] = x + s.width
            rows = max(rows, row + 1)
            frames.append(CGRect(x: x, y: CGFloat(row) * (line + lineGap), width: s.width, height: s.height))
        }
        return (frames, CGFloat(rows) * line + CGFloat(rows - 1) * lineGap)
    }

    private func width(_ proposal: ProposedViewSize, _ subviews: Subviews) -> CGFloat {
        if let w = proposal.width, w.isFinite { return w }
        return subviews.map { $0.sizeThatFits(.unspecified).width + gap }.reduce(0, +)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = width(proposal, subviews)
        return CGSize(width: w, height: arrange(subviews, width: w).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let made = arrange(subviews, width: bounds.width)
        for (v, f) in zip(subviews, made.frames) {
            v.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }
}

/// Draft, Pilot, Proven, Always on as four steps, each a little taller than the last. The ones behind are solid,
/// the one the program stands on is marked in its colour, the ones ahead are outlines.
private struct StageSlabs: View {
    let stage: Stage

    var body: some View {
        // The light on the current step: green once the result is proven, plain white before.
        let tone: Color = stage == .proven || stage == .always ? Theme.positive : stage == .pilot ? Theme.text : Theme.muted
        VStack(spacing: 7) {
            Canvas { ctx, size in
                let all = Stage.allCases
                let w = size.width / CGFloat(all.count)
                let side = min(w * 0.5, 50, size.height * 0.62)
                let base = size.height - side * Iso.cy - 3
                func centre(_ i: Int) -> CGPoint { CGPoint(x: w * (CGFloat(i) + 0.5), y: base) }
                func tall(_ i: Int) -> CGFloat { 5 + CGFloat(i) * side * 0.15 }

                var pads = Path()
                for i in all.indices { pads.addPath(Iso.footprint(side: side * 1.32, corner: side * 0.3, at: centre(i))) }
                ctx.stroke(pads, with: .color(Color.fg.opacity(0.075)), lineWidth: 1)
                for i in all.indices.dropFirst() {
                    var link = Path()
                    link.move(to: centre(i - 1)); link.addLine(to: centre(i))
                    ctx.stroke(link, with: .color(i <= stage.step ? tone.opacity(0.8) : Color.fg.opacity(0.22)),
                               style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                }
                for i in all.indices {
                    let passed = i < stage.step, current = i == stage.step
                    let slab = IsoSlab(center: centre(i), side: side, height: tall(i), look: passed || current ? .solid : .wire,
                                       glyph: passed ? .symbol("checkmark") : .none, edge: current ? tone : nil, vents: false)
                    Iso.draw(slab, in: &ctx)
                    if current {
                        // A light lying on the step.
                        let top = CGPoint(x: slab.center.x, y: slab.center.y - slab.height)
                        let d = side * 0.3
                        func disc(_ k: CGFloat) -> Path {
                            Path(ellipseIn: CGRect(x: top.x - d * k * 0.612, y: top.y - d * k * 0.354, width: d * k * 1.2247, height: d * k * 0.7071))
                        }
                        ctx.fill(disc(2.1), with: .color(tone.opacity(0.2)))
                        ctx.fill(disc(1), with: .color(tone))
                    }
                }
            }
            .frame(height: 74)
            SlabLabels {
                ForEach(Stage.allCases, id: \.self) { s in
                    Text(s.label).eyebrow(s == stage ? Theme.text : Theme.muted).lineLimit(1).fixedSize()
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stage: \(stage.label)")
    }
}

private struct StageCard: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let prog: Program
    /// While settings have unsaved changes, saving them is the one thing to do next, so this button steps back.
    var stepsBack = false
    @State private var confirming: Stage?

    var body: some View {
        let stage = ws.stage(prog)
        // The same 20 inside as the card beside it (it was 18), so their captions start on one line.
        Tile {
            Caption("Stage")
            StageSlabs(stage: stage).padding(.top, 6)
            Spacer(minLength: 12)
            Hairline().padding(.bottom, 12)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 14) {
                    status(stage).frame(minWidth: 110, idealWidth: 128, maxWidth: .infinity, alignment: .leading)
                    next(stage)
                }
                VStack(alignment: .leading, spacing: 12) {
                    status(stage)
                    next(stage)
                }
            }
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), titleVisibility: .visible) {
            if let to = confirming {
                Button(confirmButton(to)) { model.setStage(prog, to: to); confirming = nil }
                Button("Cancel", role: .cancel) { confirming = nil }
            }
        } message: {
            Text(confirmMessage.keepAmountsTogether)
        }
    }

    private func status(_ stage: Stage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                StatusDot(color: statusTone(stage), size: 7)
                Text(statusLine(stage)).textStyle(.title).foregroundStyle(Theme.text).lineLimit(1).fixedSize()
            }
            Text(statusDetail(stage).keepAmountsTogether).textStyle(.label).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func next(_ stage: Stage) -> some View {
        if let next = nextStep(stage) {
            Button(next.label) { confirming = next.to }
                .controlSize(.large)
                .buttonStyle(ConsoleButtonStyle(kind: stepsBack ? .secondary : .primary))
                .fixedSize()
        }
    }

    private func nextStep(_ s: Stage) -> (label: String, to: Stage)? {
        switch s {
        case .draft: ("Approve the Pilot…", .pilot)
        case .pilot: ws.estimate(prog)?.isClear == true ? ("Mark as Proven…", .proven) : nil
        case .proven: ("Switch to Always On…", .always)
        case .always: nil
        }
    }

    private func statusLine(_ s: Stage) -> String {
        switch s {
        case .draft: "Projection only"
        case .pilot: ws.estimate(prog)?.isClear == true ? "Result proven" : "Not proven yet"
        case .proven, .always: "Proven"
        }
    }

    private func statusTone(_ s: Stage) -> Color {
        switch s {
        case .draft: Theme.neutral
        case .pilot: ws.estimate(prog)?.isClear == true ? Theme.positive : Theme.caution
        case .proven, .always: Theme.positive
        }
    }

    private func statusDetail(_ s: Stage) -> String {
        if ws.estimate(prog)?.isClear == true || ws.clearSince(prog) != nil {
            return s == .always ? "A random few stay on today’s offer, so it stays measured." : "The whole likely range is above zero."
        }
        if s == .draft {
            return "Nothing has gone out yet."
        }
        switch ws.likelyClear(prog) {
        case let .date(d, days)?:
            let left = days - ws.pilotDays(prog)
            let by = Format.dayMaybeYear(d, now: ws.asOf)
            return left > 0 ? "Likely to be proven by \(by), \(Self.more(left))." : "It was likely to be proven by \(by) and is taking longer."
        case let .sends(n)?: return "Likely to be proven after \(Format.plural(n, "email", "emails"))."
        case nil: return "Not expected to be proven at these settings."
        }
    }

    /// "about 8 more months": how long is left, in the largest unit that fits.
    static func more(_ days: Int) -> String {
        if days < 21 { return "about \(Format.plural(days, "more day", "more days"))" }
        if days < 75 { return "about \(Int((Double(days) / 7).rounded())) more weeks" }
        return "about \(Int((Double(days) / 30.4).rounded())) more months"
    }

    private var confirmTitle: String {
        switch confirming {
        case .pilot: "Start the \(prog.name.lowercased()) pilot?"
        case .proven: "Mark \(prog.name.lowercased()) as proven?"
        case .always: "Switch \(prog.name.lowercased()) to always on?"
        default: ""
        }
    }
    private var confirmMessage: String {
        let s = ws.settings(prog)
        switch confirming {
        case .pilot: return "Ignitris will decide offers for \(Format.pct(1 - s.control / 100, 0)) of \(prog.people)\(prog.isPerSend ? ", starting with the email on \(Format.day(ws.nextSend))" : ""). The rest stay on today’s offer so the result can be measured. Offers over \(Format.usd(s.approval)) still need a manager’s yes."
        case .proven: return "The whole likely range for gain per \(prog.person) is above zero. Marking it proven doesn’t change any offers."
        case .always: return "Ignitris will decide for 90% of \(prog.people). 10% stay on today’s offer so the result stays measured and you’d see it if it stopped working. You can change this in the settings below."
        default: return ""
        }
    }
    private func confirmButton(_ s: Stage) -> String {
        switch s {
        case .pilot: "Start the Pilot"
        case .proven: "Mark as Proven"
        case .always: "Switch to Always On"
        case .draft: "OK"
        }
    }
}

// MARK: Result

/// The one number the program stands on, who is counted behind it, and how it has moved day by day. The chart
/// carries the likely range, so the card never spells it out a second time.
private struct ResultCard: View {
    @Environment(\.roomy) private var roomy
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let prog: Program
    let e: Estimate
    var index: String? = nil

    var body: some View {
        Tile {
            // Who is counted stands beside the number: wide enough for its caption on one line when there is room,
            // narrower when the number is a long one, and under the number on a narrow page.
            ViewThatFits(in: .horizontal) {
                ForEach([352.0, 316.0], id: \.self) { w in
                    HStack(alignment: .top, spacing: 24) {
                        gain
                        Spacer(minLength: 0)
                        Counted(prog: prog, e: e).frame(width: w * min(scale, 1.25))
                    }
                }
                VStack(alignment: .leading, spacing: 18) {
                    gain
                    Counted(prog: prog, e: e).frame(maxWidth: 460 * min(scale, 1.25), alignment: .leading)
                }
            }
            ProofChart(points: ws.series(prog), clearSince: ws.clearSince(prog), person: prog.person,
                       height: roomy ? 190 : 236 * min(scale, 1.2), grows: roomy)
                .padding(.top, ws.clearSince(prog) != nil ? 10 : 18)
        }
    }

    private var gain: some View {
        VStack(alignment: .leading, spacing: 2) {
            Caption("Gain per \(prog.person)", index: index)
            Numeral(Format.usdSigned(e.diff, 2), style: .hero, tone: Theme.text, rigid: true)
                .padding(.top, 2)
            Text("per \(prog.person), over today’s offer").textStyle(.label).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Who stands behind the number: every mark is so many people. Solid marks are the people Ignitris decided for,
/// outlined ones the comparison group, dim ones the people whose days are not up yet.
private struct Counted: View {
    let prog: Program
    let e: Estimate

    var body: some View {
        let out = (prog.mix?.ignitris.reduce(0, +) ?? e.nt) + (prog.mix?.control.reduce(0, +) ?? e.nc)
        let waiting = max(0, out - e.nt - e.nc)
        let unit = UnitGrid.unit(for: e.nt + e.nc + waiting)
        let days = prog.mature ?? 14
        VStack(alignment: .leading, spacing: 9) {
            // The key to the marks stands at the far end of the caption, or under it when there is no room.
            ChipFlow(spacing: 10, lastTrailing: true) {
                Text("\(Format.int(e.nt + e.nc)) \(prog.people) counted").eyebrow(Theme.text).lineLimit(1).fixedSize()
                Text("Each mark is \(Format.int(unit))").eyebrow(Theme.muted).lineLimit(1).fixedSize()
            }
            UnitGrid(groups: [(e.nt, .solid), (e.nc, .ring), (waiting, .dim)], unit: unit)
            VStack(alignment: .leading, spacing: 4) {
                key(.solid, e.nt, "decided by Ignitris")
                key(.ring, e.nc, "kept on today’s offer")
                if waiting > 0 { key(.dim, waiting, "still inside their \(days) days, not counted yet") }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func key(_ kind: Swatch.Kind, _ n: Double, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Swatch(kind: kind)
            (Text(Format.int(n)).foregroundStyle(Theme.text).fontWeight(.semibold) + Text(" \(label)").foregroundStyle(Theme.muted))
                .textStyle(.label).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// People as a field of small marks, so many to a mark, group after group.
private struct UnitGrid: View {
    let groups: [(count: Double, kind: Swatch.Kind)]
    let unit: Double
    var columns = 30

    /// The smallest round number of people to a mark that keeps the field to about five rows.
    static func unit(for total: Double, most: Double = 150) -> Double {
        var mag = 1.0
        while mag < 1e12 {
            for m in [1.0, 2, 2.5, 5] {
                let u = m * mag
                if u == u.rounded(), total / u <= most { return u }
            }
            mag *= 10
        }
        return max(total, 1)
    }

    private var marks: [Swatch.Kind] {
        groups.flatMap { g in Array(repeating: g.kind, count: g.count > 0 ? max(1, Int((g.count / unit).rounded())) : 0) }
    }

    var body: some View {
        let all = marks
        let rows = max(1, Int((Double(all.count) / Double(columns)).rounded(.up)))
        Canvas { ctx, size in
            let pitch = size.width / CGFloat(columns)
            let cell = pitch * 0.72
            for (i, kind) in all.enumerated() {
                let r = CGRect(x: CGFloat(i % columns) * pitch, y: CGFloat(i / columns) * pitch, width: cell, height: cell)
                let p = Path(roundedRect: r, cornerRadius: cell * 0.26, style: .continuous)
                switch kind {
                // Decided by Ignitris in its blue; kept on today's offer as plain rings.
                case .solid: ctx.fill(p, with: .color(Color(hex: 0x8CC2FF).opacity(0.95)))
                case .ring: ctx.stroke(Path(roundedRect: r.insetBy(dx: 0.6, dy: 0.6), cornerRadius: cell * 0.26, style: .continuous),
                                       with: .color(Theme.text.opacity(0.72)), lineWidth: 1.2)
                case .dim: ctx.fill(p, with: .color(Theme.text.opacity(0.17)))
                }
            }
        }
        .aspectRatio(CGFloat(columns) / CGFloat(rows), contentMode: .fit)
        // Its height follows its width. Left to share the card's height, a narrow card squeezed it to a sliver.
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityHidden(true)
    }
}

/// Where the gain comes from. For each group, what a person brought in and what their offer cost: the solid part
/// of a bar is what is left, the outlined end is what went on offers. Both bars are on one scale.
private struct NetValueCard: View {
    let prog: Program
    let e: Estimate

    var body: some View {
        let a = e.ignitris, b = e.control
        let costA = a.n > 0 ? a.spent / a.n : 0, costB = b.n > 0 ? b.spent / b.n : 0
        let top = max(a.mean + costA, b.mean + costB, 1e-9)
        Tile {
            Caption("Net value per \(prog.person)")
            Text("What a \(prog.person) brings in, less what the offer cost.")
                .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            group("Ignitris", net: a.mean, cost: costA, top: top, strong: true)
                .frame(maxHeight: .infinity)
                .padding(.top, 12)
            Hairline()
            group("Today’s offer", net: b.mean, cost: costB, top: top, strong: false)
                .frame(maxHeight: .infinity)
            Hairline()
            HStack(alignment: .center, spacing: 14) {
                HStack(spacing: 6) {
                    Capsule().fill(Color(hex: 0x8CC2FF)).frame(width: 14, height: 5)
                    Text("Kept").textStyle(.small).foregroundStyle(Theme.muted)
                }
                HStack(spacing: 6) {
                    Capsule().strokeBorder(ChartInk.color(0).opacity(0.75), lineWidth: 1).frame(width: 14, height: 6)
                    Text("Went on offers").textStyle(.small).foregroundStyle(Theme.muted)
                }
            }
            .fixedSize()
            .padding(.top, 10)
            .accessibilityHidden(true)
        }
    }

    private func group(_ name: String, net: Double, cost: Double, top: Double, strong: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(name).textStyle(.bodyStrong).foregroundStyle(strong ? Theme.text : Theme.muted).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                Numeral(Format.usd(net, 2), style: .metric, tone: strong ? Theme.text : Theme.muted, rigid: true)
            }
            SplitBar(kept: net / top, spent: cost / top, strong: strong)
            Text("\(Format.usd(net + cost, 2)) from \(prog.successPlural), less \(Format.usd(cost, 2)) in offers")
                .textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(Format.usd(net, 2)) per \(prog.person). \(Format.usd(net + cost, 2)) from \(prog.successPlural), less \(Format.usd(cost, 2)) in offers.")
    }
}

/// One bar in two parts: a solid part for what was kept and an outlined end for what was spent.
private struct SplitBar: View {
    let kept: Double
    let spent: Double
    var strong = true
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let k = max(3, w * min(max(kept, 0), 1))
            let s = max(0, min(w - k, w * max(spent, 0)))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.fg.opacity(0.06))
                HStack(spacing: 2) {
                    // Ignitris in blue, today's offer in slate, as in every chart.
                    let ink = strong ? ChartInk.color(0) : ChartInk.color(2)
                    Capsule().fill(LinearGradient(colors: [ink.opacity(0.6), strong ? Color(hex: 0x8CC2FF) : ink], startPoint: .leading, endPoint: .trailing))
                        .frame(width: k)
                    if s > 3 {
                        Capsule().strokeBorder(ink.opacity(0.75), lineWidth: 1).frame(width: s - 2)
                    }
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// The four numbers that matter most, on colour tiles. Each is a measure that stands nowhere else on the page.
struct ResultTiles: View {
    let ws: Workspace
    let prog: Program
    let e: Estimate
    /// Four in a row, or two rows of two on a narrow page.
    var columns = 4

    var body: some View {
        let gap = e.rateGap
        let ratio = e.control.givenPerSuccess > 0 ? e.ignitris.givenPerSuccess / e.control.givenPerSuccess : 0
        let run = Self.thin(ws.series(prog).map(\.estimate))
        let total = StatTile(label: "Extra value so far", value: Format.usdSigned(e.total),
                             detail: "Likely between \(Format.usdSigned(e.lo * e.nt)) and \(Format.usdSigned(e.hi * e.nt))",
                             tone: Theme.lime, icon: "arrow.up.right", floor: true) {
            TileSpark(values: run.map(\.total), color: Theme.lime)
        }
        let given = StatTile(label: "Given per \(prog.successNoun)", value: Format.usd(e.ignitris.givenPerSuccess, 2),
                             detail: "Today’s offer \(Format.usd(e.control.givenPerSuccess, 2)) · \(Format.pct(abs(1 - ratio), 0)) \(ratio <= 1 ? "less" : "more")",
                             tone: Theme.butter, icon: "gift", floor: true) {
            TileSpark(values: run.map(\.ignitris.givenPerSuccess), color: Theme.butter)
        }
        let rate = StatTile(label: prog.success, value: Format.pct(e.ignitris.rate),
                            detail: "Today’s offer \(Format.pct(e.control.rate)) · \(gap.withinNoise ? "too close to call" : shownPoints(e.ignitris.rate, e.control.rate))",
                            tone: Theme.sky, icon: "person.crop.circle.badge.checkmark", floor: true) {
            TileSpark(values: run.map(\.ignitris.rate), color: Theme.sky)
        }
        let fee = StatTile(label: "Ignitris fee to date", value: Format.usd(e.fee(share: ws.meta.feeShare)),
                           detail: "\(Format.pct(ws.meta.feeShare, 0)) of the low end of the likely gain. Nothing is owed until a gain is proven.",
                           tone: Theme.lilac, icon: "creditcard", floor: true) {
            TileSpark(values: run.map { $0.fee(share: ws.meta.feeShare) }, color: Theme.lilac)
        }
        Group {
            if columns >= 4 {
                HStack(spacing: 16) { total; given; rate; fee }
            } else {
                VStack(spacing: 16) {
                    HStack(spacing: 16) { total; given }.fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 16) { rate; fee }.fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension ResultTiles {
    /// At most 48 points from a long run, the last always kept, so a small line stays smooth.
    static func thin<T>(_ a: [T]) -> [T] {
        guard a.count > 48 else { return a }
        let step = Double(a.count - 1) / 47
        return (0..<48).map { a[min(a.count - 1, Int((Double($0) * step).rounded()))] }
    }
}

/// The shape of a tile's number since launch, under it.
struct TileSpark: View {
    let values: [Double]
    let color: Color
    var body: some View {
        if values.count > 2 {
            // Sits on the tile's floor, so the lines in a row of tiles stand level whatever the words above them.
            Sparkline(values: values, color: color).frame(height: 30).padding(.top, 12)
        }
    }
}

// MARK: Offers

private extension Program {
    /// People Ignitris gave each offer to and how many of them it worked for, among those counted. nil for a draft.
    var counted: [[Double]]? {
        guard let v = rungStats?.ignitris, v.count == rungs.count, v.contains(where: { ($0.first ?? 0) > 0 }) else { return nil }
        return v
    }
}

/// The offers as one row of steps, each as tall as what it costs. The step Ignitris gave most often is the one lit
/// thing on the page; today's offer is named under its step; the offers that wait for a yes stand under a bracket.
private struct OffersDrawing: View {
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let prog: Program
    /// How tall the steps are drawn: from `least` up to `most`, whatever the card has room for.
    var least: CGFloat = 96
    var most: CGFloat = 170

    var body: some View {
        let s = ws.settings(prog)
        let measured = prog.counted != nil
        // The offer Ignitris gave most often; for a draft, the one it is projected to give most often.
        let weights = prog.counted?.map { $0.first ?? 0 } ?? ws.simulate(prog).mix
        let top = weights.indices.max { weights[$0] < weights[$1] }
        let steps = prog.rungs.map { OfferSteps.Step(label: $0.label, cost: $0.cost) }
        let over = prog.rungs.indices.contains { $0 <= s.maxRung && prog.rungs[$0].cost > s.approval }
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // The sheen marks what Ignitris chose, and nothing else on this page.
                SheenBar(width: 3, height: 11)
                Text(top.map { "Ignitris \(measured ? "gave" : "would give") offer \(twoDigits($0)) most often" } ?? "Offers")
                    .eyebrow(Theme.text).fixedSize(horizontal: false, vertical: true)
            }
            GeometryReader { geo in
                OfferSteps(steps: steps, lit: top, off: Set(prog.rungs.indices.filter { $0 > s.maxRung }),
                           limit: s.approval, limitLabel: over ? "Over \(Format.usd(s.approval)): needs a yes" : nil,
                           height: geo.size.height, labels: false, scaleTop: prog.rungs.map(\.cost).max(), reserveHead: true)
            }
            .frame(minHeight: least, idealHeight: least, maxHeight: most)
            .padding(.top, 4)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(twoDigits(k)).eyebrow(Theme.muted)
                        Numeral(Format.price(r.cost), style: .bodyStrong, tone: k > s.maxRung ? Theme.muted : Theme.text, rigid: true)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 5)
            // Under its own step, and never cut by the edge of the card.
            SlabLabels {
                ForEach(prog.rungs.indices, id: \.self) { k in
                    if k == prog.current {
                        Text("Today’s offer").eyebrow(Theme.text).lineLimit(1).fixedSize()
                    } else {
                        Color.clear.frame(width: 0, height: 0)
                    }
                }
            }
            .padding(.top, 3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(s, top: top, measured: measured))
    }

    private func label(_ s: PolicySettings, top: Int?, measured: Bool) -> String {
        var parts = ["Today’s offer gives everyone \(prog.rungs[safe: prog.current]?.label.lowerFirst ?? "the same offer")"]
        if let top, let r = prog.rungs[safe: top] { parts.append("Ignitris \(measured ? "gave" : "would give") \(r.label.lowerFirst) most often") }
        parts.append(prog.rungs.map { "\($0.label), \(Format.price($0.cost))" }.joined(separator: "; "))
        if prog.rungs.contains(where: { $0.cost > s.approval }) { parts.append("Offers over \(Format.usd(s.approval)) need a yes") }
        return parts.joined(separator: ". ") + "."
    }
}

/// The drawing of the offers as a card of its own, beside the result.
private struct StepsCard: View {
    let ws: Workspace
    let prog: Program

    var body: some View {
        ZStack(alignment: .top) {
            DrawingGrid(pitch: 26, strength: 0.8)
            OffersDrawing(ws: ws, prog: prog, least: 92, most: 260)
                .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .panel()
    }
}

/// What went out and what was accepted, offer by offer. For a draft, where nothing has gone out, the offers and
/// what they cost beside their drawing.
private struct OffersCard: View {
    @Environment(\.roomy) private var roomy
    @Environment(\.room) private var room
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let prog: Program
    var index: String? = nil

    var body: some View {
        let s = ws.settings(prog)
        Tile {
            Caption("Offers", index: index)
            if let stats = prog.counted {
                Text("What went out and what was accepted. Today’s offer gives everyone the same thing; Ignitris gives each person the offer worth the most after its cost.")
                    .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 640, alignment: .leading)
                    .padding(.top, 6).padding(.bottom, 16)
                rows(stats, s: s)
            } else {
                Text("Today’s offer gives everyone the same thing. Ignitris would give each person the offer worth the most after its cost.")
                    .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 640, alignment: .leading)
                    .padding(.top, 6).padding(.bottom, 16)
                Bento(weights: [1.1, 1], spacing: 22, stackBelow: room >= 700 ? 0 : .infinity, fills: true) {
                    ZStack(alignment: .top) {
                        DrawingGrid(pitch: 26, strength: 0.8)
                        OffersDrawing(ws: ws, prog: prog, least: 128, most: 300).padding(16)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .well(radius: 14)
                    draftRows(s)
                }
            }
        }
    }

    private func name(_ k: Int, _ r: Rung, off: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            HStack(spacing: 6) {
                // The offer's colour, the same as on the rings and the projected mix.
                SeriesRing(color: ChartInk.rung(k), size: 8)
                Text(twoDigits(k)).eyebrow(Theme.muted)
            }
            .padding(.top, 3.5)
            // A plain white mark on today's offer. Every row keeps the room for it, so the names line up.
            Capsule().fill(k == prog.current ? Theme.text : .clear).frame(width: 3).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.label).textStyle(.bodyStrong).foregroundStyle(off ? Theme.muted : Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text((off ? "Not allowed by the settings below. " : "") + r.note.inPlainWords.keepAmountsTogether)
                    .textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ stats: [[Double]], s: PolicySettings) -> some View {
        let people = stats.map { $0.first ?? 0 }
        let won = stats.map { $0.count > 1 ? $0[1] : 0 }
        let total = max(people.reduce(0, +), 1)
        let shares = wholeShares(people)
        let top = max(people.max() ?? 1, 1)
        let wide = room >= 700
        let cost = 58 * scale, given = 190 * scale, worked = 92 * scale
        return VStack(alignment: .leading, spacing: 0) {
            if wide {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text("Offer").eyebrow().frame(maxWidth: .infinity, alignment: .leading)
                    Text("Cost").eyebrow().frame(width: cost, alignment: .trailing)
                    Text("Ignitris gave it to").eyebrow().lineLimit(1).frame(width: given, alignment: .leading)
                    Text(prog.successVerb.upperFirst).eyebrow().lineLimit(1).frame(width: worked, alignment: .trailing)
                }
                .padding(.bottom, 10)
            }
            ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                let off = k > s.maxRung
                let rate = people[k] > 0 ? Format.pct(won[k] / people[k]) : "No data yet"
                let giveCell = VStack(alignment: .leading, spacing: 5) {
                    // Without the column headings, the line says what it is.
                    (Text(wide ? "" : "Given to ").foregroundStyle(Theme.muted)
                     + Text("\(shares[k])%").foregroundStyle(Theme.text).fontWeight(.semibold)
                     + Text("\(wide ? " " : " ·") \(Format.int(people[k])) \(people[k] == 1 ? prog.person : prog.people)").foregroundStyle(Theme.muted))
                        .textStyle(.label).lineLimit(1)
                    GivenBar(given: people[k] / top, taken: won[k] / top)
                }
                let workCell = VStack(alignment: .trailing, spacing: 3) {
                    Text(rate).textStyle(.bodyStrong).foregroundStyle(people[k] > 0 ? Theme.text : Theme.muted).lineLimit(1).fixedSize()
                    if people[k] > 0 {
                        Text("\(Format.int(won[k])) \(prog.successVerb)").textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
                    }
                }
                Hairline()
                Group {
                    if wide {
                        HStack(alignment: .center, spacing: 16) {
                            name(k, r, off: off)
                            Numeral(Format.price(r.cost), style: .bodyStrong, tone: off ? Theme.muted : Theme.text, rigid: true)
                                .frame(width: cost, alignment: .trailing)
                            giveCell.frame(width: given, alignment: .leading)
                            workCell.frame(width: worked, alignment: .trailing)
                        }
                    } else {
                        // A narrow page: the name and cost on one line, what happened on the next.
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(alignment: .top, spacing: 12) {
                                name(k, r, off: off)
                                Numeral(Format.price(r.cost), style: .bodyStrong, tone: off ? Theme.muted : Theme.text, rigid: true)
                            }
                            HStack(alignment: .bottom, spacing: 16) {
                                giveCell.frame(maxWidth: .infinity, alignment: .leading)
                                // One width in every row, so the bars share a scale.
                                workCell.frame(width: worked, alignment: .trailing)
                            }
                            .padding(.leading, 34 * min(scale, 1.2))
                        }
                    }
                }
                .padding(.vertical, 11)
                .frame(maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(r.label), \(Format.price(r.cost)). Ignitris gave it to \(Format.int(people[k])) \(prog.people), \(shares[k])%. \(people[k] > 0 ? "\(rate) \(prog.successVerb)" : "No data yet").")
            }
            Hairline()
            ChipFlow(spacing: 14, lastTrailing: true) {
                HStack(spacing: 6) {
                    Capsule().fill(ChartInk.color(0).opacity(0.3)).frame(width: 14, height: 5)
                    Text("Given").textStyle(.small).foregroundStyle(Theme.muted)
                }
                .fixedSize()
                HStack(spacing: 6) {
                    Capsule().fill(Color(hex: 0x8CC2FF)).frame(width: 14, height: 5)
                    Text("Of those, \(prog.successVerb)").textStyle(.small).foregroundStyle(Theme.muted)
                }
                .fixedSize()
                Text("Of the \(Format.int(total)) \(prog.people) decided by Ignitris").textStyle(.small).foregroundStyle(Theme.muted).fixedSize()
            }
            .padding(.top, 10)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// A draft: the offers and what they cost. Nobody has been given one yet.
    private func draftRows(_ s: PolicySettings) -> some View {
        let cost = 46 * scale
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text("Offer").eyebrow().frame(maxWidth: .infinity, alignment: .leading)
                Text("Cost").eyebrow().frame(width: cost, alignment: .trailing)
            }
            .padding(.bottom, 10)
            ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                let off = k > s.maxRung
                Hairline()
                HStack(alignment: .center, spacing: 16) {
                    name(k, r, off: off)
                    Numeral(Format.price(r.cost), style: .bodyStrong, tone: off ? Theme.muted : Theme.text, rigid: true)
                        .frame(width: cost, alignment: .trailing)
                }
                .padding(.vertical, 12)
                .frame(maxHeight: .infinity)
                .accessibilityElement(children: .combine)
            }
            Hairline()
            Text("What each offer would do is projected in the settings below.")
                .textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// How many people were given an offer, and inside that, how many of them it worked for.
private struct GivenBar: View {
    let given: Double
    let taken: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.fg.opacity(0.08))
                if given > 0 { Capsule().fill(ChartInk.color(0).opacity(0.3)).frame(width: max(4, geo.size.width * min(given, 1))) }
                if taken > 0 {
                    Capsule().fill(LinearGradient(colors: [ChartInk.color(0), Color(hex: 0x8CC2FF)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(3, geo.size.width * min(taken, 1)))
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// A draft's reach: the people on its next send, split the way the settings would split them.
private struct ReachCard: View {
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let prog: Program

    var body: some View {
        let s = ws.settings(prog)
        let kept = (prog.volume * s.control / 100).rounded()
        let decided = prog.volume - kept
        let unit = UnitGrid.unit(for: prog.volume)
        Tile(padding: 18) {
            Caption("Who it would reach")
            UnitGrid(groups: [(decided, .solid), (kept, .ring)], unit: unit, columns: 24)
                .frame(maxWidth: 420 * min(scale, 1.25), alignment: .leading)
                .padding(.top, 12)
            VStack(alignment: .leading, spacing: 4) {
                key(.solid, decided, "for Ignitris to decide")
                key(.ring, kept, "to stay on today’s offer, picked at random")
            }
            .padding(.top, 10)
            Text("Each mark is \(Format.plural(Int(unit), prog.person, prog.people)).")
                .textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
        .accessibilityElement(children: .combine)
    }

    private func key(_ kind: Swatch.Kind, _ n: Double, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Swatch(kind: kind)
            (Text(Format.int(n)).foregroundStyle(Theme.text).fontWeight(.semibold) + Text(" \(label)").foregroundStyle(Theme.muted))
                .textStyle(.label).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: Settings and projection

private struct SettingsCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.roomy) private var roomy
    let ws: Workspace
    let prog: Program
    let e: Estimate?
    var index: String? = nil
    /// Told whenever the form starts or stops having changes that are not saved.
    var onUnsaved: (Bool) -> Void = { _ in }
    @State private var draft: PolicySettings?

    var body: some View {
        let saved = ws.settings(prog)
        let current = draft ?? saved
        let unsaved = draft != nil && draft != saved
        let binding = Binding<PolicySettings>(get: { draft ?? saved }, set: { draft = $0 })
        Bento(weights: Side.weights, stackBelow: roomy ? 0 : .infinity, limits: Side.limits) {
            Tile {
                Caption("Settings", index: index)
                Text("Change a setting and the projection updates straight away. Nothing changes for real until you save.")
                    .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6).padding(.bottom, 8)
                SettingsForm(prog: prog, s: binding)
                Spacer(minLength: 0)
                Hairline()
                ChipFlow(spacing: 10, lastTrailing: true) {
                    if unsaved {
                        HStack(spacing: 7) {
                            StatusDot(color: Theme.caution, size: 7)
                            Text("Unsaved changes").textStyle(.label).foregroundStyle(Theme.text)
                        }
                        .fixedSize()
                        .padding(.vertical, 9)
                    }
                    HStack(spacing: 10) {
                        Button("Undo Changes") { draft = nil }
                            .buttonStyle(.secondaryAction)
                            .disabled(!unsaved)
                        Button("Save Settings") {
                            if let d = draft { model.saveSettings(prog, d) }
                            draft = nil
                        }
                        .buttonStyle(ConsoleButtonStyle(kind: unsaved ? .primary : .secondary))
                        .disabled(!unsaved || !isValid(current))
                    }
                    .fixedSize()
                }
                .controlSize(.large)
                .padding(.top, 14)
            }
            Projection(ws: ws, prog: prog, s: current, saved: saved, e: e)
        }
        .onChange(of: unsaved) { _, now in onUnsaved(now) }
    }

    private func isValid(_ s: PolicySettings) -> Bool { s.value > 0 && s.approval >= 0 && s.budget >= 0 }
}

private struct SettingsForm: View {
    @Environment(\.textScale) private var scale
    let prog: Program
    @Binding var s: PolicySettings

    var body: some View {
        let budget = prog.isPerSend ? "Offer budget for each email" : "Monthly offer budget"
        VStack(alignment: .leading, spacing: 0) {
            field(prog.worthLabel, note: prog.valueNote) {
                MoneyField(label: prog.worthLabel, value: $s.value, warning: s.value <= 0)
            }
            Hairline()
            field("Most generous offer", note: "Ignitris never goes above this.") {
                OfferMenu(prog: prog, selection: $s.maxRung)
            }
            Hairline()
            field("Needs a yes over", note: "Offers that cost more wait for a manager’s yes before they go out.") {
                MoneyField(label: "Needs a yes over", value: $s.approval, warning: s.approval < 0)
            }
            Hairline()
            field(budget, note: "Ignitris holds back the costliest offers to stay under it. 0 means no limit.") {
                MoneyField(label: budget, value: $s.budget, warning: s.budget < 0)
            }
            Hairline()
            field("Kept on today’s offer", note: "The comparison group, picked at random. Between 5% and 50%: without it, nothing can be proven.") {
                ShareStepper(label: "Kept on today’s offer", value: $s.control, range: PolicySettings.controlRange, step: 5)
            }
        }
    }

    /// The control sits beside its label when there is room and under it when there isn't.
    private func field<C: View>(_ label: String, note: String, @ViewBuilder control: () -> C) -> some View {
        let words = VStack(alignment: .leading, spacing: 3) {
            Text(label).textStyle(.bodyStrong).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            Text(note.keepAmountsTogether).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        let made = control()
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 20) {
                // A wrapped paragraph's natural width is one long line, so it is given a modest one to be judged by.
                words.frame(minWidth: 170 * scale, idealWidth: 190 * scale, maxWidth: .infinity, alignment: .leading)
                made
            }
            VStack(alignment: .leading, spacing: 10) {
                words
                made
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 13)
    }
}

/// A dollar amount in a well.
private struct MoneyField: View {
    let label: String
    @Binding var value: Double
    var warning = false
    @FocusState private var focused: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        TextField("", value: $value, format: .currency(code: "USD").precision(.fractionLength(0)))
            .multilineTextAlignment(.trailing)
            .focused($focused)
            .fieldWell($focused, warning: warning)
            .frame(width: 150 * scale)
            .accessibilityLabel(label)
    }
}

/// Picks one of the program's offers from a menu, drawn as a well.
private struct OfferMenu: View {
    let prog: Program
    @Binding var selection: Int
    @State private var hover = false
    @Environment(\.textScale) private var scale

    private func title(_ r: Rung) -> String { "\(r.label) (\(Format.price(r.cost)))" }

    var body: some View {
        let current = prog.rungs[safe: selection].map(title) ?? ""
        Menu {
            ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                Button { selection = k } label: {
                    if k == selection { Label(title(r), systemImage: "checkmark") } else { Text(title(r)) }
                }
            }
        } label: {
            HStack(spacing: 10) {
                Text(current).textStyle(.body).foregroundStyle(Theme.text).lineLimit(2).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Glyph("chevron.up.chevron.down", size: 10 * scale).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(hover ? Color.fg.opacity(0.28) : Theme.lineStrong, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(width: 312 * min(scale, 1.25))
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.14), value: hover)
        .accessibilityLabel("Most generous offer")
        .accessibilityValue(current)
    }
}

/// A share stepped up and down in fives, with a row of marks that shows where it sits in its range.
private struct ShareStepper: View {
    @Environment(\.textScale) private var scale
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 5

    var body: some View {
        let marks = Int(((range.upperBound - range.lowerBound) / step).rounded()) + 1
        let lit = Int(((value - range.lowerBound) / step).rounded()) + 1
        HStack(spacing: 11) {
            round("minus", on: value > range.lowerBound, says: "Keep fewer") { value = max(range.lowerBound, value - step) }
            HStack(spacing: 3) {
                ForEach(0..<marks, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(i < lit ? Theme.text : Color.fg.opacity(0.14))
                        .frame(width: 5, height: 14)
                }
            }
            Text("\(Int(value))%").textStyle(.bodyStrong).foregroundStyle(Theme.text)
                .frame(width: 40 * scale, alignment: .trailing)
            round("plus", on: value < range.upperBound, says: "Keep more") { value = min(range.upperBound, value + step) }
        }
        .padding(5)
        .background(Theme.well, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.lineStrong, lineWidth: 1))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(value))%")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(range.upperBound, value + step)
            case .decrement: value = max(range.lowerBound, value - step)
            @unknown default: break
            }
        }
    }

    private func round(_ symbol: String, on: Bool, says: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Glyph(symbol, size: 11 * min(scale, 1.25)).foregroundStyle(Theme.text)
                .frame(width: 28 * min(scale, 1.25), height: 28 * min(scale, 1.25))
                .background(Color.fg.opacity(0.1), in: Circle())
                .overlay(Circle().strokeBorder(LinearGradient(colors: [Color.fg.opacity(0.2), Color.fg.opacity(0.05)], startPoint: .top, endPoint: .bottom)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!on)
        .opacity(on ? 1 : 0.35)
        .help(says)
    }
}

/// What the settings are projected to do over the program's next period, worked out from its recent people.
/// Every figure here says it is projected. For a program that is already measured the card never restates a
/// measured figure with the model's own estimate of it: it shows what the next period would bring at the measured
/// gain, and, once a setting is changed, how far each measure is projected to move.
private struct Projection: View {
    @Environment(\.roomy) private var roomy
    @Environment(\.room) private var room
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let ws: Workspace
    let prog: Program
    /// The settings in the form, saved or not.
    let s: PolicySettings
    let saved: PolicySettings
    let e: Estimate?

    var body: some View {
        let sim = Policy.simulate(prog, s)
        let was = Policy.simulate(prog, saved)
        Tile {
            Caption("Projected with these settings")
            if roomy || room < 620 {
                // Beside a taller form the card has height to spare: it is shared between the three parts.
                spend(sim).padding(.top, 14)
                Spacer(minLength: 16)
                Hairline()
                facts(sim, was)
                Hairline()
                Spacer(minLength: 14)
                moves(sim, was)
                Spacer(minLength: 14)
                foot
            } else {
                // Under the form instead of beside it: two columns.
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 0) {
                        spend(sim)
                        moves(sim, was).padding(.top, 20)
                        foot.padding(.top, 14)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 0) { facts(sim, was) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 14)
            }
        }
    }

    private func spend(_ sim: Simulation) -> some View {
        let share = s.budget > 0 ? sim.totalSpend / s.budget : 0
        return HStack(alignment: .center, spacing: 18) {
            RingGauge(share: share, size: 92, line: 7, tone: sim.budgetBinding ? Theme.caution : nil) {
                if s.budget > 0 { Numeral(Format.pct(min(share, 1), 0), style: .title) }
            }
            .animation(reduceMotion || AppModel.isSnapshot ? nil : .easeOut(duration: 0.35), value: share)
            VStack(alignment: .leading, spacing: 3) {
                Text("Projected spend on offers, \(prog.volumeLabel)").eyebrow().fixedSize(horizontal: false, vertical: true)
                Numeral(Format.usd(sim.totalSpend), style: .bigMetric, rigid: true)
                Text(s.budget > 0 ? "of the \(Format.usd(s.budget)) budget\(sim.budgetBinding ? ". Ignitris is holding offers back to stay under it." : "")" : "No budget limit is set")
                    .textStyle(.label).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func facts(_ sim: Simulation, _ was: Simulation) -> some View {
        if let e {
            // Measured already: the next period at the measured gain, moved by whatever the form has changed.
            Fact(label: "\(prog.people.upperFirst) for Ignitris to decide", value: Format.int(sim.decided))
            Hairline()
            Fact(label: "Extra value, projected", value: Format.usdSigned((e.diff + sim.gain - was.gain) * sim.decided))
            Hairline()
            Fact(label: "Approvals needed", value: approvals(sim))
            if !e.isClear && ws.clearSince(prog) == nil {
                Hairline()
                Fact(label: "Likely to be proven", value: provenText(sim))
            }
        } else {
            Fact(label: "Gain per \(prog.person), projected", value: Format.usdSigned(sim.gain, 2))
            Hairline()
            Fact(label: "Extra value, projected", value: Format.usdSigned(sim.totalGain))
            Hairline()
            Fact(label: "\(prog.success), projected", value: Format.pct(sim.successRate))
            Hairline()
            Fact(label: "On today’s offer, projected", value: Format.pct(sim.baseSuccessRate))
            Hairline()
            Fact(label: "Approvals needed", value: approvals(sim))
            Hairline()
            Fact(label: "Likely to be proven", value: provenText(sim))
        }
    }

    /// Once a setting is changed on a measured program: how far each measure is projected to move. Then the offers
    /// that would go out.
    private func moves(_ sim: Simulation, _ was: Simulation) -> some View {
        let shares = mix(sim, was)
        let whole = wholeShares(shares)
        let step: Double = sim.decided >= 500 ? 10 : 1
        return VStack(alignment: .leading, spacing: 0) {
            if e != nil, s != saved {
                Text("Against the saved settings").eyebrow()
                Fact(label: "Gain per \(prog.person)", value: moved(Format.usdSigned(sim.gain - was.gain, 2), by: sim.gain - was.gain, small: 0.005))
                    .padding(.top, 4)
                Hairline()
                Fact(label: prog.success, value: moved(Format.pts(sim.successRate - was.successRate), by: sim.successRate - was.successRate, small: 0.0005))
                Hairline()
                // From the two whole-dollar figures as they are shown, so the card adds up.
                Fact(label: "Spend on offers", value: moved(Format.usdSigned(sim.totalSpend.rounded() - was.totalSpend.rounded()),
                                                            by: sim.totalSpend.rounded() - was.totalSpend.rounded(), small: 0.5))
                Hairline().padding(.bottom, 14)
            }
            Text(e != nil ? "Offers going out, projected" : "Offer mix, projected").eyebrow().padding(.bottom, 9)
            MixBar(mix: shares, labels: prog.rungs.map(\.label),
                   values: e != nil ? shares.map { about(($0 * sim.decided / step).rounded() * step) } : whole.map { "\($0)%" })
        }
    }

    private var foot: some View {
        Text("Worked out from \(Format.int(Double(prog.population.count))) recent \(prog.people).")
            .textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
    }

    /// The projected share of people given each offer. For a measured program it starts from what Ignitris has
    /// given so far and moves by as much as the changed settings move the model, so with nothing changed it is
    /// what was measured.
    private func mix(_ sim: Simulation, _ was: Simulation) -> [Double] {
        guard let stats = prog.counted else { return sim.mix }
        let people = stats.map { $0.first ?? 0 }
        let total = max(people.reduce(0, +), 1)
        var out = people.indices.map { k -> Double in
            let now = sim.mix[safe: k] ?? 0, before = was.mix[safe: k] ?? 0
            return now <= 0 ? 0 : max(0, people[k] / total + now - before)
        }
        let sum = out.reduce(0, +)
        if sum > 0 { out = out.map { $0 / sum } }
        return out
    }

    private func about(_ n: Double) -> String { n < 1 ? "None" : "About \(Format.int(n))" }

    private func moved(_ text: String, by d: Double, small: Double) -> String {
        abs(d) < small ? "No change projected" : "\(text) projected"
    }

    private func approvals(_ sim: Simulation) -> String {
        if let d = sim.approvalsPerDay { return d <= 0 ? "None" : d < 0.5 ? "Fewer than 1 a day" : "About \(Format.int(d)) a day" }
        if let n = sim.approvalsPerSend { return n < 0.5 ? "None" : "About \(Format.int(n)) for each email" }
        return "None"
    }

    private func provenText(_ sim: Simulation) -> String {
        guard sim.need.isFinite else { return "Not at these settings" }
        if let n = sim.sends(volume: prog.volume) { return "After \(Format.plural(Int(n.rounded(.up)), "email", "emails"))" }
        guard let days = sim.days(volume: prog.volume) else { return "Not known yet" }
        let d = Int(days.rounded(.up))
        let date = ws.clock.addDays(ws.start(prog) ?? ws.asOf, d)
        return "By \(Format.dayMaybeYear(date, now: ws.asOf))"
    }
}

/// The share of people given each offer: one bar cut into pieces, each in its offer's colour, and a key under it.
private struct MixBar: View {
    let mix: [Double]
    let labels: [String]
    /// What stands at the end of each line of the key.
    let values: [String]

    private func shade(_ k: Int) -> Color { ChartInk.rung(k) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(Array(mix.enumerated()), id: \.offset) { k, m in
                        Rectangle().fill(shade(k))
                            .frame(width: max(0, (g.size.width - CGFloat(max(mix.count - 1, 0)) * 2) * m))
                    }
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(zip(labels, values).enumerated()), id: \.offset) { k, pair in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous).fill(shade(k)).frame(width: 9, height: 9)
                            .overlay(RoundedRectangle(cornerRadius: 2, style: .continuous).strokeBorder(Color.fg.opacity(0.18), lineWidth: 0.5))
                        Text(pair.0).textStyle(.label).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(pair.1).textStyle(.label).foregroundStyle(Theme.muted).fixedSize()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: Can you trust it

private struct TrustSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.roomy) private var roomy
    @Environment(\.room) private var room
    let ws: Workspace
    let prog: Program
    var index: String? = nil

    var body: some View {
        let cal = prog.calibration.flatMap { $0.isEmpty ? nil : $0 }
        let fair = prog.fairness.flatMap { $0.isEmpty ? nil : $0 }
        let clubs = prog.byClub.flatMap { $0.isEmpty ? nil : $0 }
        let site = model.vertical.site
        let checks = [cal != nil ? "does the chance Ignitris gave match what happened" : nil,
                      clubs != nil ? "does the result hold \(site) by \(site)" : nil,
                      fair != nil ? "does it treat people of every age the same" : nil].compactMap { $0 }
        if !checks.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        if let index { Text(index).eyebrow(Theme.faint).accessibilityHidden(true) }
                        Text("Can you trust it?").textStyle(.title).foregroundStyle(Theme.text)
                    }
                    Text(lede(checks))
                        .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 6)
                // One small check fits beside the locations even on a narrower page; two need the full width.
                let both = cal != nil && fair != nil
                if let clubs, cal != nil || fair != nil, roomy || (!both && room >= 700) {
                    // Two halves: the gap between them is the gap between the second and third tile above.
                    Bento(weights: [1, 1]) {
                        VStack(spacing: 16) {
                            if let cal { CalibrationCard(prog: prog, points: cal) }
                            if let fair { FairnessCard(prog: prog, rows: fair).fixedSize(horizontal: false, vertical: cal != nil) }
                        }
                        ClubsCard(prog: prog, clubs: clubs)
                    }
                } else if let clubs, cal != nil || fair != nil {
                    // Less room: the two small checks side by side (or one above the other), the locations below.
                    Bento(stackBelow: room >= 700 ? 0 : .infinity) {
                        if let cal { CalibrationCard(prog: prog, points: cal) }
                        if let fair { FairnessCard(prog: prog, rows: fair) }
                    }
                    ClubsCard(prog: prog, clubs: clubs)
                } else if let clubs {
                    ClubsCard(prog: prog, clubs: clubs)
                } else {
                    Bento(stackBelow: room >= 700 ? 0 : .infinity) {
                        if let cal { CalibrationCard(prog: prog, points: cal) }
                        if let fair { FairnessCard(prog: prog, rows: fair) }
                    }
                }
            }
        }
    }

    private func lede(_ checks: [String]) -> String {
        let count = ["One check", "Two checks", "Three checks"][min(checks.count, 3) - 1]
        let list = checks.count > 1 ? checks.dropLast().joined(separator: ", ") + ", and " + (checks.last ?? "") : checks[0]
        return "\(count) anyone can read: \(list)."
    }
}

private struct CalibrationCard: View {
    @Environment(\.textScale) private var scale
    let prog: Program
    let points: [CalibrationPoint]

    var body: some View {
        let top = max(10, (points.map { max($0.predicted, $0.actual) }.max() ?? 10) * 1.1)
        Tile {
            Caption("Chance given, and what happened")
            Text("Each ring is a group of \(prog.people) Ignitris gave a similar chance. On the dashed line, the chance was right.")
                .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            Chart {
                // On this line the chance given was exactly what happened.
                ForEach([0.0, top], id: \.self) { v in
                    LineMark(x: .value("Given", v), y: .value("Happened", v), series: .value("Line", "right"))
                        .foregroundStyle(Color.fg.opacity(0.42))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                ForEach(Array(points.enumerated()), id: \.offset) { _, p in
                    // How far off each group was.
                    RuleMark(x: .value("Given", p.predicted), yStart: .value("Happened", p.predicted), yEnd: .value("Happened", p.actual))
                        .foregroundStyle(Color.fg.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                    PointMark(x: .value("Given", p.predicted), y: .value("Happened", p.actual))
                        .symbol {
                            let d = max(7, Double(min(400, max(30, p.n / 4))).squareRoot() * 0.72)
                            Circle().fill(Theme.card).frame(width: d, height: d)
                                .overlay(Circle().strokeBorder(Color(hex: 0x8CC2FF), lineWidth: 1.6))
                                .shadow(color: ChartInk.color(0).opacity(0.45), radius: 4)
                        }
                }
            }
            .chartXScale(domain: 0...top, range: .plotDimension(endPadding: 10))
            .chartYScale(domain: 0...top)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { v in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.fg.opacity(0.055))
                    AxisTick(length: 4, stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.fg.opacity(0.28))
                    AxisValueLabel(anchor: .top) { if let d = v.as(Double.self) { Text(Format.num(d)).textStyle(.small).foregroundStyle(Theme.muted).fixedSize().environment(\.textScale, scale) } }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { v in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.fg.opacity(0.055))
                    AxisTick(length: 4, stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.fg.opacity(0.28))
                    AxisValueLabel { if let d = v.as(Double.self) { Text(Format.num(d)).textStyle(.small).foregroundStyle(Theme.muted).fixedSize().environment(\.textScale, scale) } }
                }
            }
            .chartXAxisLabel(position: .bottom, alignment: .center) { Text("Chance Ignitris gave (%)").eyebrow().environment(\.textScale, scale) }
            .chartYAxisLabel(position: .top, alignment: .leading) { Text("Share who \(prog.successVerb) (%)").eyebrow().environment(\.textScale, scale) }
            .chartLegend(.hidden)
            .frame(minHeight: 230 * min(scale, 1.3), idealHeight: 230 * min(scale, 1.3), maxHeight: .infinity)
            .padding(.top, 14)
            .accessibilityLabel("Chance given against what happened, group by group")
        }
    }
}

private struct FairnessCard: View {
    @Environment(\.textScale) private var scale
    let prog: Program
    let rows: [FairnessRow]

    var body: some View {
        // Every age together, each row counted by its people. The rows are then read against it, because that is
        // the question: is any age treated differently from the rest?
        let people = rows.reduce(0.0) { $0 + Double($1.n) }
        let all = people > 0 ? rows.reduce(0.0) { $0 + $1.rate * Double($1.n) } / people : 0
        // In points, to the one decimal that is shown.
        let gaps = rows.map { (($0.rate - all) * 1000).rounded() / 10 }
        let span = max(5, (gaps.map { abs($0) }.max() ?? 0).rounded(.up))
        Tile {
            Caption("Fairness by age")
            Text("Age is never used to decide. It’s kept only for this check. The middle line is all ages together; each dot is one age group.")
                .textStyle(.label).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            // With room, each row has its dot on a rule; without, the numbers alone. A heading is never broken
            // inside a word.
            ViewThatFits(in: .horizontal) {
                table(gaps: gaps, span: span, strip: true)
                table(gaps: gaps, span: span, strip: false)
            }
            .padding(.top, 14)
        }
    }

    private func word(_ gap: Double) -> String { abs(gap) < 0.05 ? "The same" : Format.pts(gap / 100) }

    private func table(gaps: [Double], span: Double, strip: Bool) -> some View {
        let head = "\(prog.successVerb.upperFirst), against all ages"
        // Room for the widest figure, "+1.2 pts".
        let figure = 60 * scale
        return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 0) {
            GridRow(alignment: .lastTextBaseline) {
                Text("Age").eyebrow().fixedSize()
                Text(prog.people.upperFirst).eyebrow().fixedSize().gridColumnAlignment(.trailing)
                // Two short lines, so the rule keeps its room.
                Text("Average offer").eyebrow().multilineTextAlignment(.trailing).lineLimit(2)
                    .frame(width: 74 * scale, alignment: .trailing).fixedSize(horizontal: false, vertical: true)
                    .gridColumnAlignment(.trailing)
                if strip {
                    // Over the rule and the figure beside it. It takes the width they have and wraps inside it.
                    Text(head).eyebrow().fixedSize(horizontal: false, vertical: true)
                        .frame(minWidth: 84 + 12 + figure, idealWidth: 84 + 12 + figure, maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(head).eyebrow().multilineTextAlignment(.trailing)
                        .frame(width: 96 * scale, alignment: .trailing).fixedSize(horizontal: false, vertical: true)
                        .gridCellAnchor(.trailing)
                }
            }
            .padding(.bottom, 9)
            ForEach(Array(rows.enumerated()), id: \.offset) { k, r in
                Hairline().gridCellUnsizedAxes(.horizontal)
                GridRow(alignment: .center) {
                    Text(r.band).textStyle(.bodyStrong).foregroundStyle(Theme.text).fixedSize()
                    Text(Format.int(Double(r.n))).textStyle(.body).foregroundStyle(Theme.muted).fixedSize()
                    Text(Format.usd(r.avgOffer, 2)).textStyle(.body).foregroundStyle(Theme.text).fixedSize()
                    if strip {
                        // The rule and its figure are one cell, so the rule takes every point the figure leaves.
                        HStack(spacing: 12) {
                            GapRule(gap: gaps[k], span: span).frame(minWidth: 84, idealWidth: 84, maxWidth: .infinity)
                            Text(word(gaps[k])).textStyle(.body).foregroundStyle(Theme.text).monospacedDigit()
                                .lineLimit(1).fixedSize().frame(width: figure, alignment: .trailing)
                        }
                    } else {
                        Text(word(gaps[k])).textStyle(.body).foregroundStyle(Theme.text).monospacedDigit().fixedSize()
                            .gridCellAnchor(.trailing)
                    }
                }
                .padding(.vertical, 8.5)
            }
            if strip {
                Hairline().gridCellUnsizedAxes(.horizontal)
                GridRow(alignment: .center) {
                    Color.clear.frame(width: 1, height: 1)
                    Color.clear.frame(width: 1, height: 1)
                    Color.clear.frame(width: 1, height: 1)
                    // The ends of the rule, in points.
                    ZStack {
                        HStack(spacing: 0) {
                            Text(Format.pts(-span / 100, 0)).fixedSize()
                            Spacer(minLength: 4)
                            Text(Format.pts(span / 100, 0)).fixedSize()
                        }
                        Text("0").fixedSize()
                    }
                    .textStyle(.small).foregroundStyle(Theme.muted)
                    .padding(.trailing, 12 + figure)
                    .accessibilityHidden(true)
                }
                .padding(.top, 7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One row of a check against an average: a rule with a tick at every point, a taller one in the middle, and a
/// dot as far from the middle as this row is from the average.
private struct GapRule: View {
    let gap: Double
    let span: Double
    var body: some View {
        Canvas { ctx, size in
            let mid = size.width / 2, y = size.height / 2, half = max(size.width / 2 - 6, 1)
            var line = Path()
            line.move(to: CGPoint(x: mid - half, y: y)); line.addLine(to: CGPoint(x: mid + half, y: y))
            ctx.stroke(line, with: .color(Color.fg.opacity(0.14)), lineWidth: 1)
            for p in stride(from: -span, through: span, by: 1) {
                let x = mid + CGFloat(p / span) * half
                let tall: CGFloat = p == 0 ? size.height / 2 : abs(p) == span ? 4 : 2.5
                var t = Path(); t.move(to: CGPoint(x: x, y: y - tall)); t.addLine(to: CGPoint(x: x, y: y + tall))
                ctx.stroke(t, with: .color(Color.fg.opacity(p == 0 ? 0.5 : 0.24)), lineWidth: 1)
            }
            let c = CGPoint(x: mid + CGFloat(max(-1, min(1, gap / span))) * half, y: y)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 6.5, y: c.y - 6.5, width: 13, height: 13)), with: .color(Theme.card))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(Color(hex: 0x8CC2FF)))
        }
        .frame(height: 18)
        .accessibilityHidden(true)
    }
}

private struct ClubsCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let prog: Program
    let clubs: [ClubTotals]

    /// Round tick values inside lo...hi, about four or five of them.
    static func ticks(_ lo: Double, _ hi: Double) -> [Double] {
        let raw = max(hi - lo, 1) / 4
        let mag = pow(10, floor(log10(raw)))
        let step = [1, 2, 2.5, 5, 10].map { $0 * mag }.first { $0 >= raw } ?? 10 * mag
        var out: [Double] = []
        var t = (lo / step).rounded(.up) * step
        while t <= hi + 1e-9 { out.append(abs(t) < 1e-9 ? 0 : t); t += step }
        return out
    }

    var body: some View {
        let rows = clubs.compactMap { c in prog.estimate(club: c).map { (c.club, $0) } }.sorted { $0.1.diff > $1.1.diff }
        let lo = min(0, rows.map(\.1.lo).min() ?? 0), hi = max(0, rows.map(\.1.hi).max() ?? 1)
        let ticks = Self.ticks(lo, hi)
        let least = 28 * scale, axisH = 24 * scale, inset: CGFloat = 24
        let site = model.vertical.site
        Tile {
            Caption("Gain per \(prog.person), \(site) by \(site)")
            Text("Each \(site) has fewer \(prog.people), so its likely range is wider. What matters is that they lean the same way.")
                .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            GeometryReader { geo in
                // The rows share whatever height the card is given.
                let rowH = max(least, (geo.size.height - axisH) / CGFloat(max(rows.count, 1)))
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(rows, id: \.0) { name, _ in
                            Text(name).textStyle(.label).foregroundStyle(Theme.text).lineLimit(1).frame(height: rowH, alignment: .leading)
                        }
                    }
                    .fixedSize()
                    Canvas { ctx, size in
                        let w = size.width - 2 * inset
                        func x(_ v: Double) -> CGFloat { inset + CGFloat((v - lo) / (hi - lo)) * w }
                        let plotH = CGFloat(rows.count) * rowH
                        for t in ticks where t != 0 {
                            var g = Path(); g.move(to: CGPoint(x: x(t), y: 0)); g.addLine(to: CGPoint(x: x(t), y: plotH))
                            ctx.stroke(g, with: .color(Color.fg.opacity(0.055)), lineWidth: 1)
                        }
                        var zero = Path(); zero.move(to: CGPoint(x: x(0), y: 0)); zero.addLine(to: CGPoint(x: x(0), y: plotH))
                        ctx.stroke(zero, with: .color(Color.fg.opacity(0.42)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        for (k, row) in rows.enumerated() {
                            let y = (CGFloat(k) + 0.5) * rowH
                            let a = x(row.1.lo), b = x(row.1.hi)
                            // The likely range: a soft band with a hairline round it.
                            let band = Path(roundedRect: CGRect(x: a, y: y - 3.5, width: max(b - a, 1), height: 7), cornerRadius: 3.5)
                            // Blue for a location leaning up, coral for one leaning down: the band in the same ink.
                            let tone = row.1.diff < 0 ? Theme.negative : Color(hex: 0x8CC2FF)
                            let ink = row.1.diff < 0 ? Theme.negative : ChartInk.color(0)
                            ctx.fill(band, with: .color(ink.opacity(0.16)))
                            ctx.stroke(band, with: .color(ink.opacity(0.38)), lineWidth: 1)
                            let c = CGPoint(x: x(row.1.diff), y: y)
                            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 6.5, y: c.y - 6.5, width: 13, height: 13)), with: .color(Theme.card))
                            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(tone))
                        }
                        for t in ticks {
                            var tick = Path(); tick.move(to: CGPoint(x: x(t), y: plotH)); tick.addLine(to: CGPoint(x: x(t), y: plotH + 4))
                            ctx.stroke(tick, with: .color(Color.fg.opacity(0.28)), lineWidth: 1)
                            ctx.draw(Text(Format.usdSigned(t)).font(.ig(TextStyle.small.size * scale)).foregroundColor(Theme.muted),
                                     at: CGPoint(x: x(t), y: plotH + 7), anchor: .top)
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel(rows.map { "\($0.0): \(Format.usdSigned($0.1.diff, 2)) per \(prog.person), likely between \(Format.usdSigned($0.1.lo, 2)) and \(Format.usdSigned($0.1.hi, 2))" }.joined(separator: ". "))
                    VStack(alignment: .trailing, spacing: 0) {
                        ForEach(rows, id: \.0) { _, est in
                            Text(Format.usdSigned(est.diff, 2)).textStyle(.label).monospacedDigit()
                                .foregroundStyle(est.diff < 0 ? Theme.negative : Theme.text)
                                .lineLimit(1).frame(height: rowH, alignment: .trailing)
                        }
                    }
                    .fixedSize()
                    .accessibilityHidden(true)
                }
            }
            .frame(minHeight: CGFloat(rows.count) * least + axisH, idealHeight: CGFloat(rows.count) * least + axisH, maxHeight: .infinity)
            .padding(.top, 14)
        }
    }
}

// MARK: History

private struct HistoryCard: View {
    let ws: Workspace
    let prog: Program
    var index: String? = nil

    var body: some View {
        let entries = ws.changes(prog).sorted { $0.at > $1.at }
        Tile {
            Bento(weights: [1, 2.4], spacing: 32, stackBelow: 620) {
                VStack(alignment: .leading, spacing: 0) {
                    Caption("History", index: index)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Numeral("\(entries.count)", style: .bigMetric, rigid: true)
                        Text(entries.count == 1 ? "entry" : "entries").textStyle(.label).foregroundStyle(Theme.muted)
                    }
                    .padding(.top, 6)
                    Text("Every decision about this program, newest first. Changes made here are also in the audit trail.")
                        .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
                // The newest entry has a white dot; the rest are dim.
                Rail(entries: entries.enumerated().map { i, c in
                    Rail.Entry(when: Format.when(c.at, now: .now), text: c.what.inPlainWords, detail: c.who, tone: i == 0 ? Theme.text : nil)
                })
            }
        }
    }
}
