import SwiftUI
import Charts
import IgnitrisCore

// Programs, in the plain look. One program at a time: the programs are tabs under the title, and the chosen one
// reads from top to bottom as a sum that can be followed. What it has earned; the two groups side by side, line by
// line, down to the two sums that make the gain; how the figure has held up day by day; where it stands; what was
// given. Under that, the limits it works within, the checks behind the result and everything decided about it.

struct ProgramsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace

    var body: some View {
        // The reader has no smallest size of its own, so nothing on the page can set the window's.
        GeometryReader { geo in
            let inner = max(min(geo.size.width, PageSize.widest) - PageSize.side * 2, 280)
            Page {
                if let prog = ws.programs[model.programID] ?? ws.snapshot.programs.first {
                    // A new gym or a new program starts with clean settings: nothing typed for the last one stays.
                    ProgramDetail(ws: ws, prog: prog, inner: inner)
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
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let prog: Program
    /// The width of the page between its margins.
    let inner: CGFloat
    /// True while the settings have changes that are not saved. Saving is then the one thing to do next.
    @State private var unsaved = false

    var body: some View {
        let e = ws.estimate(prog)
        // The same three columns as Overview, all the way down the page: the wide part of each block takes two of
        // them and what stands beside it the third.
        let wide = inner >= 860 * min(scale, 1.3)
        let gap: CGFloat = inner >= 1040 ? 64 : 44
        let grid = PageGrid(wide: wide, gap: gap, column: max((inner - gap * 2) / 3, 300 * min(scale, 1.2)))
        VStack(alignment: .leading, spacing: 0) {
            ProgramHeading(ws: ws, prog: prog)
            ProgramTabs(ws: ws, current: prog.id).padding(.top, 12)
            Text("\(prog.who). Ignitris \(e != nil ? "picks" : "would pick") the offer \(prog.decides.lowerFirst).")
                .ov(14).foregroundStyle(Ov.text2).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 860 * min(scale, 1.25), alignment: .leading)
                .padding(.top, 20)
            ProgramStats(ws: ws, prog: prog, e: e, columns: inner >= 700 * min(scale, 1.3) ? 3 : 1, gap: wide ? gap : 36).padding(.top, 24)
            PlainRule().padding(.top, 28)
            Split(grid: grid) { sums(e) } right: { side(e) }
                .padding(.top, 28)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 20)
        .railMark("Result")

        if e != nil, prog.daily?.isEmpty == false {
            part { ActivityBlock(ws: ws, prog: prog, e: e, grid: grid) }.railMark("Activity")
        }
        part { SettingsCard(ws: ws, prog: prog, e: e, grid: grid) { unsaved = $0 } }.railMark("Settings")
        if e != nil, TrustSection.has(prog) { part { TrustSection(ws: ws, prog: prog, grid: grid) }.railMark("Checks") }
        part { HistoryCard(ws: ws, prog: prog) }.railMark("History")
    }

    /// A part of the page under the first: a hairline above it, and the same air round it as the parts higher up.
    private func part<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PlainRule()
            content().padding(.top, 28)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 20)
    }

    /// The wide column: the gain as sums and as a line. A draft has nothing measured, so its offers stand here.
    @ViewBuilder private func sums(_ e: Estimate?) -> some View {
        if let e {
            VStack(alignment: .leading, spacing: 36) {
                GainTable(ws: ws, prog: prog, e: e)
                GainLine(ws: ws, prog: prog, e: e)
                if prog.counted == nil { OffersTable(ws: ws, prog: prog) }
            }
        } else {
            OffersTable(ws: ws, prog: prog)
        }
    }

    /// The narrow column: the stage and its next step, and what Ignitris gave.
    @ViewBuilder private func side(_ e: Estimate?) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            StageBlock(ws: ws, prog: prog, stepsBack: unsaved)
            if e != nil, prog.counted != nil {
                PlainRule()
                OffersGiven(ws: ws, prog: prog)
            }
        }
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

/// The page's columns: three, with the same gap between them all the way down.
struct PageGrid {
    /// False on a narrow page, where the two sides of a split stand one above the other.
    let wide: Bool
    let gap: CGFloat
    /// The width of one column.
    let column: CGFloat
}

/// The page's one split: the wide part of a block across two columns and what stands beside it in the third. On
/// a narrow page the second goes under the first, with a hairline between.
struct Split<Left: View, Right: View>: View {
    let grid: PageGrid
    @ViewBuilder var left: Left
    @ViewBuilder var right: Right
    var body: some View {
        if grid.wide {
            HStack(alignment: .top, spacing: grid.gap) {
                left.frame(maxWidth: .infinity, alignment: .topLeading)
                right.frame(width: grid.column, alignment: .topLeading)
            }
        } else {
            VStack(alignment: .leading, spacing: 28) {
                left
                PlainRule()
                right
            }
        }
    }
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

/// A block of a page. It was a card once: now it has no box, and space and hairlines set it apart.
struct Tile<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The name of a block: small and semibold, as every block's title is. A block inside another block's part of the
/// page is `minor`, a step lighter.
struct Caption: View {
    let title: String
    var minor = false
    init(_ title: String, minor: Bool = false) { self.title = title; self.minor = minor }
    var body: some View {
        Text(title).ov(14, minor ? .medium : .semibold).foregroundStyle(Ov.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1) }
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

private extension String {
    /// Notes and older entries in a gym's data still use earlier words for a few things. They are shown in the
    /// words the rest of the app uses.
    var inPlainWords: String {
        var s = self
        for (old, new) in [("Result clear: the 95% range", "Result proven: the whole likely range"),
                           ("The current offer", "Your usual offer"), ("the current offer", "your usual offer"),
                           ("The current ", "Today’s "), ("the current rule", "your usual offer"),
                           ("today’s rule", "your usual offer"), ("today's rule", "your usual offer"),
                           ("control group", "comparison group"), ("95% range", "likely range"),
                           ("within noise", "too close to call"), ("manager's approval", "manager’s yes"),
                           ("manager’s approval", "manager’s yes"),
                           // Notes written before the comparison group's offer was called the usual one.
                           ("Today\u{2019}s offer", "Your usual offer"), ("today\u{2019}s offer", "your usual offer"),
                           ("Today's offer", "Your usual offer"), ("today's offer", "your usual offer"),
                           // The same thing has one name everywhere, and the trade's words give way to plain ones.
                           ("for gain per", "for the extra per"), ("Back-tested on", "Tested first on"),
                           ("as a signal", "as something Ignitris looks at"),
                           ("matched across systems", "matched between your systems")] {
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

// MARK: Title, tabs and the three numbers

/// The page is named for what it holds, with how long the chosen program has run at the far end of the line.
private struct ProgramHeading: View {
    let ws: Workspace
    let prog: Program

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                title
                Spacer(minLength: 16)
                period
            }
            VStack(alignment: .leading, spacing: 6) {
                title
                period
            }
        }
    }

    private var title: some View {
        Text("Programs").textStyle(.pageTitle).foregroundStyle(Ov.text).lineLimit(1).fixedSize()
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var period: some View {
        if let start = ws.start(prog) {
            Text("\(Format.day(start)) \u{2013} \(Format.day(ws.asOf)) · \(Format.plural(ws.pilotDays(prog), "day", "days")) running")
                .ov(13).foregroundStyle(Ov.text3).lineLimit(1).fixedSize()
        }
    }
}

/// The programs as plain tabs on one hairline: each a name and the word for its stage. The open one is blue with
/// a blue line under it.
private struct ProgramTabs: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let current: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 28) { tabs }.fixedSize()
            // No room for one row: the tabs wrap.
            ChipFlow(spacing: 20) { tabs }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottom) { PlainRule() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Programs")
    }

    @ViewBuilder private var tabs: some View {
        ForEach(ws.snapshot.programs) { p in
            ProgramTab(name: p.name, stage: ws.stage(p), on: p.id == current) { model.programID = p.id }
        }
    }
}

private struct ProgramTab: View {
    @Environment(\.textScale) private var scale
    let name: String
    let stage: Stage
    let on: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(name).ov(14, .medium).foregroundStyle(on ? Ov.link : hover ? Ov.text : Ov.text2)
                PlainBadge(stage.label, tone: BadgeTone.stage(stage))
            }
            .lineLimit(1)
            .fixedSize()
            .frame(height: 40 * min(scale, 1.2))
            .overlay(alignment: .bottom) {
                Rectangle().fill(on ? Ov.accent : hover ? Ov.strong : Color.clear).frame(height: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("\(name): \(stage.label.lowerFirst)")
        .accessibilityLabel("\(name), \(stage.label)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The three numbers the program stands on, each with a line saying how sure it is or what it is made of. A draft
/// has nothing measured: its three are when it would start, who it would reach and how they would be split.
private struct ProgramStats: View {
    let ws: Workspace
    let prog: Program
    let e: Estimate?
    var columns = 3
    var gap: CGFloat = 64

    private struct Stat {
        let label: String
        let value: String
        /// A figure that is not proven yet is written in grey, so it never passes for one that is.
        var quiet = false
        var lines: [Text] = []
    }

    private var stats: [Stat] {
        let s = ws.settings(prog)
        guard let e else {
            let kept = (prog.volume * s.control / 100).rounded()
            return [
                Stat(label: prog.isPerSend ? "First email, if you approve" : "First day, if you approve", value: Format.day(ws.nextSend),
                     lines: [Text("Nothing has gone out yet.")]),
                Stat(label: "\(prog.people.upperFirst) \(prog.volumePhrase)", value: Format.int(prog.volume),
                     lines: [Text("Everyone Ignitris would look at.")]),
                Stat(label: "For Ignitris to decide", value: Format.int(prog.volume - kept),
                     lines: [Text("The other \(Format.int(kept)) keep your usual offer, picked at random, to compare.")]),
            ]
        }
        let proven = e.isClear
        let fee: Text = proven
            ? Text("Ignitris fee so far: ") + Text(Format.usd(e.fee(share: ws.meta.feeShare))).fontWeight(.semibold).foregroundStyle(Ov.text)
                + Text(", \(Format.pct(ws.meta.feeShare, 0)) of the low end.")
            : Text("No fee: nothing is owed until the gain is proven.")
        return [
            Stat(label: "Extra money so far", value: Format.usd(e.total), quiet: !proven,
                 lines: [Text("Likely between \(Format.usd(e.lo * e.nt)) and \(Format.usd(e.hi * e.nt)).".keepAmountsTogether), fee]),
            Stat(label: "Extra per \(prog.person)", value: Format.usdSigned(e.diff, 2), quiet: !proven,
                 lines: [Text("Likely between \(Format.usd(e.lo, 2)) and \(Format.usd(e.hi, 2)).".keepAmountsTogether)]
                    + (proven ? [] : [Text("Not proven until the low end is above $0.")])),
            Stat(label: "\(prog.people.upperFirst) Ignitris decided for", value: Format.int(e.nt),
                 lines: [Text("Another \(Format.int(e.nc)) kept your usual offer, to compare.")]),
        ]
    }

    var body: some View {
        let all = stats
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .topLeading), count: max(1, min(columns, all.count))),
                  alignment: .leading, spacing: 24) {
            ForEach(Array(all.enumerated()), id: \.offset) { _, s in
                VStack(alignment: .leading, spacing: 0) {
                    Text(s.label).ov(14, .semibold).foregroundStyle(Ov.text).lineLimit(1)
                    Text(s.value).ov(26).foregroundStyle(s.quiet ? Ov.text3 : Ov.text).lineLimit(1).fixedSize()
                        .padding(.top, 8)
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(s.lines.enumerated()), id: \.offset) { _, line in
                            line.ov(13).foregroundStyle(Ov.text3).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: The gain as sums

/// The two groups side by side, line by line, and under them the two sums that make the gain: what one person is
/// worth with Ignitris less what they are worth on the usual offer, and that times the people Ignitris decided for.
private struct GainTable: View {
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let prog: Program
    let e: Estimate

    var body: some View {
        let a = e.ignitris, b = e.control
        let col = 132 * min(scale, 1.2)
        VStack(alignment: .leading, spacing: 0) {
            Text("Where the extra money comes from").ov(14, .semibold).foregroundStyle(Ov.text)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 16) {
                Spacer(minLength: 0)
                Text("With Ignitris").frame(width: col, alignment: .trailing)
                Text("Your usual offer").frame(width: col, alignment: .trailing)
            }
            .ov(13).foregroundStyle(Ov.text3).lineLimit(1)
            .padding(.top, 14).padding(.bottom, 9)
            .accessibilityHidden(true)
            row(prog.people.upperFirst, Format.int(e.nt), Format.int(e.nc), col)
            row(prog.success, Format.pct(a.rate), Format.pct(b.rate), col)
            row("Given away per \(prog.successNoun)", Format.usd(a.givenPerSuccess, 2), Format.usd(b.givenPerSuccess, 2), col)
            row("Worth per \(prog.person), after what was given away", Format.usd(a.mean, 2), Format.usd(b.mean, 2), col,
                working: "\(prog.success) × (\(Format.usd(ws.settings(prog).value)) \u{2212} given away)")
            sum("Extra per \(prog.person)", "\(Format.usd(a.mean, 2)) \u{2212} \(Format.usd(b.mean, 2)) =", Format.usdSigned(e.diff, 2))
            sum("Extra money so far", "\(Format.usd(e.diff, 2)) × \(Format.int(e.nt)) \(prog.people) =", Format.usd(e.total))
            Text(note).ov(13).foregroundStyle(Ov.text3).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
    }

    /// One line of the table. `working` says in grey how the line comes from the ones above it.
    private func row(_ label: String, _ a: String, _ b: String, _ col: CGFloat, working: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).foregroundStyle(Ov.text2).fixedSize(horizontal: false, vertical: true)
                if let working {
                    Text(working).ov(13).foregroundStyle(Ov.text3).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(a).foregroundStyle(Ov.text).lineLimit(1).frame(width: col, alignment: .trailing)
            Text(b).foregroundStyle(Ov.text).lineLimit(1).frame(width: col, alignment: .trailing)
        }
        .ov(14)
        .padding(.vertical, 9)
        .overlay(alignment: .top) { PlainRule() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(a) with Ignitris, \(b) on your usual offer")
    }

    /// A line of the sum: its name, the working in grey and the answer in black.
    private func sum(_ label: String, _ working: String, _ answer: String) -> some View {
        let name = Text(label).ov(14, .semibold).foregroundStyle(Ov.text)
        let figures = (Text(working + " ").foregroundStyle(Ov.text3) + Text(answer).fontWeight(.semibold).foregroundStyle(Ov.text))
            .ov(14).lineLimit(1).fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                name.lineLimit(1).fixedSize()
                Spacer(minLength: 12)
                figures
            }
            VStack(alignment: .leading, spacing: 3) {
                name
                figures
            }
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { PlainRule() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(working) \(answer)")
    }

    /// What a success is worth, who is not counted yet, and why a line can be a few dollars off.
    private var note: String {
        let s = ws.settings(prog)
        let out = (prog.mix?.ignitris.reduce(0, +) ?? e.nt) + (prog.mix?.control.reduce(0, +) ?? e.nc)
        let waiting = max(0, out - e.nt - e.nc)
        let why = prog.valueNote.hasSuffix(".") ? prog.valueNote : prog.valueNote + "."
        var parts = ["\(prog.worthLabel) \(Format.usd(s.value)) to you. \(why)"]
        if waiting > 0 {
            parts.append("\(Format.int(waiting)) newer \(waiting == 1 ? "\(prog.person) is" : "\(prog.people) are") still inside their \(prog.mature ?? 14) days and not counted yet.")
        }
        parts.append("Cents are rounded, so a line can be a few dollars off.")
        return parts.joined(separator: " ").keepAmountsTogether
    }
}

/// How the gain per person has stood each morning: one plain line against zero, which is the usual offer.
private struct GainLine: View {
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let prog: Program
    let e: Estimate

    var body: some View {
        let series = ws.series(prog)
        let dates = series.map(\.date)
        let since = ws.clearSince(prog)
        let mark: PlainLineChart.Mark? = since.flatMap { d in
            dates.firstIndex { $0 >= d }.map { PlainLineChart.Mark(at: $0, label: "Proven since \(Format.day(d))") }
        }
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    title
                    Spacer(minLength: 12)
                    zero
                }
                VStack(alignment: .leading, spacing: 3) {
                    title
                    zero
                }
            }
            if series.count > 1 {
                PlainLineChart(values: series.map(\.estimate.diff), dates: dates,
                               scaleLabel: { Format.usdSigned($0) },
                               readout: { k in
                                   let p = series[k].estimate
                                   return [("Extra per \(prog.person)", Format.usdSigned(p.diff, 2), Ov.accent),
                                           ("Likely", "\(Format.usdSigned(p.lo, 2)) to \(Format.usdSigned(p.hi, 2))", nil),
                                           ("\(prog.people.upperFirst) counted", Format.int(p.nt + p.nc), nil)]
                               },
                               endLabel: Format.usdSigned(e.diff, 2), mark: mark,
                               leftCaption: dates.first.map { "\(Format.day($0)) · first \(prog.people) counted" } ?? "",
                               rightCaption: dates.last.map(Format.day) ?? "",
                               spoken: "Extra per \(prog.person) over time, now \(Format.usdSigned(e.diff, 2))")
                    .frame(height: 196 * min(scale, 1.2))
                    .padding(.top, 16)
                // A line above $0 is not proof on its own: say so while the range still reaches below it.
                if since == nil, e.lo < 0, e.hi > 0 {
                    Text("Not proven yet: the likely range, \(Format.usdSigned(e.lo, 2)) to \(Format.usdSigned(e.hi, 2)), still reaches below $0.".keepAmountsTogether)
                        .ov(13).foregroundStyle(Ov.text3).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                }
            } else {
                Text("The line starts once there are two mornings of counted results.")
                    .ov(13).foregroundStyle(Ov.text3).padding(.top, 10)
            }
        }
    }

    private var title: some View {
        Text("Extra per \(prog.person) so far").ov(14, .semibold).foregroundStyle(Ov.text).lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }

    private var zero: some View {
        Text("$0 is the same as your usual offer").ov(13).foregroundStyle(Ov.text3).lineLimit(1)
    }
}

// MARK: Stage

/// Draft, Pilot, Proven, Always on as four dots on one line: blue as far as the program has come, open after.
private struct StageLine: View {
    @Environment(\.textScale) private var scale
    let stage: Stage

    var body: some View {
        let all = Stage.allCases
        let s = min(scale, 1.2)
        GeometryReader { geo in
            let w = geo.size.width
            let x0: CGFloat = 5, x1 = w - 5
            // Where each stage's dot stands along the line.
            let xs = all.indices.map { x0 + (x1 - x0) * CGFloat($0) / CGFloat(max(all.count - 1, 1)) }
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    let y: CGFloat = 6
                    var rest = Path(); rest.move(to: CGPoint(x: xs[stage.step], y: y)); rest.addLine(to: CGPoint(x: x1, y: y))
                    ctx.stroke(rest, with: .color(Ov.strong), lineWidth: 2)
                    var done = Path(); done.move(to: CGPoint(x: x0, y: y)); done.addLine(to: CGPoint(x: xs[stage.step], y: y))
                    ctx.stroke(done, with: .color(Ov.accent), lineWidth: 2)
                    for i in all.indices {
                        let r: CGFloat = i == stage.step ? 5 : 4
                        let dot = Path(ellipseIn: CGRect(x: xs[i] - r, y: y - r, width: r * 2, height: r * 2))
                        if i <= stage.step {
                            ctx.fill(dot, with: .color(Ov.accent))
                        } else {
                            ctx.fill(dot, with: .color(Ov.page))
                            ctx.stroke(dot, with: .color(Ov.strong), lineWidth: 1.5)
                        }
                    }
                }
                .frame(height: 12)
                ForEach(Array(all.enumerated()), id: \.offset) { i, st in
                    Text(st.label).ov(13, st == stage ? .semibold : .regular).foregroundStyle(st == stage ? Ov.text : Ov.text3)
                        .lineLimit(1).fixedSize()
                        // Each name under its own dot; the first and last stay inside the line's ends.
                        .alignmentGuide(.leading) { d in -min(max(0, xs[i] - d.width / 2), w - d.width) }
                        .alignmentGuide(.top) { _ in -(22 * s) }
                }
            }
        }
        .frame(height: 42 * s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stage: \(stage.label)")
    }
}

/// Where the program stands, in a sentence, and the one step that can be taken next with what it would change.
private struct StageBlock: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let prog: Program
    /// While settings have unsaved changes, saving them is the one thing to do next, so this button steps back.
    var stepsBack = false
    @State private var confirming: Stage?

    var body: some View {
        let stage = ws.stage(prog)
        VStack(alignment: .leading, spacing: 0) {
            Text("Stage").ov(14, .semibold).foregroundStyle(Ov.text)
                .accessibilityAddTraits(.isHeader)
            StageLine(stage: stage).padding(.top, 18)
            Text(status(stage).keepAmountsTogether).ov(13).foregroundStyle(Ov.text3).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            if let next = nextStep(stage) {
                Button(next.label) { confirming = next.to }
                    .buttonStyle(OvButtonStyle(primary: !stepsBack))
                    .padding(.top, 14)
                Text(after(next.to).keepAmountsTogether).ov(13).foregroundStyle(Ov.text3).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), titleVisibility: .visible) {
            if let to = confirming {
                Button(confirmButton(to)) { model.setStage(prog, to: to); confirming = nil }
                Button("Cancel", role: .cancel) { confirming = nil }
            }
        } message: {
            Text(confirmMessage.keepAmountsTogether)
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

    /// Where it stands and why, in a sentence or two.
    private func status(_ s: Stage) -> String {
        let e = ws.estimate(prog)
        if e?.isClear == true || ws.clearSince(prog) != nil {
            var out = ws.clearSince(prog).map { "Proven since \(Format.day($0))." } ?? "The result is proven."
            if let e, e.isClear {
                out += " Even the low end of the likely range, \(Format.usdSigned(e.lo, 2)) a \(prog.person), beats your usual offer."
            }
            if s == .always { out += " A random few stay on your usual offer, so it stays measured." }
            return out
        }
        if s == .draft { return "Nothing has gone out yet. Until it does, every figure for this program is a projection." }
        switch ws.likelyClear(prog) {
        case let .date(d, days)?:
            let left = days - ws.pilotDays(prog)
            let by = Format.dayMaybeYear(d, now: ws.asOf)
            return left > 0 ? "Not proven yet. Likely to be proven by \(by), \(Self.more(left))."
                            : "Not proven yet. It was likely to be proven by \(by) and is taking longer."
        case let .sends(n)?: return "Not proven yet. Likely to be proven after \(Format.plural(n, "email", "emails"))."
        case nil: return "Not proven yet, and not expected to be at these settings."
        }
    }

    /// What the next step would change, said before it is taken.
    private func after(_ to: Stage) -> String {
        let s = ws.settings(prog)
        let now = Format.pct(1 - s.control / 100, 0)
        switch to {
        case .pilot:
            return "Ignitris then decides offers for \(now) of \(prog.people)\(prog.isPerSend ? ", starting with the email on \(Format.day(ws.nextSend))" : ""). The rest keep your usual offer to compare."
        case .proven: return "Marking it proven doesn’t change any offers."
        case .always:
            return "Ignitris then decides for 90% of \(prog.people)\(now == "90%" ? "" : ", not \(now)"). The rest keep your usual offer to compare."
        case .draft: return ""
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
        case .pilot: return "Ignitris will decide offers for \(Format.pct(1 - s.control / 100, 0)) of \(prog.people)\(prog.isPerSend ? ", starting with the email on \(Format.day(ws.nextSend))" : ""). The rest stay on your usual offer so the result can be measured. Offers over \(Format.usd(s.approval)) still need a manager’s yes."
        case .proven: return "The whole likely range for gain per \(prog.person) is above zero. Marking it proven doesn’t change any offers."
        case .always: return "Ignitris will decide for 90% of \(prog.people). 10% stay on your usual offer so the result stays measured and you’d see it if it stopped working. You can change this in the settings below."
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

// MARK: Numbers for the report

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
                             detail: "Your usual offer \(Format.usd(e.control.givenPerSuccess, 2)) · \(Format.pct(abs(1 - ratio), 0)) \(ratio <= 1 ? "less" : "more")",
                             tone: Theme.butter, icon: "gift", floor: true) {
            TileSpark(values: run.map(\.ignitris.givenPerSuccess), color: Theme.butter)
        }
        let rate = StatTile(label: prog.success, value: Format.pct(e.ignitris.rate),
                            detail: "Your usual offer \(Format.pct(e.control.rate)) · \(gap.withinNoise ? "too close to call" : shownPoints(e.ignitris.rate, e.control.rate))",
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

/// The small grey words that mark an offer: the one everyone gets today, one that waits for a person's yes, one
/// the settings do not allow.
private func offerMarks(_ prog: Program, _ k: Int, _ s: PolicySettings) -> [String] {
    var out: [String] = []
    if k == prog.current { out.append("your usual offer") }
    if k > s.maxRung { out.append("not allowed") }
    else if prog.rungs[k].cost > s.approval { out.append("needs your OK") }
    return out
}

/// What Ignitris gave, offer by offer: the share of people who got it, how many that is, what it costs and how
/// many of them it worked for. The bar is filled to the share written beside it.
private struct OffersGiven: View {
    let ws: Workspace
    let prog: Program

    var body: some View {
        let s = ws.settings(prog)
        let stats = prog.counted ?? []
        let people = stats.map { $0.first ?? 0 }
        let won = stats.map { $0.count > 1 ? $0[1] : 0 }
        let shares = wholeShares(people)
        // The offer that costs nothing goes to the people likeliest to say yes anyway, so its row shows the highest
        // share. Without a word on why, the list reads as if offers put people off.
        let rates = people.indices.map { people[$0] > 0 ? won[$0] / people[$0] : 0 }
        let free = prog.rungs.indices.first { $0 < people.count && prog.rungs[$0].cost <= 0 && people[$0] > 0 }
        let freeLeads = free.map { f in rates.indices.allSatisfy { $0 == f || people[$0] <= 0 || rates[f] > rates[$0] } } ?? false
        let why = freeLeads ? " The people likeliest to say yes anyway get \(prog.rungs[free ?? 0].label.lowerFirst), which is why that row has the highest share who \(prog.successVerb)." : ""
        VStack(alignment: .leading, spacing: 0) {
            Text("Offers Ignitris gave").ov(14, .semibold).foregroundStyle(Ov.text)
                .accessibilityAddTraits(.isHeader)
            Text("Your usual offer gives everyone the same thing. Ignitris gives each person the offer worth the most after its cost.\(why)")
                .ov(13).foregroundStyle(Ov.text3).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                    if k < people.count {
                        let detail = "\(Format.int(people[k])) \(people[k] == 1 ? prog.person : prog.people) · \(r.cost > 0 ? "costs you \(Format.price(r.cost))" : "costs nothing") · "
                            + (people[k] > 0 ? "\(Format.pct(won[k] / people[k], 0)) \(prog.successVerb)" : "no result yet")
                        let marks = offerMarks(prog, k, s)
                        let share = Text("\(shares[k])%").ov(14).monospacedDigit().foregroundStyle(Ov.text).lineLimit(1).fixedSize()
                        VStack(alignment: .leading, spacing: 0) {
                            // The marks sit beside the offer's name, or under it where the column is too narrow.
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(r.label).ov(14).foregroundStyle(Ov.text).lineLimit(1).fixedSize()
                                    ForEach(marks, id: \.self) { PlainBadge($0) }
                                    Spacer(minLength: 8)
                                    share
                                }
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                                        Text(r.label).ov(14).foregroundStyle(Ov.text).fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 8)
                                        share
                                    }
                                    if !marks.isEmpty { HStack(spacing: 6) { ForEach(marks, id: \.self) { PlainBadge($0) } } }
                                }
                            }
                            Text(detail).ov(13).foregroundStyle(Ov.text3).fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 3)
                            PlainShareBar(share: Double(shares[k]) / 100).padding(.top, 9)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(r.label): \(shares[k])%, \(detail)\(marks.isEmpty ? "" : ", " + marks.joined(separator: ", "))")
                    }
                }
            }
            .padding(.top, 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The offers themselves and what each costs the gym, for a program where nobody has been given one yet.
private struct OffersTable: View {
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let prog: Program

    var body: some View {
        let s = ws.settings(prog)
        let col = 96 * min(scale, 1.2)
        VStack(alignment: .leading, spacing: 0) {
            Text("Offers Ignitris would choose from").ov(14, .semibold).foregroundStyle(Ov.text)
                .accessibilityAddTraits(.isHeader)
            Text("Your usual offer gives everyone the same thing. Ignitris would give each person the offer worth the most after its cost.")
                .ov(13).foregroundStyle(Ov.text3).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            HStack(spacing: 16) {
                Text("Offer").frame(maxWidth: .infinity, alignment: .leading)
                Text("Costs you").frame(width: col, alignment: .trailing)
            }
            .ov(13).foregroundStyle(Ov.text3).lineLimit(1)
            .padding(.top, 16).padding(.bottom, 9)
            .accessibilityHidden(true)
            ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                let marks = offerMarks(prog, k, s)
                let off = k > s.maxRung
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(r.label).ov(14).foregroundStyle(off ? Ov.text3 : Ov.text).fixedSize(horizontal: false, vertical: true)
                            ForEach(marks, id: \.self) { PlainBadge($0) }
                        }
                        Text(r.note.inPlainWords.keepAmountsTogether).ov(13).foregroundStyle(Ov.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(r.cost > 0 ? Format.price(r.cost) : "Nothing").ov(14).foregroundStyle(off ? Ov.text3 : Ov.text)
                        .lineLimit(1).frame(width: col, alignment: .trailing)
                }
                .padding(.vertical, 11)
                .overlay(alignment: .top) { PlainRule() }
                .accessibilityElement(children: .combine)
            }
            PlainRule()
            Text("What each offer is projected to do is worked out in the settings below.")
                .ov(13).foregroundStyle(Ov.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Settings and projection

private struct SettingsCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.roomy) private var roomy
    let ws: Workspace
    let prog: Program
    let e: Estimate?
    let grid: PageGrid
    /// Told whenever the form starts or stops having changes that are not saved.
    var onUnsaved: (Bool) -> Void = { _ in }
    @State private var draft: PolicySettings?

    var body: some View {
        let saved = ws.settings(prog)
        let current = draft ?? saved
        let unsaved = draft != nil && draft != saved
        let binding = Binding<PolicySettings>(get: { draft ?? saved }, set: { draft = $0 })
        Split(grid: grid) {
            VStack(alignment: .leading, spacing: 0) {
                Caption("Settings")
                Text("Change a setting and the projection updates straight away. Nothing changes for real until you save.")
                    .ov(13).foregroundStyle(Ov.text3).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4).padding(.bottom, 8)
                SettingsForm(prog: prog, s: binding)
                PlainRule()
                ChipFlow(spacing: 10, lastTrailing: true) {
                    if unsaved {
                        HStack(spacing: 7) {
                            StatusDot(color: Theme.caution, size: 7)
                            Text("Unsaved changes").ov(13).foregroundStyle(Ov.text)
                        }
                        .fixedSize()
                        .padding(.vertical, 8)
                    }
                    HStack(spacing: 8) {
                        Button("Undo Changes") { draft = nil }
                            .buttonStyle(OvButtonStyle(primary: false))
                            .disabled(!unsaved)
                        Button("Save Settings") {
                            if let d = draft { model.saveSettings(prog, d) }
                            draft = nil
                        }
                        .buttonStyle(OvButtonStyle(primary: unsaved))
                        .disabled(!unsaved || !isValid(current))
                    }
                    .fixedSize()
                }
                .padding(.top, 14)
            }
        } right: {
            Projection(ws: ws, prog: prog, s: current, saved: saved, e: e, wide: grid.wide)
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
            field("Kept on your usual offer", note: "The comparison group, picked at random. Between 5% and 50%: without it, nothing can be proven.") {
                ShareStepper(label: "Kept on your usual offer", value: $s.control, range: PolicySettings.controlRange, step: 5)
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

/// A share stepped up and down in fives: a field like the others, with a step each side of the number.
private struct ShareStepper: View {
    @Environment(\.textScale) private var scale
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 5

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        HStack(spacing: 0) {
            StepKey(symbol: "minus", on: value > range.lowerBound, says: "Keep fewer") { value = max(range.lowerBound, value - step) }
            Text("\(Int(value))%").textStyle(.body).foregroundStyle(Theme.text).monospacedDigit()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
            StepKey(symbol: "plus", on: value < range.upperBound, says: "Keep more") { value = min(range.upperBound, value + step) }
        }
        .padding(.horizontal, 3)
        .frame(width: 150 * scale)
        .background(Color(hex: 0x16171A), in: shape)
        .overlay(shape.strokeBorder(Color(hex: 0x37393E), lineWidth: 1))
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
}

/// The minus or plus at one end of a stepped field.
private struct StepKey: View {
    @Environment(\.textScale) private var scale
    let symbol: String
    let on: Bool
    let says: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Glyph(symbol, size: 11 * min(scale, 1.25)).foregroundStyle(Theme.text)
                .frame(width: 30 * min(scale, 1.25), height: 28 * min(scale, 1.25))
                .background(Color.fg.opacity(hover && on ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!on)
        .opacity(on ? 1 : 0.3)
        .onHover { hover = $0 }
        .help(says)
    }
}

/// What the settings are projected to do over the program's next period, worked out from its recent people.
/// Every figure here says it is projected. For a program that is already measured the card never restates a
/// measured figure with the model's own estimate of it: it shows what the next period would bring at the measured
/// gain, and, once a setting is changed, how far each measure is projected to move.
private struct Projection: View {
    @Environment(\.room) private var room
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let ws: Workspace
    let prog: Program
    /// The settings in the form, saved or not.
    let s: PolicySettings
    let saved: PolicySettings
    let e: Estimate?
    /// True when it stands in the page's third column, beside the form.
    let wide: Bool

    var body: some View {
        let sim = Policy.simulate(prog, s)
        let was = Policy.simulate(prog, saved)
        VStack(alignment: .leading, spacing: 0) {
            Caption("Projected with these settings")
            if wide || room < 620 {
                spend(sim).padding(.top, 14)
                PlainRule().padding(.top, 16)
                facts(sim, was)
                PlainRule()
                moves(sim, was).padding(.top, 16)
                foot.padding(.top, 14)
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

    /// The spend as a number, and how much of the budget it is as a thin bar.
    private func spend(_ sim: Simulation) -> some View {
        let share = s.budget > 0 ? sim.totalSpend / s.budget : 0
        let words = s.budget > 0
            ? "\(Format.pct(min(share, 1), 0)) of the \(Format.usd(s.budget)) budget\(sim.budgetBinding ? ". Ignitris is holding offers back to stay under it." : "")"
            : "No budget limit is set"
        return VStack(alignment: .leading, spacing: 0) {
            Text("Projected spend on offers, \(prog.volumeLabel)").ov(13).foregroundStyle(Ov.text3)
                .fixedSize(horizontal: false, vertical: true)
            Text(Format.usd(sim.totalSpend)).ov(26).monospacedDigit().foregroundStyle(Ov.text).lineLimit(1)
                .contentTransition(.numericText(value: sim.totalSpend))
                .padding(.top, 4)
            if s.budget > 0 {
                PlainShareBar(share: min(share, 1), color: sim.budgetBinding ? Ov.waiting : Ov.accent)
                    .animation(reduceMotion || AppModel.isSnapshot ? nil : .easeOut(duration: 0.35), value: share)
                    .padding(.top, 10)
            }
            Text(words.keepAmountsTogether).ov(13).foregroundStyle(Ov.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func facts(_ sim: Simulation, _ was: Simulation) -> some View {
        if let e {
            // Measured already: the next period at the measured gain, moved by whatever the form has changed.
            Fact(label: "\(prog.people.upperFirst) for Ignitris to decide", value: Format.int(sim.decided))
            Hairline()
            Fact(label: "Extra money, projected", value: Format.usdSigned((e.diff + sim.gain - was.gain) * sim.decided))
            Hairline()
            Fact(label: "Approvals needed", value: approvals(sim))
            if !e.isClear && ws.clearSince(prog) == nil {
                Hairline()
                Fact(label: "Likely to be proven", value: provenText(sim))
            }
        } else {
            Fact(label: "Extra per \(prog.person), projected", value: Format.usdSigned(sim.gain, 2))
            Hairline()
            Fact(label: "Extra money, projected", value: Format.usdSigned(sim.totalGain))
            Hairline()
            Fact(label: "\(prog.success), projected", value: Format.pct(sim.successRate))
            Hairline()
            Fact(label: "On your usual offer, projected", value: Format.pct(sim.baseSuccessRate))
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
                Text("Against the saved settings").ov(13).foregroundStyle(Ov.text3)
                Fact(label: "Extra per \(prog.person)", value: moved(Format.usdSigned(sim.gain - was.gain, 2), by: sim.gain - was.gain, small: 0.005))
                    .padding(.top, 4)
                Hairline()
                Fact(label: prog.success, value: moved(Format.pts(sim.successRate - was.successRate), by: sim.successRate - was.successRate, small: 0.0005))
                Hairline()
                // From the two whole-dollar figures as they are shown, so the card adds up.
                Fact(label: "Spend on offers", value: moved(Format.usdSigned(sim.totalSpend.rounded() - was.totalSpend.rounded()),
                                                            by: sim.totalSpend.rounded() - was.totalSpend.rounded(), small: 0.5))
                Hairline().padding(.bottom, 14)
            }
            Text(e != nil ? "Offers going out, projected" : "Offer mix, projected").ov(13).foregroundStyle(Ov.text3).padding(.bottom, 9)
            MixBar(mix: shares, labels: prog.rungs.map(\.label),
                   values: e != nil ? shares.map { about(($0 * sim.decided / step).rounded() * step) } : whole.map { "\($0)%" })
        }
    }

    private var foot: some View {
        Text("Worked out from \(Format.int(Double(prog.population.count))) recent \(prog.people).")
            .ov(13).foregroundStyle(Ov.text3).fixedSize(horizontal: false, vertical: true)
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
    let grid: PageGrid

    /// True when the program has at least one check to show.
    static func has(_ prog: Program) -> Bool {
        prog.calibration?.isEmpty == false || prog.fairness?.isEmpty == false || prog.byClub?.isEmpty == false
    }

    var body: some View {
        let cal = prog.calibration.flatMap { $0.isEmpty ? nil : $0 }
        let fair = prog.fairness.flatMap { $0.isEmpty ? nil : $0 }
        let clubs = prog.byClub.flatMap { $0.isEmpty ? nil : $0 }
        let site = model.vertical.site
        let checks = [cal != nil ? "did the chance Ignitris expected match what happened" : nil,
                      clubs != nil ? "does the result hold \(site) by \(site)" : nil,
                      fair != nil ? "does it treat people of every age the same" : nil].compactMap { $0 }
        if !checks.isEmpty {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Caption("Can you trust it?")
                    Text(lede(checks))
                        .ov(13).foregroundStyle(Ov.text3).fixedSize(horizontal: false, vertical: true)
                }
                // One small check fits beside the locations even on a narrower page; two need the full width.
                let both = cal != nil && fair != nil
                if let clubs, cal != nil || fair != nil, roomy || (!both && room >= 700) {
                    // Two halves: the gap between them is the gap between the second and third tile above.
                    Bento(weights: [1, 1], spacing: grid.gap) {
                        VStack(spacing: 24) {
                            if let cal { CalibrationCard(prog: prog, points: cal) }
                            if cal != nil, fair != nil { PlainRule() }
                            if let fair { FairnessCard(prog: prog, rows: fair).fixedSize(horizontal: false, vertical: cal != nil) }
                        }
                        ClubsCard(prog: prog, clubs: clubs)
                    }
                } else if let clubs, cal != nil || fair != nil {
                    // Less room: the two small checks side by side (or one above the other), the locations below.
                    Bento(spacing: 36, stackBelow: room >= 700 ? 0 : .infinity) {
                        if let cal { CalibrationCard(prog: prog, points: cal) }
                        if let fair { FairnessCard(prog: prog, rows: fair) }
                    }
                    PlainRule()
                    ClubsCard(prog: prog, clubs: clubs)
                } else if let clubs {
                    ClubsCard(prog: prog, clubs: clubs)
                } else {
                    Bento(spacing: 36, stackBelow: room >= 700 ? 0 : .infinity) {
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
            Caption("The chance Ignitris expected, and what happened", minor: true)
            Text("Each ring is a group of \(prog.people) with a similar chance. On the dashed line, what Ignitris expected is exactly what happened.")
                .ov(13).foregroundStyle(Ov.text3).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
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
                            Circle().fill(Ov.page).frame(width: d, height: d)
                                .overlay(Circle().strokeBorder(Ov.accent, lineWidth: 1.6))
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
            .chartXAxisLabel(position: .bottom, alignment: .center) { Text("Chance Ignitris expected (%)").eyebrow().environment(\.textScale, scale) }
            .chartYAxisLabel(position: .top, alignment: .leading) { Text("Share who \(prog.successVerb) (%)").eyebrow().environment(\.textScale, scale) }
            .chartLegend(.hidden)
            .frame(minHeight: 230 * min(scale, 1.3), idealHeight: 230 * min(scale, 1.3), maxHeight: .infinity)
            .padding(.top, 14)
            .accessibilityLabel("Chance expected against what happened, group by group")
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
            Caption("Fairness by age", minor: true)
            Text("Age is never used to decide. It’s kept only for this check, which covers the \(Format.int(people)) \(prog.people) whose age is on file. The middle line is all ages together; each dot is one age group.")
                .ov(13).foregroundStyle(Ov.text3)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            // With room, each row has its dot on a rule; without, the numbers alone. A heading is never broken
            // inside a word.
            ViewThatFits(in: .horizontal) {
                table(gaps: gaps, span: span, strip: true)
                table(gaps: gaps, span: span, strip: false)
            }
            .padding(.top, 14)
        }
    }

    private func word(_ gap: Double) -> String { abs(gap) < 0.05 ? "The same" : points(Format.pts(gap / 100)) }
    /// "+1.2 pts" in whole words.
    private func points(_ s: String) -> String { s.replacingOccurrences(of: "pts", with: "points").replacingOccurrences(of: "pt", with: "point") }

    private func table(gaps: [Double], span: Double, strip: Bool) -> some View {
        let head = "\(prog.successVerb.upperFirst), against all ages"
        // Room for the widest figure, "+1.2 points".
        let figure = 78 * scale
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
                            Text(points(Format.pts(-span / 100, 0))).fixedSize()
                            Spacer(minLength: 4)
                            Text(points(Format.pts(span / 100, 0))).fixedSize()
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
            Caption("Extra per \(prog.person), \(site) by \(site)", minor: true)
            Text(reading(rows.map(\.1)).keepAmountsTogether)
                .ov(13).foregroundStyle(Ov.text3).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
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
                            // One ink for every row. A location under $0 whose range still reaches over it is not a
                            // loss, and a red row would say it was: where each one stands against $0 says enough.
                            ctx.fill(band, with: .color(Ov.accent.opacity(0.14)))
                            ctx.stroke(band, with: .color(Ov.accent.opacity(0.34)), lineWidth: 1)
                            let c = CGPoint(x: x(row.1.diff), y: y)
                            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 6.5, y: c.y - 6.5, width: 13, height: 13)), with: .color(Ov.page))
                            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(Ov.accent))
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
                                .foregroundStyle(Theme.text)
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

private extension ClubsCard {
    /// How to read the rows: how many stand above $0, why each range is wide, and that one under $0 is not a
    /// loss while its range still reaches over it.
    func reading(_ rows: [Estimate]) -> String {
        let site = model.vertical.site, sites = model.vertical.sites
        let above = rows.filter { $0.diff > 0 }.count
        let under = rows.filter { $0.diff < 0 }
        var s = "\(above) of \(rows.count) \(rows.count == 1 ? site : sites) \(above == 1 ? "is" : "are") above $0. One \(site) has far fewer \(prog.people) than all of them together, so its likely range is wide."
        if !under.isEmpty, under.allSatisfy({ $0.hi > 0 }) {
            s += under.count == 1 ? " The one under $0 still reaches over it, so it is not clear yet rather than a loss."
                                  : " The \(under.count) under $0 still reach over it, so they are not clear yet rather than losses."
        }
        return s
    }
}

// MARK: History

private struct HistoryCard: View {
    let ws: Workspace
    let prog: Program

    var body: some View {
        let entries = ws.changes(prog).sorted { $0.at > $1.at }
        VStack(alignment: .leading, spacing: 0) {
            Caption("History")
            Text("Every decision about this program, newest first. The Data page keeps the full record.")
                .ov(13).foregroundStyle(Ov.text3).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            // The newest entry has a dark dot; the rest are dim.
            Rail(entries: entries.enumerated().map { i, c in
                Rail.Entry(when: Format.when(c.at, now: .now), text: c.what.inPlainWords, detail: c.who, tone: i == 0 ? Theme.text : nil)
            })
            .padding(.top, 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
