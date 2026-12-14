import SwiftUI
import IgnitrisCore

// Approvals: decisions on over-limit offers before the send time.
//  • Header with a progress ring for today's over-limit offers decided.
//  • Status tabs, plus the primary action.
//  • Bench: offers drawn as slabs scaled by cost, one highlighted (the modal offer, or the selected row's), with
//    dollars at stake and a per-location count. With a selection it shows that person and the decision. Collapses
//    to a band in short windows.
//  • ConsoleList with the same headers, keys and VoiceOver behaviour as People.

struct ApprovalsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let ws: Workspace
    @State private var confirmAll = false
    @State private var selection: ActionRow.ID?
    /// Default: highest chance first.
    @State private var sort = [KeyPathComparator(\ApprovalLine.chance, order: .reverse)]
    @State private var listing = ApprovalListing()

    init(ws: Workspace, selecting: ActionRow.ID? = nil) {
        self.ws = ws
        _selection = State(initialValue: selecting)
    }

    var body: some View {
        let filter = model.approvalsFilter
        // Recomputed only when data, tab or sort change; selection changes reuse the same rows.
        listing.bring(ws: ws, data: "\(model.record?.id ?? "")/\(model.record?.snapshotSHA256 ?? "")", filter: filter, sort: sort)
        let desk = listing.desk
        let picked = selection.flatMap { listing.line($0) }
        return GeometryReader { geo in
            // Fill the window with the tallest bench that still leaves the list a few rows. If even the band doesn't fit
            // (large text, small window), the page scrolls and the list keeps a usable height.
            ViewThatFits(in: .vertical) {
                page(.tall, in: geo.size, filter: filter, desk: desk, picked: picked)
                page(.low, in: geo.size, filter: filter, desk: desk, picked: picked)
                page(.band, in: geo.size, filter: filter, desk: desk, picked: picked)
                ScrollView(.vertical) { page(.band, in: geo.size, filter: filter, desk: desk, picked: picked, scrolls: true) }
                    .scrollBounceBehavior(.basedOnSize)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        // Zero minimums: wrapped text must never set the window's minimum size (see ConsoleShell).
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        // Selection never carries across tabs.
        .onChange(of: filter) { selection = nil }
        .confirmationDialog("Approve all \(desk.pending) offers?", isPresented: $confirmAll, titleVisibility: .visible) {
            Button("Approve All \(desk.pending)") { model.approveAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They go out at \(Format.sendTime). Each approval is recorded in your name in the audit trail.")
        }
        #if DEBUG
        .onAppear {
            // `--approvals-pick 3` selects row index 3 in snapshots.
            if AppModel.isSnapshot, selection == nil, let i = CommandLine.arguments.firstIndex(of: "--approvals-pick"),
               let n = CommandLine.arguments[safe: i + 1].flatMap({ Int($0) }), let line = listing.lines[safe: n] {
                selection = line.id
            }
        }
        #endif
    }

    /// Page at a given bench cut. With `scrolls`, the page is inside a scroll view and nothing stretches.
    private func page(_ cut: Bench.Cut, in size: CGSize, filter: ActionStatus, desk: Desk, picked: ApprovalLine?, scrolls: Bool = false) -> some View {
        let lines = listing.lines
        let room = size.width - 56
        // Minimum visible list rows before the bench yields height.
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

    /// Status tabs and actions for the current tab. When space runs out, exports collapse to text links, then the
    /// buttons wrap to their own line.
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

    /// Only one primary button: with a waiting person open on the bench, their Approve takes it and this demotes.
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

    /// List rows. Columns that don't fit fold under others; nothing is dropped.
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

    /// Columns are fixed per tab so approving a row never reshuffles them. Only the waiting tab has a decision column.
    private func columns(_ filter: ActionStatus, _ s: CGFloat) -> [ConsoleColumn<ApprovalLine, DeskColumn>] {
        let waiting = filter == .approval
        var out: [ConsoleColumn<ApprovalLine, DeskColumn>] = [
            // Offer column has no max, so the last column always ends at the card inset.
            ConsoleColumn(.person, "Person", width: .flexible(min: 150 * s, max: 280 * s), sort: KeyPathComparator(\.name)),
            ConsoleColumn(.place, model.vertical.site.upperFirst, width: .flexible(min: 98 * s, max: 136 * s, weight: 0.5),
                          sort: KeyPathComparator(\.club), foldsInto: .person, foldOrder: 1),
            ConsoleColumn(.offer, "Offer", width: .flexible(min: 168 * s), sort: KeyPathComparator(\.cost),
                          foldsInto: .person, foldOrder: 2),
            // Waiting tab shows a second chance line; widen the minimum for it.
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

/// Today's action counts.
private struct Desk {
    var counts: [ActionStatus: Int] = [:]
    /// Offers that required approval today, decided or not.
    var needing = 0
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

/// List row with its sort keys.
private struct ApprovalLine: Identifiable {
    /// Fallback offer when a waiting one is declined or left undecided, and the chance with it.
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

    /// VoiceOver label with every field, regardless of which columns are visible.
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

/// Who decided on a row and what, if anyone.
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

/// Delivery channel.
private enum Dest {
    /// `done`: already delivered (e.g. a listed call has been made).
    static func label(_ d: String, done: Bool = false) -> String {
        if done, d == "call" { return "On a call" }
        return ["text": "Text at \(Format.sendTime)", "email": "Email at \(Format.sendTime)", "desk": "At the desk", "phone": "On the phone",
                "call": "Call by \(Format.callBy)"][d] ?? d.upperFirst
    }
    static func icon(_ d: String) -> String {
        ["text": "message", "email": "envelope", "desk": "storefront", "phone": "phone", "call": "phone.arrow.up.right"][d] ?? "paperplane"
    }
    static func sentence(_ d: String, done: Bool) -> String {
        if done, d == "call" { return "Offered on a call" }
        return ["text": "Goes out by text at \(Format.sendTime)", "email": "Goes out by email at \(Format.sendTime)", "desk": "Shown at the front desk",
                "phone": "Offered on the phone", "call": "On the call list, by \(Format.callBy)"][d] ?? d.upperFirst
    }
    /// Count phrase, e.g. "24 by text".
    static func way(_ d: String) -> String {
        ["text": "by text", "email": "by email", "desk": "at the desk", "phone": "on the phone", "call": "to call"][d] ?? d
    }
    static let order = ["text", "email", "desk", "phone", "call"]

    /// Column header for each tab.
    static func heading(_ s: ActionStatus) -> String {
        switch s {
        case .approval, .scheduled: "Goes out"
        case .delivered: "Given"
        case .call: "To do"
        }
    }
}

/// Visible rows aggregated for the bench: by offer, location and channel.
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
    var total = 0.0
    var groups: [OfferGroup] = []
    /// Descending by count, ties by name.
    var places: [Place] = []
    var ways: [Way] = []
    /// Most expensive offer across visible programs. All slabs scale against it so height is comparable across programs.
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

    /// Set when every row is on the same offer of the same program.
    var single: (group: OfferGroup, step: Int)? {
        guard groups.count == 1, let g = groups.first, let k = g.lit, g.counts[k] == count else { return nil }
        return (g, k)
    }
}

/// A program's offers with the visible row count on each.
private struct OfferGroup: Identifiable {
    let program: Program
    var counts: [Int]
    /// For waiting rows: the fallback offer index per row.
    var instead: [Int]
    /// Highlighted step (the modal offer). At most one group has one.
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
        // One highlight across the whole bench: the offer with the most people.
        var best: (group: Int, step: Int, n: Int)? = nil
        for (i, g) in groups.enumerated() {
            for (k, n) in g.counts.enumerated() where n > (best?.n ?? 0) { best = (i, k, n) }
        }
        if let best { groups[best.group].lit = best.step }
        return groups
    }
}

/// Cached rows and bench tally. Reading actions, filtering, sorting and counting is O(n) in rows, so it runs only
/// on data, tab or sort changes; selection changes hand the list the same array.
@MainActor
private final class ApprovalListing {
    private var stamp: String?
    private var filter: ActionStatus?
    private var sort: [KeyPathComparator<ApprovalLine>] = []
    private var all: [ActionRow] = []
    private var unsorted: [ApprovalLine] = []
    private var index: [String: Int] = [:]
    private(set) var desk = Desk([])
    private(set) var lines: [ApprovalLine] = []
    private(set) var tally = Tally()

    nonisolated init() {}

    /// `data` identifies the dataset revision (record id + snapshot hash).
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

/// Standard page header with the day's progress trailing.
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

/// "3 of 29 decided" as a filling ring.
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
    /// Nothing folded under the name, so the contact line shows.
    let alone: Bool

    var body: some View {
        HStack(spacing: 10) {
            Initials(name: name, size: 28, round: true).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).textStyle(.bodyStrong).foregroundStyle(Theme.text).lineLimit(2)
                // Contact drops out once location and offer fold under the name; it's still on the bench and in the VoiceOver label.
                if alone { Text(contact).textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1) }
            }
        }
        .help(alone ? "" : contact)
    }
}

/// Offer with program and price beneath.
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

/// Chance as number and bar. Waiting rows also show the fallback offer's chance: the cost of a decline.
private struct ChanceCell: View {
    let chance: Double
    let instead: ApprovalLine.Instead?
    let width: CGFloat
    let folded: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        if folded {
            // Folded under the name: no room for the bar, so show the number only.
            Text("\(Format.pct(chance / 100, 0)) chance").textStyle(.label).foregroundStyle(Theme.text).lineLimit(1)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                // Number has fixed width; the bar takes the remainder.
                ChanceLine(value: chance, width: width)
                if let instead {
                    // Aligned to the number and header above.
                    Text("\(Format.pct(instead.chance / 100, 0)) with \(Format.price(instead.cost))")
                    .textStyle(.small).foregroundStyle(Theme.muted)
                    .lineLimit(1).fixedSize()
                    .help("Their chance with \(instead.label.lowerFirst) (\(Format.price(instead.cost))), which goes out if this offer is declined or nobody decides.")
                }
            }
        }
    }
}

/// Delivery channel, plus who decided and what.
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
                    // Text only, in the status colour. A long name drops out entirely when short of room; it's in the tooltip and on the bench.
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

/// Decision buttons on a waiting row, deliberately quiet so a column of them doesn't dominate the page. Also in
/// the context menu (right-click and VoiceOver).
private struct DecisionCell: View {
    let width: CGFloat
    let approve: () -> Void
    let decline: () -> Void

    var body: some View {
        // Approve aligns under the header; Decline ends at the card inset like every row. Offsets the plain button's
        // built-in 2 pt inset.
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

/// Visualises the visible rows, or the selected row.
private struct Bench: View {
    enum Cut {
        /// Full diagram with all captions.
        case tall
        /// Shorter: offers keep prices, drop names.
        case low
        /// Single line: the figure, with small slabs beside it.
        case band
    }

    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let filter: ActionStatus
    let tally: Tally
    let picked: ApprovalLine?
    let cut: Cut
    let width: CGFloat
    let close: () -> Void
    let open: (ActionRow) -> Void

    /// Bench height for a cut; taller windows give the diagram more.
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

    /// Three ruled panels: offers, their total, locations. With a selection the last two become person and decision.
    /// The third drops in narrower windows.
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
            // Divider the highlight leader runs to; same hairline as the next divider.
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

    /// One-line bench for windows with no spare height.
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

    /// Diagram model: every visible program, or the selected person's program.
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
            // Fallback arrow, when every waiting row falls back to the same offer.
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

    /// Symbol on the highlighted slab describing what's happening to the visible offers.
    private var glyph: String {
        switch picked?.row.status ?? filter {
        case .approval: "hourglass"
        case .scheduled: "paperplane"
        case .delivered: "checkmark"
        case .call: "phone"
        }
    }

    /// Figure beside the diagram, per tab.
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

    /// One or two sentences on what happens to this person's offer.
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

/// Diagram model plus its captions.
private struct BenchPlan {
    var groups: [BenchGroup]
    /// Captions describe the highlighted slab only, so a leader joins them.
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
    /// Over the limit and awaiting approval.
    var waits = false
    var notes: [BenchNote] = []
    /// No visible rows on this step.
    var quiet = false
}

private struct BenchGroup: Identifiable {
    let id: String
    var name: String
    var steps: [BenchStep]
    /// Arrow from the waiting offer back to its fallback.
    var fallback: (from: Int, to: Int)? = nil
    var lit: Int? { steps.firstIndex { $0.look == .lit } }
}

/// Horizontal slab positions, shared by the diagram and its captions.
private struct BenchRow {
    struct Slot: Identifiable {
        let group: Int
        let step: Int
        /// Slot centre.
        let x: CGFloat
        var id: Int { group * 100 + step }
    }
    let slots: [Slot]
    let pitch: CGFloat
    let gap: CGFloat
    /// Leading x of each program.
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

/// Offers as cost-scaled slabs with price, name and notes. One is highlighted. Over-limit offers sit under a
/// dashed bracket; a dashed arrow under the floor runs from a waiting offer to its fallback; optionally a leader
/// runs from the highlight to the trailing caption.
private struct OfferBench: View {
    let groups: [BenchGroup]
    /// Cost drawn at full height.
    let top: Double
    var limitLabel: String
    var leader = false
    /// Show offer names under slabs.
    var names = true
    var glyph: String? = nil
    var caption: String
    var hint: String
    /// Offset of the card corner from the diagram's origin; when set, the sheet grid is ruled under the slabs out to it.
    var sheet: (leading: CGFloat, top: CGFloat)? = nil
    @Environment(\.textScale) private var scale

    var body: some View {
        GeometryReader { geo in
            let row = BenchRow(groups, width: geo.size.width, run: leader ? 36 : 12)
            VStack(alignment: .leading, spacing: 2) {
                Canvas { ctx, size in draw(&ctx, size, row) }
                    .background {
                        // Grid only under the slabs: a cross landing after a price would read as part of it ("$100+").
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

    /// Corner caption, placed over the low end of the diagram.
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
            // No wider than the two low slabs beneath it.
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
        // Rigid so a cramped bench never shrinks the prices.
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
        // Headroom for the bracket and its label; footroom for the fallback arrow and the highlight glow.
        let head: CGFloat = bracketed ? 13 + 13 * scale : 10
        let foot: CGFloat = groups.contains { $0.fallback != nil } ? 21 : 13
        let avail = max(size.height - head - foot, 24)
        let side = max(14, min(row.pitch / (2 * Iso.cx) - 4, avail * 0.47, 80))
        let base = size.height - foot - side * Iso.cy
        let room = max(8, base - side * Iso.cy - head)
        func tall(_ cost: Double) -> CGFloat { 5 + CGFloat(min(max(cost, 0) / max(top, 1), 1)) * (room - 5) }
        func centre(_ slot: BenchRow.Slot) -> CGPoint { CGPoint(x: slot.x, y: base) }

        // Floor: a pad per slab and a dashed line joining a program's slabs.
        var pads = Path(), link = Path()
        for slot in row.slots {
            pads.addPath(Iso.footprint(side: side * 1.24, corner: side * 0.26, at: centre(slot)))
            if slot.step > 0 {
                link.move(to: CGPoint(x: slot.x - row.pitch, y: base)); link.addLine(to: centre(slot))
            }
        }
        ctx.stroke(pads, with: .color(Color.fg.opacity(0.08)), lineWidth: 1)
        ctx.stroke(link, with: .color(Color.fg.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))

        // Left to right. The highlight's leader is drawn before the slabs to its right so it passes behind them.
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
            // Bracket over waiting offers, label inline to its left (above when there's no room).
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
            // Fallback arrow under the floor.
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

/// Total of the visible offers, sized to the panel.
private struct Figure: View {
    let brief: Brief
    let ways: [Tally.Way]
    /// Tall bench: room for the largest numeral.
    let roomy: Bool
    /// Available width. Variants are laid out at this width and judged on height only; judging on both rejected
    /// every variant whose note wraps.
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
                // Long amounts scale down to fit rather than overflow.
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

/// Visible people by location: one bar each, one block per person at small counts. Locations that don't fit are
/// summed on a final line.
private struct PlacePanel: View {
    let title: String
    let places: [Tally.Place]
    let site: String
    let sites: String
    /// Locations with counts, when mappable.
    var map: [MapPlace]? = nil
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                EyebrowTick()
                Text(title).eyebrow(Theme.text.opacity(0.86)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                // Negative padding so the taller button doesn't push the caption 3 pt off the shared baseline.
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

/// Bar filled to n of top; one block per person up to eight.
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

/// Person and chance. Carries the decision too when there's no third panel.
private struct PersonCallout: View {
    @Environment(AppModel.self) private var model
    let line: ApprovalLine
    /// Outcome sentence, when this panel has to show it.
    let sentence: String?
    /// Buttons live here rather than in their own panel.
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

/// Decision for the selected person: outcome, buttons, link to their file.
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

/// Approve/Decline for a waiting row, plus a link to the file. With a waiting person on the bench, their Approve
/// is the page's primary button.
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
                // 24 pt visual, 40 pt hit target, without affecting layout.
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

/// Selected person in band mode: identity, chance, offer, decision.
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

/// Empty bench placeholder: three slab slots, the middle filled.
private struct EmptyDesk: View {
    let title: String
    let detail: String
    /// True when everything is decided, as opposed to there being nothing at all.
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
