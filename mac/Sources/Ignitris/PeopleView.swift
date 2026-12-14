import SwiftUI
import IgnitrisCore

// People: list plus a fixed side panel. With no selection the panel shows the scope (baseline vs. offer chance
// for everyone); with a selection it shows that person's file.

struct PersonRow: Identifiable {
    let id: String
    let person: Person
    let name: String
    let club: String
    let program: String
    let offer: String
    let chance: Double
    let status: PersonStatus
    let statusLabel: String
    let last: Date
}

struct PeopleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let ws: Workspace
    @State private var sort = [KeyPathComparator(\PersonRow.last, order: .reverse)]
    @State private var listing = PeopleListing()

    var body: some View {
        @Bindable var model = model
        let filter = model.peopleFilter
        // Recomputed only when data, filters or sort change; selection changes reuse the same rows.
        listing.bring(ws: ws, data: "\(model.record?.id ?? "")/\(model.record?.snapshotSHA256 ?? "")", filter: filter, sort: sort)
        let everyone = listing.everyone
        let rows = listing.rows
        let selected = model.personID.flatMap { ws.people[$0] }
        return GeometryReader { geo in
            // Below ~1240 pt of window the panel appears only with a selection.
            let wide = geo.size.width >= 1000
            let panel: CGFloat = wide ? min(400, max(368, geo.size.width * 0.335)) : 348
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(title: "People", lede: "Everyone Ignitris has decided for or is about to, and the comparison group kept on your usual offer. Select a person to see their offer and why.",
                               eyebrow: "Everyone in play")
                    FilterBar(ws: ws, filter: $model.peopleFilter, count: rows.count, sort: $sort)
                    PeopleList(rows: rows, selection: $model.personID, sort: $sort, site: model.vertical.site.upperFirst, scope: filter)
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)

                // Plain side panel; .inspector mislays this screen on macOS 26.
                if wide || selected != nil {
                    Group {
                        if let p = selected {
                            PersonDetail(ws: ws, person: p, everyone: everyone, listed: listing.listed) { model.personID = nil }
                                .id(p.id)
                        } else {
                            ScopePanel(everyone: everyone, rows: rows, facet: listing.facet,
                                       status: $model.peopleFilter.status) { model.personID = $0 }
                        }
                    }
                    .frame(width: panel)
                    .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, PageSize.side).padding(.top, PageSize.top).padding(.bottom, 16)
            .animation(reduceMotion || AppModel.isSnapshot ? nil : .easeOut(duration: 0.18), value: selected?.id)
        }
    }

    fileprivate static func everyone(in ws: Workspace) -> [PersonRow] {
        ws.snapshot.people.compactMap { p -> PersonRow? in
            guard let prog = ws.programs[p.program] else { return nil }
            let st = ws.status(p)
            let g = ws.given(p)
            return PersonRow(id: p.id, person: p, name: p.name, club: p.club, program: prog.name,
                             offer: prog.rungs[safe: g]?.label ?? "No offer", chance: p.chances[safe: g] ?? p.p0,
                             status: st, statusLabel: st.label, last: ws.clock.at(p.last))
        }
    }

    fileprivate static func matches(_ r: PersonRow, _ f: PeopleFilter, ignoringStatus: Bool = false) -> Bool {
        let p = r.person
        if f.program != "all", p.program != f.program { return false }
        if f.group != "all", p.group != f.group { return false }
        if !ignoringStatus, f.status != "all", r.status.kind.rawValue != f.status { return false }
        if f.club != "all", p.club != f.club { return false }
        let q = f.query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty, !(p.name.lowercased().contains(q) || p.club.lowercased().contains(q) || p.contact.contains(q)) { return false }
        return true
    }
}

/// Cached rows. Building, filtering and sorting is O(n) in people, so it runs only on data, filter or sort
/// changes; selection changes hand the list the same array.
@MainActor
private final class PeopleListing {
    private var data: String?
    private var filter = PeopleFilter()
    private var sort: [KeyPathComparator<PersonRow>] = []
    private(set) var everyone: [PersonRow] = []
    /// Filtered and sorted list rows.
    private(set) var rows: [PersonRow] = []
    /// Rows matching every filter except status; feeds the status tiles.
    private(set) var facet: [PersonRow] = []
    private(set) var listed: Set<String> = []

    nonisolated init() {}

    /// `data` identifies the dataset revision (record id + snapshot hash).
    func bring(ws: Workspace, data: String, filter: PeopleFilter, sort: [KeyPathComparator<PersonRow>]) {
        let stamp = "\(data)/\(ws.history.count)/\(ws.snapshot.people.count)/\(ws.clock.dayShift)"
        let fresh = stamp != self.data
        if fresh {
            self.data = stamp
            everyone = PeopleView.everyone(in: ws)
        }
        guard fresh || filter != self.filter || sort != self.sort else { return }
        self.filter = filter
        self.sort = sort
        rows = everyone.filter { PeopleView.matches($0, filter) }.sorted(using: sort)
        facet = everyone.filter { PeopleView.matches($0, filter, ignoringStatus: true) }
        listed = Set(rows.map(\.id))
    }
}

// MARK: Sorting

/// Sort keys; each is also a column when width allows.
private enum PeopleColumn: CaseIterable, Hashable {
    case name, club, program, offer, chance, status, last

    func title(site: String) -> String {
        switch self {
        case .name: "Name"
        case .club: site
        case .program: "Program"
        case .offer: "Offer"
        case .chance: "Chance"
        case .status: "Status"
        case .last: "Last activity"
        }
    }

    var keyPath: PartialKeyPath<PersonRow> {
        switch self {
        case .name: \PersonRow.name
        case .club: \PersonRow.club
        case .program: \PersonRow.program
        case .offer: \PersonRow.offer
        case .chance: \PersonRow.chance
        case .status: \PersonRow.statusLabel
        case .last: \PersonRow.last
        }
    }

    func comparator(_ order: SortOrder) -> KeyPathComparator<PersonRow> {
        switch self {
        case .name: KeyPathComparator(\PersonRow.name, order: order)
        case .club: KeyPathComparator(\PersonRow.club, order: order)
        case .program: KeyPathComparator(\PersonRow.program, order: order)
        case .offer: KeyPathComparator(\PersonRow.offer, order: order)
        case .chance: KeyPathComparator(\PersonRow.chance, order: order)
        case .status: KeyPathComparator(\PersonRow.statusLabel, order: order)
        case .last: KeyPathComparator(\PersonRow.last, order: order)
        }
    }

    static func leading(_ sort: [KeyPathComparator<PersonRow>]) -> (column: PeopleColumn, order: SortOrder)? {
        guard let first = sort.first, let c = allCases.first(where: { $0.keyPath == first.keyPath }) else { return nil }
        return (c, first.order)
    }

    /// New column sorts ascending; the same column again reverses.
    func pick(in sort: [KeyPathComparator<PersonRow>]) -> [KeyPathComparator<PersonRow>] {
        if let first = sort.first, first.keyPath == keyPath {
            var s = sort
            s[0].order = first.order == .forward ? .reverse : .forward
            return s
        }
        return [comparator(.forward)] + sort.filter { $0.keyPath != keyPath }
    }
}

// MARK: Filters

struct FilterBar: View {
    let ws: Workspace
    @Binding var filter: PeopleFilter
    let count: Int
    var sort: Binding<[KeyPathComparator<PersonRow>]>? = nil
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale

    // The search row's layout is invariant so showing Clear Filters while typing can't rebuild it and drop focus.
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Narrow widths put search on its own row. The choice depends only on width, never on the query.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    // Search wins space over the spacer so its prompt isn't truncated.
                    search.frame(minWidth: 250 * min(scale, 1.3), maxWidth: 330 * scale).layoutPriority(1)
                    Spacer(minLength: 6)
                    clear
                    counted
                }
                VStack(alignment: .leading, spacing: 10) {
                    search
                    HStack(spacing: 10) {
                        counted
                        clear
                        Spacer(minLength: 0)
                    }
                }
            }
            ChipFlow(lastTrailing: sort != nil) { pickers; sorter }
        }
        .controlSize(.large)
    }

    private var search: some View {
        ConsoleField(prompt: "Search by name, \(model.vertical.site) or phone", text: $filter.query, icon: "magnifyingglass")
    }

    private var clear: some View {
        Button("Clear Filters") { filter = PeopleFilter() }
            .opacity(filter != PeopleFilter() ? 1 : 0)
            .disabled(filter == PeopleFilter())
    }

    private var counted: some View {
        StatChip(value: Format.int(Double(count)), label: count == 1 ? "person" : "people")
    }

    @ViewBuilder private var pickers: some View {
        MenuChip(title: "Program", value: ws.programs[filter.program]?.name ?? "All programs", on: filter.program != "all") {
            Picker("Program", selection: $filter.program) {
                Text("All programs").tag("all")
                ForEach(ws.snapshot.programs) { p in Text(p.name).tag(p.id) }
            }
        }
        MenuChip(title: "Group", value: ["ignitris": "Decided by Ignitris", "control": "Kept on your usual offer"][filter.group] ?? "Both groups", on: filter.group != "all") {
            Picker("Group", selection: $filter.group) {
                Text("Both groups").tag("all")
                Text("Decided by Ignitris").tag("ignitris")
                Text("Kept on your usual offer").tag("control")
            }
        }
        MenuChip(title: "Status", value: PeopleStatus.label(filter.status) ?? "Any status", on: filter.status != "all") {
            Picker("Status", selection: $filter.status) {
                Text("Any status").tag("all")
                ForEach(PeopleStatus.all, id: \.key) { Text($0.label).tag($0.key) }
            }
        }
        MenuChip(title: model.vertical.site.upperFirst, value: filter.club == "all" ? "All \(model.vertical.sites)" : filter.club, on: filter.club != "all") {
            Picker(model.vertical.site.upperFirst, selection: $filter.club) {
                Text("All \(model.vertical.sites)").tag("all")
                ForEach(ws.meta.clubs, id: \.self) { Text($0).tag($0) }
            }
        }
    }

    /// Sort menu; also reaches columns folded away in a narrow list.
    @ViewBuilder private var sorter: some View {
        if let sort {
            let site = model.vertical.site.upperFirst
            let now = PeopleColumn.leading(sort.wrappedValue)
            MenuChip(title: "Sorted by", value: now?.column.title(site: site) ?? "Last activity", on: false,
                     icon: now?.order == .forward ? "arrow.up" : "arrow.down") {
                ForEach(PeopleColumn.allCases, id: \.self) { c in
                    Button { sort.wrappedValue = c.pick(in: sort.wrappedValue) } label: {
                        if c == now?.column { Label(c.title(site: site), systemImage: now?.order == .forward ? "arrow.up" : "arrow.down") }
                        else { Text(c.title(site: site)) }
                    }
                }
            }
            .help("Put the list in order. Pick the same one again to turn the order round.")
        }
    }
}

/// Status filter values and their tile tones.
private enum PeopleStatus {
    struct Kind { let key: String; let label: String; let tone: Color }
    static let all = [
        Kind(key: "waiting", label: "No offer yet", tone: Theme.butter),
        Kind(key: "open", label: "Offer out", tone: Theme.sky),
        Kind(key: "won", label: "Joined or stayed", tone: Theme.lime),
        Kind(key: "lost", label: "Left or didn’t join", tone: Theme.tangerine),
    ]
    static func label(_ key: String) -> String? { all.first { $0.key == key }?.label }
}

/// Field-styled menu. Shows a dot and darker edge while it narrows the list.
private struct MenuChip<Content: View>: View {
    let title: String
    let value: String
    let on: Bool
    var icon: String? = nil
    @ViewBuilder var content: Content
    @State private var hover = false
    private let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    var body: some View {
        Menu {
            content.pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 7) {
                if on { Circle().fill(Theme.text).frame(width: 5, height: 5) }
                if icon != nil { Text(title).textStyle(.label).foregroundStyle(Theme.muted) }
                Text(value).textStyle(.label).foregroundStyle(on || icon != nil ? Theme.text : Theme.text.opacity(0.82)).lineLimit(1)
                Glyph(icon ?? "chevron.down", size: icon == nil ? 10 : 10.5).accessibilityHidden(true)
                    .foregroundStyle(icon == nil ? Theme.muted : Theme.text)
            }
            .padding(.horizontal, 12).padding(.vertical, 7.5)
            // Same control fill and hairline as the search field.
            .background(hover || on ? Ov.controlHover : Ov.control, in: shape)
            .overlay(shape.strokeBorder(on ? Color.fg.opacity(0.34) : hover ? Ov.controlEdgeHover : Ov.controlEdge))
            .contentShape(shape)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hover = $0 }
        .accessibilityLabel("\(title): \(value)")
    }
}

// MARK: The list

/// People columns. Fold order as width shrinks: last activity under status, program under location, then
/// location, offer, and finally chance and status under the name.
private struct PeopleList: View {
    let rows: [PersonRow]
    @Binding var selection: Person.ID?
    @Binding var sort: [KeyPathComparator<PersonRow>]
    let site: String
    var scope = PeopleFilter()
    @Environment(\.textScale) private var scale

    var body: some View {
        let s = scale
        ConsoleList(rows, columns: columns(s), selection: $selection, sort: $sort, label: "People", rowLabel: Self.spoken) { row, cell in
            switch cell.column {
            case .name:
                HStack(spacing: 10) {
                    Initials(name: row.name, size: 28, round: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.name).textStyle(.bodyStrong).foregroundStyle(Theme.text).lineLimit(2)
                        // Contact drops out once location and offer fold under the name; it's still in the file and the VoiceOver label.
                        if cell.holds.isEmpty {
                            Text(row.person.contact).textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                }
                .help(cell.holds.isEmpty ? "" : row.person.contact)
            case .club:
                Text(row.club).textStyle(cell.folded ? .small : .body).foregroundStyle(cell.folded ? Theme.muted : Theme.text).lineLimit(1)
            case .program:
                Text(row.program).textStyle(cell.folded ? .small : .body).foregroundStyle(cell.folded ? Theme.muted : Theme.text).lineLimit(1)
            case .offer:
                // Uniform ink. Comparison-group offers were previously grey with no explanation; the group is a filter and is
                // named in the person's file.
                Text(row.offer).textStyle(cell.folded ? .label : .body).foregroundStyle(Theme.text)
                    .lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            case .chance:
                if cell.folded {
                    // Folded under the name: no room for the bar, so show the number only.
                    Text("\(Format.pct(row.chance / 100, 0)) chance").textStyle(.label).foregroundStyle(Theme.text).lineLimit(1)
                } else {
                    // Number has fixed width; the bar takes the remainder.
                    ChanceLine(value: row.chance, width: cell.width)
                }
            case .status:
                Chip(text: row.status.label, color: Theme.statusColor(row.status.kind))
            case .last:
                Text(Format.when(row.last, now: .now).upperFirst).textStyle(cell.folded ? .small : .label).foregroundStyle(Theme.muted)
                    .lineLimit(1).padding(.leading, cell.folded ? 2 : 0)
            }
        }
        .emptyState { NoOneMatches() }
        .scope(scope)
    }

    private func columns(_ s: CGFloat) -> [ConsoleColumn<PersonRow, PeopleColumn>] {
        func column(_ c: PeopleColumn, _ width: ConsoleColumnWidth, under: PeopleColumn? = nil, order: Int = 0) -> ConsoleColumn<PersonRow, PeopleColumn> {
            ConsoleColumn(c, c.title(site: site), width: width, sort: c.comparator(.forward), foldsInto: under, foldOrder: order)
        }
        return [
            column(.name, .flexible(min: 168 * s, max: 280 * s)),
            column(.club, .fixed(86 * s), under: .name, order: 2),
            column(.program, .fixed(92 * s), under: .club, order: 1),
            column(.offer, .flexible(min: 124 * s), under: .name, order: 3),
            column(.chance, .flexible(min: 40 * s + 33, max: 40 * s + 55, weight: 4), under: .name, order: 4),
            column(.status, .fixed(150 * s), under: .name, order: 5),
            column(.last, .fixed(134 * s), under: .status, order: 0),
        ]
    }

    /// VoiceOver label with every field, regardless of which columns are visible.
    private static func spoken(_ r: PersonRow) -> String {
        "\(r.name). \(r.club), \(r.program). Offer: \(r.offer). Chance \(Format.pct(r.chance / 100, 0)). \(r.status.label). "
            + "Last activity \(Format.when(r.last, now: .now)). Contact \(r.person.contact)."
    }
}

private struct NoOneMatches: View {
    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().strokeBorder(Color.fg.opacity(0.16), style: StrokeStyle(lineWidth: 1, dash: [3, 4])).frame(width: 64, height: 64)
                Circle().strokeBorder(Color.fg.opacity(0.28), lineWidth: 1).frame(width: 30, height: 30)
                Rectangle().fill(Color.fg.opacity(0.28)).frame(width: 84, height: 1)
                Rectangle().fill(Color.fg.opacity(0.28)).frame(width: 1, height: 84)
            }
            .frame(height: 92)
            .accessibilityHidden(true)
            Text("No one matches").textStyle(.title).foregroundStyle(Theme.text)
            Text("Try a different search or clear the filters.").textStyle(.body).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
        }
        .padding(24)
    }
}

// MARK: The scope

private struct ScopeDot: Identifiable {
    let id: String
    let name: String
    /// Baseline chance (no offer), percent.
    let base: Double
    /// Chance with the assigned offer, percent.
    let chance: Double
    let control: Bool
    /// False when filtered out; drawn dimmed.
    let listed: Bool

    init(_ r: PersonRow, listed: Bool) {
        id = r.id; name = r.name; base = r.person.p0; chance = r.chance; control = !r.person.isIgnitris
        self.listed = listed
    }
}

/// Plot geometry shared by drawing and hit-testing.
private struct ScopeFrame {
    let plot: CGRect
    /// Upper bound of both axes, percent.
    let top: Double

    init(size: CGSize, top: Double, scale: CGFloat, compact: Bool) {
        let left = (37 * scale).rounded(), bottom = (20 * scale).rounded()
        // Right inset for half the last tick label.
        plot = CGRect(x: left, y: 9, width: max(size.width - left - (15 * scale).rounded(), 20).rounded(.down),
                      height: max(size.height - bottom - 9, 20).rounded(.down))
        self.top = top
    }

    func x(_ v: Double) -> CGFloat { plot.minX + plot.width * CGFloat(v / top) }
    func y(_ v: Double) -> CGFloat { plot.maxY - plot.height * CGFloat(v / top) }
    func point(_ d: ScopeDot) -> CGPoint { CGPoint(x: x(d.base), y: y(d.chance)) }
}

/// Scatter of everyone: x = baseline chance, y = chance with offer. The dashed diagonal is "no effect"; distance
/// above it is lift. Comparison group renders as rings.
private struct Scope: View {
    let dots: [ScopeDot]
    var marked: String? = nil
    var compact = false
    var select: ((String) -> Void)? = nil
    @Environment(\.textScale) private var scale
    @State private var hover: String?

    private var top: Double {
        let m = dots.map { max($0.base, $0.chance) }.max() ?? 80
        return max(40, (m / 20).rounded(.up) * 20)
    }

    var body: some View {
        GeometryReader { geo in
            let frame = ScopeFrame(size: geo.size, top: top, scale: scale, compact: compact)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    draw(&ctx, ScopeFrame(size: size, top: top, scale: scale, compact: compact))
                }
                if let d = dots.first(where: { $0.id == hover }) {
                    let p = frame.point(d)
                    ScopeTag(dot: d)
                        .position(x: min(max(p.x, 96), max(geo.size.width - 96, 96)), y: p.y > 44 ? p.y - 30 : p.y + 32)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                guard select != nil else { return }
                switch phase {
                case .active(let p): hover = nearest(p, frame)?.id
                case .ended: hover = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { tap in
                if let select, let d = nearest(tap.location, frame) { select(d.id) }
            })
        }
        .accessibilityElement()
        .accessibilityLabel(summary)
    }

    private var summary: String {
        let listed = dots.filter(\.listed)
        let above = listed.filter { $0.chance > $0.base + 0.005 }.count
        var s = "A plot of \(Format.plural(listed.count, "person", "people")): the chance with no offer against the chance with their offer. \(above) sit above the line, where the offer helps."
        if let m = dots.first(where: { $0.id == marked }) {
            s += " \(m.name) is marked: \(Format.pct(m.base / 100, 0)) with no offer, \(Format.pct(m.chance / 100, 0)) with their offer."
        }
        return s
    }

    /// Nearest listed dot within hit radius.
    private func nearest(_ at: CGPoint, _ f: ScopeFrame) -> ScopeDot? {
        var best: ScopeDot?
        var bestD = CGFloat(13 * 13)
        for d in dots where d.listed && d.id != marked {
            let p = f.point(d)
            let dd = (p.x - at.x) * (p.x - at.x) + (p.y - at.y) * (p.y - at.y)
            if dd < bestD { bestD = dd; best = d }
        }
        return best
    }

    private func draw(_ ctx: inout GraphicsContext, _ f: ScopeFrame) {
        let r = f.plot
        let small = Font.ig(11.5 * scale)
        let caps = Font.ig(11 * scale, .medium)

        // Shade the region above the diagonal (positive lift).
        var helps = Path()
        helps.move(to: CGPoint(x: r.minX, y: r.maxY)); helps.addLine(to: CGPoint(x: r.minX, y: r.minY))
        helps.addLine(to: CGPoint(x: r.maxX, y: r.minY)); helps.closeSubpath()
        ctx.fill(helps, with: .linearGradient(Gradient(colors: [Color.fg.opacity(0.07), Color.fg.opacity(0.012)]),
                                              startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.midY)))

        // Grid, intersection crosses and tick labels. Ticks yield to the marked person's own values.
        let at = dots.first { $0.id == marked }.map { f.point($0) }
        var grid = Path(), crosses = Path()
        var t = 0.0
        while t <= f.top + 0.01 {
            let x = f.x(t).rounded(), y = f.y(t).rounded()
            if t > 0 {
                grid.move(to: CGPoint(x: x, y: r.minY)); grid.addLine(to: CGPoint(x: x, y: r.maxY))
                grid.move(to: CGPoint(x: r.minX, y: y)); grid.addLine(to: CGPoint(x: r.maxX, y: y))
            }
            let everyOther = Int((t / 20).rounded()) % 2 == 0
            // Label the origin once, on the y axis.
            if t > 0, !compact || everyOther, at.map({ abs($0.x - x) > 30 * scale }) ?? true {
                ctx.draw(Text(Format.pct(t / 100, 0)).font(small).foregroundColor(Theme.muted), at: CGPoint(x: x, y: r.maxY + 5), anchor: .top)
            }
            if !compact || t == 0 || t >= f.top - 0.01, at.map({ abs($0.y - y) > 17 * scale }) ?? true {
                ctx.draw(Text(Format.pct(t / 100, 0)).font(small).foregroundColor(Theme.muted), at: CGPoint(x: r.minX - 6, y: y), anchor: .trailing)
            }
            if !compact, t > 0 {
                var u = 20.0
                while u <= f.top + 0.01 {
                    let cy = f.y(u).rounded()
                    crosses.move(to: CGPoint(x: x - 3, y: cy)); crosses.addLine(to: CGPoint(x: x + 3, y: cy))
                    crosses.move(to: CGPoint(x: x, y: cy - 3)); crosses.addLine(to: CGPoint(x: x, y: cy + 3))
                    u += 20
                }
            }
            t += 20
        }
        ctx.stroke(grid, with: .color(ChartInk.grid), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [0.01, 4]))
        ctx.stroke(crosses, with: .color(Color.fg.opacity(0.16)), lineWidth: 1)
        var axes = Path()
        axes.move(to: CGPoint(x: r.minX, y: r.minY)); axes.addLine(to: CGPoint(x: r.minX, y: r.maxY)); axes.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        ctx.stroke(axes, with: .color(Color.fg.opacity(0.26)), lineWidth: 1)

        // Diagonal, labelled where no dots overlap it.
        var line = Path()
        line.move(to: CGPoint(x: r.minX, y: r.maxY)); line.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        ctx.stroke(line, with: .color(Color.fg.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        // Place the label as far along as possible without overrunning the plot.
        let name = ctx.resolve(Text("No difference").font(caps).foregroundColor(Theme.muted))
        let nameWidth = name.measure(in: CGSize(width: 1000, height: 100)).width
        let length = (r.width * r.width + r.height * r.height).squareRoot()
        if nameWidth + 24 < length {
            let t = min(0.8, 1 - (nameWidth / 2 + 10) / length)
            var along = ctx
            along.translateBy(x: r.minX + r.width * t, y: r.maxY - r.height * t)
            along.rotate(by: .radians(-atan2(Double(r.height), Double(r.width))))
            along.draw(name, at: CGPoint(x: 0, y: 5), anchor: .top)
        }

        // Draw order: filtered-out (faint), comparison group (rings), everyone else.
        let quiet = marked != nil
        let rad: CGFloat = compact ? 2.1 : 2.7
        func mark(_ d: ScopeDot, _ alpha: Double) {
            let p = f.point(d)
            if d.control {
                ctx.stroke(Path(ellipseIn: CGRect(x: p.x - rad - 0.4, y: p.y - rad - 0.4, width: rad * 2 + 0.8, height: rad * 2 + 0.8)),
                           with: .color(Color.fg.opacity(min(alpha * 1.25, 1))), lineWidth: 1.1)
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - rad, y: p.y - rad, width: rad * 2, height: rad * 2)), with: .color(Color(hex: 0x8CC2FF).opacity(min(1, alpha * 1.3))))
            }
        }
        var stems = Path()
        for d in dots where d.listed && d.chance > d.base + 0.3 {
            let p = f.point(d)
            stems.move(to: CGPoint(x: p.x, y: p.y + rad)); stems.addLine(to: CGPoint(x: p.x, y: f.y(d.base)))
        }
        ctx.stroke(stems, with: .color(ChartInk.color(0).opacity(quiet ? 0.1 : 0.2)), lineWidth: 1)
        for d in dots where !d.listed && d.id != marked { mark(d, 0.1) }
        for d in dots where d.listed && d.control && d.id != marked { mark(d, quiet ? 0.36 : 0.62) }
        for d in dots where d.listed && !d.control && d.id != marked { mark(d, quiet ? 0.36 : 0.62) }

        if let h = dots.first(where: { $0.id == hover }) {
            let p = f.point(h)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(Color.fg))
            ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)), with: .color(Color.fg.opacity(0.6)), lineWidth: 1)
        }

        // Marked person: leader lines to both axes, a ring, and their values on the axes.
        if let m = dots.first(where: { $0.id == marked }) {
            let p = f.point(m)
            var cross = Path()
            cross.move(to: CGPoint(x: p.x, y: p.y)); cross.addLine(to: CGPoint(x: p.x, y: r.maxY))
            cross.move(to: CGPoint(x: p.x, y: p.y)); cross.addLine(to: CGPoint(x: r.minX, y: p.y))
            ctx.stroke(cross, with: .color(Color.fg.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 13, y: p.y - 13, width: 26, height: 26)), with: .color(ChartInk.color(0).opacity(0.18)))
            ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 7.5, y: p.y - 7.5, width: 15, height: 15)), with: .color(Color.fg.opacity(0.92)), lineWidth: 1.4)
            if m.control {
                ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 3.2, y: p.y - 3.2, width: 6.4, height: 6.4)), with: .color(Color.fg), lineWidth: 1.4)
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3.4, y: p.y - 3.4, width: 6.8, height: 6.8)), with: .color(Color.fg))
            }
            let bold = Font.ig(11.5 * scale, .medium)
            func tag(_ value: Double, at: CGPoint, anchor: UnitPoint) {
                let text = ctx.resolve(Text(Format.pct(value / 100, 0)).font(bold).foregroundColor(Theme.ink))
                let s = text.measure(in: CGSize(width: 200, height: 40))
                let w = s.width + 10, h = s.height + 3
                let box = CGRect(x: max(at.x - w * anchor.x, 0), y: at.y - h * anchor.y, width: w, height: h)
                ctx.fill(Path(roundedRect: box, cornerRadius: 5, style: .continuous), with: .color(Theme.text))
                ctx.draw(text, at: CGPoint(x: box.midX, y: box.midY), anchor: .center)
            }
            tag(m.base, at: CGPoint(x: min(max(p.x, r.minX + 14), r.maxX - 14), y: r.maxY + 3), anchor: .top)
            tag(m.chance, at: CGPoint(x: r.minX - 3, y: min(max(p.y, r.minY + 2), r.maxY - 2)), anchor: .trailing)
        }
    }
}

/// Hover tag that follows the pointer.
private struct ScopeTag: View {
    let dot: ScopeDot
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(dot.name).textStyle(.label).foregroundStyle(Theme.text)
            Text("\(Format.pct(dot.base / 100, 0)) with no offer · \(Format.pct(dot.chance / 100, 0)) with theirs")
                .textStyle(.small).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        // Opaque so marks and legend don't show through.
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.raised))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.fg.opacity(0.2)))
        // Composite first so the group casts a single shadow instead of one per subview.
        .compositingGroup()
        .shadow(color: Color.shade.opacity(0.45), radius: 10, y: 4)
        .fixedSize()
    }
}

private struct ScopeLegend: View {
    var upright = false
    var body: some View {
        let layout = upright ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            HStack(spacing: 7) {
                Circle().fill(Color(hex: 0x8CC2FF)).frame(width: 6, height: 6).frame(width: 8)
                Text("Decided by Ignitris").textStyle(.small).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 7) {
                Circle().strokeBorder(Color.fg.opacity(0.8), lineWidth: 1.1).frame(width: 8, height: 8)
                Text("Kept on your usual offer").textStyle(.small).foregroundStyle(Theme.muted)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityHidden(true)
    }
}

/// Axis title with a direction arrow.
private struct AxisName: View {
    let text: String
    let up: Bool
    var body: some View {
        HStack(spacing: 6) {
            if up { Glyph("arrow.up", size: 9.5).foregroundStyle(Theme.muted) }
            Text(text).eyebrow(Theme.muted).lineLimit(1)
            if !up { Glyph("arrow.right", size: 9.5).foregroundStyle(Theme.muted) }
        }
        .accessibilityHidden(true)
    }
}

/// Panel with no selection: scope plus status breakdown.
private struct ScopePanel: View {
    let everyone: [PersonRow]
    let rows: [PersonRow]
    /// Rows matching every filter except status; feeds the status tiles.
    let facet: [PersonRow]
    @Binding var status: String
    let select: (String) -> Void
    @Environment(\.textScale) private var scale

    // At default sizes everything fits and the plot takes the remaining height. With large text or a short window
    // the plot keeps a minimum readable height and the panel scrolls.
    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 12) {
                    card
                    StatusTiles(rows: facet, status: $status)
                }
                .frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var card: some View {
        let listed = Set(rows.map(\.id))
        let above = rows.filter { $0.chance > $0.person.p0 + 0.005 }.count
        let share = rows.isEmpty ? 0 : Double(above) / Double(rows.count)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("The scope").eyebrow()
                    HStack(alignment: .lastTextBaseline, spacing: 8) {
                        Numeral(Format.int(Double(above)), style: .bigMetric)
                        Text("of \(Format.int(Double(rows.count)))").textStyle(.title).foregroundStyle(Theme.muted)
                    }
                    Text("sit above the line: their offer lifts their chance.").textStyle(.label).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 10)
                RingGauge(share: share, size: 54, line: 4.5) {
                    Text(Format.pct(share, 0)).textStyle(.label).fontWeight(.semibold).foregroundStyle(Theme.text)
                }
                .padding(.top, 2)
            }
            .accessibilityElement(children: .combine)
            AxisName(text: "Chance with their offer", up: true).padding(.top, 16)
            let roomy = scale <= 1.15
            Scope(dots: everyone.map { ScopeDot($0, listed: listed.contains($0.id)) }, select: select)
                .frame(minHeight: 210, maxHeight: 420)
                // Legend sits in the empty region below the diagonal, behind the plot so hover tags cover it. Below the plot
                // at large text sizes.
                .background(alignment: .bottomTrailing) {
                    if roomy { ScopeLegend(upright: true).padding(.trailing, 24).padding(.bottom, 38).allowsHitTesting(false) }
                }
                .padding(.top, 4)
            AxisName(text: "Chance with no offer", up: false)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 3)
            if !roomy {
                ViewThatFits(in: .horizontal) {
                    ScopeLegend()
                    ScopeLegend(upright: true)
                }
                .padding(.top, 10)
            }
            Text("Each dot is a person: the higher it sits above the dashed line, the more their offer lifts their chance.")
                .textStyle(.label).foregroundStyle(Theme.text.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel()
    }
}

/// Status breakdown tiles. Click to filter; click again to clear.
private struct StatusTiles: View {
    let rows: [PersonRow]
    @Binding var status: String
    @Environment(\.textScale) private var scale

    var body: some View {
        let kinds = PeopleStatus.all
        VStack(spacing: 12) {
            HStack(spacing: 12) { tile(kinds[0]); tile(kinds[1]) }
            HStack(spacing: 12) { tile(kinds[2]); tile(kinds[3]) }
        }
    }

    private func tile(_ k: PeopleStatus.Kind) -> some View {
        let n = rows.filter { $0.status.kind.rawValue == k.key }.count
        let on = status == k.key
        return Button { status = on ? "all" : k.key } label: {
            StatTile(label: k.label, value: Format.int(Double(n)), tone: k.tone) {
                InkBar(share: rows.isEmpty ? 0 : Double(n) / Double(rows.count)).padding(.top, 10)
            }
            // Large text wraps longer names to two lines.
            .frame(height: 122 + max(0, scale - 1) * 80)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .opacity(status == "all" || on ? 1 : 0.4)
        .help(on ? "Show every status again" : "Show only these people")
        .accessibilityLabel("\(k.label): \(n)")
        .accessibilityHint(on ? "Shows every status again" : "Shows only these people")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: One person

/// Person file: identity, scope position, offer, reasons, history.
struct PersonDetail: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let person: Person
    /// Population for the scope; omitted when empty.
    private var everyone: [PersonRow] = []
    private var listed: Set<String> = []
    /// Adds a Close button when set.
    private var close: (() -> Void)? = nil
    @State private var changing = false

    init(ws: Workspace, person: Person) {
        self.ws = ws; self.person = person
    }

    fileprivate init(ws: Workspace, person: Person, everyone: [PersonRow], listed: Set<String>, close: @escaping () -> Void) {
        self.ws = ws; self.person = person; self.everyone = everyone; self.listed = listed; self.close = close
    }

    var body: some View {
        let p = person
        let prog = ws.programs[p.program]
        VStack(spacing: 12) {
            PersonHeader(ws: ws, person: p, program: prog?.name ?? p.program, close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Card(padding: 16) { ChanceBlock(ws: ws, person: p, everyone: everyone, listed: listed) }
                    // Reasons sit directly under the chance they explain.
                    Card(padding: 16) { Reasons(person: p) }
                    if let prog {
                        Card(padding: 16) {
                            OfferBlock(ws: ws, person: p, prog: prog, changing: $changing)
                            Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 16)
                            Ladder(ws: ws, person: p, prog: prog)
                        }
                    }
                    Card(padding: 16) { PriceSense(sens: p.sens) }
                    Card(padding: 16) { Timeline(ws: ws, person: p) }
                }
                .padding(.bottom, 30)
            }
            .scrollContentBackground(.hidden)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .footFade(30)
        }
        .sheet(isPresented: $changing) {
            if let prog { ChangeOfferSheet(ws: ws, person: p, prog: prog) }
        }
    }
}

private struct PersonHeader: View {
    let ws: Workspace
    let person: Person
    let program: String
    let close: (() -> Void)?

    var body: some View {
        let p = person
        let st = ws.status(p)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Initials(name: p.name, size: 46, round: true).padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .center) {
                        Text("Person").eyebrow(Theme.muted)
                        Spacer(minLength: 6)
                        if let close {
                            // Same size as row Approve/Decline; avoids introducing a fourth button height.
                            Button(action: close) { Label("Close", systemImage: "xmark") }
                                .controlSize(.regular)
                                .keyboardShortcut(.cancelAction)
                                .help("Close (Esc)")
                        }
                    }
                    .frame(minHeight: 22)
                    Text(p.name).textStyle(.title).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
                    Text("\(p.contact) · \(p.club) · \(program)").textStyle(.label).foregroundStyle(Theme.muted)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { chips(st) }
                VStack(alignment: .leading, spacing: 6) { chips(st) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(fill: Theme.cardTop)
        // Match the card radius so both edges align.
        .litEdge(radius: 15)
    }

    @ViewBuilder private func chips(_ st: PersonStatus) -> some View {
        Chip(text: st.label, color: Theme.statusColor(st.kind))
        Chip(text: person.isIgnitris ? "Decided by Ignitris" : "Kept on your usual offer", color: person.isIgnitris ? Theme.text : Theme.neutral)
    }
}

/// Headline chance with the offer, and its rank among everyone.
private struct ChanceBlock: View {
    let ws: Workspace
    let person: Person
    let everyone: [PersonRow]
    let listed: Set<String>
    @Environment(AppModel.self) private var model

    var body: some View {
        let chance = person.chances[safe: ws.given(person)] ?? person.p0
        VStack(alignment: .leading, spacing: 0) {
            Text("Chance with their offer").eyebrow()
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                Numeral(Format.pct(chance / 100, 1), style: .bigMetric)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Format.pct(person.p0 / 100, 1)) with no offer").textStyle(.label).foregroundStyle(Theme.text)
                    Text(lift(chance - person.p0)).textStyle(.small).foregroundStyle(Theme.muted)
                }
            }
            .padding(.top, 4)
            .accessibilityElement(children: .combine)
            if !everyone.isEmpty {
                Scope(dots: everyone.map { ScopeDot($0, listed: listed.contains($0.id) || $0.id == person.id) }, marked: person.id, compact: true) { model.personID = $0 }
                    .frame(height: 116)
                    .padding(.top, 10)
                AxisName(text: "Chance with no offer", up: false)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 3)
                ViewThatFits(in: .horizontal) {
                    ScopeLegend()
                    ScopeLegend(upright: true)
                }
                .padding(.top, 8)
            }
        }
    }

    private func lift(_ d: Double) -> String {
        abs(d) < 0.05 ? "The offer makes no difference" : "\(Format.pts(d / 100)) from the offer"
    }
}

struct OfferBlock: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let person: Person
    let prog: Program
    @Binding var changing: Bool

    var body: some View {
        let g = ws.given(person)
        let rung = prog.rungs[safe: g]
        let ap = ws.approval(of: person)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Offer").eyebrow()
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(rung?.label ?? "No offer").textStyle(.title).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Numeral(Format.price(rung?.cost ?? 0), style: .metric)
                }
                if let dest = ws.actionByPerson[person.id]?.dest {
                    HStack(spacing: 7) {
                        Glyph(Self.icons[dest] ?? "arrow.up.right", size: 11).foregroundStyle(Theme.muted)
                            .frame(width: 16)
                        Text(where_(dest)).textStyle(.label).foregroundStyle(Theme.muted)
                    }
                }
            }
            if let o = ws.state.overrides[person.id] {
                Note(text: "Changed by \(o.by): \(o.reason)", icon: "pencil.circle")
            }
            if ap == "pending" {
                VStack(alignment: .leading, spacing: 10) {
                    Text("This offer is over \(Format.usd(ws.meta.approvalOver)), so it waits for a manager’s yes. If nobody decides by \(Format.sendTime), \(prog.rungs[safe: ws.fallbackRung(person)]?.label.lowercased() ?? "the best smaller offer") goes out instead.")
                        .textStyle(.label).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button("Approve") { model.approve(person) }.buttonStyle(.primaryAction)
                        Button("Decline") { model.decline(person) }
                    }
                    .controlSize(.large)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.butter.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.butter.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            } else if let ap, let d = ws.state.approvals[person.id] {
                Note(text: "\(ap == "approved" ? "Approved" : "Declined") by \(d.by), \(Format.when(d.at, now: .now)).", icon: ap == "approved" ? "checkmark.circle" : "xmark.circle")
            } else if ap == "approved" || ap == "declined" {
                Note(text: ap == "approved" ? "Approved." : "Declined.", icon: "checkmark.circle")
            }
            if ws.canChange(person) {
                Button("Change Offer…") { changing = true }.controlSize(.large)
            } else if !person.isIgnitris {
                Note(text: "People in the comparison group always get your usual offer. That’s what makes the result fair.")
            }
        }
    }

    private static let icons = ["text": "message", "email": "envelope", "desk": "person.crop.square", "phone": "phone", "call": "phone.arrow.up.right"]

    private func where_(_ dest: String) -> String {
        ["text": "Sent by text at \(Format.sendTime)", "email": "Sent by email at \(Format.sendTime)", "desk": "Shown at the front desk",
         "phone": "Offered on the phone", "call": "On the call list, by \(Format.callBy)"][dest] ?? dest
    }
}

/// Each offer as a step sized by cost, with chance and net value below. The assigned offer is highlighted.
struct Ladder: View {
    let ws: Workspace
    let person: Person
    let prog: Program

    var body: some View {
        let s = ws.settings(prog)
        let given = ws.given(person)
        VStack(alignment: .leading, spacing: 8) {
            // Gap under the heading: at default window height the file's clip falls here rather than through the chart label.
            Text("Each offer, by cost").eyebrow().padding(.bottom, 16)
            VStack(spacing: 6) {
                OfferSteps(steps: prog.rungs.map { OfferSteps.Step(label: $0.label, cost: $0.cost) }, lit: given,
                           off: Set(prog.rungs.indices.filter { $0 > s.maxRung && $0 != given }),
                           limit: ws.meta.approvalOver, limitLabel: "Over \(Format.usd(ws.meta.approvalOver)): waits for a yes",
                           height: 112, labels: false)
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow(alignment: .top) {
                        ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                            VStack(spacing: 2) {
                                Numeral(Format.price(r.cost), style: .bodyStrong, tone: Theme.text)
                                Text(r.label).textStyle(.small).foregroundStyle(k == given ? Theme.text : Theme.muted)
                                    .multilineTextAlignment(.center).lineLimit(4)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.horizontal, 3)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    LadderCaption(text: "Chance").gridCellColumns(max(prog.rungs.count, 1)).padding(.top, 10).padding(.bottom, 5)
                    GridRow {
                        ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, _ in
                            Text(Format.pct((person.chances[safe: k] ?? 0) / 100, 1)).textStyle(k == given ? .bodyStrong : .body)
                                .foregroundStyle(Theme.text).frame(maxWidth: .infinity)
                        }
                    }
                    LadderCaption(text: "Worth after cost").gridCellColumns(max(prog.rungs.count, 1)).padding(.top, 10).padding(.bottom, 5)
                    GridRow(alignment: .top) {
                        ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                            VStack(spacing: 2) {
                                Text(Format.usd((person.chances[safe: k] ?? 0) / 100 * (s.value - r.cost), 2)).textStyle(k == given ? .bodyStrong : .body)
                                    .foregroundStyle(Theme.text)
                                if k == person.best { Text("Best value").textStyle(.small).foregroundStyle(Theme.positive) }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(prog.rungs.enumerated().map { k, r in
                    let c = person.chances[safe: k] ?? 0
                    return "\(r.label), \(Format.price(r.cost)): \(Format.pct(c / 100, 1)) chance, worth \(Format.usd(c / 100 * (s.value - r.cost), 2))\(k == person.best ? ", best value" : "")\(k == given ? ", their offer" : "")"
                }.joined(separator: ". "))
            }
            Text("Worth after cost = chance × (\(Format.usd(s.value)) − the offer’s cost). Ignitris picks the highest.")
                .textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
    }
}

private struct LadderCaption: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Text(text).eyebrow(Theme.muted).fixedSize()
            Rectangle().fill(Theme.line).frame(height: 1)
        }
    }
}

/// Drivers of the chance as diverging bars from a centre line.
struct Reasons: View {
    let person: Person
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = AppModel.isSnapshot

    private let bar: CGFloat = 104

    var body: some View {
        let maxPts = max(1, person.signals.map { abs($0.points) }.max() ?? 1)
        let number = 34 * scale
        VStack(alignment: .leading, spacing: 10) {
            Text("Why").eyebrow()
            Text("What moved the chance with no offer to \(Format.pct(person.p0 / 100, 0)), in points.").textStyle(.label).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(person.signals, id: \.self) { s in
                    HStack(spacing: 10) {
                        Text(s.text).textStyle(.label).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ReasonBar(share: s.points / maxPts, grown: grown).frame(width: bar, height: 16)
                        Text((s.points > 0 ? "+" : s.points < 0 ? Format.minus : "") + Format.num(abs(s.points)))
                            .textStyle(.bodyStrong).foregroundStyle(Theme.text).frame(width: number, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .overlay(alignment: .trailing) {
                Rectangle().fill(Color.fg.opacity(0.3)).frame(width: 1).padding(.vertical, -3)
                    .padding(.trailing, number + 10 + bar / 2 - 0.5)
            }
            .padding(.top, 2)
        }
        .onAppear {
            guard !grown else { return }
            if reduceMotion { grown = true } else { withAnimation(.easeOut(duration: 0.45).delay(0.08)) { grown = true } }
        }
    }
}

/// Solid bar right for an increase, outline left for a decrease.
private struct ReasonBar: View {
    /// Signed fraction of the half width, -1...1.
    let share: Double
    let grown: Bool

    var body: some View {
        GeometryReader { g in
            let half = g.size.width / 2
            let w = max(3, half * CGFloat(min(abs(share), 1))) * (grown ? 1 : 0.02)
            ZStack(alignment: .leading) {
                if share >= 0 {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(LinearGradient(colors: [ChartInk.color(0).opacity(0.6), Color(hex: 0x8CC2FF)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: w, height: 8).offset(x: half)
                } else {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(ChartInk.down.opacity(0.14))
                        .overlay(RoundedRectangle(cornerRadius: 2.5, style: .continuous).strokeBorder(ChartInk.down.opacity(0.85), lineWidth: 1))
                        .frame(width: w, height: 8).offset(x: half - w)
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .accessibilityHidden(true)
    }
}

/// Price sensitivity on a three-step scale, with the reason.
private struct PriceSense: View {
    let sens: Sensitivity
    private static let levels = ["Low", "Medium", "High"]

    var body: some View {
        let at = Self.levels.firstIndex(of: sens.level)
        VStack(alignment: .leading, spacing: 10) {
            Text("How sensitive to price").eyebrow()
            HStack(alignment: .center, spacing: 14) {
                Text(sens.level).textStyle(.title).foregroundStyle(Theme.text)
                if let at {
                    HStack(spacing: 4) {
                        ForEach(0..<3, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(i <= at ? ChartInk.color(0).opacity(0.55 + 0.2 * Double(i)) : Color.fg.opacity(0.1))
                                .frame(height: 5)
                        }
                    }
                    .frame(maxWidth: 150)
                    .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(sens.why, id: \.self) { why in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        RoundedRectangle(cornerRadius: 1).strokeBorder(Color.fg.opacity(0.55), lineWidth: 1).frame(width: 6, height: 6)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
                        Text(why).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

struct Timeline: View {
    let ws: Workspace
    let person: Person
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Timeline").eyebrow()
            Rail(entries: person.timeline.map { e in
                // Rail renders the top line small and faint, so it carries the source system and the timestamp goes below.
                Rail.Entry(when: e.source, text: e.text, detail: Format.when(ws.clock.at(e.t), now: .now).upperFirst,
                           tone: e.source == "Ignitris" ? Theme.text : nil)
            }, lead: false)
        }
    }
}

// MARK: Changing an offer

struct ChangeOfferSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let person: Person
    let prog: Program
    @State private var choice: Int
    @State private var reason = ""
    /// 0 offer, 1 reason, 2 check.
    @State private var step = 0
    /// Validation message shown when Continue is pressed with missing input.
    @State private var nudge: String? = nil

    init(ws: Workspace, person: Person, prog: Program, startAt: Int = 0) {
        self.ws = ws; self.person = person; self.prog = prog
        let now = ws.given(person)
        // Snapshot support: later steps start with a different offer and a reason filled in.
        let pick = startAt > 0 ? (now == 0 ? min(1, prog.rungs.count - 1) : 0) : now
        _choice = State(initialValue: pick)
        _reason = State(initialValue: startAt > 1 ? "Already agreed this at the desk" : "")
        _step = State(initialValue: startAt)
    }

    var body: some View {
        let now = ws.given(person)
        StepSheet(steps: ["Offer", "Reason", "Check"], current: step) {
            VStack(alignment: .leading, spacing: 18) {
                StepWho(name: person.name, line: "\(person.club) · \(prog.name)")
                switch step {
                case 0: offers(now)
                case 1: why
                default: check(now)
                }
            }
        } foot: {
            VStack(alignment: .leading, spacing: 14) {
                if let nudge { StepMissing(lines: [nudge]).transition(.opacity) }
                HStack(spacing: 10) {
                    Button("Cancel") { dismiss() }
                        .buttonStyle(StepQuietStyle(leads: true))
                        .keyboardShortcut(.cancelAction)
                    Spacer(minLength: 0)
                    if step > 0 { StepBackButton { nudge = nil; step -= 1 } }
                    StepGoButton(title: step == 2 ? "Change Offer" : "Continue") { goOn(now) }
                }
            }
            .animation(.easeOut(duration: 0.16), value: nudge)
        }
    }

    private func offers(_ now: Int) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeading(title: "Which offer should they get?", sub: "Staff know things Ignitris doesn’t. Pick the one that fits.")
            VStack(spacing: 8) {
                ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                    let notes = [k == now ? "Has it now" : nil, k == person.best ? "Best value" : nil,
                                 "\(Format.pct((person.chances[safe: k] ?? 0) / 100, 1)) chance"].compactMap { $0 }
                    StepChoice(title: r.label, caption: notes.joined(separator: " · "), on: k == choice,
                               pick: { choice = k; nudge = nil }) {
                        Glyph(r.cost > 0 ? "gift" : "xmark", size: 13 * scale).frame(width: 20)
                    } trail: {
                        Text(r.cost > 0 ? Format.price(r.cost) : "Free").font(.ig(14 * scale, .medium)).monospacedDigit()
                            .foregroundStyle(Theme.text)
                    }
                }
            }
        }
    }

    private var why: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeading(title: "Why change it?", sub: "Your reason goes in the audit trail with the change, so it still makes sense later.")
            ConsoleField(prompt: "For example: already agreed this at the desk", text: $reason) { goOn(ws.given(person)) }
        }
    }

    private func check(_ now: Int) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeading(title: "Check the change", sub: "Ignitris sends the new offer instead, and keeps a note of who changed it and why.")
            VStack(spacing: 0) {
                line("From", prog.rungs[safe: now])
                Rectangle().fill(StepLook.fieldEdge).frame(height: 1)
                line("To", prog.rungs[safe: choice])
                Rectangle().fill(StepLook.fieldEdge).frame(height: 1)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Reason").font(.ig(13 * scale)).foregroundStyle(Theme.muted).frame(width: 60, alignment: .leading)
                    Text(reason.trimmingCharacters(in: .whitespaces)).font(.ig(14 * scale)).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16).padding(.vertical, 13)
            }
            .background(StepLook.field, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(StepLook.fieldEdge, lineWidth: 1))
        }
    }

    private func line(_ label: String, _ rung: Rung?) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.ig(13 * scale)).foregroundStyle(Theme.muted).frame(width: 60, alignment: .leading)
            Text(rung?.label ?? "No offer").font(.ig(14 * scale, .medium)).foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            Text((rung?.cost ?? 0) > 0 ? Format.price(rung?.cost ?? 0) : "Free").font(.ig(14 * scale, .medium)).monospacedDigit()
                .foregroundStyle(Theme.text)
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
    }

    private func goOn(_ now: Int) {
        switch step {
        case 0:
            if choice == now { nudge = "Pick a different offer to change it."; return }
        case 1:
            if reason.trimmingCharacters(in: .whitespaces).isEmpty { nudge = "Give a reason to change it."; return }
        default:
            model.changeOffer(person, to: choice, reason: reason.trimmingCharacters(in: .whitespaces))
            dismiss()
            return
        }
        nudge = nil
        step += 1
    }
}
