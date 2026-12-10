import SwiftUI
import IgnitrisCore

// The decision desk before the send time.
//  • The title and one sentence, with a ring on the right that fills as today's offers over the limit are decided.
//  • The four lists as pill tabs, and the one thing to do next as a white pill.
//  • The bench: one wide card that draws what the list holds. The offers stand as slabs, as tall as what they
//    cost. One is lit (the offer most of the rows are on, or the offer of the person picked); a hairline runs from
//    it to the dollars at stake; and the people are counted location by location. Pick a row and the bench shows
//    that person instead, with the decision to make. In a short window it folds down to a band.
//  • The list, on the app's one list (ConsoleList): the same headings, rows, keys and VoiceOver as People.

struct ApprovalsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let ws: Workspace
    @State private var confirmAll = false
    @State private var selection: ActionRow.ID?
    /// Highest chance first, until a column heading is clicked.
    @State private var sort = [KeyPathComparator(\ApprovalLine.chance, order: .reverse)]
    @State private var listing = ApprovalListing()

    init(ws: Workspace, selecting: ActionRow.ID? = nil) {
        self.ws = ws
        _selection = State(initialValue: selecting)
    }

    var body: some View {
        let filter = model.approvalsFilter
        // Worked out once for this data, this tab and this order: a click or an arrow key changes who is picked,
        // not what is listed.
        listing.bring(ws: ws, data: "\(model.record?.id ?? "")/\(model.record?.snapshotSHA256 ?? "")", filter: filter, sort: sort)
        let desk = listing.desk
        let picked = selection.flatMap { listing.line($0) }
        return GeometryReader { geo in
            // The page fills the window, with the tallest bench that still leaves the list a few rows. When large
            // text in a small window leaves no room even for the band, the page scrolls and the list keeps a
            // useful height.
            ViewThatFits(in: .vertical) {
                page(.tall, in: geo.size, filter: filter, desk: desk, picked: picked)
                page(.low, in: geo.size, filter: filter, desk: desk, picked: picked)
                page(.band, in: geo.size, filter: filter, desk: desk, picked: picked)
                ScrollView(.vertical) { page(.band, in: geo.size, filter: filter, desk: desk, picked: picked, scrolls: true) }
                    .scrollBounceBehavior(.basedOnSize)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        // minWidth/minHeight 0: wrapped text here must never set the window's minimum size (see ConsoleShell).
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        // A person picked on one tab is never carried to the next.
        .onChange(of: filter) { selection = nil }
        .confirmationDialog("Approve all \(desk.pending) offers?", isPresented: $confirmAll, titleVisibility: .visible) {
            Button("Approve All \(desk.pending)") { model.approveAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They go out at \(Format.sendTime). Each approval is recorded in your name in the audit trail.")
        }
        #if DEBUG
        .onAppear {
            // `--approvals-pick 3` opens the fourth row in a snapshot, where nobody can click.
            if AppModel.isSnapshot, selection == nil, let i = CommandLine.arguments.firstIndex(of: "--approvals-pick"),
               let n = CommandLine.arguments[safe: i + 1].flatMap({ Int($0) }), let line = listing.lines[safe: n] {
                selection = line.id
            }
        }
        #endif
    }

    /// The whole page with one cut of the bench. `scrolls` is the page inside a scroll view: nothing stretches.
    private func page(_ cut: Bench.Cut, in size: CGSize, filter: ActionStatus, desk: Desk, picked: ApprovalLine?, scrolls: Bool = false) -> some View {
        let lines = listing.lines
        let room = size.width - 56
        // The fewest rows the list may show before the bench gives up height for it.
        let rows: CGFloat = cut == .tall ? 3.4 : cut == .low ? 3 : 2.4
        let least = scrolls ? 300 * scale : rows * (40 + 18 * scale) + 28 + 14 * scale
        return VStack(alignment: .leading, spacing: 14) {
            DeskHeader(lede: "Today’s offers. Any over \(Format.usd(ws.meta.approvalOver)) wait here for a manager’s yes before the \(Format.sendTime) send.",
                       desk: desk)
            controls(desk, filter: filter, deciding: picked?.row.status == .approval)
                .padding(.top, 2)
            if !lines.isEmpty {
                Bench(ws: ws, filter: filter, tally: listing.tally, picked: picked, cut: cut, width: room,
                      close: { selection = nil }, open: open)
                    .frame(height: cut == .band ? nil : Bench.height(cut, page: size.height, scale: scale))
                    .animation(reduceMotion || AppModel.isSnapshot ? nil : .easeOut(duration: 0.16), value: picked?.id)
            }
            ledger(lines, filter: filter, desk: desk)
                .frame(minHeight: least, idealHeight: least, maxHeight: scrolls ? least : .infinity)
        }
        .padding(.horizontal, PageSize.side).padding(.top, PageSize.top).padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: scrolls ? nil : .infinity, alignment: .topLeading)
    }

    // MARK: The controls

    /// The four lists as pill tabs, and on the right what can be done with the one on show. When they do not fit on
    /// one line the exports step back to plain words, and then the buttons drop to a line of their own.
    private func controls(_ desk: Desk, filter: ActionStatus, deciding: Bool) -> some View {
        @Bindable var model = model
        let tabs = Segments(options: ActionStatus.allCases.map { s in (s, "\(s.label) · \(desk.counts[s] ?? 0)") },
                            selection: $model.approvalsFilter)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                tabs
                Spacer(minLength: 12)
                actions(desk.pending, filter: filter, deciding: deciding, plain: false)
            }
            HStack(spacing: 16) {
                tabs
                Spacer(minLength: 4)
                actions(desk.pending, filter: filter, deciding: deciding, plain: true)
            }
            VStack(alignment: .leading, spacing: 10) {
                tabs
                HStack(spacing: 10) { actions(desk.pending, filter: filter, deciding: deciding, plain: false) }
            }
        }
        .controlSize(.large)
    }

    /// One white button at a time: with a waiting person open on the bench it is their Approve, and this one steps back.
    @ViewBuilder private func actions(_ pending: Int, filter: ActionStatus, deciding: Bool, plain: Bool) -> some View {
        if filter == .approval && pending > 0 {
            Button("Approve All \(pending)…") { confirmAll = true }
                .buttonStyle(ConsoleButtonStyle(kind: deciding ? .secondary : .primary))
        }
        if filter == .call {
            Button("Save Call List…") { Exporter.saveCallList(model) }
                .buttonStyle(ConsoleButtonStyle(kind: plain ? .quiet : .secondary))
        }
        Button("Save as Spreadsheet…") { Exporter.saveActionsCSV(model, filter: filter) }
            .buttonStyle(ConsoleButtonStyle(kind: plain ? .quiet : .secondary))
            .help("Saves the rows on show as a CSV file that opens in Numbers or Excel")
    }

    // MARK: The list

    /// The rows on the app's one list. A fact that has no room for a column of its own folds under another;
    /// nothing is dropped.
    private func ledger(_ lines: [ApprovalLine], filter: ActionStatus, desk: Desk) -> some View {
        let model = model
        return ConsoleList(lines, columns: columns(filter, scale), selection: $selection, sort: $sort,
                           label: filter.label, rowLabel: ApprovalLine.spoken) { line, cell in
            switch cell.column {
            case .person:
                PersonCell(name: line.name, contact: line.contact, alone: cell.holds.isEmpty)
            case .place:
                Text(line.club).textStyle(cell.folded ? .small : .body).foregroundStyle(cell.folded ? Theme.muted : Theme.text).lineLimit(1)
            case .offer:
                OfferCell(label: line.offer, program: line.program, cost: line.cost, folded: cell.folded)
            case .chance:
                ChanceCell(chance: line.chance, instead: line.instead, width: cell.width, folded: cell.folded)
            case .goes:
                GoesCell(dest: line.row.action.dest, done: line.row.status == .delivered, verdict: line.verdict, folded: cell.folded)
            case .decision:
                DecisionCell(width: cell.width, approve: { model.approve(line.row.person) }, decline: { model.decline(line.row.person) })
            }
        }
        .onOpen { open($0.row) }
        .rowMenu { line in
            Button("Show \(line.name)") { open(line.row) }
            if line.row.status == .approval {
                Button("Approve") { model.approve(line.row.person) }
                Button("Decline") { model.decline(line.row.person) }
            }
        }
        .emptyState {
            EmptyDesk(title: filter == .approval ? "Nothing waiting for approval" : "Nothing here today",
                      detail: filter != .approval ? "" : desk.needing > 0
                          ? "\(desk.needing == 1 ? "The one offer" : "All \(desk.needing) offers") over \(Format.usd(ws.meta.approvalOver)) today \(desk.needing == 1 ? "has" : "have") a decision."
                          : "No offer today is over \(Format.usd(ws.meta.approvalOver)).",
                      done: filter == .approval && desk.needing > 0)
        }
    }

    /// The same columns for as long as a tab is on show: approving a row never changes them. Only the waiting list
    /// has a decision to make on the row.
    private func columns(_ filter: ActionStatus, _ s: CGFloat) -> [ConsoleColumn<ApprovalLine, DeskColumn>] {
        let waiting = filter == .approval
        var out: [ConsoleColumn<ApprovalLine, DeskColumn>] = [
            // The offer has no widest: whatever the others leave is its, so the last column always ends at the
            // card's inset however wide the window.
            ConsoleColumn(.person, "Person", width: .flexible(min: 150 * s, max: 280 * s), sort: KeyPathComparator(\.name)),
            ConsoleColumn(.place, model.vertical.site.upperFirst, width: .flexible(min: 98 * s, max: 136 * s, weight: 0.5),
                          sort: KeyPathComparator(\.club), foldsInto: .person, foldOrder: 1),
            ConsoleColumn(.offer, "Offer", width: .flexible(min: 168 * s), sort: KeyPathComparator(\.cost),
                          foldsInto: .person, foldOrder: 2),
            // The waiting list sets a second chance under the first: room for its few words.
            ConsoleColumn(.chance, "Chance", width: .flexible(min: waiting ? 98 * s : 40 * s + 33, max: 40 * s + 136, weight: 2),
                          sort: KeyPathComparator(\.chance, order: .reverse), foldsInto: .person, foldOrder: 3),
            ConsoleColumn(.goes, Dest.heading(filter), width: .fixed(126 * s + 26), sort: KeyPathComparator(\.goes),
                          foldsInto: .offer, foldOrder: 0),
        ]
        if waiting { out.append(ConsoleColumn(.decision, "Decision", width: .fixed(104 * s + 40))) }
        return out
    }

    private func open(_ r: ActionRow) {
        model.peopleFilter = PeopleFilter()
        model.personID = r.person.id
        model.go(.people)
    }
}

private enum DeskColumn: Hashable { case person, place, offer, chance, goes, decision }

// MARK: What the desk knows

/// The day's actions, counted.
private struct Desk {
    var counts: [ActionStatus: Int] = [:]
    /// Offers that needed a yes today, decided or not.
    var needing = 0
    /// Offers still waiting.
    var pending = 0

    init(_ all: [ActionRow]) {
        for r in all {
            counts[r.status, default: 0] += 1
            if r.action.status == "approval" { needing += 1 }
            if r.status == .approval { pending += 1 }
        }
    }

    var decided: Int { needing - pending }
}

/// One row of the list, with the values its columns sort by.
private struct ApprovalLine: Identifiable {
    /// The offer that goes out when a waiting one is declined or nobody decides, and the person's chance with it.
    struct Instead {
        let step: Int
        let label: String
        let cost: Double
        let chance: Double
    }

    let row: ActionRow
    let name: String
    let club: String
    let contact: String
    let program: String
    let offer: String
    let cost: Double
    let chance: Double
    let goes: String
    let instead: Instead?
    let verdict: Verdict?
    var id: String { row.id }

    init(_ r: ActionRow, ws: Workspace) {
        row = r
        name = r.person.name
        club = r.person.club.isEmpty ? "No location" : r.person.club
        contact = r.person.contact
        program = r.program.name
        let rung = r.program.rungs[safe: r.given]
        offer = rung?.label ?? "Not known"
        cost = rung?.cost ?? 0
        chance = r.person.chances[safe: r.given] ?? 0
        goes = Dest.label(r.action.dest, done: r.status == .delivered)
        if r.status == .approval {
            let k = ws.fallbackRung(r.person)
            instead = k == r.given ? nil : r.program.rungs[safe: k].map {
                Instead(step: k, label: $0.label, cost: $0.cost, chance: r.person.chances[safe: k] ?? 0)
            }
        } else {
            instead = nil
        }
        verdict = r.status == .approval ? nil : Verdict(r)
    }

    /// What VoiceOver reads for a row: every fact with its name, whichever columns are showing.
    static func spoken(_ l: ApprovalLine) -> String {
        var out = "\(l.name). \(l.club). \(l.program): \(l.offer), \(Format.price(l.cost)). Chance \(Format.pct(l.chance / 100, 0))."
        if let i = l.instead {
            out += " \(Format.pct(i.chance / 100, 0)) with \(i.label.lowerFirst), \(Format.price(i.cost)), which goes out if nobody says yes."
        }
        out += " \(l.goes)."
        if l.row.status == .approval { out += " Waiting for a yes." }
        if let v = l.verdict { out += " \(v.text)." }
        return out + " Contact \(l.contact)."
    }
}

/// What someone decided about a row, if anyone has.
private struct Verdict {
    let text: String
    let approved: Bool

    init?(_ row: ActionRow) {
        if let d = row.decision {
            text = "\(d.approved ? "Approved" : "Declined") by \(d.by)"
            approved = d.approved
        } else if row.approval == "approved" {
            text = "Approved"
            approved = true
        } else {
            return nil
        }
    }
}

/// How an offer reaches the person.
private enum Dest {
    /// `done` is an offer already given: a call that was on the list has been made.
    static func label(_ d: String, done: Bool = false) -> String {
        if done, d == "call" { return "On a call" }
        return ["text": "Text at \(Format.sendTime)", "email": "Email at \(Format.sendTime)", "desk": "At the desk", "phone": "On the phone",
                "call": "Call by \(Format.callBy)"][d] ?? d.upperFirst
    }
    static func icon(_ d: String) -> String {
        ["text": "message", "email": "envelope", "desk": "storefront", "phone": "phone", "call": "phone.arrow.up.right"][d] ?? "paperplane"
    }
    /// The same, as a sentence for the bench.
    static func sentence(_ d: String, done: Bool) -> String {
        if done, d == "call" { return "Offered on a call" }
        return ["text": "Goes out by text at \(Format.sendTime)", "email": "Goes out by email at \(Format.sendTime)", "desk": "Shown at the front desk",
                "phone": "Offered on the phone", "call": "On the call list, by \(Format.callBy)"][d] ?? d.upperFirst
    }
    /// A few words for a count: "24 by text".
    static func way(_ d: String) -> String {
        ["text": "by text", "email": "by email", "desk": "at the desk", "phone": "on the phone", "call": "to call"][d] ?? d
    }
    static let order = ["text", "email", "desk", "phone", "call"]

    /// The heading of the column on each tab.
    static func heading(_ s: ActionStatus) -> String {
        switch s {
        case .approval, .scheduled: "Goes out"
        case .delivered: "Given"
        case .call: "To do"
        }
    }
}

/// The rows on show, counted for the bench: by offer, by location and by how they go out.
private struct Tally {
    struct Place: Identifiable {
        let name: String
        let n: Int
        var id: String { name }
    }
    struct Way: Identifiable {
        let dest: String
        let n: Int
        var id: String { dest }
    }

    var count = 0
    /// The offers on show add up to this.
    var total = 0.0
    var groups: [OfferGroup] = []
    /// Most people first; the same count in name order.
    var places: [Place] = []
    var ways: [Way] = []
    /// The dearest offer of any program on show: every slab is drawn against it, so a dollar is as tall in one
    /// program as in the next.
    var dearest = 1.0

    init() {}

    init(_ rows: [ActionRow], ws: Workspace, waiting: Bool) {
        count = rows.count
        total = rows.reduce(0) { $0 + ($1.program.rungs[safe: $1.given]?.cost ?? 0) }
        groups = OfferGroup.make(rows, ws: ws, waiting: waiting)
        var byPlace: [String: Int] = [:], byWay: [String: Int] = [:]
        for r in rows {
            byPlace[r.person.club.isEmpty ? "No location" : r.person.club, default: 0] += 1
            byWay[r.action.dest, default: 0] += 1
        }
        places = byPlace.map { Place(name: $0.key, n: $0.value) }.sorted { ($1.n, $0.name) < ($0.n, $1.name) }
        ways = (Dest.order + byWay.keys.filter { !Dest.order.contains($0) }.sorted()).compactMap { d in byWay[d].map { Way(dest: d, n: $0) } }
        dearest = max(groups.flatMap { $0.program.rungs.map(\.cost) }.max() ?? 1, 1)
    }

    /// Every row is on one offer of one program: the bench can then speak about that one slab.
    var single: (group: OfferGroup, step: Int)? {
        guard groups.count == 1, let g = groups.first, let k = g.lit, g.counts[k] == count else { return nil }
        return (g, k)
    }
}

/// One program's offers and how many of the rows on show sit on each.
private struct OfferGroup: Identifiable {
    let program: Program
    var counts: [Int]
    /// For rows that wait for a yes: the offer each falls back to if nobody decides.
    var instead: [Int]
    /// The step to light: the offer most of the rows are on. Only one group has one.
    var lit: Int? = nil
    var id: String { program.id }

    static func make(_ rows: [ActionRow], ws: Workspace, waiting: Bool) -> [OfferGroup] {
        var groups: [OfferGroup] = []
        for prog in ws.snapshot.programs {
            let mine = rows.filter { $0.program.id == prog.id }
            guard !mine.isEmpty else { continue }
            var g = OfferGroup(program: prog, counts: Array(repeating: 0, count: prog.rungs.count), instead: Array(repeating: 0, count: prog.rungs.count))
            for r in mine {
                if g.counts.indices.contains(r.given) { g.counts[r.given] += 1 }
                if waiting {
                    let k = ws.fallbackRung(r.person)
                    if k != r.given, g.instead.indices.contains(k) { g.instead[k] += 1 }
                }
            }
            groups.append(g)
        }
        // One lit step on the whole bench: the offer with the most people on it.
        var best: (group: Int, step: Int, n: Int)? = nil
        for (i, g) in groups.enumerated() {
            for (k, n) in g.counts.enumerated() where n > (best?.n ?? 0) { best = (i, k, n) }
        }
        if let best { groups[best.group].lit = best.step }
        return groups
    }
}

/// The rows of the list and what the bench draws from them, kept from one pass of the screen to the next. Reading
/// the day's actions, filtering, sorting and counting is work in proportion to the number of rows; it is done when
/// the data, the tab or the order change, and never because a different row was picked. The list is handed the
/// same array until then.
@MainActor
private final class ApprovalListing {
    private var stamp: String?
    private var filter: ActionStatus?
    private var sort: [KeyPathComparator<ApprovalLine>] = []
    private var all: [ActionRow] = []
    private var unsorted: [ApprovalLine] = []
    private var index: [String: Int] = [:]
    private(set) var desk = Desk([])
    /// The rows on show, in the list's order.
    private(set) var lines: [ApprovalLine] = []
    private(set) var tally = Tally()

    nonisolated init() {}

    /// `data` names the gym's data; every change made to it adds to the workspace's history.
    func bring(ws: Workspace, data: String, filter: ActionStatus, sort: [KeyPathComparator<ApprovalLine>]) {
        let stamp = "\(data)/\(ws.history.count)/\(ws.snapshot.actions.count)/\(ws.clock.dayShift)"
        let fresh = stamp != self.stamp
        if fresh {
            self.stamp = stamp
            all = ws.actionRows
            desk = Desk(all)
        }
        let counted = fresh || filter != self.filter
        guard counted || sort != self.sort else { return }
        self.filter = filter
        self.sort = sort
        if counted {
            let rows = all.filter { $0.status == filter }
            unsorted = rows.map { ApprovalLine($0, ws: ws) }
            tally = Tally(rows, ws: ws, waiting: filter == .approval)
        }
        lines = unsorted.sorted(using: sort)
        index = Dictionary(lines.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func line(_ id: String) -> ApprovalLine? { index[id].flatMap { lines[safe: $0] } }
}

// MARK: The header

/// The page's title and lede, set like every other page, with the day's progress in the corner.
private struct DeskHeader: View {
    let lede: String
    let desk: Desk

    var body: some View {
        PageHeader(title: "Approvals", lede: lede, eyebrow: "Before the \(Format.sendTime) send") {
            if desk.needing > 0 { DecidedChip(decided: desk.decided, total: desk.needing).centredOnTitleRow() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "3 of 29 decided" as a ring that fills as the decisions are made, on a small flat card like every other.
private struct DecidedChip: View {
    let decided: Int
    let total: Int
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let share = total > 0 ? Double(decided) / Double(total) : 0
        let k = min(scale, 1.2)
        HStack(spacing: 10) {
            RingGauge(share: share, size: 38 * k, line: 3.5, tone: decided == total ? Theme.positive : nil) {
                Text("\(decided)").font(.ig(13 * k, .medium)).monospacedDigit().foregroundStyle(Theme.text)
            }
            .animation(reduceMotion || AppModel.isSnapshot ? nil : .easeOut(duration: 0.45), value: share)
            VStack(alignment: .leading, spacing: 1) {
                Text("of \(total) decided").textStyle(.label).foregroundStyle(Theme.text)
                Text(decided == total ? "Nothing is waiting" : "\(total - decided) still waiting").textStyle(.small).foregroundStyle(Theme.muted)
            }
            .fixedSize()
        }
        .padding(.leading, 9).padding(.trailing, 14).padding(.vertical, 8)
        .panel(radius: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(decided) of \(total) offers that need a yes are decided")
    }
}

// MARK: The cells

private struct PersonCell: View {
    let name: String
    let contact: String
    /// Nothing is folded under the name, so the contact has its line.
    let alone: Bool

    var body: some View {
        HStack(spacing: 10) {
            Initials(name: name, size: 28, round: true).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).textStyle(.bodyStrong).foregroundStyle(Theme.text).lineLimit(2)
                // With the location and the offer under the name, the contact gives up its line. It is still on the
                // bench when the row is picked, and in what VoiceOver reads.
                if alone { Text(contact).textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1) }
            }
        }
        .help(alone ? "" : contact)
    }
}

/// The offer, with its program and price under it.
private struct OfferCell: View {
    let label: String
    let program: String
    let cost: Double
    let folded: Bool

    var body: some View {
        if folded {
            Text("\(label) · \(Format.price(cost))").textStyle(.label).foregroundStyle(Theme.text.opacity(0.92))
                .lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).textStyle(.body).foregroundStyle(Theme.text)
                    .lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Text("\(program) · \(Format.price(cost))").textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1)
            }
        }
    }
}

/// The chance as a number and a bar. On a row that waits for a yes, the chance with the offer that goes out
/// instead is set under it: what a no would cost.
private struct ChanceCell: View {
    let chance: Double
    let instead: ApprovalLine.Instead?
    let width: CGFloat
    let folded: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        if folded {
            // Under the name there is no room for a bar: the number, with its name.
            Text("\(Format.pct(chance / 100, 0)) chance").textStyle(.label).foregroundStyle(Theme.text).lineLimit(1)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                // The number keeps its width; the bar takes what is left of the column.
                ChanceLine(value: chance, width: width)
                if let instead {
                    // Starts on the same edge as the number above it and the heading above that.
                    Text("\(Format.pct(instead.chance / 100, 0)) with \(Format.price(instead.cost))")
                    .textStyle(.small).foregroundStyle(Theme.muted)
                    .lineLimit(1).fixedSize()
                    .help("Their chance with \(instead.label.lowerFirst) (\(Format.price(instead.cost))), which goes out if this offer is declined or nobody decides.")
                }
            }
        }
    }
}

/// How the offer reaches the person and, where someone has decided on it, who and what.
private struct GoesCell: View {
    let dest: String
    let done: Bool
    let verdict: Verdict?
    let folded: Bool

    var body: some View {
        if folded {
            HStack(spacing: 7) {
                Text(Dest.label(dest, done: done)).textStyle(.small).foregroundStyle(Theme.muted)
                if let verdict { words(verdict) }
            }
            .lineLimit(1)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Glyph(Dest.icon(dest), size: 11.5).foregroundStyle(Theme.muted)
                        .frame(width: 17)
                        .accessibilityHidden(true)
                    Text(Dest.label(dest, done: done)).textStyle(.label).foregroundStyle(Theme.text.opacity(0.9))
                }
                if let verdict {
                    // Words alone, in the status colour. Where a long name is short of room it gives way whole
                    // (it is in the tip, and on the bench when the row is picked).
                    ViewThatFits(in: .horizontal) {
                        words(verdict)
                        Text(verdict.approved ? "Approved" : "Declined").textStyle(.small)
                            .foregroundStyle(verdict.approved ? Theme.positive : Theme.negative)
                    }
                    .help(verdict.text)
                }
            }
            .lineLimit(1)
        }
    }

    private func words(_ v: Verdict) -> some View {
        Text(v.text).textStyle(.small).foregroundStyle(v.approved ? Theme.positive : Theme.negative)
    }
}

/// The decision on a waiting row. Quiet on purpose: a column of white buttons would be the brightest thing on the
/// page. The same two actions are in the row's menu, for the right mouse button and for VoiceOver.
private struct DecisionCell: View {
    /// The width of the column.
    let width: CGFloat
    let approve: () -> Void
    let decline: () -> Void

    var body: some View {
        // Approve starts under the heading and the word Decline ends on the card's inset, where every row of the
        // list ends. (The plain button keeps 2 points of room round its word: taken back here.)
        HStack(spacing: 0) {
            Button("Approve", action: approve).buttonStyle(.secondaryAction)
            Spacer(minLength: 11)
            Button("Decline", action: decline).buttonStyle(.quietAction)
        }
        .controlSize(.regular)
        .padding(.trailing, -2)
        .frame(width: width)
    }
}

// MARK: The bench

/// The picture of what the list holds, or of the one row picked.
private struct Bench: View {
    enum Cut {
        /// The full drawing with every caption.
        case tall
        /// A lower drawing: the offers keep their prices and lose their names.
        case low
        /// One line: the figure, with the offers drawn small beside it.
        case band
    }

    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let filter: ActionStatus
    let tally: Tally
    let picked: ApprovalLine?
    let cut: Cut
    /// The width of the card.
    let width: CGFloat
    let close: () -> Void
    let open: (ActionRow) -> Void

    /// A tall window gives the drawing more of its height.
    static func height(_ cut: Cut, page: CGFloat, scale: CGFloat) -> CGFloat {
        let k = min(scale, 1.25)
        return cut == .tall ? min(max((page - 250 * scale) * 0.46, 246 * k), 336 * k) : 198 * k
    }

    var body: some View {
        Group {
            if cut == .band { band } else { wide }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    // MARK: Wide

    /// Three panels ruled off like a drawing sheet: the offers, the figure they add up to, and the locations. With
    /// a row picked the last two become the person and the decision. The third gives way in a narrower window.
    private var wide: some View {
        let aside = min(max(width * 0.245, 236), 300) * min(scale, 1.2)
        let third = min(max(width * 0.21, 204), 280) * min(scale, 1.15)
        let three = width - 36 - aside - third >= 360 * min(scale, 1.15)
        let plan = self.plan
        let pad: CGFloat = cut == .tall ? 18 : 14
        return HStack(spacing: 0) {
            OfferBench(groups: plan.groups, top: tally.dearest, limitLabel: "Over \(Format.usd(ws.meta.approvalOver)): needs a yes",
                       leader: plan.pointed, names: cut == .tall && plan.groups.count == 1, glyph: glyph,
                       caption: plan.caption, hint: plan.hint, sheet: (18, pad))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, pad)
            // The rule the hairline from the lit slab runs to: the same hairline, top to bottom, as the next one.
            Rectangle().fill(Theme.line).frame(width: 1)
            Group {
                if let picked {
                    PersonCallout(line: picked, sentence: three ? nil : sentence(picked), decide: !three, close: close, open: open)
                } else {
                    Figure(brief: brief, ways: tally.ways, roomy: cut == .tall, width: aside - 16 - (three ? 16 : 0))
                }
            }
            .padding(.leading, 16).padding(.trailing, three ? 16 : 0).padding(.vertical, pad)
            .frame(width: aside, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            if three {
                Rectangle().fill(Theme.line).frame(width: 1)
                Group {
                    if let picked {
                        DecisionPanel(line: picked, sentence: sentence(picked), close: close, open: open)
                    } else {
                        PlacePanel(title: placesTitle, places: tally.places, site: model.vertical.site, sites: model.vertical.sites,
                                   map: model.isSample ? ws.meta.clubs.map { c in MapPlace(name: c, n: tally.places.first { $0.name == c }?.n ?? 0) } : nil)
                    }
                }
                .padding(.leading, 16).padding(.vertical, pad)
                .frame(width: third, alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, 18)
        .transition(.opacity)
    }

    // MARK: Band

    /// The bench in one line, for a window with no height to spare.
    private var band: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 1.5).fill(Color.fg.opacity(0.16))
                if plan.pointed { SheenBar(width: 3) }
            }
            .frame(width: 3)
            if let picked {
                PersonBand(line: picked, close: close)
            } else {
                let b = brief
                VStack(alignment: .leading, spacing: 3) {
                    Text(b.caption).eyebrow(Theme.text.opacity(0.86))
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Numeral(b.value, style: .metric, rigid: true)
                        Text([b.unit, b.detail].compactMap { $0 }.joined(separator: " · ")).textStyle(.label).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                if let g = tally.groups.first(where: { $0.lit != nil }) ?? tally.groups.first {
                    OfferSteps(steps: g.program.rungs.map { OfferSteps.Step(label: $0.label, cost: $0.cost) }, lit: g.lit,
                               height: 52 * min(scale, 1.2), labels: false, scaleTop: tally.dearest)
                        .frame(width: 176 * min(scale, 1.2))
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: What it says

    /// What the drawing shows: every program on show, or the one program of the person picked.
    private var plan: BenchPlan {
        let limit = ws.meta.approvalOver
        if let line = picked {
            let p = line.row.person, prog = line.row.program, given = line.row.given
            let waits = line.row.status == .approval
            let first = model.firstName(p)
            let steps = prog.rungs.enumerated().map { k, r in
                var notes = [BenchNote(text: Format.pct((p.chances[safe: k] ?? 0) / 100, 0) + (k == given ? " chance" : ""), strong: k == given)]
                if waits, k == line.instead?.step { notes.append(BenchNote(text: "goes out if nobody says yes")) }
                return BenchStep(label: r.label, cost: r.cost, look: k == given ? .lit : .solid, waits: waits && r.cost > limit, notes: notes)
            }
            return BenchPlan(groups: [BenchGroup(id: prog.id, name: prog.name, steps: steps,
                                                 fallback: line.instead.map { (given, $0.step) })],
                             pointed: true, caption: "\(prog.name) by cost",
                             hint: "Taller costs more. Under each: \(first)’s chance with it.")
        }
        let one = tally.groups.count == 1
        let groups = tally.groups.map { g in
            let steps = g.program.rungs.enumerated().map { k, r in
                var notes: [BenchNote] = []
                if g.counts[k] > 0 {
                    notes.append(BenchNote(text: filter == .approval ? "\(g.counts[k]) waiting" : one ? Format.plural(g.counts[k], "person", "people") : "\(g.counts[k])",
                                           strong: true))
                }
                if g.instead[k] > 0 {
                    notes.append(BenchNote(text: one ? "\(g.instead[k]) get this if nobody says yes" : "\(g.instead[k]) if no yes"))
                }
                let empty = g.counts[k] == 0 && g.instead[k] == 0
                return BenchStep(label: r.label, cost: r.cost, look: k == g.lit ? .lit : empty ? .wire : .solid,
                                 waits: filter == .approval && r.cost > limit, notes: notes, quiet: empty)
            }
            // The arrow back to the offer that goes out instead, when every waiting row falls back to the same one.
            var fallback: (Int, Int)? = nil
            if filter == .approval, let lit = g.lit, let to = g.instead.firstIndex(where: { $0 > 0 }),
               g.instead.filter({ $0 > 0 }).count == 1, to != lit, g.counts.filter({ $0 > 0 }).count == 1 {
                fallback = (lit, to)
            }
            return BenchGroup(id: g.id, name: g.program.name, steps: steps, fallback: fallback)
        }
        let pointed = tally.single != nil
        return BenchPlan(groups: groups, pointed: pointed,
                         caption: one ? "\(tally.groups[0].program.name) by cost" : "Offers by cost",
                         hint: one ? (pointed ? "Taller costs more." : "Taller costs more. Lit: the offer most are on.")
                                   : "Taller costs more. Under each: what it costs and how many people.")
    }

    /// The symbol on the lit slab: what is happening to the offers on show.
    private var glyph: String {
        switch picked?.row.status ?? filter {
        case .approval: "hourglass"
        case .scheduled: "paperplane"
        case .delivered: "checkmark"
        case .call: "phone"
        }
    }

    /// The figure beside the drawing, tab by tab.
    private var brief: Brief {
        let over = Format.usd(ws.meta.approvalOver)
        let people = Format.plural(tally.count, "person", "people")
        switch filter {
        case .approval:
            return Brief(caption: "Waiting for a yes", value: Format.price(tally.total),
                         detail: "in \(Format.plural(tally.count, "offer", "offers")) over \(over)",
                         note: "If nobody decides by \(Format.sendTime), the best offer under \(over) goes out instead.")
        case .scheduled:
            return Brief(caption: "Going out at \(Format.sendTime)", value: Format.price(tally.total), detail: "in offers for \(people)",
                         note: "Decided, and approved where needed.")
        case .delivered:
            return Brief(caption: "Given today", value: Format.price(tally.total), detail: "in offers for \(people)",
                         note: "Already given, at the desk or on the phone.")
        case .call:
            let v = model.vertical
            return Brief(caption: "To call by \(Format.callBy)", value: "\(tally.count)", unit: tally.count == 1 ? v.customer : v.customers,
                         detail: "\(Format.price(tally.total)) in offers to make",
                         note: "They asked to cancel online. Make the offer shown. If the offer is none, ask why and confirm the cancel.")
        }
    }

    private var placesTitle: String {
        let site = model.vertical.site
        switch filter {
        case .approval: return "Waiting by \(site)"
        case .scheduled: return "Going out by \(site)"
        case .delivered: return "Given by \(site)"
        case .call: return "To call by \(site)"
        }
    }

    /// What happens to this person's offer, in one or two plain sentences.
    private func sentence(_ line: ApprovalLine) -> String {
        let row = line.row
        if row.status == .approval {
            let instead = line.instead.map { "\($0.label.lowerFirst) (\(Format.price($0.cost)))" } ?? "the best offer under the limit"
            return "Over \(Format.usd(ws.meta.approvalOver)), so it waits for a manager’s yes. Declined, or with no answer by \(Format.sendTime), \(instead) goes out instead."
        }
        let how = Dest.sentence(row.action.dest, done: row.status == .delivered) + "."
        if let d = row.decision {
            return "\(d.approved ? "Approved" : "Declined") by \(d.by), \(Format.when(d.at, now: .now)). \(how)"
        }
        if row.approval == "approved" { return "Approved. \(how)" }
        return how
    }
}

/// What the bench draws, and the words that go with the drawing.
private struct BenchPlan {
    var groups: [BenchGroup]
    /// The words beside the drawing are about the lit slab alone, so a hairline joins the two.
    var pointed: Bool
    var caption: String
    var hint: String
}

private struct Brief {
    var caption: String
    var value: String
    var unit: String? = nil
    var detail: String
    var note: String
}

private struct BenchNote {
    var text: String
    var strong = false
}

private struct BenchStep {
    var label: String
    var cost: Double
    var look: IsoLook = .solid
    /// Costs more than the limit, and waits for a yes.
    var waits = false
    var notes: [BenchNote] = []
    /// Nothing on show sits on this step.
    var quiet = false
}

private struct BenchGroup: Identifiable {
    let id: String
    var name: String
    var steps: [BenchStep]
    /// An arrow from the offer that waits back to the one that goes out instead.
    var fallback: (from: Int, to: Int)? = nil
    var lit: Int? { steps.firstIndex { $0.look == .lit } }
}

/// Where the slabs stand across the width of the drawing. The drawing and the captions under it both read this.
private struct BenchRow {
    struct Slot: Identifiable {
        let group: Int
        let step: Int
        /// The middle of the slot.
        let x: CGFloat
        var id: Int { group * 100 + step }
    }
    let slots: [Slot]
    /// The width of one slot.
    let pitch: CGFloat
    /// The gap between two programs.
    let gap: CGFloat
    /// Where each program starts.
    let starts: [CGFloat]

    init(_ groups: [BenchGroup], width: CGFloat, run: CGFloat) {
        let n = max(groups.reduce(0) { $0 + $1.steps.count }, 1)
        let gap: CGFloat = groups.count > 1 ? min(26, width * 0.05) : 0
        let pitch = max((width - run - gap * CGFloat(groups.count - 1)) / CGFloat(n), 24)
        var slots: [Slot] = [], starts: [CGFloat] = []
        var x: CGFloat = 0
        for (g, group) in groups.enumerated() {
            starts.append(x)
            for k in group.steps.indices { slots.append(Slot(group: g, step: k, x: x + pitch * (CGFloat(k) + 0.5))) }
            x += pitch * CGFloat(group.steps.count) + gap
        }
        self.slots = slots
        self.pitch = pitch
        self.gap = gap
        self.starts = starts
    }
}

/// The offers as slabs on the bench, each as tall as what it costs, with its price, its name and a note or two
/// under it. One slab is lit. The offers over the limit stand under a dashed bracket; a dashed arrow runs under
/// the floor from the offer that waits to the one that goes out instead; and, when asked, a hairline runs from the
/// lit slab to the right-hand edge, where its caption stands.
private struct OfferBench: View {
    let groups: [BenchGroup]
    /// The cost that stands at full height.
    let top: Double
    var limitLabel: String
    var leader = false
    /// Offer names under the slabs.
    var names = true
    var glyph: String? = nil
    var caption: String
    var hint: String
    /// How far the card's corner is up and to the left of the drawing. Set to rule the drawing sheet's grid under
    /// the slabs, out to that corner.
    var sheet: (leading: CGFloat, top: CGFloat)? = nil
    @Environment(\.textScale) private var scale

    var body: some View {
        GeometryReader { geo in
            let row = BenchRow(groups, width: geo.size.width, run: leader ? 36 : 12)
            VStack(alignment: .leading, spacing: 2) {
                Canvas { ctx, size in draw(&ctx, size, row) }
                    .background {
                        // Under the slabs only. Behind the prices and the figures beside the drawing, one of its
                        // crosses could land after a number and read as part of it ("$100+").
                        if let sheet {
                            DrawingGrid(pitch: 44, strength: 0.9)
                                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 15, style: .continuous))
                                .padding(.leading, -sheet.leading).padding(.top, -sheet.top)
                        }
                    }
                    .overlay(alignment: .topLeading) { title(row) }
                captions(row)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    /// The caption in the corner, over the low end of the drawing where nothing stands tall.
    @ViewBuilder private func title(_ row: BenchRow) -> some View {
        if groups.count > 1 {
            ZStack(alignment: .topLeading) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { g, group in
                    HStack(spacing: 8) {
                        if g == 0 { EyebrowTick() }
                        Text(group.name).eyebrow(Theme.text.opacity(0.86)).lineLimit(1)
                    }
                    .fixedSize()
                    .offset(x: row.starts[g] + (g == 0 ? 0 : 6))
                }
                Text(hint).textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
                    .offset(y: 15 * scale + 4)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 9) {
                    EyebrowTick()
                    Text(caption).eyebrow(Theme.text.opacity(0.86))
                }
                Text(hint).textStyle(.small).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // No wider than the two low slabs it stands over.
            .frame(maxWidth: max(row.pitch * 2 - 8, 150), alignment: .leading)
        }
    }

    private func captions(_ row: BenchRow) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(row.slots) { slot in
                let step = groups[slot.group].steps[slot.step]
                if slot.step == 0, slot.group > 0 { Color.clear.frame(width: row.gap, height: 1) }
                VStack(spacing: 2) {
                    Numeral(Format.price(step.cost), style: .bodyStrong, tone: step.quiet ? Theme.muted : Theme.text)
                    if names {
                        Text(step.label).textStyle(.small)
                            .foregroundStyle(step.look == .lit ? Theme.text : Theme.muted)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(Array(step.notes.enumerated()), id: \.offset) { _, n in
                        Text(n.text).textStyle(.small).fontWeight(n.strong ? .semibold : .regular)
                            .foregroundStyle(n.strong ? Theme.text : Theme.text.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 3)
                .frame(width: row.pitch)
            }
        }
        // Rigid, so a bench that is short of room never squeezes the prices small.
        .fixedSize(horizontal: false, vertical: true)
    }

    private var spoken: String {
        let parts = groups.map { g in
            (groups.count > 1 ? "\(g.name): " : "") + g.steps.map { s in ([s.label, Format.price(s.cost)] + s.notes.map(\.text)).joined(separator: ", ") }.joined(separator: ". ")
        }
        return "\(caption). \(parts.joined(separator: ". "))."
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ row: BenchRow) {
        guard !row.slots.isEmpty else { return }
        let bracketed = groups.contains { $0.steps.contains(where: \.waits) }
        // Room above for the bracket and its words; room below for the arrow under the floor and the lit slab's light.
        let head: CGFloat = bracketed ? 13 + 13 * scale : 10
        let foot: CGFloat = groups.contains { $0.fallback != nil } ? 21 : 13
        let avail = max(size.height - head - foot, 24)
        let side = max(14, min(row.pitch / (2 * Iso.cx) - 4, avail * 0.47, 80))
        let base = size.height - foot - side * Iso.cy
        let room = max(8, base - side * Iso.cy - head)
        func tall(_ cost: Double) -> CGFloat { 5 + CGFloat(min(max(cost, 0) / max(top, 1), 1)) * (room - 5) }
        func centre(_ slot: BenchRow.Slot) -> CGPoint { CGPoint(x: slot.x, y: base) }

        // The floor: a pad under each slab and a dashed line joining the slabs of a program.
        var pads = Path(), link = Path()
        for slot in row.slots {
            pads.addPath(Iso.footprint(side: side * 1.24, corner: side * 0.26, at: centre(slot)))
            if slot.step > 0 {
                link.move(to: CGPoint(x: slot.x - row.pitch, y: base)); link.addLine(to: centre(slot))
            }
        }
        ctx.stroke(pads, with: .color(Color.fg.opacity(0.08)), lineWidth: 1)
        ctx.stroke(link, with: .color(Color.fg.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))

        // The slabs, left to right. The hairline from the lit one is laid down before the slabs to its right, so
        // it passes behind them.
        for slot in row.slots {
            let step = groups[slot.group].steps[slot.step]
            let h = tall(step.cost)
            let lit = step.look == .lit
            Iso.draw(IsoSlab(center: centre(slot), side: side, height: h, look: step.look,
                             glyph: lit && side >= 40 ? glyph.map { .symbol($0) } ?? .none : .none,
                             edge: step.look == .solid && step.waits ? Theme.butter : nil, vents: side >= 44), in: &ctx)
            if lit, leader {
                let from = CGPoint(x: slot.x + side * Iso.cx, y: base - (h >= 14 ? h / 2 : h))
                Iso.leader(from: CGPoint(x: size.width, y: from.y), to: from, in: &ctx)
            }
        }

        for (g, group) in groups.enumerated() {
            let mine = row.slots.filter { $0.group == g }
            // The bracket over the offers that wait for a yes, with its words on the same line to its left
            // (above it when there is no room there).
            let waiting = mine.filter { group.steps[$0.step].waits }
            if let a = waiting.first, let b = waiting.last {
                let x0 = a.x - side * Iso.cx, x1 = b.x + side * Iso.cx, y = head - 8
                var br = Path()
                br.move(to: CGPoint(x: x0, y: y + 5)); br.addLine(to: CGPoint(x: x0, y: y))
                br.addLine(to: CGPoint(x: x1, y: y)); br.addLine(to: CGPoint(x: x1, y: y + 5))
                ctx.stroke(br, with: .color(Theme.butter.opacity(0.85)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                let words = ctx.resolve(Text(limitLabel).font(.ig(11 * scale, .medium)).foregroundColor(Theme.butter))
                let tw = words.measure(in: size).width
                let x = min(max((x0 + x1) / 2, tw / 2 + 2), size.width - tw / 2 - 2)
                ctx.draw(words, at: CGPoint(x: x, y: y - 3), anchor: .bottom)
            }
            // The arrow under the floor.
            if let f = group.fallback, let from = mine[safe: f.from], let to = mine[safe: f.to] {
                let y = base + side * 1.24 * Iso.cy + 3
                var path = Path()
                path.move(to: CGPoint(x: from.x, y: y))
                path.addLine(to: CGPoint(x: from.x, y: y + 7))
                path.addLine(to: CGPoint(x: to.x, y: y + 7))
                path.addLine(to: CGPoint(x: to.x, y: y + 2))
                ctx.stroke(path, with: .color(Color.fg.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                var tip = Path()
                tip.move(to: CGPoint(x: to.x, y: y - 1)); tip.addLine(to: CGPoint(x: to.x - 4, y: y + 5)); tip.addLine(to: CGPoint(x: to.x + 4, y: y + 5))
                tip.closeSubpath()
                ctx.fill(tip, with: .color(Color.fg.opacity(0.8)))
            }
        }
    }
}

// MARK: Beside the drawing, with nothing picked

/// The figure the offers on show add up to, as large as its panel allows.
private struct Figure: View {
    let brief: Brief
    let ways: [Tally.Way]
    /// A tall bench has room for the largest numeral.
    let roomy: Bool
    /// The room across. Each version is laid out at this width and judged by its height alone: judged both ways,
    /// a note that wraps counts as too wide, and every version with the note was passed over.
    let width: CGFloat

    var body: some View {
        ViewThatFits(in: .vertical) {
            if roomy { content(.hero, note: true, chips: true) }
            content(.bigMetric, note: true, chips: true)
            content(.bigMetric, note: true, chips: false)
            content(.metric, note: true, chips: false)
            content(.metric, note: false, chips: false)
        }
        .accessibilityElement(children: .combine)
    }

    private func content(_ style: TextStyle, note: Bool, chips: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(brief.caption).eyebrow(Theme.text.opacity(0.86)).fixedSize()
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // A very long amount shrinks to the column rather than running out of it.
                Numeral(brief.value, style: style)
                if let unit = brief.unit { Text(unit).textStyle(.body).foregroundStyle(Theme.muted).fixedSize() }
            }
            .padding(.top, style == .hero ? 0 : 3)
            Text(brief.detail).textStyle(.label).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if note {
                Text(brief.note).textStyle(.label).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            if chips, !ways.isEmpty {
                Spacer(minLength: 10)
                ChipFlow(spacing: 6) {
                    ForEach(ways) { w in
                        HStack(spacing: 5) {
                            Glyph(Dest.icon(w.dest), size: 11.5).foregroundStyle(Theme.muted).accessibilityHidden(true)
                            Text("\(w.n)").textStyle(.label).fontWeight(.semibold).foregroundStyle(Theme.text)
                            Text(Dest.way(w.dest)).textStyle(.small).foregroundStyle(Theme.muted)
                        }
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Color.fg.opacity(0.06), in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.line))
                        .fixedSize()
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .frame(width: max(width, 120), alignment: .leading)
    }
}

/// The people on show, location by location: a bar for each, one block per person while the counts are small.
/// Every location that fits is shown; any that do not are added up on a last line.
private struct PlacePanel: View {
    let title: String
    let places: [Tally.Place]
    let site: String
    let sites: String
    /// Every location with its number, when they can be shown on a map.
    var map: [MapPlace]? = nil
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                EyebrowTick()
                Text(title).eyebrow(Theme.text.opacity(0.86)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                // The button is taller than the caption. It takes no more room than the caption does, so the caption
                // stays on the line of the two captions to its left and is not pushed 3 points down.
                if let map { MapButton(title: title, places: map).padding(.vertical, -4) }
            }
            GeometryReader { geo in
                let top = max(places.map(\.n).max() ?? 1, 1)
                let least = 16 * scale
                let fit = max(1, Int(geo.size.height / least))
                let shown = places.count <= fit ? places : Array(places.prefix(max(fit - 1, 1)))
                let rest = places.dropFirst(shown.count)
                let lines = CGFloat(shown.count + (rest.isEmpty ? 0 : 1))
                let line = min(geo.size.height / max(lines, 1), 25 * scale)
                let tight = line < 19 * scale
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { p in
                        HStack(spacing: 8) {
                            Text(p.name).textStyle(tight ? .small : .label).foregroundStyle(Theme.text.opacity(0.9)).lineLimit(1)
                                .frame(width: 84 * scale, alignment: .leading)
                            UnitBar(n: p.n, top: top)
                            Text("\(p.n)").textStyle(tight ? .label : .bodyStrong).fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.text)
                                .frame(minWidth: 17 * scale, alignment: .trailing)
                        }
                        .frame(height: line)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(p.name): \(p.n)")
                    }
                    if !rest.isEmpty {
                        Text("and \(Format.plural(rest.count, "more \(site)", "more \(sites)")) with \(rest.reduce(0) { $0 + $1.n })")
                            .textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1)
                            .frame(height: line)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// A bar filled to n of top. Up to eight, it is one block per person.
private struct UnitBar: View {
    let n: Int
    let top: Int

    var body: some View {
        GeometryReader { geo in
            let block = (geo.size.width - CGFloat(top - 1) * 2) / CGFloat(max(top, 1))
            if top <= 8, block <= 16 {
                HStack(spacing: 2) {
                    ForEach(0..<top, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(i < n ? AnyShapeStyle(ChartInk.color(0).opacity(0.85)) : AnyShapeStyle(Color.fg.opacity(0.08)))
                    }
                }
            } else {
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.fg.opacity(0.08))
                    Capsule().fill(LinearGradient(colors: [ChartInk.color(0).opacity(0.55), Color(hex: 0x8CC2FF)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, geo.size.width * CGFloat(n) / CGFloat(top)))
                }
                .frame(height: 6)
                .frame(maxHeight: .infinity)
            }
        }
        .frame(height: 8)
    }
}

// MARK: Beside the drawing, with a row picked

/// Who the person is and their chance. In a window with no third panel it also carries the decision.
private struct PersonCallout: View {
    @Environment(AppModel.self) private var model
    let line: ApprovalLine
    /// What happens to the offer, when this panel has to say it.
    let sentence: String?
    /// Whether the buttons are here, not in a panel of their own.
    let decide: Bool
    let close: () -> Void
    let open: (ActionRow) -> Void

    var body: some View {
        if decide {
            ViewThatFits(in: .vertical) {
                content(words: true, way: true)
                content(words: true, way: false)
                content(words: false, way: false)
            }
        } else {
            content(words: false, way: true)
        }
    }

    private func content(words: Bool, way: Bool) -> some View {
        let p = line.row.person
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Initials(name: line.name, size: 38, round: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.name).textStyle(.title).foregroundStyle(Theme.text).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(line.club) · \(line.contact)").textStyle(.small).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if decide {
                    Spacer(minLength: 4)
                    CloseButton(action: close)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Numeral(Format.pct(line.chance / 100, 0), style: .bigMetric, rigid: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.cost == 0 ? "Chance with no offer" : "Chance with this offer").textStyle(.label).foregroundStyle(Theme.text)
                    if line.cost > 0 {
                        Text("\(Format.pct(p.p0 / 100, 0)) with no offer").textStyle(.small).foregroundStyle(Theme.muted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 8)
            .accessibilityElement(children: .combine)
            if way {
                HStack(spacing: 7) {
                    Glyph(Dest.icon(line.row.action.dest), size: 11.5).foregroundStyle(Theme.muted).frame(width: 17)
                        .accessibilityHidden(true)
                    Text(line.goes).textStyle(.label).foregroundStyle(Theme.text.opacity(0.9))
                }
                .padding(.top, 6)
            }
            if words, let sentence {
                Text(sentence).textStyle(.small).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            if decide {
                Spacer(minLength: 10)
                DecideButtons(line: line, close: close, open: open)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The decision on the person picked: what will happen, the two buttons, and the way to their full file.
private struct DecisionPanel: View {
    let line: ApprovalLine
    let sentence: String
    let close: () -> Void
    let open: (ActionRow) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                EyebrowTick()
                Text(heading).eyebrow(Theme.text.opacity(0.86)).lineLimit(1)
                Spacer(minLength: 4)
                CloseButton(action: close)
            }
            ViewThatFits(in: .vertical) {
                words(.label)
                words(.small)
            }
            .padding(.top, 8)
            Spacer(minLength: 10)
            DecideButtons(line: line, close: close, open: open)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var heading: String {
        if line.row.status == .approval { return "Your decision" }
        if let v = line.verdict { return v.approved ? "Approved" : "Declined" }
        switch line.row.status {
        case .delivered: return "Given"
        case .call: return "To call"
        default: return "Scheduled"
        }
    }

    private func words(_ style: TextStyle) -> some View {
        Text(sentence).textStyle(style).foregroundStyle(Theme.text.opacity(0.86))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Approve and Decline for a row that waits, and the way to the person's full file. With a waiting person on the
/// bench, their Approve is the page's one white button.
private struct DecideButtons: View {
    @Environment(AppModel.self) private var model
    let line: ApprovalLine
    let close: () -> Void
    let open: (ActionRow) -> Void

    var body: some View {
        let p = line.row.person
        VStack(alignment: .leading, spacing: 9) {
            if line.row.status == .approval {
                HStack(spacing: 8) {
                    Button { model.approve(p); close() } label: { Text("Approve").frame(maxWidth: .infinity) }
                        .buttonStyle(.primaryAction)
                    Button { model.decline(p); close() } label: { Text("Decline").frame(maxWidth: .infinity) }
                        .buttonStyle(.secondaryAction)
                }
                .controlSize(.large)
            }
            Button { open(line.row) } label: {
                HStack(spacing: 5) {
                    Text("Open in People")
                    Glyph("arrow.up.right", size: 10.5)
                }
            }
            .buttonStyle(.quietAction)
            .padding(.leading, 2)
        }
    }
}

private struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Glyph("xmark", size: 11.5).foregroundStyle(Theme.muted)
                .frame(width: 24, height: 24)
                .background(Color.fg.opacity(0.06), in: Circle())
                .overlay(Circle().strokeBorder(Theme.line))
                // Drawn at 24, clicked at 40: the click area reaches 8 points past the circle on every side
                // without moving anything around it.
                .padding(8)
                .contentShape(Rectangle())
                .padding(-8)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .help("Close (Esc)")
        .accessibilityLabel("Close")
    }
}

/// The person picked, in the band: who, their chance and offer, and the decision.
private struct PersonBand: View {
    @Environment(AppModel.self) private var model
    let line: ApprovalLine
    let close: () -> Void

    var body: some View {
        let p = line.row.person
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(line.name).textStyle(.bodyStrong).foregroundStyle(Theme.text).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(Format.pct(line.chance / 100, 0)) chance with \(line.offer.lowerFirst), \(Format.price(line.cost))")
                    .textStyle(.label).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if line.row.status == .approval {
                Button("Approve") { model.approve(p); close() }.buttonStyle(.primaryAction)
                Button("Decline") { model.decline(p); close() }.buttonStyle(.secondaryAction)
            }
            CloseButton(action: close)
        }
        .controlSize(.large)
    }
}

// MARK: Nothing to show

/// An empty bench: three places for a slab, the middle one filled in.
private struct EmptyDesk: View {
    let title: String
    let detail: String
    /// Everything has a decision, as against nothing being here at all.
    let done: Bool

    var body: some View {
        VStack(spacing: 6) {
            Canvas { ctx, size in
                let side: CGFloat = 78
                let y = size.height - side * Iso.cy - 10
                let xs = [size.width / 2 - side * 1.9, size.width / 2 + side * 1.9, size.width / 2]
                var link = Path()
                link.move(to: CGPoint(x: xs[0], y: y)); link.addLine(to: CGPoint(x: xs[1], y: y))
                ctx.stroke(link, with: .color(Color.fg.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                for x in xs {
                    ctx.stroke(Iso.footprint(side: side * 1.3, corner: side * 0.28, at: CGPoint(x: x, y: y)), with: .color(Color.fg.opacity(0.08)), lineWidth: 1)
                }
                Iso.draw(IsoSlab(center: CGPoint(x: xs[0], y: y), side: side, height: 6, look: .wire, vents: false), in: &ctx)
                Iso.draw(IsoSlab(center: CGPoint(x: xs[1], y: y), side: side, height: 6, look: .wire, vents: false), in: &ctx)
                Iso.draw(IsoSlab(center: CGPoint(x: xs[2], y: y), side: side, height: 24, look: .solid,
                                 glyph: .symbol(done ? "checkmark" : "tray"), edge: done ? Theme.positive : nil, vents: false), in: &ctx)
            }
            .frame(width: 440, height: 146)
            .accessibilityHidden(true)
            Text(title).textStyle(.title).foregroundStyle(Theme.text)
            if !detail.isEmpty {
                Text(detail).textStyle(.body).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
