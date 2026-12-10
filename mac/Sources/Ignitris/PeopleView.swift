import SwiftUI
import IgnitrisCore

// People: everyone in play. On the left the list, on the right a fixed panel. With nobody picked the panel is
// "the scope", a plot of everyone: how likely each person is with no offer against how likely with theirs. With a
// person picked it is their file: who they are, where they sit on the scope, their offer, why, and what happened.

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
        // Worked out once for this data, these filters and this order: a click or an arrow key changes who is
        // picked, not who is listed.
        listing.bring(ws: ws, data: "\(model.record?.id ?? "")/\(model.record?.snapshotSHA256 ?? "")", filter: filter, sort: sort)
        let everyone = listing.everyone
        let rows = listing.rows
        let selected = model.personID.flatMap { ws.people[$0] }
        return GeometryReader { geo in
            // About 1240 points of window. Narrower than that, the panel only shows once someone is picked.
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

                // A plain side panel. (SwiftUI's .inspector mislays this screen on macOS 26.)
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
            // The same margins as every other page: 28 either side, 24 above.
            .padding(.horizontal, PageSize.side).padding(.top, PageSize.top).padding(.bottom, 16)
            .animation(reduceMotion || AppModel.isSnapshot ? nil : .easeOut(duration: 0.18), value: selected?.id)
        }
    }

    /// Everyone in the workspace, as rows.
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

/// The rows of the list, kept from one pass of the screen to the next. Building a row for everyone, filtering and
/// sorting is work in proportion to the number of people; it is done when the data, the filters or the order
/// change, and never because a different person was picked. The list is handed the same array until then.
@MainActor
private final class PeopleListing {
    private var data: String?
    private var filter = PeopleFilter()
    private var sort: [KeyPathComparator<PersonRow>] = []
    private(set) var everyone: [PersonRow] = []
    /// The people in the list, in its order.
    private(set) var rows: [PersonRow] = []
    /// The people who match every filter but status, for the status tiles.
    private(set) var facet: [PersonRow] = []
    private(set) var listed: Set<String> = []

    nonisolated init() {}

    /// `data` names the gym's data; every change made to it adds to the workspace's history.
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

/// What the list can be put in order by. Each is a column when there is room for it.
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

    /// What a click on a column heading does, the way a table does it: a new column sorts upwards, the same
    /// column again turns the order round.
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

    // The search box sits in a row whose layout never changes, so typing (which brings up Clear Filters) can't
    // rebuild it and take the cursor away mid-word.
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // In a narrow column the search box takes a row of its own, so its prompt is never squeezed. Which of the
            // two is used depends only on the width, never on what is typed.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    // The search takes the room before the gap does, so its prompt is never cut short.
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

    /// The order of the list. Every column heading does the same; this also reaches the ones a narrow list folds away.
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

/// The four kinds of status, in the words the filter uses, and the tile colour each one gets.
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

/// A menu that looks like a small field: what is picked, and a small arrow. A dot and a darker edge when it
/// narrows the list.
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
            // The same white box and hairline as the search field and the count beside it: one family of controls.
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

/// The list of people: the app's one list, with the People columns. When the list is narrow, facts fold under
/// others rather than going: last activity under the status, the program under the location, then the location,
/// the offer and at last the chance and the status under the name.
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
                        // With the location and the offer under the name, the contact gives up its line. It is
                        // still in the person's file, and in what VoiceOver reads.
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
                // The same ink for everyone. (The comparison group's offers used to be grey, with nothing on the
                // page to say why: it read as a mistake. The group is a filter, and is named in the person's file.)
                Text(row.offer).textStyle(cell.folded ? .label : .body).foregroundStyle(Theme.text)
                    .lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            case .chance:
                if cell.folded {
                    // Under the name there is no room for a bar: the number, with its name.
                    Text("\(Format.pct(row.chance / 100, 0)) chance").textStyle(.label).foregroundStyle(Theme.text).lineLimit(1)
                } else {
                    // The number keeps its width; the bar takes what is left of the column.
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
            // A shorter bar before anything has to fold, a longer one as soon as there is room.
            column(.chance, .flexible(min: 40 * s + 33, max: 40 * s + 55, weight: 4), under: .name, order: 4),
            column(.status, .fixed(150 * s), under: .name, order: 5),
            column(.last, .fixed(134 * s), under: .status, order: 0),
        ]
    }

    /// What VoiceOver reads for a person: every fact with its name, whichever columns are showing.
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

/// One person on the scope.
private struct ScopeDot: Identifiable {
    let id: String
    let name: String
    /// The chance with no offer, in %.
    let base: Double
    /// The chance with their offer, in %.
    let chance: Double
    let control: Bool
    /// Whether the person is in the list. People filtered out are dimmed.
    let listed: Bool

    init(_ r: PersonRow, listed: Bool) {
        id = r.id; name = r.name; base = r.person.p0; chance = r.chance; control = !r.person.isIgnitris
        self.listed = listed
    }
}

/// Where things sit in the scope's drawing, shared by the drawing and the pointer.
private struct ScopeFrame {
    let plot: CGRect
    /// The top of both scales, in %.
    let top: Double

    init(size: CGSize, top: Double, scale: CGFloat, compact: Bool) {
        let left = (37 * scale).rounded(), bottom = (20 * scale).rounded()
        // Room on the right for half of the last number on the scale.
        plot = CGRect(x: left, y: 9, width: max(size.width - left - (15 * scale).rounded(), 20).rounded(.down),
                      height: max(size.height - bottom - 9, 20).rounded(.down))
        self.top = top
    }

    func x(_ v: Double) -> CGFloat { plot.minX + plot.width * CGFloat(v / top) }
    func y(_ v: Double) -> CGFloat { plot.maxY - plot.height * CGFloat(v / top) }
    func point(_ d: ScopeDot) -> CGPoint { CGPoint(x: x(d.base), y: y(d.chance)) }
}

/// Everyone in play as a plot. Across: the chance with no offer. Up: the chance with their offer. On the dashed
/// line the offer makes no difference; the higher above it, the more it helps. The comparison group is drawn as
/// rings. One person can be marked.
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

    /// The person in the list nearest the pointer, if one is close.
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

        // Above the line, where an offer helps, the ground is a shade lighter.
        var helps = Path()
        helps.move(to: CGPoint(x: r.minX, y: r.maxY)); helps.addLine(to: CGPoint(x: r.minX, y: r.minY))
        helps.addLine(to: CGPoint(x: r.maxX, y: r.minY)); helps.closeSubpath()
        ctx.fill(helps, with: .linearGradient(Gradient(colors: [Color.fg.opacity(0.07), Color.fg.opacity(0.012)]),
                                              startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.midY)))

        // The grid, a small cross where the lines meet, and the scales. A number on a scale steps aside for
        // the marked person's own.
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
            // The corner is named once, on the upright scale: a second "0%" under it only crowds it.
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

        // The line of no difference, with its name set along it where nobody is.
        var line = Path()
        line.move(to: CGPoint(x: r.minX, y: r.maxY)); line.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        ctx.stroke(line, with: .color(Color.fg.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        // The name sits as far along the line as it can without running past the end of the plot.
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

        // People. Those filtered out first and faint, then the comparison group as rings, then everyone else.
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

        // The person under the pointer.
        if let h = dots.first(where: { $0.id == hover }) {
            let p = f.point(h)
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(Color.fg))
            ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)), with: .color(Color.fg.opacity(0.6)), lineWidth: 1)
        }

        // The marked person: lines out to both scales, a ring, and their two numbers on the scales.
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

/// The name that follows the pointer over the scope.
private struct ScopeTag: View {
    let dot: ScopeDot
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(dot.name).textStyle(.label).foregroundStyle(Theme.text)
            Text("\(Format.pct(dot.base / 100, 0)) with no offer · \(Format.pct(dot.chance / 100, 0)) with theirs")
                .textStyle(.small).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        // Solid, so the marks and the key under it can't show through the words.
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.raised))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.fg.opacity(0.2)))
        // One shape casts the shadow. Without this the words and pills inside each cast their own, as smudges.
        .compositingGroup()
        .shadow(color: Color.shade.opacity(0.45), radius: 10, y: 4)
        .fixedSize()
    }
}

/// What the marks on the scope mean.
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

/// The name of one of the scope's two scales, with an arrow the way it runs.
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

/// The side panel with nobody picked: the scope over everyone, and how the list splits by status.
private struct ScopePanel: View {
    let everyone: [PersonRow]
    /// The people in the list.
    let rows: [PersonRow]
    /// The people who match every filter but status, for the status tiles.
    let facet: [PersonRow]
    @Binding var status: String
    let select: (String) -> Void
    @Environment(\.textScale) private var scale

    // In a window of the usual size everything fits and the plot takes the room left over. With large text or a
    // short window the plot keeps a height it can be read at, and the panel scrolls instead.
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
                // Nobody sits under the line, so the key to the marks goes there, behind the plot so a name tag
                // covers it. Large text gets it underneath.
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

/// How the list splits by status, on colour tiles. A click on one narrows the list to it; again, and everyone is back.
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
            // Large text sets the longer names on two lines.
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

/// A person's file: who they are, where they sit on the scope, their offer, why, and what has happened.
struct PersonDetail: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let person: Person
    /// Everyone, for the scope. Without them the scope is left out.
    private var everyone: [PersonRow] = []
    private var listed: Set<String> = []
    /// Set where the file can be closed: adds the Close button.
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
                    // Why comes straight after the chance, so the reason is on screen with the number it explains.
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
            // The file is longer than the window: it fades out at the foot so the cut reads as more below.
            .footFade(30)
        }
        .sheet(isPresented: $changing) {
            if let prog { ChangeOfferSheet(ws: ws, person: p, prog: prog) }
        }
    }
}

/// The top of the file.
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
                            // The size of Approve and Decline on a row: one of the three button heights, not a fourth.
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
        // The same corner as the card under it, so the two edges lie on one line.
        .litEdge(radius: 15)
    }

    @ViewBuilder private func chips(_ st: PersonStatus) -> some View {
        Chip(text: st.label, color: Theme.statusColor(st.kind))
        Chip(text: person.isIgnitris ? "Decided by Ignitris" : "Kept on your usual offer", color: person.isIgnitris ? Theme.text : Theme.neutral)
    }
}

/// The person's chance with their offer, set large, and where that puts them among everyone else.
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

/// Every offer as a step as tall as its cost, with the chance under it and what it's worth after its cost. The one
/// this person gets is lit.
struct Ladder: View {
    let ws: Workspace
    let person: Person
    let prog: Program

    var body: some View {
        let s = ws.settings(prog)
        let given = ws.given(person)
        VStack(alignment: .leading, spacing: 8) {
            // Room under the heading before the drawing's own label. In a window of the usual height the file is
            // cut just here, and the cut then falls in this gap instead of through that label.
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

/// A row's name in the table under the steps: wide capitals and a hairline.
private struct LadderCaption: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Text(text).eyebrow(Theme.muted).fixedSize()
            Rectangle().fill(Theme.line).frame(height: 1)
        }
    }
}

/// What moved this person's chance, as bars growing right (up) and left (down) from a centre line.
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
            // One centre line through every row.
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

/// One bar: solid to the right for a rise, an outline to the left for a fall.
private struct ReasonBar: View {
    /// −1…1 of the half width.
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

/// How much a lower price is likely to matter to this person, on three steps, and why.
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
                // The rail sets its top line small and faint, so that line carries the system the entry came from
                // and the time goes underneath, where it is easy to read.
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
    /// Offer, Reason, Check.
    @State private var step = 0
    /// What Continue still needs, said when it is pressed.
    @State private var nudge: String? = nil

    init(ws: Workspace, person: Person, prog: Program, startAt: Int = 0) {
        self.ws = ws; self.person = person; self.prog = prog
        let now = ws.given(person)
        // For pictures of the later steps: a different offer and a reason already given.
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
