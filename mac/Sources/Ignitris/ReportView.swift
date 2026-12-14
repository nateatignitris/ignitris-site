import SwiftUI
import Charts
import IgnitrisCore
import IgnitrisStore

/// Results report: two US Letter pages, identical on screen, in PDF and on paper. A side panel holds send/print,
/// page contents and the result at a glance; on narrow windows it collapses to a strip above the pages.
struct ReportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.textScale) private var scale
    let ws: Workspace

    @State private var page = 0
    @State private var tops = PageTops()
    /// User-selected zoom; nil fits pages to the table width.
    @State private var zoomPick: CGFloat? = Desk.snapshotZoom

    var body: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                let pick = Binding(get: { page }, set: { jump(to: $0, with: proxy) })
                Group {
                    if geo.size.width >= Desk.sideBySide(scale) {
                        wide(geo.size, pick)
                    } else {
                        narrow(geo.size, pick)
                    }
                }
                .task {
                    // Snapshot builds only: `--page 2` opens on the second page.
                    guard Desk.snapshotPage > 0, Desk.snapshotPage < ReportPages.count else { return }
                    page = Desk.snapshotPage
                    tops.hold = Date().addingTimeInterval(0.5)
                    proxy.scrollTo(Desk.id(Desk.snapshotPage), anchor: .top)
                }
            }
        }
        // Zero minimums so wrapped text never drives the window's minimum size.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    // MARK: Wide layout

    private func wide(_ size: CGSize, _ pick: Binding<Int>) -> some View {
        let beside = Desk.column(for: size.width, scale)
        let table = size.width - Desk.outer * 2 - Desk.gap - beside
        let fit = Desk.fit(for: table, scale)
        let zoom = max(zoomPick ?? fit, 1)
        return HStack(alignment: .top, spacing: Desk.gap) {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "Report", lede: Desk.lede, eyebrow: "For owners")
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Text("As it prints").eyebrow(Theme.text).fixedSize()
                        ViewThatFits(in: .horizontal) {
                            Text(Desk.paper).eyebrow(Theme.muted).fixedSize()
                            Color.clear.frame(width: 0, height: 0)
                        }
                        Spacer(minLength: 8)
                        ZoomControl(zoom: zoom, fit: fit, pick: $zoomPick)
                        pagePicker(pick)
                    }
                    .padding(.leading, 18).padding(.trailing, 10)
                    .frame(minHeight: 54)
                    Rectangle().fill(Theme.line).frame(height: 1)
                    ZStack {
                        TableGround()
                        ScrollView(zoom > fit + 0.004 ? [.vertical, .horizontal] : .vertical) {
                            pages(zoom: zoom)
                                .padding(.bottom, 40)
                                .frame(minWidth: table)
                        }
                        .scrollContentBackground(.hidden)
                        .coordinateSpace(name: Desk.space)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .panel()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            // The panel scrolls independently of the pages. ViewThatFits picks the richest variant that fits; only if the
            // leanest overflows does it scroll, with a visible scroller.
            ViewThatFits(in: .vertical) {
                // Each variant absorbs leftover height so the column ends level with the pages; the slack is always small and
                // goes to the drawing.
                panel(Fit(drawing: 240, notes: true, grow: 170), pick)
                panel(Fit(drawing: 204, notes: true, grow: 150), pick)
                panel(Fit(drawing: 204, grow: 150), pick)
                panel(Fit(drawing: 168, grow: 150), pick)
                panel(Fit(drawing: 168, compact: true, grow: 150), pick)
                panel(Fit(drawing: 152, compact: true, grow: 150), pick)
                panel(Fit(drawing: 136, compact: true, grow: 150), pick)
                panel(Fit(drawing: 116, compact: true, grow: 150), pick)
                panel(Fit(drawing: nil, compact: true), pick)
                ScrollView { panel(Fit(drawing: nil, compact: true), pick).padding(.bottom, 6) }
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.visible)
            }
            .frame(width: beside)
        }
        .padding(.horizontal, Desk.outer).padding(.top, PageSize.top).padding(.bottom, 16)
    }

    /// Panel density: group drawing height (nil omits it), per-page notes, and compact totals and tiles.
    private struct Fit {
        var drawing: CGFloat?
        var notes = false
        var compact = false
        /// Extra height absorbed by the drawing so the column ends level with the pages.
        var grow: CGFloat = 0
    }

    private func panel(_ fit: Fit, _ pick: Binding<Int>) -> some View {
        let lead = ws.lead
        let standing = lead.map { ws.standing($0) } ?? .none
        return VStack(alignment: .leading, spacing: 12) {
            SendCard(covers: covers(lead), page: pick, notes: fit.notes) {
                exportButton(wide: true)
                printButton(wide: false)
            }
            // Gain, range and fee appear only once the sample supports them.
            if let lead, let e = ws.estimate(lead), standing.hasResult {
                Glance(ws: ws, prog: lead, e: e, drawing: fit.drawing, compact: fit.compact, grow: fit.grow)
                HStack(spacing: 12) {
                    gainTile(lead, e, compact: fit.compact)
                    feeTile(lead, e, compact: fit.compact)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else if !model.isSample {
                NotYetCard(ws: ws, prog: lead, standing: standing, today: model.today)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: fit.grow > 0 ? .infinity : nil, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: fit.grow == 0)
    }

    // MARK: Narrow layout

    private func narrow(_ size: CGSize, _ pick: Binding<Int>) -> some View {
        let fit = Desk.fit(for: size.width, scale)
        let zoom = max(zoomPick ?? fit, 1)
        return VStack(spacing: 0) {
            NarrowHeader {
                ZoomControl(zoom: zoom, fit: fit, pick: $zoomPick)
                pagePicker(pick)
                printButton(wide: false)
                exportButton(wide: false)
            }
            .padding(.horizontal, Desk.outer).padding(.top, PageSize.top).padding(.bottom, 16)
            Rectangle().fill(Theme.line).frame(height: 1)
            ScrollView(zoom > fit + 0.004 ? [.vertical, .horizontal] : .vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    let lead = ws.lead
                    let standing = lead.map { ws.standing($0) } ?? .none
                    if let lead, let e = ws.estimate(lead), standing.hasResult {
                        GlanceStrip(ws: ws, prog: lead, e: e) {
                            gainTile(lead, e, compact: true)
                            feeTile(lead, e, compact: true)
                        }
                        .frame(width: max(size.width - Desk.outer * 2, 0))
                        .padding(.leading, Desk.outer).padding(.top, 16)
                    } else if !model.isSample {
                        NotYetCard(ws: ws, prog: lead, standing: standing, today: model.today)
                            .frame(width: max(size.width - Desk.outer * 2, 0))
                            .padding(.leading, Desk.outer).padding(.top, 16)
                    }
                    pages(zoom: zoom)
                        .padding(.bottom, 40)
                        .frame(minWidth: size.width)
                }
            }
            .scrollContentBackground(.hidden)
            .coordinateSpace(name: Desk.space)
        }
    }

    // MARK: Shared pieces

    private func pages(zoom: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<ReportPages.count, id: \.self) { i in
                PaperOnTable(index: i, zoom: zoom) {
                    ReportPages.page(i, ws: ws, ledger: model.ledger, record: model.record, vertical: model.vertical)
                }
                .background {
                    GeometryReader { g in
                        Color.clear.onChange(of: g.frame(in: .named(Desk.space)).minY, initial: true) { _, y in moved(i, to: y) }
                    }
                }
                .id(Desk.id(i))
            }
        }
    }

    private func pagePicker(_ pick: Binding<Int>) -> some View {
        Segments(options: (0..<ReportPages.count).map { ($0, "Page \($0 + 1)") }, selection: pick)
            .accessibilityLabel("Go to page")
    }

    private func exportButton(wide: Bool) -> some View {
        Button { Exporter.saveReportPDF(model) } label: {
            HStack(spacing: 7) {
                Glyph("arrow.down.doc", size: 12 * scale)
                Text("Export PDF…")
            }
            .frame(maxWidth: wide ? .infinity : nil)
        }
        .buttonStyle(.primaryAction)
        .buttonIcon(.leading)
        .disabled(!model.canReport)
        .help(model.canReport ? "Save the report as a PDF (⌘E)" : "There is nothing to report until a list has gone to the front desk")
    }

    private func printButton(wide: Bool) -> some View {
        Button { Exporter.printReport(model) } label: {
            HStack(spacing: 7) {
                Glyph("printer", size: 12 * scale)
                Text("Print…")
            }
            .frame(maxWidth: wide ? .infinity : nil)
        }
        .buttonIcon(.leading)
        .disabled(!model.canReport)
        .help(model.canReport ? "Print the report (⌘P)" : "There is nothing to report until a list has gone to the front desk")
    }

    private func gainTile(_ prog: Program, _ e: Estimate, compact: Bool = false) -> some View {
        let label = "Gain per \(prog.person)", value = Format.usdSigned(e.diff, 2)
        let detail = "Likely between \(Format.usdSigned(e.lo, 2)) and \(Format.usdSigned(e.hi, 2))"
        return Group {
            if compact {
                CompactTile(label: label, value: value, detail: detail, tone: Theme.lime)
            } else {
                StatTile(label: label, value: value, tone: Theme.lime) {
                    TileDetail(text: detail)
                    TileSpark(values: ResultTiles.thin(ws.series(prog).map(\.estimate.diff)), color: Theme.lime)
                }
            }
        }
    }

    private func feeTile(_ prog: Program, _ e: Estimate, compact: Bool = false) -> some View {
        let label = "Ignitris fee to date", value = Format.usd(ws.fee(prog))
        let detail = ws.proven(prog) ? "\(Format.pct(ws.meta.feeShare, 0)) of the low end of the likely gain" : "Nothing is owed until the gain is proven"
        return Group {
            if compact {
                CompactTile(label: label, value: value, detail: detail, tone: Theme.lilac)
            } else {
                StatTile(label: label, value: value, tone: Theme.lilac) {
                    TileDetail(text: detail)
                    TileSpark(values: ResultTiles.thin(ws.series(prog).map { $0.estimate.fee(share: ws.meta.feeShare) }), color: Theme.lilac)
                }
            }
        }
    }

    /// Report date range, briefly.
    private func covers(_ prog: Program?) -> String {
        // Non-breaking spaces keep each date on one line.
        func whole(_ s: String) -> String { s.replacingOccurrences(of: " ", with: "\u{00A0}") }
        let cal = ws.clock.calendar
        // A range starting today is one day; one spanning a new year names both years.
        if let prog, let from = ws.start(prog), !cal.isDate(from, inSameDayAs: ws.asOf) {
            let sameYear = cal.component(.year, from: from) == cal.component(.year, from: ws.asOf)
            return "\(whole(sameYear ? Format.day(from) : Format.dayYear(from))) to \(whole(Format.dayYear(ws.asOf)))."
        }
        return "As of \(whole(Format.dayYear(ws.asOf)))."
    }

    // MARK: Page in view

    private func jump(to p: Int, with proxy: ScrollViewProxy) {
        page = p
        // Suppress pick updates from pages scrolling past during the programmatic scroll.
        tops.hold = Date().addingTimeInterval(0.6)
        withAnimation(reduceMotion || AppModel.isSnapshot ? nil : .easeInOut(duration: 0.4)) {
            proxy.scrollTo(Desk.id(p), anchor: .top)
        }
    }

    /// The page in view is the last one whose top has crossed the reach line.
    private func moved(_ i: Int, to y: CGFloat) {
        tops.y[i] = y
        guard Date() >= tops.hold else { return }
        let now = (0..<ReportPages.count).last { (tops.y[$0] ?? .infinity) <= Desk.reach } ?? 0
        if now != page { page = now }
    }
}

/// Tile detail line. Always reserves two lines so adjacent tile numerals share a baseline.
private struct TileDetail: View {
    let text: String
    var body: some View {
        Text(text.keepAmountsTogether).textStyle(.small)
            .foregroundStyle(Theme.muted)
            .lineLimit(2, reservesSpace: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 3)
    }
}

/// Page top offsets, held outside view state so scrolling invalidates nothing until the visible page changes.
@MainActor
private final class PageTops {
    var y: [Int: CGFloat] = [:]
    var hold = Date.distantPast
}

/// Report screen metrics.
private enum Desk {
    static let space = "report.table"
    static let lede = "Two pages to print or send to a partner. They show the same numbers as the app."
    static var paper: String { "\(Format.plural(ReportPages.count, "page", "pages")) · US Letter" }
    /// Panel width at standard text size.
    static let column: CGFloat = 344
    static let columnMax: CGFloat = 430
    /// Table-to-panel gap and outer padding, matching other pages.
    static let gap: CGFloat = 16
    static let outer: CGFloat = PageSize.side
    /// Minimum space either side of a page.
    static let margin: CGFloat = 20
    /// Corner mark offset outside a page.
    static let mark: CGFloat = 7
    /// Distance from the table top at which a page counts as in view.
    static let reach: CGFloat = 240
    /// Zoom stops for the plus/minus buttons.
    static let steps: [CGFloat] = [1, 1.25, 1.5, 1.75, 2]

    static func id(_ page: Int) -> String { "report.page.\(page)" }

    /// Panel widens with text scale so tiles and buttons keep their room.
    static func column(for width: CGFloat, _ scale: CGFloat) -> CGFloat {
        let least = leastColumn(scale)
        return min(max(columnMax, least), max(least, (width * 0.3).rounded()))
    }

    /// Narrowest panel that keeps its largest numeral unclipped at this scale.
    static func leastColumn(_ scale: CGFloat) -> CGFloat { (column + 200 * (min(scale, 1.4) - 1)).rounded() }

    /// Minimum width for a full-size page beside the panel; below it the panel collapses to a strip.
    static func sideBySide(_ scale: CGFloat) -> CGFloat {
        ReportPages.size.width + margin * 2 + gap + leastColumn(scale) + outer * 2
    }

    /// Fit-to-width zoom: never below print size, and with spare room grown until paper text (2/3 of UI size) matches
    /// UI text at this scale.
    static func fit(for width: CGFloat, _ scale: CGFloat) -> CGFloat {
        let z = min(max((width - margin * 2) / ReportPages.size.width, 1), 1.5 * scale, 2)
        return (z * 100).rounded(.down) / 100
    }

    // Snapshot builds only: `--zoom 150` and `--page 2`.
    @MainActor private static func snapshotNumber(_ name: String) -> Double? {
        guard AppModel.isSnapshot else { return nil }
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
        return Double(a[i + 1])
    }
    @MainActor static let snapshotZoom: CGFloat? = snapshotNumber("--zoom").map { CGFloat($0) / 100 }
    @MainActor static let snapshotPage = Int(snapshotNumber("--page") ?? 1) - 1
}

// MARK: Title and controls

/// Narrow-window title styled like `PageHeader`. Controls sit beside the title when they fit, otherwise on their
/// own lines below; never truncated.
private struct NarrowHeader<Controls: View>: View {
    @ViewBuilder var controls: Controls

    var body: some View {
        ViewThatFits(in: .horizontal) {
            layout(beside: true)
            layout(beside: false)
        }
    }

    private func layout(beside: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                EyebrowTick()
                Text("For owners").eyebrow(Theme.muted)
            }
            .padding(.bottom, 2)
            HStack(alignment: .center, spacing: 16) {
                Text("Report").textStyle(.pageTitle).foregroundStyle(Theme.text).fixedSize()
                Spacer(minLength: 0)
                if beside { HStack(spacing: 8) { controls }.fixedSize() }
            }
            if beside {
                Text(Desk.lede).textStyle(.body).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    // Zero ideal width so the wrapping sentence doesn't affect row measurement.
                    .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
            } else {
                // No room beside the title: controls replace the sentence to preserve page area.
                ChipFlow(spacing: 8) { controls }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
        }
    }
}

/// Zoom out, current size, zoom in. Clicking the size resets to fit-to-width.
private struct ZoomControl: View {
    let zoom: CGFloat
    let fit: CGFloat
    @Binding var pick: CGFloat?
    @Environment(\.textScale) private var scale

    private var lower: CGFloat? { ([fit] + Desk.steps).filter { $0 < zoom - 0.004 }.max() }
    private var higher: CGFloat? { ([fit] + Desk.steps).filter { $0 > zoom + 0.004 }.min() }

    var body: some View {
        // Matches the Segments page tabs beside it: corner, fill, border and text-derived height.
        let box = RoundedRectangle(cornerRadius: 9, style: .continuous)
        HStack(spacing: 0) {
            step("minus", "Show the pages smaller", to: lower)
            Button { pick = nil } label: {
                Text(Format.pct(Double(zoom), 0)).textStyle(.bodyStrong).monospacedDigit()
                    .foregroundStyle(Theme.text)
                    .padding(.vertical, 6)
                    .frame(minWidth: 44 * scale)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(pick == nil ? "The pages fill the width" : "Back to filling the width")
            .accessibilityLabel("Page size \(Format.pct(Double(zoom), 0))")
            .accessibilityHint("Fits the pages to the width")
            step("plus", "Show the pages larger", to: higher)
        }
        .fixedSize()
        .padding(3)
        .background(Color(hex: 0x1C1D21), in: box)
        .overlay(box.strokeBorder(Color(hex: 0x37393E)))
    }

    private func step(_ icon: String, _ words: String, to target: CGFloat?) -> some View {
        Button {
            guard let target else { return }
            pick = abs(target - fit) < 0.004 ? nil : target
        } label: {
            Glyph(icon, size: 11 * scale)
                .foregroundStyle(target == nil ? Theme.faint.opacity(0.5) : Theme.text)
                // 40pt minimum hit target.
                .frame(width: max(40, 26 * scale)).frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(target == nil)
        .help(words)
        .accessibilityLabel(words)
    }
}

// MARK: Side panel

/// Report page titles and summaries.
private let reportContents: [(title: String, note: String)] = [
    ("Results", "Extra value, the chart and every program"),
    ("How it is measured", "The comparison group, the fee, fairness and the audit trail"),
]

/// Send/print and page contents. Clicking a line scrolls to that page; the visible page gets a white outline.
private struct SendCard<Buttons: View>: View {
    let covers: String
    @Binding var page: Int
    /// Room for each page's summary line.
    var notes = true
    @ViewBuilder var buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 9) {
                    head
                    Spacer(minLength: 8)
                    Text(Desk.paper).eyebrow(Theme.muted).fixedSize()
                }
                HStack(spacing: 9) { head; Spacer(minLength: 0) }
            }
            HStack(spacing: 8) { buttons }
                .controlSize(.large)
                .padding(.top, 12)
            Text("For owners and partners. \(covers)")
                .textStyle(.label).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            Rectangle().fill(Theme.line).frame(height: 1).padding(.top, 12).padding(.bottom, 8)
            VStack(spacing: 4) {
                ForEach(Array(reportContents.enumerated()), id: \.offset) { i, c in
                    ContentsLine(number: i + 1, title: c.title, note: notes ? c.note : nil, on: page == i) { page = i }
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .panel()
    }

    private var head: some View {
        HStack(spacing: 9) {
            EyebrowTick()
            Text("Send or print").eyebrow(Theme.text).fixedSize()
        }
    }
}

/// One report page as a panel line: number, title, summary.
private struct ContentsLine: View {
    let number: Int
    let title: String
    let note: String?
    let on: Bool
    let go: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: go) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(format: "%02d", number)).textStyle(.eyebrow).foregroundStyle(on ? Theme.text : Theme.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if let note {
                        Text(note).textStyle(.small).foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 6)
                Text(on ? "In view" : "Go").eyebrow(on || hover ? Theme.text : Theme.muted).fixedSize()
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Inset to the card's content edge to align with the buttons above.
            .background(Color.fg.opacity(on ? 0.07 : hover ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.fg.opacity(on ? 0.34 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Go to page \(number), \(title)")
        .accessibilityValue(note ?? "")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// Report glance card: total with likely range, then both groups as slabs sized by cost per success. The Ignitris
/// slab is the only lit element.
private struct Glance: View {
    let ws: Workspace
    let prog: Program
    let e: Estimate
    /// Group drawing height; nil omits the drawing but keeps its numbers.
    var drawing: CGFloat?
    /// Smaller total when the panel is short and the drawing needs the room.
    var compact = false
    /// Extra height the drawing may absorb so the card ends level with the pages.
    var grow: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Extra value from \(prog.name.lowercased())").eyebrow()
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                // Offset by the 9pt padding inside its 30pt button so the drawing ends on the card inset, as on Overview.
                if let f = ShareFigures.impact(ws) {
                    ShareResultButton(figures: f).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                        .padding(.trailing, -9)
                }
            }
            Numeral(Format.usdSigned(e.total), style: compact ? .bigMetric : .hero, tone: Theme.text)
                .padding(.top, 2)
            Text("Likely between \(Format.usdSigned(e.lo * e.nt)) and \(Format.usdSigned(e.hi * e.nt))".keepAmountsTogether)
                .textStyle(.label).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            StageLine(ws: ws, prog: prog, e: e).padding(.top, 9)
            Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 14)
            groups
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .panel()
    }

    private var groups: some View {
        let mine = e.ignitris.givenPerSuccess, theirs = e.control.givenPerSuccess
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                // Sheen bar marks the caption of the lit element.
                if drawing != nil { SheenBar(height: 11) } else { EyebrowTick() }
                Text("Given per \(prog.successNoun)").eyebrow(Theme.text)
            }
            Text("The average discount for each \(prog.successNoun).").textStyle(.small).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            if let drawing {
                GroupPair(ignitris: mine, today: theirs, gap: Self.gap(mine, theirs), height: drawing, grow: grow)
                    .padding(.top, 8)
            }
            HStack(alignment: .top, spacing: 8) {
                caption(Format.usd(theirs, 2), "among \(Format.int(e.nc)) \(prog.people)", name: drawing == nil ? "Your usual offer" : nil)
                caption(Format.usd(mine, 2), "among \(Format.int(e.nt)) \(prog.people)", name: drawing == nil ? "Ignitris" : nil)
            }
            .padding(.top, drawing == nil ? 10 : 4)
        }
    }

    /// Label for the gap between groups, e.g. "55% less".
    static func gap(_ mine: Double, _ theirs: Double) -> String? {
        guard theirs > 0, mine != theirs else { return nil }
        let less = 1 - mine / theirs
        return "\(Format.pct(abs(less), 0)) \(less > 0 ? "less" : "more")"
    }

    private func caption(_ amount: String, _ count: String, name: String?) -> some View {
        VStack(spacing: 1) {
            if let name { Text(name).eyebrow(Theme.text).padding(.bottom, 2) }
            Numeral(amount, style: .metric, tone: Theme.text)
            Text(count).textStyle(.label).foregroundStyle(Theme.muted)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Stage chip with its start date: "Proven since Nov 1".
private struct StageLine: View {
    let ws: Workspace
    let prog: Program
    let e: Estimate

    var body: some View {
        let (stage, label) = ws.shownStage(prog)
        HStack(spacing: 8) {
            Chip(text: label, color: Theme.stageColor(stage))
            if let words {
                Text(words).textStyle(.label).foregroundStyle(Theme.muted).fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var words: String? {
        let stage = ws.shownStage(prog).stage
        if let since = ws.clearSince(prog) { return stage == .proven ? "since \(Format.day(since))" : "proven since \(Format.day(since))" }
        return ws.proven(prog) ? nil : "not proven yet"
    }
}

extension Workspace {
    /// Stage as shown on the report. List-based programs are "Running" until their own results prove them; programs a
    /// gym can't run from files are not started.
    func shownStage(_ p: Program) -> (stage: Stage, label: String) {
        let s = stage(p)
        if p.proofs != nil {
            if proven(p) { return (.proven, Stage.proven.label) }
            return s == .draft ? (.draft, "Not started") : (.pilot, "Running")
        }
        return snapshot.setup != nil && s == .draft ? (.draft, "Not started") : (s, s.label)
    }
}

/// Gym report before there is a gain: progress so far and its counts, in place of the total and groups.
private struct NotYetCard: View {
    let ws: Workspace
    let prog: Program?
    let standing: Standing
    let today: String

    var body: some View {
        let words = ResultWords(ws: ws, prog: prog, today: today)
        let facts = words.facts(standing) + (prog != nil && standing != .none ? [("Ignitris fee to date", Format.usd(0))] : [])
        VStack(alignment: .leading, spacing: 0) {
            Text(prog.map { "Extra value from \($0.name.lowercased())" } ?? "Results").eyebrow()
                .fixedSize(horizontal: false, vertical: true)
            Text(words.headline(standing)).textStyle(.metric).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            Text(words.detail(standing).keepAmountsTogether).textStyle(.label).foregroundStyle(Theme.muted).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            if !facts.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(facts.enumerated()), id: \.offset) { _, f in
                        Rectangle().fill(Theme.line).frame(height: 1)
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(f.label).textStyle(.label).foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Text(f.value).textStyle(.bodyStrong).foregroundStyle(Theme.text).monospacedDigit().fixedSize()
                        }
                        .padding(.vertical, 9)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 14)
            }
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, facts.isEmpty ? 16 : 7)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .panel()
    }
}

/// Narrow-window glance strip: total with range, then two tiles (on their own line at the largest text sizes).
private struct GlanceStrip<Tiles: View>: View {
    let ws: Workspace
    let prog: Program
    let e: Estimate
    @ViewBuilder var tiles: Tiles
    @Environment(\.textScale) private var scale

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                total
                HStack(spacing: 12) { tiles }.frame(width: 312 * min(scale, 1.25))
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 12) {
                total
                HStack(spacing: 12) { tiles }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var total: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Extra value from \(prog.name.lowercased())").eyebrow().fixedSize()
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Numeral(Format.usdSigned(e.total), style: .bigMetric, tone: Theme.text, rigid: true)
                StageLine(ws: ws, prog: prog, e: e)
            }
            Text("Likely between \(Format.usdSigned(e.lo * e.nt)) and \(Format.usdSigned(e.hi * e.nt))".keepAmountsTogether)
                .textStyle(.label).foregroundStyle(Theme.muted).fixedSize()
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .panel()
        .accessibilityElement(children: .combine)
    }
}

/// Compact strip tile: `StatTile` at one third height.
private struct CompactTile: View {
    let label: String
    let value: String
    let detail: String
    let tone: Color
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                StatusDot(color: tone, size: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                Text(label).textStyle(.eyebrow).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Tile numeral at 70% size.
            Numeral(value, style: .tile, tone: Theme.text)
                .environment(\.textScale, scale * 0.7)
                .padding(.top, 3)
            Spacer(minLength: 2)
            Text(detail.keepAmountsTogether).textStyle(.small).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel(radius: 13)
        .accessibilityElement(children: .combine)
    }
}

/// Both groups as slabs on one floor: control (left, graphite) and Ignitris (right, lit, with eyes). Heights are
/// cost per success, with the difference dimensioned between them. Plates on leaders name each group.
private struct GroupPair: View {
    let ignitris: Double
    let today: Double
    /// Gap label, e.g. "55% less".
    var gap: String? = nil
    var height: CGFloat = 164
    /// Extra growth allowed past `height` when the column has slack; zero fixes it.
    var grow: CGFloat = 0
    @Environment(\.textScale) private var scale

    var body: some View {
        // Plate plus leader height.
        let plate = 14 * scale + 10
        ZStack(alignment: .top) {
            Canvas { ctx, size in
                let w = size.width / 2
                let head = plate + 12
                let side = min(w * 0.36, 60, (size.height - head) * 0.34)
                // Room below the slabs for pads and the lit slab's glow.
                let base = (size.height - side * 0.73 - 2).rounded()
                let room = max(12, base - side * Iso.cy - head)
                let top = max(ignitris, today, 0.01)
                func tall(_ v: Double) -> CGFloat { (6 + CGFloat(max(v, 0) / top) * (room - 6)).rounded() }
                // Pixel-aligned so hairlines and leader squares stay crisp.
                let a = CGPoint(x: (w * 0.5).rounded(), y: base), b = CGPoint(x: (w * 1.5).rounded(), y: base)
                let ha = tall(today), hb = tall(ignitris)
                // Half the drawn slab width, to its rounded corners.
                let reach = Iso.footprint(side: side, corner: side * 0.2, at: .zero).boundingRect.width / 2

                // Floor: pads plus a dashed connector.
                var pads = Path()
                pads.addPath(Iso.footprint(side: side * 1.34, corner: side * 0.3, at: a))
                pads.addPath(Iso.footprint(side: side * 1.34, corner: side * 0.3, at: b))
                ctx.stroke(pads, with: .color(Color.fg.opacity(0.11)), lineWidth: 1)
                var link = Path()
                link.move(to: a); link.addLine(to: b)
                ctx.stroke(link, with: .color(Color.fg.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))

                Iso.draw(IsoSlab(center: a, side: side, height: ha, look: .solid), in: &ctx)
                Iso.draw(IsoSlab(center: b, side: side, height: hb, look: .lit, glyph: .eyes), in: &ctx)

                // Leaders from plates to each slab's far top corner.
                for (c, h) in [(a, ha), (b, hb)] {
                    Iso.leader(from: CGPoint(x: c.x, y: plate), to: CGPoint(x: c.x, y: (c.y - h - side * Iso.cy * 0.74).rounded()), in: &ctx)
                }

                // Height difference dimensioned between the slabs.
                let (low, high, lowH, highH) = ha <= hb ? (a, b, ha, hb) : (b, a, hb, ha)
                guard highH - lowH > 8 else { return }
                let toLow: CGFloat = low.x > high.x ? 1 : -1
                let yHigh = high.y - highH, yLow = low.y - lowH
                let xPost = high.x + toLow * (reach + 9)
                var level = Path()
                level.move(to: CGPoint(x: high.x + toLow * reach, y: yHigh)); level.addLine(to: CGPoint(x: xPost, y: yHigh))
                level.move(to: CGPoint(x: xPost, y: yLow)); level.addLine(to: CGPoint(x: low.x - toLow * reach, y: yLow))
                ctx.stroke(level, with: .color(Color.fg.opacity(0.42)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                var post = Path()
                post.move(to: CGPoint(x: xPost, y: yHigh)); post.addLine(to: CGPoint(x: xPost, y: yLow))
                post.move(to: CGPoint(x: xPost - 4, y: yHigh)); post.addLine(to: CGPoint(x: xPost + 4, y: yHigh))
                post.move(to: CGPoint(x: xPost - 4, y: yLow)); post.addLine(to: CGPoint(x: xPost + 4, y: yLow))
                ctx.stroke(post, with: .color(Color.fg.opacity(0.85)), lineWidth: 1)
                if let gap, yLow - yHigh >= 18 * scale {
                    // Label beside the post, above the dashed line.
                    let words = ctx.resolve(Text(gap).font(.ig(12.5 * scale, .medium)).foregroundColor(Theme.text))
                    let room = abs(low.x - toLow * reach - xPost) - 10
                    if words.measure(in: size).width <= room + reach * 0.9 {
                        ctx.draw(words, at: CGPoint(x: xPost + toLow * 7, y: (yHigh + yLow) / 2), anchor: toLow > 0 ? .leading : .trailing)
                    }
                }
            }
            HStack(spacing: 0) {
                SlabPlate(title: "Your usual offer").frame(maxWidth: .infinity)
                SlabPlate(title: "Ignitris", strong: true).frame(maxWidth: .infinity)
            }
            .frame(height: plate)
        }
        .frame(minHeight: height, idealHeight: height, maxHeight: height + grow)
        .accessibilityElement()
        .accessibilityLabel("Given for every success: \(Format.usd(today, 2)) by the group kept on your usual offer, \(Format.usd(ignitris, 2)) by the group Ignitris decided for\(gap.map { ", \($0)" } ?? "")")
    }
}

// MARK: Table

/// Page backdrop: darker glass, top-lit, ruled like a cutting mat.
private struct TableGround: View {
    var body: some View {
        ZStack {
            Theme.well.opacity(0.72)
            GeometryReader { geo in
                RadialGradient(colors: [Color.fg.opacity(0.07), Color.fg.opacity(0.02), .clear],
                               center: UnitPoint(x: 0.5, y: 0.2), startRadius: 0, endRadius: max(geo.size.width, geo.size.height) * 0.62)
            }
            DrawingGrid(pitch: 36, strength: 1.15)
        }
        .accessibilityHidden(true)
    }
}

/// Page on the table: number above, corner marks, dashed guides to the previous page. The paper is the print
/// output in a warmer white; `zoom` only scales the view.
private struct PaperOnTable<Paper: View>: View {
    let index: Int
    let zoom: CGFloat
    @ViewBuilder var paper: Paper

    var body: some View {
        let w = ReportPages.size.width * zoom, h = ReportPages.size.height * zoom
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Page \(index + 1) of \(ReportPages.count)").eyebrow(Theme.text).fixedSize()
                Spacer(minLength: 8)
                Text(index == 0 ? "Results" : "How it is measured").eyebrow(Theme.muted).lineLimit(1)
            }
            .padding(.top, index == 0 ? 18 : 34).padding(.bottom, 14)
            .overlay { if index > 0 { Guides().padding(.horizontal, -Desk.mark) } }
            // Rendered at display size, not scaled up from print size, so text stays sharp at any zoom.
            Canvas { ctx, _ in
                guard let sheet = ctx.resolveSymbol(id: 0) else { return }
                ctx.scaleBy(x: zoom, y: zoom)
                ctx.draw(sheet, in: CGRect(origin: .zero, size: ReportPages.size))
            } symbols: {
                paper
                    .environment(\.paperTone, Ink.warm)
                    .frame(width: ReportPages.size.width, height: ReportPages.size.height)
                    .tag(0)
            }
                .frame(width: w, height: h, alignment: .topLeading)
                // Canvas has no accessibility content; expose the page view instead.
                .accessibilityRepresentation { paper.environment(\.paperTone, Ink.warm) }
                .background {
                    // Soft shadow plus a slight glow around the sheet.
                    ZStack {
                        Rectangle().fill(Color.fg.opacity(0.16)).blur(radius: 38).padding(-6)
                        Rectangle().fill(Color.shade.opacity(0.6)).blur(radius: 14).offset(y: 10).padding(.horizontal, 6)
                    }
                    .accessibilityHidden(true)
                }
                .overlay { CornerMarks().padding(-Desk.mark) }
        }
        .frame(width: w)
    }
}

/// Hairline corner marks outside the page, plus a tick at each edge midpoint.
private struct CornerMarks: View {
    var arm: CGFloat = 18
    var body: some View {
        Canvas { ctx, size in
            let a = arm, x0: CGFloat = 0.5, y0: CGFloat = 0.5, x1 = size.width - 0.5, y1 = size.height - 0.5
            var p = Path()
            p.move(to: CGPoint(x: x0, y: y0 + a)); p.addLine(to: CGPoint(x: x0, y: y0)); p.addLine(to: CGPoint(x: x0 + a, y: y0))
            p.move(to: CGPoint(x: x1 - a, y: y0)); p.addLine(to: CGPoint(x: x1, y: y0)); p.addLine(to: CGPoint(x: x1, y: y0 + a))
            p.move(to: CGPoint(x: x1, y: y1 - a)); p.addLine(to: CGPoint(x: x1, y: y1)); p.addLine(to: CGPoint(x: x1 - a, y: y1))
            p.move(to: CGPoint(x: x0 + a, y: y1)); p.addLine(to: CGPoint(x: x0, y: y1)); p.addLine(to: CGPoint(x: x0, y: y1 - a))
            ctx.stroke(p, with: .color(Color.fg.opacity(0.6)), lineWidth: 1)
            var t = Path()
            let mx = size.width / 2, my = size.height / 2
            t.move(to: CGPoint(x: mx - 5, y: y0)); t.addLine(to: CGPoint(x: mx + 5, y: y0))
            t.move(to: CGPoint(x: mx - 5, y: y1)); t.addLine(to: CGPoint(x: mx + 5, y: y1))
            t.move(to: CGPoint(x: x0, y: my - 5)); t.addLine(to: CGPoint(x: x0, y: my + 5))
            t.move(to: CGPoint(x: x1, y: my - 5)); t.addLine(to: CGPoint(x: x1, y: my + 5))
            ctx.stroke(t, with: .color(Color.fg.opacity(0.32)), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Dashed verticals joining one page's corner marks to the next.
private struct Guides: View {
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            for x in [0.5, size.width - 0.5] {
                p.move(to: CGPoint(x: x, y: Desk.mark + 2)); p.addLine(to: CGPoint(x: x, y: size.height - Desk.mark - 2))
            }
            ctx.stroke(p, with: .color(Color.fg.opacity(0.26)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: Pages

enum ReportPages {
    static let size = CGSize(width: 612, height: 792)
    static let count = 2

    @MainActor @ViewBuilder
    static func page(_ i: Int, ws: Workspace, ledger: LedgerCheck?, record: WorkspaceRecord?, vertical: Vertical) -> some View {
        let sample = record?.isSample ?? true
        switch i {
        case 0: ReportPageOne(ws: ws, sample: sample).environment(\.textScale, 1)
        default: ReportPageTwo(ws: ws, ledger: ledger, record: record, sample: sample).environment(\.textScale, 1)
        }
    }
}

/// Print palette: graphite and greys, green for proven. Only the Ignitris eyes are blue.
private enum Ink {
    static let text = Color(fixed: 0x17181A)
    static let muted = Color(fixed: 0x5C5D61)
    static let faint = Color(fixed: 0x9C9DA1)
    static let rule = Color(fixed: 0xD7D7DA)
    static let wash = Color(fixed: 0xF1F1F2)
    static let green = Color(fixed: 0x17784A)
    /// Paper colour; the on-screen tone is slightly warm to avoid glare against the dark window.
    static let paper = Color.white
    static let warm = Color(fixed: 0xF4F1EA)
}

private struct PaperToneKey: EnvironmentKey { static let defaultValue = Ink.paper }
private extension EnvironmentValues {
    /// Sheet colour: white except on screen.
    var paperTone: Color {
        get { self[PaperToneKey.self] }
        set { self[PaperToneKey.self] = newValue }
    }
}

private extension View {
    /// Paper caption: small wide-tracked caps, matching the app.
    func paperCaption(_ color: Color = Ink.muted, size: CGFloat = 7) -> some View {
        font(.ig(size, .medium)).tracking(size * 0.07).foregroundStyle(color)
    }
}

private extension String {
    /// Legacy entry text mapped to current terminology.
    var inTodaysWords: String {
        var s = self
        for (old, new) in [("your current rule", "your usual offer"), ("the current rule", "your usual offer"), ("the current offer", "your usual offer"),
                           ("your current offer", "your usual offer"), ("control group", "comparison group"), ("Result clear", "Result proven"),
                           ("the 95% range", "the likely range"), ("95% range", "likely range"), ("not clear yet", "not proven yet")] {
            s = s.replacingOccurrences(of: old, with: new)
        }
        return s.replacingOccurrences(of: "'", with: "’")
    }
}

/// Paper numeral: large and light, with sign, currency and cents de-emphasised, as in the app.
private struct PaperNumeral: View {
    let value: String
    var size: CGFloat = 20
    var weight: Font.Weight = .light
    var tone: Color = Ink.text

    var body: some View {
        Text(attributed).monospacedDigit().lineLimit(1).fixedSize().accessibilityLabel(value)
    }

    private var attributed: AttributedString {
        let dim = tone.opacity(0.48)
        let chars = Array(value)
        var out = AttributedString()
        var afterPoint = false
        for (i, ch) in chars.enumerated() {
            var run = AttributedString(String(ch))
            run.font = .ig(size, weight)
            run.kern = -size * 0.035
            if ch.isNumber {
                run.foregroundColor = afterPoint ? dim : tone
            } else if ch == "," {
                run.foregroundColor = tone
            } else if ch == ".", i + 1 < chars.count, chars[i + 1].isNumber, i > 0, chars[i - 1].isNumber {
                afterPoint = true
                run.foregroundColor = dim
            } else {
                afterPoint = false
                run.foregroundColor = dim
                if ch == "%" { run.font = .ig(size * 0.6, weight == .light ? .regular : weight) }
            }
            out += run
        }
        return out
    }
}

/// Print logo: flat fills only, since gradients and soft light don't survive PDF output.
private struct PrintedMark: View {
    let size: CGFloat
    var body: some View { MarkArtwork(size: size) }
}

private struct PageFrame<Content: View>: View {
    let ws: Workspace
    let number: Int
    let sample: Bool
    @ViewBuilder var content: Content
    @Environment(\.paperTone) private var paper

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                // Mark only, no wordmark.
                PrintedMark(size: 13)
                    .accessibilityLabel("Ignitris")
                Spacer()
                Text("\(ws.meta.workspace) · as of \(Format.dateFull(ws.asOf))").paperCaption()
            }
            Rectangle().fill(Ink.text).frame(height: 0.75).padding(.top, 9).padding(.bottom, 20)
            content
            Spacer(minLength: 0)
            Rectangle().fill(Ink.rule).frame(height: 0.75).padding(.bottom, 8)
            HStack {
                Text(sample ? "Sample gym: people and businesses are fictional." : ws.meta.workspace).font(.ig(7.5)).foregroundStyle(Ink.muted)
                Spacer()
                Text("Page \(number) of \(ReportPages.count)").paperCaption()
            }
        }
        .foregroundStyle(Ink.text)
        .padding(.horizontal, 54).padding(.top, 40).padding(.bottom, 36)
        .frame(width: ReportPages.size.width, height: ReportPages.size.height, alignment: .topLeading)
        .background(paper)
        .environment(\.colorScheme, .light)
    }
}

/// One of the four first-page metrics: caption, number, two detail lines.
private struct PaperMetric: View {
    let label: String, value: String, detail: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).paperCaption().fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 17, alignment: .topLeading)
            PaperNumeral(value: value, size: 21)
            VStack(alignment: .leading, spacing: 1) {
                ForEach(detail, id: \.self) { line in
                    Text(line.keepAmountsTogether).font(.ig(7.8)).foregroundStyle(Ink.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 3)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct ReportPageOne: View {
    let ws: Workspace
    let sample: Bool

    var body: some View {
        PageFrame(ws: ws, number: 1, sample: sample) {
            let lead = ws.lead
            let standing = lead.map { ws.standing($0) } ?? .none
            if let intro = lead, let e = ws.estimate(intro), standing.hasResult {
                let proven = ws.clearSince(intro)
                let series = ws.series(intro)
                let listed = intro.proofs != nil
                HStack(alignment: .firstTextBaseline) {
                    Text(sample ? "Sample results report" : "Results report").paperCaption(Ink.text, size: 7.6)
                    Spacer()
                    if let proven {
                        HStack(spacing: 5) {
                            Rectangle().fill(Ink.green).frame(width: 4.5, height: 4.5).rotationEffect(.degrees(45))
                            Text("Proven since \(Format.day(proven))").paperCaption(Ink.green, size: 7.6)
                        }
                    } else if !ws.proven(intro) {
                        Text("Not proven yet").paperCaption(Ink.muted, size: 7.6)
                    }
                }
                Text("Estimated gain from \(intro.name.lowercased())").font(.ig(17, .medium)).padding(.top, 12)
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    PaperNumeral(value: Format.usdSigned(e.total), size: 50)
                    Text("over your usual offer").font(.ig(17, .medium))
                }
                .padding(.top, -3)
                Text(summary(intro, e, proven).keepAmountsTogether).font(.ig(9.6)).lineSpacing(3.2)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 6)

                metrics(intro, e).padding(.top, 15)

                if series.count > 1 {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("Gain per \(intro.person), as it stood \(listed ? "each time a list was counted" : "each morning")").paperCaption(Ink.text)
                        Spacer()
                        key { RoundedRectangle(cornerRadius: 0.5).fill(Ink.text).frame(width: 12, height: 1.4) } text: { "Gain" }
                        key { Rectangle().fill(Ink.text.opacity(0.13)).frame(width: 12, height: 7) } text: { "Likely range" }
                    }
                    .padding(.top, 17)
                    // The chart is the only element that yields height, so longer pages still fit.
                    PaperChart(points: series, proven: proven).frame(minHeight: 82, maxHeight: 112).padding(.top, 5)
                        .layoutPriority(1)
                }

                Text("Given per \(intro.successNoun), group by group").paperCaption(Ink.text).padding(.top, 15)
                PaperGroups(prog: intro, e: e).padding(.top, 5)
            } else if !sample {
                notYet(lead, standing)
            } else {
                Text("Sample results report").paperCaption(Ink.text, size: 7.6)
                Text("No results to report yet").font(.ig(17, .medium)).padding(.top, 12)
            }
            Text("All programs").paperCaption(Ink.text).padding(.top, 15).padding(.bottom, 2)
            VStack(spacing: 0) {
                let all = ws.snapshot.programs
                row("Program", "Stage", "Gain", "Likely range", head: true)
                // Gym's running program first.
                ForEach(sample ? all : all.filter { $0.proofs != nil } + all.filter { $0.proofs == nil }) { p in
                    let (stage, label) = ws.shownStage(p)
                    let standing = ws.standing(p)
                    if let e = ws.estimate(p), standing.hasResult {
                        row(p.name, label, "\(Format.usdSigned(e.diff, 2)) per \(p.person)",
                            "\(Format.usdSigned(e.lo, 2)) to \(Format.usdSigned(e.hi, 2))\(ws.proven(p) ? "" : ", not proven yet")", stage: stage)
                    } else if sample {
                        row(p.name, label, "\(Format.usdSigned(ws.simulate(p).gain, 2)) per \(p.person)", "Projected. Not started yet", stage: stage)
                    } else {
                        // A gym's own report never shows a projected or underpowered figure.
                        row(p.name, label, "\u{2013}", unmeasured(p, standing), stage: stage)
                    }
                }
            }
        }
    }

    /// Reason a gym program has no figure yet.
    private func unmeasured(_ p: Program, _ standing: Standing) -> String {
        guard p.proofs != nil else { return "Needs daily data from the gym’s system" }
        switch standing {
        case .none: return "No list has gone to the front desk yet"
        case .waiting: return p.lists?.waiting.map { "First result from \(WinbackWords.day($0.settles))" } ?? "Waiting for a result"
        default:
            let counted = ws.estimate(p).map { Int($0.nt + $0.nc) } ?? 0
            return "Too early to say: \(Format.plural(counted, "person", "people")) counted so far"
        }
    }

    /// Gym first page before there is a gain: progress and its counts.
    @ViewBuilder private func notYet(_ p: Program?, _ standing: Standing) -> some View {
        let words = ResultWords(ws: ws, prog: p, today: String(ws.meta.asOf.prefix(10)))
        HStack(alignment: .firstTextBaseline) {
            Text("Results report").paperCaption(Ink.text, size: 7.6)
            Spacer()
            if standing == .early { Text("Not proven yet").paperCaption(Ink.muted, size: 7.6) }
        }
        Text(standing == .early ? "\(p?.name ?? "Results"): too early to say" : "No results to report yet").font(.ig(17, .medium)).padding(.top, 12)
        Text(words.detail(standing).keepAmountsTogether).font(.ig(9.6)).lineSpacing(3.2)
            .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
        let cells = counts(p, standing)
        if !cells.isEmpty { ruled(cells).padding(.top, 15) }
    }

    /// Pre-gain counts: who was asked and when, then who returned.
    private func counts(_ p: Program?, _ standing: Standing) -> [PaperMetric] {
        guard let p, let l = p.lists else { return [] }
        let drifting = p.id == Drifting.programID
        switch standing {
        case .waiting:
            guard let w = l.waiting else { return [] }
            return [PaperMetric(label: drifting ? "Reached" : "Asked back", value: Format.int(Double(l.asked + l.back + (drifting ? l.notBack : 0))),
                                detail: ["\(p.people) Ignitris", "chose an offer for"]),
                    PaperMetric(label: "Kept for comparison", value: Format.int(Double(l.kept)), detail: ["\(p.people) on", "your usual offer"]),
                    PaperMetric(label: "Handed over", value: WinbackWords.day(w.sent), detail: ["to the front desk"]),
                    PaperMetric(label: "Can be counted", value: WinbackWords.day(w.settles), detail: ["from a member list", "exported that day or later"])]
        case .early:
            guard let e = ws.estimate(p) else { return [] }
            let need = ws.peopleNeeded(p)
            let word = drifting ? "Stayed" : "Back", are = drifting ? "are still members" : "are members again"
            return [PaperMetric(label: "\(word), offer from Ignitris", value: "\(Format.int(e.ignitris.successes)) of \(Format.int(e.nt))",
                                detail: ["\(WinbackWords.rate(Int(e.ignitris.successes), of: Int(e.nt))) \(are)"]),
                    PaperMetric(label: "\(word), on your usual offer", value: "\(Format.int(e.control.successes)) of \(Format.int(e.nc))",
                                detail: ["\(WinbackWords.rate(Int(e.control.successes), of: Int(e.nc))) \(are)"]),
                    PaperMetric(label: "People needed", value: need.map { "About \(Format.int(Double($0)))" } ?? "More",
                                detail: ["on the lists, at this rate", "\(Format.int(e.nt + e.nc)) counted so far"]),
                    PaperMetric(label: "Ignitris fee to date", value: Format.usd(0), detail: ["Nothing is owed until", "a gain is proven"])]
        default:
            return []
        }
    }

    private func summary(_ p: Program, _ e: Estimate, _ proven: Date?) -> String {
        let since = ws.start(p).map { "Since \(Format.day($0)), " } ?? ""
        let worth = "After the cost of offers, each \(p.person) Ignitris decided for was worth \(Format.usdSigned(e.diff, 2)) more (likely between \(Format.usdSigned(e.lo, 2)) and \(Format.usdSigned(e.hi, 2)))."
        // List-based programs count only lists whose 30 days have elapsed.
        if let l = p.lists {
            let end = proven.map { " That range has been above zero since \(Format.day($0)), so the result is proven." }
                ?? " That range still includes zero, so the result is not proven and nothing is owed."
            return "\(since)Ignitris has chosen an offer for \(Format.int(e.nt)) \(p.people) on \(Format.plural(l.settled, "come-back list", "come-back lists")) and kept a random \(Format.int(e.nc)) on your usual offer as a comparison group. A newer member list showed who was a member again 30 days after each list went to the front desk. \(worth)\(end)"
        }
        return "\(since)Ignitris has chosen the offer for \(Format.int(e.nt)) \(p.people) and kept a random \(Format.int(e.nc)) on your usual offer as a comparison group. \(worth)\(proven.map { " That range has been above zero since \(Format.day($0)), so the result is proven." } ?? "")"
    }

    /// The Today tile metrics, ruled like a spec line.
    private func metrics(_ p: Program, _ e: Estimate) -> some View {
        let gap = e.rateGap
        let mine = e.ignitris.givenPerSuccess, theirs = e.control.givenPerSuccess
        let cells = [
            PaperMetric(label: "Gain per \(p.person)", value: Format.usdSigned(e.diff, 2),
                        detail: ["Likely between", "\(Format.usdSigned(e.lo, 2)) and \(Format.usdSigned(e.hi, 2))"]),
            PaperMetric(label: "Given per \(p.successNoun)", value: Format.usd(mine, 2),
                        detail: ["Your usual offer \(Format.usd(theirs, 2))"] + (Glance.gap(mine, theirs).map { [$0] } ?? [])),
            PaperMetric(label: p.success, value: Format.pct(e.ignitris.rate),
                        detail: ["Your usual offer \(Format.pct(e.control.rate))", gap.withinNoise ? "Too close to call" : Format.pts(gap.diff)]),
            PaperMetric(label: "Ignitris fee to date", value: Format.usd(ws.fee(p)),
                        detail: ws.proven(p) ? ["\(Format.pct(ws.meta.feeShare, 0)) of the low end", "of the likely gain"]
                                             : ["Nothing is owed until", "the gain is proven"]),
        ]
        return ruled(cells)
    }

    /// Four ruled metrics across the page.
    private func ruled(_ cells: [PaperMetric]) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Ink.text).frame(height: 0.75)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(cells.enumerated()), id: \.offset) { i, cell in
                    if i > 0 { Rectangle().fill(Ink.rule).frame(width: 0.6).padding(.trailing, 11) }
                    cell.padding(.trailing, 8)
                }
            }
            .padding(.vertical, 10)
            .fixedSize(horizontal: false, vertical: true)
            Rectangle().fill(Ink.rule).frame(height: 0.75)
        }
    }

    private func key<Mark: View>(@ViewBuilder _ mark: () -> Mark, text: () -> String) -> some View {
        HStack(spacing: 4) {
            mark()
            Text(text()).font(.ig(7.5)).foregroundStyle(Ink.muted)
        }
    }

    private func row(_ a: String, _ b: String, _ c: String, _ d: String, head: Bool = false, stage: Stage? = nil) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Group {
                    if head {
                        Text(a).paperCaption().frame(width: 104, alignment: .leading)
                        Text(b).paperCaption().frame(width: 62, alignment: .leading)
                        Text(c).paperCaption().frame(width: 128, alignment: .trailing)
                        Text(d).paperCaption().frame(maxWidth: .infinity, alignment: .trailing)
                    } else {
                        Text(a).fontWeight(.medium).fixedSize(horizontal: false, vertical: true).frame(width: 104, alignment: .leading)
                        HStack(spacing: 5) {
                            if let stage { StageDot(stage: stage) }
                            Text(b)
                        }
                        .frame(width: 62, alignment: .leading)
                        Text(c.keepAmountsTogether).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                            .frame(width: 128, alignment: .trailing)
                        Text(d.keepAmountsTogether).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
            .font(.ig(9.2)).monospacedDigit()
            .padding(.vertical, head ? 5 : 5.5)
            Rectangle().fill(head ? Ink.text.opacity(0.55) : Ink.rule).frame(height: 0.75)
        }
    }
}

/// Stage marker: filled green when proven, half for pilot, ring for draft.
private struct StageDot: View {
    let stage: Stage
    var body: some View {
        ZStack {
            switch stage {
            case .proven, .always: Circle().fill(Ink.green)
            case .pilot:
                Circle().strokeBorder(Ink.text, lineWidth: 0.8)
                Circle().trim(from: 0.25, to: 0.75).fill(Ink.text)
            case .draft: Circle().strokeBorder(Ink.faint, lineWidth: 0.8)
            }
        }
        .frame(width: 5.5, height: 5.5)
        .accessibilityHidden(true)
    }
}

/// Gain over time in ink: grey band for the likely range, dashed zero, black gain line, green rule on the day proven.
private struct PaperChart: View {
    let points: [(date: Date, estimate: Estimate)]
    let proven: Date?

    var body: some View {
        let mark = proven.flatMap { d in points.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }
        Chart {
            ForEach(points, id: \.date) { p in
                AreaMark(x: .value("Day", p.date), yStart: .value("Low", p.estimate.lo), yEnd: .value("High", p.estimate.hi))
                    .foregroundStyle(Ink.text.opacity(0.11)).interpolationMethod(.monotone)
            }
            RuleMark(y: .value("Zero", 0)).foregroundStyle(Ink.muted).lineStyle(StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
            ForEach(points, id: \.date) { p in
                LineMark(x: .value("Day", p.date), y: .value("Gain", p.estimate.diff))
                    .foregroundStyle(Ink.text).lineStyle(StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round)).interpolationMethod(.monotone)
            }
            if let mark, let proven {
                RuleMark(x: .value("Proven", mark.date)).foregroundStyle(Ink.green).lineStyle(StrokeStyle(lineWidth: 0.8))
                    .annotation(position: .top, alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Rectangle().fill(Ink.green).frame(width: 4, height: 4).rotationEffect(.degrees(45))
                            Text("Proven since \(Format.day(proven))").paperCaption(Ink.green, size: 6.6)
                        }
                        .padding(.leading, -2.5)
                        .fixedSize()
                    }
                PointMark(x: .value("Proven", mark.date), y: .value("Gain", mark.estimate.diff))
                    .symbol {
                        Rectangle().fill(Color.white).frame(width: 5, height: 5)
                            .overlay(Rectangle().strokeBorder(Ink.green, lineWidth: 1))
                            .rotationEffect(.degrees(45))
                    }
            }
            if let last = points.last {
                PointMark(x: .value("Day", last.date), y: .value("Gain", last.estimate.diff))
                    .symbol {
                        Circle().fill(Color.white).frame(width: 5.5, height: 5.5)
                            .overlay(Circle().strokeBorder(Ink.text, lineWidth: 1.2))
                    }
                    .annotation(position: .top, alignment: .trailing, spacing: 3) {
                        Text(Format.usdSigned(last.estimate.diff, 2)).font(.ig(7.5, .medium)).foregroundStyle(Ink.text).fixedSize()
                    }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Ink.rule)
                AxisValueLabel { if let d = v.as(Double.self) { Text(Format.usdSigned(d)).font(.ig(7.2)).foregroundStyle(Ink.muted) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { v in
                AxisTick(length: 3, stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Ink.faint)
                AxisValueLabel { if let d = v.as(Date.self) { Text(Format.day(d)).font(.ig(7.2)).foregroundStyle(Ink.muted) } }
            }
        }
        .chartXScale(range: .plotDimension(startPadding: 2, endPadding: 10))
        .chartLegend(.hidden)
        .padding(.top, 9)
    }
}

/// Flat slab for print, no gradients.
private struct FlatSlab {
    var center: CGPoint
    var side: CGFloat
    var height: CGFloat
    var corner: CGFloat { side * 0.2 }
    var topCenter: CGPoint { CGPoint(x: center.x, y: center.y - height) }
    var bottom: Path { Iso.footprint(side: side, corner: corner, at: center) }
    var top: Path { Iso.footprint(side: side, corner: corner, at: topCenter) }
    var box: CGRect { bottom.boundingRect }
    var reach: CGFloat { box.width / 2 }
    var walls: Path { bottom.union(Path(CGRect(x: box.minX, y: topCenter.y, width: box.width, height: height))) }
    /// Right half of the walls, drawn in shade.
    var rightHalf: RightOf { RightOf(x: center.x) }
    /// Short vent slots near the far ends of both walls.
    var vents: Path {
        var p = Path()
        guard height >= 14 else { return p }
        let z0 = height * 0.28, z1 = height * 0.74
        for i in 0..<4 {
            let d = corner * 0.9 + 4 + CGFloat(i) * 2.6
            let a = Iso.point(-side / 2 + d, side / 2, 0, origin: center)
            p.move(to: CGPoint(x: a.x, y: a.y - z0)); p.addLine(to: CGPoint(x: a.x, y: a.y - z1))
            let b = Iso.point(side / 2, -side / 2 + d, 0, origin: center)
            p.move(to: CGPoint(x: b.x, y: b.y - z0)); p.addLine(to: CGPoint(x: b.x, y: b.y - z1))
        }
        return p
    }
}

/// Region right of a vertical line.
private struct RightOf: Shape {
    let x: CGFloat
    func path(in rect: CGRect) -> Path { Path(CGRect(x: x, y: rect.minY, width: max(rect.maxX - x, 0), height: rect.height)) }
}

/// Both groups on paper, in screen order: control as a white slab, Ignitris as a black one with eyes. Heights are
/// cost per success; a leader runs from each top to its numbers.
private struct PaperGroups: View {
    let prog: Program
    let e: Estimate

    private let height: CGFloat = 88
    private let side: CGFloat = 44
    private let textX: CGFloat = 248

    var body: some View {
        let mine = e.ignitris.givenPerSuccess, theirs = e.control.givenPerSuccess
        let base = height - side * Iso.cy - 2
        let room = base - side * Iso.cy - 4
        let top = max(mine, theirs, 0.01)
        let a = FlatSlab(center: CGPoint(x: 58, y: base), side: side, height: 4 + CGFloat(theirs / top) * (room - 4))
        let b = FlatSlab(center: CGPoint(x: 158, y: base), side: side, height: 4 + CGFloat(mine / top) * (room - 4))
        let gap = e.rateGap
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .topLeading) {
                Iso.footprint(side: side * 1.34, corner: side * 0.3, at: a.center).stroke(Ink.rule, lineWidth: 0.6)
                Iso.footprint(side: side * 1.34, corner: side * 0.3, at: b.center).stroke(Ink.rule, lineWidth: 0.6)
                Path { p in p.move(to: a.center); p.addLine(to: b.center) }
                    .stroke(Ink.faint, style: StrokeStyle(lineWidth: 0.6, dash: [2, 3]))
                // Leaders from each top's right corner to the bar beside its numbers, drawn behind the slabs.
                leader(from: a, to: textX - 9, into: 2...(height / 2 - 4))
                leader(from: b, to: textX - 9, into: (height / 2 + 2)...(height - 4))
                // Control: white, ink outline.
                a.walls.fill(Color.white)
                a.walls.fill(Ink.wash).clipShape(a.rightHalf)
                a.vents.stroke(Ink.faint, lineWidth: 0.6)
                a.walls.stroke(Ink.text, lineWidth: 0.75)
                a.top.fill(Color.white)
                a.top.stroke(Ink.text, lineWidth: 0.75)
                // Ignitris: solid ink, white eyes on top.
                b.walls.fill(Color(fixed: 0x3A3B3F))
                b.walls.fill(Ink.text).clipShape(b.rightHalf)
                b.vents.stroke(Color.white.opacity(0.4), lineWidth: 0.6)
                b.top.fill(Ink.text)
                b.top.stroke(Color.white.opacity(0.85), lineWidth: 0.6)
                eyes(on: b)
                corner(of: a)
                corner(of: b)
                block(name: "Your usual offer", count: e.nc, amount: theirs, extra: nil, strong: false)
                    .offset(x: textX - 9, y: 2)
                block(name: "Ignitris", count: e.nt, amount: mine, extra: Glance.gap(mine, theirs), strong: true)
                    .offset(x: textX - 9, y: height / 2 + 2)
            }
            .frame(height: height, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            Text("With Ignitris \(Format.pct(e.ignitris.rate)) of \(prog.people) \(prog.successVerb), against \(Format.pct(e.control.rate)) on your usual offer\(gap.withinNoise ? ": too close to call" : " (\(Format.pts(gap.diff)))").")
                .font(.ig(8.6)).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func eyes(on s: FlatSlab) -> some View {
        let d = s.side * 0.5
        let ew = d * 0.195 * 1.2247, eh = d * 0.335 * 0.7071, gap = d * 0.065 * 1.2247
        return HStack(spacing: gap) {
            Ellipse().fill(Color.white).frame(width: ew, height: eh)
            Ellipse().fill(Color.white).frame(width: ew, height: eh)
        }
        .position(s.topCenter)
    }

    /// Hairline from a slab top's right corner to the numbers' bar, with a step when the two aren't level.
    private func leader(from s: FlatSlab, to x: CGFloat, into bar: ClosedRange<CGFloat>) -> some View {
        let start = CGPoint(x: s.center.x + s.reach, y: s.topCenter.y)
        let y = min(max(start.y, bar.lowerBound + 6), bar.upperBound - 6)
        return Path { p in
            p.move(to: start)
            if abs(y - start.y) > 0.5 {
                p.addLine(to: CGPoint(x: x - 14, y: start.y))
                p.addLine(to: CGPoint(x: x - 14, y: y))
            }
            p.addLine(to: CGPoint(x: x, y: y))
        }
        .stroke(Ink.muted, lineWidth: 0.5)
    }

    /// Square where a leader leaves its slab.
    private func corner(of s: FlatSlab) -> some View {
        Rectangle().fill(Color.white).frame(width: 4.5, height: 4.5)
            .overlay(Rectangle().strokeBorder(Ink.text, lineWidth: 0.75))
            .position(x: s.center.x + s.reach, y: s.topCenter.y)
    }

    /// Group numbers beside the drawing, with an edge bar where the leader lands.
    private func block(name: String, count: Double, amount: Double, extra: String?, strong: Bool) -> some View {
        HStack(spacing: 9) {
            Rectangle().fill(strong ? Ink.text : Ink.faint).frame(width: strong ? 1.6 : 0.8)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(name) · \(Format.int(count)) \(prog.people)").paperCaption(strong ? Ink.text : Ink.muted)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    PaperNumeral(value: Format.usd(amount, 2), size: 19)
                    Text("given for each \(prog.successNoun)").font(.ig(8.6)).foregroundStyle(Ink.muted)
                    if let extra { Text(extra).font(.ig(8.6, .medium)).foregroundStyle(Ink.text) }
                }
            }
        }
        .frame(height: height / 2 - 6, alignment: .leading)
        .fixedSize()
    }
}

private struct ReportPageTwo: View {
    let ws: Workspace
    let ledger: LedgerCheck?
    let record: WorkspaceRecord?
    let sample: Bool

    var body: some View {
        // Gym programs are always list-based, running or not.
        let intro = ws.lead ?? (sample ? nil : ws.snapshot.setup?.program(Winback.programID))
        let e = intro.flatMap { ws.estimate($0) }
        let listed = !sample
        let drifting = intro?.id == Drifting.programID
        PageFrame(ws: ws, number: 2, sample: sample) {
            Text("How it is measured").paperCaption(Ink.text, size: 7.6)
            Text(listed ? "A fair comparison, list by list" : "A fair comparison, every day").font(.ig(17, .medium)).padding(.top, 12)
            para(listed && drifting
                 ? "Everyone on a drifting list is put at random in one of two groups. Ignitris chooses an offer for one group; the other stays on your usual offer. Sixty days after a list goes to the front desk, a newer member list shows who is still a member. The difference between the two groups estimates what Ignitris added."
                 : listed
                 ? "Everyone on a come-back list is put at random in one of two groups. Ignitris chooses an offer for one group; the other stays on your usual offer. Thirty days after a list goes to the front desk, a newer member list shows who is a member again. The difference between the two groups estimates what Ignitris added."
                 : "Each \(intro?.person ?? "person") is assigned at random to Ignitris or to the existing offer rule. We compare the average net value per person after the outcome window closes. The difference estimates what Ignitris added.")
                .padding(.top, 6)
            if let intro, let e {
                PaperSplit(prog: intro, e: e).padding(.bottom, 16)
            }

            HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .leading, spacing: 0) {
                    heading("What counts")
                    if listed {
                        para("Each \(intro?.person ?? "person") counts as the value of a \(intro?.successNoun ?? "success") minus the cost of their offer, or as nothing if they \(drifting ? "left" : "did not come back"). Only lists whose \(drifting ? 60 : 30) days have passed are counted, so nothing still in play moves the result.")
                        para("The likely range is the estimated gain plus or minus about three standard errors, and more while the groups are small. A test looked at once would use two; this result is worked out again with every member list, and a range checked that often has to be wider to stay honest. Ignitris calls a result proven only when both groups are large enough to tell a gain from chance and the whole range is above zero. If Ignitris added nothing, the chance of that ever happening, however many lists there are, is about 1 in 40.")
                    } else {
                        para("Each \(intro?.person ?? "person") counts as the value of a \(intro?.successNoun ?? "success") minus the cost of their offer, or as nothing if they did not become one. Only people whose deadline has passed are counted, so nothing still in play moves the result.")
                        para("The 95% range is the estimated gain plus or minus about three standard errors. A test looked at once would use two; this result is worked out again every morning, and a range checked that often has to be wider to stay honest. Ignitris labels a result proven when the whole range is above zero. If Ignitris added nothing, the chance of that ever happening, however often it is checked, is about 1 in 40.")
                    }
                    if listed {
                        heading("The fee")
                        if let intro, let e, ws.proven(intro) {
                            para("Ignitris charges \(Format.pct(ws.meta.feeShare, 0)) of the low end of the likely range, and nothing until the result is proven. For \(intro.name.lowercased()): \(Format.pct(ws.meta.feeShare, 0)) of the low end (\(Format.usdSigned(e.lo, 2)) a \(intro.person), to the nearest cent) for \(Format.int(e.nt)) \(intro.people) comes to \(Format.usd(ws.fee(intro))).")
                        } else {
                            para("Ignitris charges \(Format.pct(ws.meta.feeShare, 0)) of the low end of the likely range, and nothing until the result is proven. Nothing is owed so far.")
                        }
                    } else if let intro, let e {
                        heading("The fee")
                        para("Ignitris charges \(Format.pct(ws.meta.feeShare, 0)) of the low end of the likely range, and nothing while the range includes zero. For \(intro.name.lowercased()): \(Format.pct(ws.meta.feeShare, 0)) of the low end (\(Format.usdSigned(e.lo, 2)) a \(intro.person), to the nearest cent) for \(Format.int(e.nt)) \(intro.people) comes to \(Format.usd(ws.fee(intro))).")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                if let fair = intro?.fairness {
                    VStack(alignment: .leading, spacing: 0) {
                        heading("Fairness by age")
                        para("Age is never used to decide. It is kept only to check that offers land alike in every age band.")
                        if fair.isEmpty {
                            para("The figures by age band are not available for this report.")
                        } else {
                            fairness(fair)
                        }
                    }
                    .frame(width: 226, alignment: .topLeading)
                } else if listed, let intro, let clubs = intro.byClub, clubs.count > 1 {
                    VStack(alignment: .leading, spacing: 0) {
                        heading("\(site.upperFirst) by \(site)")
                        para("Each \(site)’s own comparison, to set them side by side. With several \(site)s, one will now and then look strong by chance, so only the whole result counts as proven.")
                        locations(intro, clubs)
                    }
                    .frame(width: 226, alignment: .topLeading)
                }
            }

            heading("Changes along the way").padding(.top, 4)
            let log = ws.snapshot.programs.flatMap { ws.changes($0) }.sorted { $0.at > $1.at }
            if log.isEmpty {
                para("No changes have been made yet.")
            } else {
                // Newest seven, or as many as fit.
                ViewThatFits(in: .vertical) {
                    ForEach(Array(stride(from: min(log.count, 7), through: 1, by: -1)), id: \.self) { n in
                        changes(Array(log.prefix(n)), of: log.count)
                    }
                }
                .padding(.bottom, 14)
                .layoutPriority(1)
            }

            heading("Audit trail")
            if let ledger, let record {
                para(audit(ledger, listed: !log.isEmpty))
                VStack(alignment: .leading, spacing: 3) {
                    seal("Seal of the data", record.snapshotSHA256)
                    seal("Seal of the audit trail", ledger.head)
                }
            } else {
                para("The audit trail is not available for this report.")
            }
        }
    }

    private func changes(_ log: [LogEntry], of all: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(log, id: \.id) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(Format.dayYear(entry.at)).font(.ig(8.2)).monospacedDigit().foregroundStyle(Ink.muted).frame(width: 62, alignment: .leading)
                    Text("\(Text(entry.what.inTodaysWords.keepAmountsTogether))  \(Text(entry.who).foregroundStyle(Ink.muted))")
                        .font(.ig(8.8)).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 3.4)
                Rectangle().fill(Ink.rule).frame(height: 0.75)
            }
            if all > log.count {
                Text("The newest \(Format.plural(log.count, "change", "changes")) of \(Format.int(Double(all))). The rest are in the app, under each program.")
                    .font(.ig(7.8)).foregroundStyle(Ink.muted).padding(.top, 4)
            }
        }
    }

    /// The audit trail covers only in-app actions; the change list above also includes imported history, so the
    /// wording distinguishes them.
    private func audit(_ l: LedgerCheck, listed: Bool) -> String {
        let how = "Every approval, change of offer and setting made in this app is written to an audit trail, each entry sealed to the one before it (SHA-256)."
        guard l.isIntact else { return "\(how) The audit trail did NOT pass its check when this report was made: change \(l.brokenAt ?? 0) has been altered." }
        let count = l.entries > 0
            ? "It holds \(Format.plural(l.entries, "change", "changes")) made in this app."
            : "Nothing has been changed in this app yet\(listed ? ": the changes listed above came with the gym’s data" : "")."
        return "\(how) The trail was checked when this report was made: it is complete and nothing has been altered. \(count)"
    }

    private func seal(_ name: String, _ code: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name).paperCaption(Ink.muted, size: 6.4).fixedSize().frame(width: 132, alignment: .leading)
            Text(code).font(.ig(6.6, mono: true)).foregroundStyle(Ink.muted).lineLimit(1)
        }
    }

    private let site = "location"

    /// Per-location result: group counts and per-person gain, with range once both groups are large enough.
    private func locations(_ prog: Program, _ clubs: [ClubTotals]) -> some View {
        let verb = prog.id == Drifting.programID ? "stayed" : "back"
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(site.upperFirst).paperCaption()
                Spacer(minLength: 6)
                Text("Gain per \(prog.person)").paperCaption().fixedSize()
            }
            .padding(.bottom, 4)
            Rectangle().fill(Ink.text.opacity(0.55)).frame(height: 0.75)
            ForEach(clubs, id: \.club) { c in
                let e = prog.estimate(club: c)
                let told = Winback.enough(n: c.n, s: c.s) && e != nil
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(c.club).fontWeight(.medium).lineLimit(1)
                        Spacer(minLength: 6)
                        if let e, told {
                            // Single ink for all locations: each is one of several looks, and green would imply a proven result.
                            Text("\(Format.usdSigned(e.lo)) to \(Format.usdSigned(e.hi))").foregroundStyle(Ink.text).fixedSize()
                        } else {
                            Text("Too few to tell").foregroundStyle(Ink.muted).fixedSize()
                        }
                    }
                    .font(.ig(8.8)).monospacedDigit()
                    Text("Ignitris \(Format.int(c.s[0])) of \(Format.int(c.n[0])) \(verb) · usual \(Format.int(c.s[1])) of \(Format.int(c.n[1]))")
                        .font(.ig(7.8)).monospacedDigit().foregroundStyle(Ink.muted).lineLimit(1)
                }
                .padding(.vertical, 3.6)
                Rectangle().fill(Ink.rule).frame(height: 0.75)
            }
        }
    }

    /// Offers by age band. The no-offer share should be similar across bands.
    private func fairness(_ rows: [FairnessRow]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("Age").paperCaption().frame(width: 40, alignment: .leading)
                Text("Average offer").paperCaption().fixedSize().frame(maxWidth: .infinity, alignment: .trailing)
                Text("Got no offer").paperCaption().fixedSize().frame(width: 88, alignment: .trailing)
            }
            .padding(.bottom, 4)
            Rectangle().fill(Ink.text.opacity(0.55)).frame(height: 0.75)
            ForEach(rows, id: \.band) { r in
                HStack(spacing: 6) {
                    Text(r.band).fontWeight(.medium).frame(width: 40, alignment: .leading)
                    Text(Format.usd(r.avgOffer, 2)).frame(maxWidth: .infinity, alignment: .trailing)
                    Text(Format.pct(r.rate)).frame(width: 88, alignment: .trailing)
                }
                .font(.ig(8.8)).monospacedDigit()
                .padding(.vertical, 3.6)
                Rectangle().fill(Ink.rule).frame(height: 0.75)
            }
            if let spread = spread(rows) {
                Text(spread.keepAmountsTogether).font(.ig(7.8)).foregroundStyle(Ink.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 5)
            }
        }
        .padding(.bottom, 12)
    }

    /// Age-band spread, computed from the figures as printed.
    private func spread(_ rows: [FairnessRow]) -> String? {
        guard rows.count > 1 else { return nil }
        let offers = rows.map { ($0.avgOffer * 100).rounded() / 100 }
        let shares = rows.map { ($0.rate * 1000).rounded() / 10 }
        guard let o0 = offers.min(), let o1 = offers.max(), let s0 = shares.min(), let s1 = shares.max() else { return nil }
        return "Across the age bands the average offer is within \(Format.usd(o1 - o0, 2)), and the share given no offer within \(Format.num(s1 - s0, 1)) points."
    }

    private func heading(_ s: String) -> some View {
        Text(s).paperCaption(Ink.text).padding(.bottom, 5)
    }
    private func para(_ s: String) -> some View {
        Text(s.keepAmountsTogether).font(.ig(9.4)).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.bottom, 10)
    }
}

/// Everyone counted as one proportional bar: solid for Ignitris, hatched for control.
private struct PaperSplit: View {
    let prog: Program
    let e: Estimate

    var body: some View {
        let all = max(e.nt + e.nc, 1)
        let share = e.nt / all
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .bottom) {
                side("Ignitris decides the offer", e.nt, share, leading: true)
                Spacer(minLength: 12)
                side("Comparison group, on your usual offer", e.nc, 1 - share, leading: false)
            }
            GeometryReader { geo in
                let cut = (geo.size.width * CGFloat(share)).rounded()
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(Ink.text).frame(width: max(cut - 1.5, 0))
                    Hatch().stroke(Ink.text, lineWidth: 0.5)
                        .frame(width: max(geo.size.width - cut - 1.5, 0))
                        .clipped()
                        .overlay(Rectangle().strokeBorder(Ink.text, lineWidth: 0.75))
                        .offset(x: cut + 1.5)
                }
            }
            .frame(height: 11)
            Text("\(Format.int(e.nt + e.nc)) \(prog.people) counted so far, each placed at random").font(.ig(7.8)).foregroundStyle(Ink.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private func side(_ name: String, _ n: Double, _ share: Double, leading: Bool) -> some View {
        VStack(alignment: leading ? .leading : .trailing, spacing: 1) {
            Text(name).paperCaption(leading ? Ink.text : Ink.muted)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                PaperNumeral(value: Format.int(n), size: 19)
                Text("\(prog.people) · \(Format.pct(share, 0))").font(.ig(8.6)).foregroundStyle(Ink.muted)
            }
        }
    }
}

/// Fine diagonal hatching filling the bounds.
private struct Hatch: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            p.move(to: CGPoint(x: x, y: rect.maxY)); p.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += 4
        }
        return p
    }
}
