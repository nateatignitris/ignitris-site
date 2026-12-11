import SwiftUI
import AppKit
import IgnitrisCore

// Win-backs for a gym's own members. One list at a time goes through four steps: who can be asked, the offer for
// each person, the file for the front desk, and who came back. The card at the top says where the list stands and
// holds the one thing to do next. The people are listed under it, and the offers stand beside them.

// MARK: Words

enum WinbackWords {
    /// A share of a list. Whole percents for fewer than 200 people, where a tenth of a percent means nothing.
    static func rate(_ a: Int, of b: Int) -> String {
        guard b > 0, a > 0 else { return "0%" }
        let x = Double(a) / Double(b)
        return Format.pct(x, b >= 200 ? 1 : 0)
    }

    /// "Dec 9", or "Dec 9, 2026" with the year.
    static func day(_ iso: String, year: Bool = false) -> String {
        guard let d = WallClock(dayShift: 0).parse(iso) else { return iso }
        return year ? Format.dayYear(d) : Format.day(d)
    }

    /// A length of time in the largest unit that fits: "9 days", "6 weeks", "5 months", "2 years".
    static func span(_ days: Int) -> String {
        switch days {
        case ..<14: Format.plural(max(days, 0), "day", "days")
        case ..<60: Format.plural(Int((Double(days) / 7).rounded()), "week", "weeks")
        case ..<700: Format.plural(Int((Double(days) / 30.4).rounded()), "month", "months")
        default: Format.plural(Int((Double(days) / 365).rounded()), "year", "years")
        }
    }
}

// MARK: Rows

/// One person as the list shows them, before a list is made (someone who can be asked) or on one.
struct WinbackRow: Identifiable, Equatable {
    enum Mark: Int { case pending, approved, declined, undecided, trying, plain, control, back, left }

    let id: String
    let name: String
    let email: String
    let phone: String
    /// The home location, or "No location".
    let club: String
    let left: String
    let leftSort: String
    /// How long they were a member, in words. Empty when the file doesn't say.
    let stayed: String
    let stayedSort: Int
    /// The chance they come back with the offer on their row, in percent. −1 before a list is made.
    let chance: Double
    let offer: String
    let cost: Double
    let given: Int
    let mark: Mark
    let markSort: Int
    /// Their chance with each offer, and what moved it.
    let chances: [Double]
    let signals: [Signal]
    let search: String
    let spoken: String

    var contact: String { [email, phone].filter { !$0.isEmpty }.joined(separator: " · ") }

    private static func stay(joined: String?, left: String) -> (String, Int) {
        guard let j = joined, let d = DayNumber.between(j, left), d >= 0 else { return ("", -1) }
        return (WinbackWords.span(d), d)
    }

    /// Everyone the newest member list lets the gym ask back, or shows drifting away, before a list is made.
    static func candidates(_ pool: WinbackPool) -> [WinbackRow] {
        let drifting = pool.job == .drifting
        return pool.candidates.map { c in
            let m = c.member
            // A drifting member is still one: how long, up to today.
            var stay = stay(joined: m.joined, left: c.left)
            if drifting, stay.1 >= 0 { stay = (WinbackWords.span(stay.1 + c.daysGone), stay.1 + c.daysGone) }
            let left = WinbackWords.day(c.left, year: true)
            return WinbackRow(id: "c\(m.id)", name: m.name, email: m.email, phone: m.phone, club: m.club.isEmpty ? "No location" : m.club,
                              left: left, leftSort: c.left, stayed: stay.0, stayedSort: stay.1, chance: -1, offer: "", cost: 0, given: 0,
                              mark: .plain, markSort: 0, chances: [], signals: [],
                              search: "\(m.name)\n\(m.email)\n\(m.phone)".lowercased(),
                              spoken: [m.name, m.club, (drifting ? "Last came in " : "Left ") + left,
                                       stay.0.isEmpty ? "" : (drifting ? "A member for " : "Was a member for ") + stay.0]
                                .filter { !$0.isEmpty }.joined(separator: ". ") + ".")
        }
    }

    /// The people on a list, each with the offer as it stands now: as handed over, or as chosen and decided so far.
    static func list(_ r: WinbackRound, book: WinbackBook, ws: Workspace) -> [WinbackRow] {
        let sent = book.sent[r.round]
        let count = book.counts[r.round]
        let back = book.back(r)
        let drifting = r.kind == .drifting
        return r.entries.map { e in
            let p = ws.people[e.id]
            let approval = p.flatMap { ws.approval(of: $0) }
            // An offer still waiting for a yes is shown as asked for, as it is on Approvals.
            let given = sent?.given[e.id] ?? (approval == "pending" ? e.given : p.map { ws.given($0) } ?? e.given)
            let rung = r.offers[safe: given]
            let settled = count?.final == true
            let mark: Mark
            // On a drifting list nearly everyone is still a member at first. Who has left is the news, and who
            // stayed only once the result is settled.
            if drifting, count != nil, !back.contains(e.id) { mark = .left }
            else if back.contains(e.id), !drifting || settled { mark = .back }
            else if e.control { mark = .control }
            // Once the result is in, how each offer came to go out no longer matters: only who came back does.
            else if settled { mark = .plain }
            else if approval == "pending" { mark = .pending }
            else if approval == "approved" { mark = .approved }
            // Handed over with no decision: nobody said no, the yes just never came.
            else if approval == "declined" { mark = sent != nil && sent?.decided[e.id] == nil ? .undecided : .declined }
            else if e.trying && given == e.given { mark = .trying }
            else { mark = .plain }
            let stay = stay(joined: e.joined, left: drifting ? r.madeDay : e.left)
            let left = WinbackWords.day(e.left, year: true)
            let chance = e.chances[safe: given] ?? 0
            let offer = rung?.label ?? "No offer"
            return WinbackRow(id: e.id, name: e.name, email: e.email, phone: e.phone, club: e.club.isEmpty ? "No location" : e.club,
                              left: left, leftSort: e.left, stayed: stay.0, stayedSort: stay.1, chance: chance, offer: offer,
                              cost: rung?.cost ?? 0, given: given, mark: mark, markSort: mark.rawValue, chances: e.chances, signals: e.signals,
                              search: "\(e.name)\n\(e.email)\n\(e.phone)".lowercased(),
                              spoken: [e.name, (drifting ? "Last came in " : "Left ") + left, "\(offer), \(Format.pct(chance / 100, 0)) chance",
                                       WinbackMark.words(mark, job: r.kind) ?? ""]
                                .filter { !$0.isEmpty }.joined(separator: ". ") + ".")
        }
    }
}

/// What a row's mark says.
enum WinbackMark {
    static func words(_ m: WinbackRow.Mark, job: ListJob = .winback) -> String? {
        switch m {
        case .pending: "Needs a yes"
        case .approved: "Approved"
        case .declined: "Declined"
        case .undecided: "No yes given"
        case .trying: "Trying this offer"
        case .plain: nil
        case .control: "Your usual offer"
        case .back: job == .drifting ? "Stayed" : "Came back"
        case .left: "Has left"
        }
    }

    static func tip(_ m: WinbackRow.Mark, job: ListJob = .winback) -> String {
        switch m {
        case .pending: "This offer costs more than your limit, so it waits for a yes."
        case .approved: "Someone said yes to this offer."
        case .declined: "The bigger offer was declined, so the best one under your limit goes out."
        case .undecided: "Nobody said yes to the bigger offer before the list was saved, so the best one under your limit went out."
        case .trying: "Ignitris is trying this offer on a few people to learn how well it works at your gym."
        case .plain: ""
        case .control: "Picked at random to stay on your usual offer, so the gain from Ignitris’s offers can be measured."
        case .back: job == .drifting ? "Still a member when the list’s result was counted." : "A member again in a newer member list."
        case .left: "No longer a member in the newest member list."
        }
    }
}

/// The list on screen, added up.
private struct WinbackFacts {
    var people = 0
    var control = 0
    var pending = 0
    /// People on each offer, as it stands.
    var byOffer: [Int] = []
    /// How many are likely to come back, and what their offers are likely to cost.
    var likelyBack = 0.0
    var likelyCost = 0.0
    var back = [0, 0]
    /// Not in the comparison group, and given an offer that costs something.
    var offered = 0

    var ignitris: Int { people - control }

    init(_ rows: [WinbackRow], round: WinbackRound?) {
        guard let r = round else { return }
        byOffer = Array(repeating: 0, count: r.offers.count)
        let controls = Set(r.entries.filter(\.control).map(\.id))
        for row in rows {
            people += 1
            let c = controls.contains(row.id)
            if c { control += 1 }
            if !c, row.cost > 0 { offered += 1 }
            if row.mark == .pending { pending += 1 }
            if byOffer.indices.contains(row.given) { byOffer[row.given] += 1 }
            likelyBack += row.chance / 100
            likelyCost += row.chance / 100 * row.cost
            if row.mark == .back { back[c ? 1 : 0] += 1 }
        }
    }
}

// MARK: The page

private enum WinbackColumn: Hashable { case name, club, left, stayed, chance, offer, mark }

struct LiveWinbacksView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    /// Win-backs, or drifting members: the same four steps for a different list.
    var job: ListJob = .winback
    /// On the Front desk step of a list not yet handed over.
    @State private var saving = LiveWinbacksView.opensSaving
    @State private var picked: WinbackRow.ID?
    @State private var sort = [KeyPathComparator(\WinbackRow.name)]
    @State private var query = ""
    @State private var waitingOnly = false

    /// Set by the development build's pictures to draw the Front desk step.
    nonisolated(unsafe) static var opensSaving = false

    var body: some View {
        let round = model.shownRound(job)
        let book = model.book(job)
        let all = round.map { WinbackRow.list($0, book: book, ws: ws) } ?? model.pool(job).map(WinbackRow.candidates) ?? []
        let facts = WinbackFacts(all, round: round)
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let rows = all.filter { (q.isEmpty || $0.search.contains(q)) && (!waitingOnly || facts.pending == 0 || $0.mark == .pending) }.sorted(using: sort)
        let chosen = picked.flatMap { id in all.first { $0.id == id } }
        let step = WinbackStepper(model: model, ws: ws, job: job, round: round, facts: facts, saving: saving) { saving = $0 }
        return GeometryReader { geo in
            let beside = geo.size.width >= 1000 + (scale - 1) * 640
            let panel = min(410, max(360, geo.size.width * 0.33)) * min(scale, 1.12)
            // The card above the list is tall. In a short window the list under it would show a row or two, so
            // there the column scrolls as a page and the list keeps a height worth reading.
            let short = geo.size.height < 820 * scale
            let column = VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: job == .winback ? "Win-backs" : "Drifting members", lede: lede(round),
                           eyebrow: job == .winback ? "Former members" : "Members") { if !beside { picker(round) } }
                WinbackCard(step: step, tight: short)
                if !beside { WinbackBand(numbers: WinbackNumbers.all(model: model, ws: ws, job: job, round: round, facts: facts)) }
                if !all.isEmpty { filters(all, facts: facts, count: rows.count, round: round) }
                list(rows, all: all, round: round)
                    .frame(height: short ? max(320, geo.size.height - 104) : nil)
            }
            HStack(alignment: .top, spacing: 16) {
                Group {
                    if short {
                        ScrollView { column }.scrollBounceBehavior(.basedOnSize)
                    } else {
                        column
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                if beside {
                    ScrollView {
                        WinbackSide(ws: ws, job: job, round: round, facts: facts, picked: chosen)
                            .frame(width: panel)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: panel)
                    .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                }
            }
            .padding(.horizontal, PageSize.side).padding(.top, PageSize.top).padding(.bottom, 16)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        }
        .onChange(of: round?.round) {
            saving = false
            picked = nil
            waitingOnly = false
        }
        .onChange(of: round.map { model.book(job).sent[$0.round] != nil }) { saving = false }
    }

    private func lede(_ round: WinbackRound?) -> String {
        if job == .drifting {
            return round == nil ? "Reach members who have stopped coming in, with an offer chosen for each one."
                                : "Reach members who have stopped coming in, then see how many stayed."
        }
        return round == nil ? "Ask people who left to come back, with an offer chosen for each one."
                            : "Ask people who left to come back, then see how many did."
    }

    /// Which list is on screen, once there is more than one.
    @ViewBuilder private func picker(_ round: WinbackRound?) -> some View {
        if model.book(job).rounds.count > 1, let round {
            LiveMenuChip(title: "List", value: name(round), on: false) {
                Picker("List", selection: Binding(get: { round.round }, set: { model.shownLists[job] = $0 })) {
                    ForEach(model.book(job).rounds.reversed()) { r in Text(name(r)).tag(r.round) }
                }
            }
            .controlSize(.large)
        }
    }

    private func name(_ r: WinbackRound) -> String { "List \(r.round) · \(WinbackWords.day(r.madeDay))" }

    // MARK: Above the list

    private func filters(_ all: [WinbackRow], facts: WinbackFacts, count: Int, round: WinbackRound?) -> some View {
        let noun = round == nil ? (job == .drifting ? "drifting" : "can be asked") : (all.count == 1 ? "person" : "people")
        return HStack(spacing: 8) {
            ConsoleField(prompt: "Search by name, email or phone", text: $query, icon: "magnifyingglass")
                .frame(minWidth: 150, maxWidth: 300 * scale)
            if facts.pending > 0 { LiveToggleChip(title: "Needs a yes only", isOn: $waitingOnly) }
            Spacer(minLength: 4)
            StatChip(value: Format.int(Double(count)), label: count == all.count ? noun : "of \(Format.int(Double(all.count)))")
        }
        .controlSize(.large)
    }

    // MARK: The list

    private func columns(_ round: WinbackRound?) -> [ConsoleColumn<WinbackRow, WinbackColumn>] {
        var out: [ConsoleColumn<WinbackRow, WinbackColumn>] = [
            ConsoleColumn(.name, "Name", width: .flexible(min: 186 * scale, weight: round == nil ? 2.2 : 1.8), sort: KeyPathComparator(\.name)),
            ConsoleColumn(.club, model.vertical.site.upperFirst, width: .flexible(min: 92 * scale, max: round == nil ? 180 * scale : 150 * scale, weight: 0.8),
                          sort: KeyPathComparator(\.club), foldsInto: .name, foldOrder: 0),
        ]
        if round == nil {
            out.append(ConsoleColumn(.left, job == .drifting ? "Last came in" : "Left", width: .fixed((job == .drifting ? 112 : 100) * scale),
                                     sort: KeyPathComparator(\.leftSort), foldsInto: .name, foldOrder: 2))
            out.append(ConsoleColumn(.stayed, job == .drifting ? "A member for" : "Was a member for", width: .flexible(min: 120 * scale, max: 220 * scale),
                                     sort: KeyPathComparator(\.stayedSort)))
        } else {
            // When they left is in the panel beside the list, with the rest of why they got their offer.
            out.append(ConsoleColumn(.chance, "Chance", width: .fixed(34 * scale + 62), sort: KeyPathComparator(\.chance), foldsInto: .offer, foldOrder: 1))
            out.append(ConsoleColumn(.offer, "Offer", width: .flexible(min: 170 * scale, weight: 2.2), sort: KeyPathComparator(\.cost)))
            out.append(ConsoleColumn(.mark, "", width: .fixed(150 * scale), sort: KeyPathComparator(\.markSort)))
        }
        return out
    }

    private func list(_ rows: [WinbackRow], all: [WinbackRow], round: WinbackRound?) -> some View {
        let top = all.map(\.chance).max() ?? 0
        let waits = round.map { model.book(job).stage($0) == .made } ?? false
        return ConsoleList(rows, columns: columns(round), selection: $picked, sort: $sort,
                           label: round == nil ? (job == .drifting ? "Drifting members" : "Former members") : "People on the list",
                           rowLabel: { $0.spoken }) { r, cell in
            WinbackCell(row: r, cell: cell, top: top, job: job,
                        approve: { if let p = ws.people[r.id] { model.approve(p) } },
                        decline: { if let p = ws.people[r.id] { model.decline(p) } })
        }
        .rowMenu { r in
            if waits, r.mark == .pending, let p = ws.people[r.id] {
                Button("Approve") { model.approve(p) }
                Button("Decline") { model.decline(p) }
                Divider()
            }
            if waits, r.mark == .approved || r.mark == .declined, let p = ws.people[r.id] {
                Button("Take Back the Decision") { model.reopen([p]) }
                Divider()
            }
            if !r.email.isEmpty { Button("Copy Email") { Self.copy(r.email) } }
            if !r.phone.isEmpty { Button("Copy Phone") { Self.copy(r.phone) } }
            Button("Copy Name") { Self.copy(r.name) }
        }
        .emptyState {
            VStack(spacing: 8) {
                if all.isEmpty {
                    Glyph("arrow.counterclockwise", size: 20 * scale).foregroundStyle(Theme.muted)
                    Text(job == .drifting ? "Members who have stopped coming in show here" : "Former members show here").textStyle(.title).foregroundStyle(Theme.text)
                    Text(job == .drifting ? "Everyone your member list shows hasn’t been in for a while, then the offer for each one."
                                          : "Everyone your member list lets you ask back, then the offer for each one.")
                        .textStyle(.body).foregroundStyle(Theme.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                } else {
                    Glyph("magnifyingglass", size: 20 * scale).foregroundStyle(Theme.muted)
                    Text("Nobody matches").textStyle(.title).foregroundStyle(Theme.text)
                    Button("Clear the Search") { query = ""; waitingOnly = false }.controlSize(.large).padding(.top, 4)
                }
            }
            .padding(24)
        }
    }

    private static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

// MARK: The card

/// What the card says and offers for the list on screen: which of the four steps it is on, in plain words, and
/// the buttons for it.
@MainActor private struct WinbackStepper {
    struct Act {
        let title: String
        let run: @MainActor () -> Void
    }
    static let names = ["Who to ask", "Offers", "Front desk", "Results"]
    var names = WinbackStepper.names

    var at = 0
    var done: Set<Int> = []
    /// A word on where the step stands, when there is one worth saying.
    var state: String?
    var title = ""
    var sub = ""
    var note: String?
    var go: Act?
    var other: Act?
    var quiet: Act?
    var back: Act?
    /// The steps that can be opened from the track, and what opening one does.
    var reached: Int?
    var open: ((Int) -> Void)?

    init(model: AppModel, ws: Workspace, job: ListJob, round: WinbackRound?, facts: WinbackFacts, saving: Bool, setSaving: @escaping (Bool) -> Void) {
        let m = ws.meta
        let system = m.system ?? "your member system"
        let limit = Format.usd(m.approvalOver)
        let pool = model.pool(job)
        let book = model.book(job)
        let canAsk = pool?.candidates.count ?? 0
        let importNewer = Act(title: "Import a Newer List…") { model.choosingNewerFile = true }
        let drifting = job == .drifting
        let window = job.rules.window
        if drifting { names[0] = "Who to reach" }

        guard let r = round else {
            // No list yet.
            if drifting {
                startDrifting(model, ws: ws, pool: pool, importNewer: importNewer)
                return
            }
            if model.members == nil {
                title = "Bring in your member list first"
                sub = "Ignitris finds the people who left in your member list. Export it from \(system) as a CSV or Excel file, with former members and the day each one left."
                go = Act(title: "Choose File…") { model.choosingNewerFile = true }
            } else if model.winbackProgram == nil {
                let share = Int(((model.winbackPlan?.controlShare ?? 0.2) * 100).rounded())
                title = "Ask former members to come back"
                sub = "Ignitris picks the people who left between 30 days and a year ago and chooses an offer for each one, inside your limits. \(share)% stay on your usual offer, so the gain is proven. You hand the list to your front desk: nothing is sent from here."
                if (pool?.former ?? 0) == 0 {
                    note = "Your member list has no former members in it yet. Export it from \(system) with former members and the day each one left."
                }
                if model.winbackPlan != nil { go = Act(title: "Turn On Win-backs") { model.turnOnWinbacks() } }
            } else if canAsk > 0, let prog = model.winbackProgram {
                let kept = prog.controlShare > 0 ? model.heldBack(.winback) : 0
                title = "\(Format.plural(canAsk, "former member", "former members")) can be asked back"
                sub = "\(canAsk == 1 ? "They" : "Each") left between 30 days and a year ago and \(canAsk == 1 ? "have" : "has") an email or phone."
                    + (kept == 1 && canAsk == 1 ? " Picked at random, they will stay on your usual offer so the gain can be measured."
                       : kept > 0 ? " \(kept) of them, picked at random, will stay on your usual offer so the gain can be measured." : "")
                // A file with no leaving dates: say what stood in for them.
                let fromVisit = model.members?.columns[MemberRead.endedFromVisit].map { "Your member list has no leaving dates, so each person’s \($0) counts as the day they left. Where an earlier list still showed someone as a member, the newer list’s day counts instead, so nobody is asked back too soon." }
                let notes = [Self.leftOut(pool, unknown: ws.snapshot.setup?.locationsWithoutState ?? []), fromVisit].compactMap { $0 }
                note = notes.isEmpty ? nil : notes.joined(separator: " ")
                go = Act(title: "Make the List") { model.makeWinbackList() }
            } else {
                title = "Nobody to ask back yet"
                let former = pool?.former ?? 0
                sub = former == 0
                    ? "Your member list has no former members in it. Export it from \(system) with former members and the day each one left, then import it here."
                    : "None of the \(Format.plural(former, "former member", "former members")) in your list can be asked yet."
                note = Self.leftOut(pool, unknown: ws.snapshot.setup?.locationsWithoutState ?? [])
                go = importNewer
            }
            return
        }

        let n = r.entries.count
        let today = r.offers[safe: r.today]?.label.lowerFirst ?? "no offer"
        switch book.stage(r) {
        case .made:
            done = saving ? [0, 1] : [0]
            reached = 2
            open = { i in if i == 1 { setSaving(false) } else if i == 2 { setSaving(true) } }
            let stale = model.membersSHA != nil && model.membersSHA != r.membersSHA256
            if !saving {
                at = 1
                title = "Check the offers on list \(r.round)"
                sub = drifting
                    ? "Ignitris chose a discount for \(facts.offered) of \(Format.plural(facts.ignitris, "person", "people")), where it is likely to keep them for more than it costs. The rest hear from your front desk with no discount. \(facts.control) \(facts.control == 1 ? "stays" : "stay") on your usual offer (\(today)), picked at random."
                    : "\(Format.plural(facts.ignitris, "person gets", "people get")) the offer Ignitris chose for them. \(facts.control) \(facts.control == 1 ? "stays" : "stay") on your usual offer (\(today)), picked at random."
                if facts.pending > 0 {
                    note = "\(Format.plural(facts.pending, "offer costs", "offers cost")) more than \(limit) and \(facts.pending == 1 ? "waits" : "wait") for a yes. Without one, the best offer under \(limit) goes out instead."
                    other = Act(title: "Approve All \(facts.pending)") { model.approveAll(in: job.programID) }
                }
                if stale { note = "A newer member list has come in since this list was made. Start over to make it from the newer one." }
                quiet = Act(title: "Start Over") { model.dropList(job) }
                go = Act(title: "Continue") { setSaving(true) }
            } else {
                at = 2
                title = "Save list \(r.round) for your front desk"
                sub = "The file has each person’s name, email, phone\(drifting ? ", when they last came in" : "") and the offer to make them, biggest offers first. Use it for calls, or load it into your email tool. Results are counted from the day you save it."
                let notices = model.notices(for: r)
                let noticed = r.entries.filter { !$0.control && notices[$0.club.lowercased()] != nil }.count
                if noticed > 0 {
                    sub += " New York’s law requires a set sentence beside an offer chosen from a person’s data: the file has it for the \(Format.plural(noticed, "person", "people")) at your New York \(noticed == 1 ? "location" : "locations"), to go with the offer word for word."
                }
                if facts.pending > 0 {
                    note = "\(Format.plural(facts.pending, "offer still waits", "offers still wait")) for a yes. Saved now, \(facts.pending == 1 ? "that person gets" : "those people get") the best offer under \(limit) instead."
                }
                back = Act(title: "Back") { setSaving(false) }
                go = Act(title: "Save the File…") { model.handOver(job) }
            }
        case .sent:
            at = 3
            done = [0, 1, 2]
            let sent = book.sent[r.round]
            let settles = book.settlesOn(r) ?? ""
            let due = !settles.isEmpty && model.today >= settles
            state = due ? "Ready to count" : "Waiting"
            if let c = book.counts[r.round] {
                if drifting {
                    let gone = n - c.back.count
                    title = gone == 0 ? "All \(Format.int(Double(n))) are still members so far" : "\(Format.int(Double(gone))) of \(Format.int(Double(n))) \(gone == 1 ? "has" : "have") left so far"
                } else {
                    title = "\(Format.int(Double(c.back.count))) of \(Format.int(Double(n))) \(c.back.count == 1 ? "is a member" : "are members") again so far"
                }
                sub = "Going by the member list brought in \(WinbackWords.day(c.countedDay)). The result settles with a member list imported on or after \(WinbackWords.day(settles))"
                    + (drifting ? ", \(window) days after the list was saved: whoever is still a member then stayed." : ".")
            } else {
                title = "List \(r.round) is with your front desk"
                sub = "Saved \(WinbackWords.day(sent?.sentDay ?? r.madeDay)) as \(sent?.file ?? "a file"). Import a newer member list on or after \(WinbackWords.day(settles)), and Ignitris counts who \(drifting ? "stayed" : "came back")."
            }
            quiet = Act(title: "Save the File Again…") { model.saveWinbackFileAgain(r) }
            let next = canAsk > 0 && book.waiting == nil ? Act(title: "Make the Next List") { model.makeList(job) } : nil
            if due || next == nil { go = importNewer; other = next } else { go = next; other = importNewer }
        case .settled:
            at = 3
            done = [0, 1, 2, 3]
            let c = book.counts[r.round]
            state = "Settled \(WinbackWords.day(c?.countedDay ?? ""))"
            let backs = facts.back[0] + facts.back[1]
            let verb = drifting ? "stayed" : "came back"
            title = "\(Format.int(Double(backs))) of \(Format.int(Double(n))) \(verb)"
            func rate(_ a: Int, _ b: Int) -> String { b > 0 ? " (\(WinbackWords.rate(a, of: b)))" : "" }
            func k(_ n: Int) -> String { Format.int(Double(n)) }
            sub = "With the offers Ignitris chose, \(k(facts.back[0])) of \(k(facts.ignitris)) \(verb)\(rate(facts.back[0], facts.ignitris)). On your usual offer, \(k(facts.back[1])) of \(k(facts.control)) did\(rate(facts.back[1], facts.control))."
            quiet = Act(title: "Save the File Again…") { model.saveWinbackFileAgain(r) }
            if canAsk > 0, book.waiting == nil {
                go = Act(title: "Make the Next List") { model.makeList(job) }
                other = importNewer
            } else {
                go = importNewer
            }
        }
    }

    /// Before the first drifting list: bring in the member list, switch the job on, or make the list.
    private mutating func startDrifting(_ model: AppModel, ws: Workspace, pool: WinbackPool?, importNewer: Act) {
        let system = ws.meta.system ?? "your member system"
        let canAsk = pool?.candidates.count ?? 0
        let noVisits = (pool?.former ?? 0) > 0 && pool?.noDate == pool?.former
        if model.members == nil {
            title = "Bring in your member list first"
            sub = "Ignitris finds the members who have stopped coming in from your member list. Export it from \(system) as a CSV or Excel file, with the day each member last came in."
            go = Act(title: "Choose File…") { model.choosingNewerFile = true }
        } else if model.program(.drifting) == nil {
            let share = Int(((model.plan(.drifting)?.controlShare ?? 0.2) * 100).rounded())
            title = "Reach members who have stopped coming in"
            sub = "Ignitris picks the members who haven’t been in for a month, or two weeks in their first 90 days, and chooses what to offer each one, inside your limits. Often that is no discount at all, just a word from your front desk. \(share)% stay on your usual offer, so the gain is proven. You hand the list to your front desk: nothing is sent from here."
            if noVisits { note = "Your member list doesn’t say when each member last came in. Export it from \(system) with the last visit date." }
            if model.plan(.drifting) != nil { go = Act(title: "Turn On Drifting Members") { model.turnOn(.drifting) } }
        } else if canAsk > 0, let prog = model.program(.drifting) {
            let kept = prog.controlShare > 0 ? model.heldBack(.drifting) : 0
            title = "\(Format.plural(canAsk, "member has", "members have")) stopped coming in"
            sub = "\(canAsk == 1 ? "They haven’t" : "Each hasn’t") been in for a month or more, or two weeks for a new member, and \(canAsk == 1 ? "has" : "has") an email or phone."
                + (kept == 1 && canAsk == 1 ? " Picked at random, they will stay on your usual offer so the gain can be measured."
                       : kept > 0 ? " \(kept) of them, picked at random, will stay on your usual offer so the gain can be measured." : "")
            note = Self.leftOut(pool)
            go = Act(title: "Make the List") { model.makeList(.drifting) }
        } else {
            title = "Nobody has stopped coming in"
            sub = noVisits
                ? "Your member list doesn’t say when each member last came in. Export it from \(system) with the last visit date, then import it here."
                : "Everyone in your member list has been in lately, or is on a recent list. Import a newer member list to look again."
            note = Self.leftOut(pool)
            go = importNewer
        }
    }

    /// Who the newest member list leaves out, as one line, and the locations no state's rules can be checked for.
    /// Nil when there is neither.
    private static func leftOut(_ pool: WinbackPool?, unknown: [String] = []) -> String? {
        var lines: [String] = []
        if let reasons = pool?.leftOut(), !reasons.isEmpty {
            lines.append((pool?.job == .drifting ? "Not listed: " : "Not asked: ") + reasons.map { "\(Format.int(Double($0.count))) \($0.why)" }.joined(separator: ", ") + ".")
        }
        if !unknown.isEmpty {
            let names = unknown.prefix(3).joined(separator: ", ") + (unknown.count > 3 ? " and \(unknown.count - 3) more" : "")
            lines.append("Ignitris doesn’t know which state \(names) \(unknown.count == 1 ? "is" : "are") in, as \(unknown.count == 1 ? "it was" : "they were") typed in by hand, so it can’t check that state’s rules on discounts.")
        }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }
}

private struct WinbackCard: View {
    let step: WinbackStepper
    /// A short window: the words sit closer.
    var tight = false
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        StepCard {
            VStack(alignment: .leading, spacing: 0) {
                StepTrack(names: step.names, current: step.at, reached: step.reached, done: step.done, go: step.open)
                VStack(alignment: .leading, spacing: 10) {
                    StepHeading(count: "Step \(step.at + 1) of 4" + (step.state.map { " · \($0)" } ?? ""),
                                title: step.title, sub: step.sub.keepAmountsTogether, size: 24)
                    if let note = step.note { Note(text: note) }
                }
                .padding(.horizontal, 16).padding(.top, tight ? 20 : 26).padding(.bottom, tight ? 14 : 20)
                .id(step.at)
                .transition(.opacity)
                HStack(spacing: 12) {
                    if let b = step.back { StepBackButton(action: b.run) }
                    if let q = step.quiet { Button(q.title, action: q.run).buttonStyle(StepQuietStyle()).fixedSize() }
                    Spacer(minLength: 0)
                    if let o = step.other { Button(o.title, action: o.run).buttonStyle(StepBackStyle()).fixedSize() }
                    if let g = step.go { StepGoButton(title: g.title, action: g.run) }
                }
                .padding(.horizontal, 16).padding(.bottom, 16)
            }
        }
        .animation(reduceMotion ? nil : StepLook.spring, value: step.at)
    }
}

// MARK: Cells

private struct WinbackCell: View {
    let row: WinbackRow
    let cell: ConsoleCell<WinbackColumn>
    /// The highest chance on the list: the bars are drawn against it.
    let top: Double
    let job: ListJob
    let approve: () -> Void
    let decline: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        switch cell.column {
        case .name:
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).textStyle(.bodyStrong).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                if cell.holds.isEmpty, !row.contact.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        Text(row.contact).textStyle(.small).foregroundStyle(Theme.muted).fixedSize()
                        VStack(alignment: .leading, spacing: 1) {
                            if !row.email.isEmpty { Text(row.email).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
                            if !row.phone.isEmpty { Text(row.phone).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }
            }
            .help(row.contact.isEmpty ? row.name : "\(row.name) · \(row.contact)")
        case .club:
            Text(row.club).textStyle(cell.folded ? .small : .body)
                .foregroundStyle(cell.folded || row.club == "No location" ? Theme.muted : Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        case .left:
            Text(cell.folded ? (job == .drifting ? "Last came in \(row.left)" : "Left \(row.left)") : row.left).textStyle(cell.folded ? .small : .body).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        case .stayed:
            Text(row.stayed.isEmpty ? "Not known" : row.stayed).textStyle(.body).foregroundStyle(row.stayed.isEmpty ? Theme.muted : Theme.text)
        case .chance:
            if cell.folded {
                Text("\(Format.pct(row.chance / 100, 0)) chance").textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1)
            } else {
                HStack(spacing: 9) {
                    Text(Format.pct(row.chance / 100, 0)).textStyle(.bodyStrong).monospacedDigit().foregroundStyle(Theme.text)
                        .fixedSize().frame(width: 34 * scale, alignment: .leading)
                    LiveHairBar(share: top > 0 ? row.chance / top : 0, tone: Theme.text.opacity(0.75)).frame(width: 53)
                }
                .accessibilityElement()
                .accessibilityLabel("\(Format.pct(row.chance / 100, 0)) chance")
            }
        case .offer:
            VStack(alignment: .leading, spacing: 2) {
                Text(row.offer).textStyle(.body).foregroundStyle(row.cost > 0 ? Theme.text : Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if row.cost > 0 {
                    Text("Worth \(Format.price(row.cost))").textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
        case .mark:
            switch row.mark {
            case .pending:
                HStack(spacing: 0) {
                    Button("Approve", action: approve).buttonStyle(.secondaryAction)
                    Spacer(minLength: 8)
                    Button("Decline", action: decline).buttonStyle(.quietAction)
                }
                .controlSize(.regular)
                .padding(.trailing, -2)
                .frame(width: cell.width)
            case .plain:
                EmptyView()
            default:
                // "Trying this offer" beside "No offer" would read as a contradiction.
                Chip(text: row.mark == .trying && row.cost == 0 ? "Trying no offer" : WinbackMark.words(row.mark, job: job) ?? "", color: tone(row.mark),
                     hollow: row.mark != .back && row.mark != .approved)
                    .help(WinbackMark.tip(row.mark, job: job))
            }
        }
    }

    private func tone(_ m: WinbackRow.Mark) -> Color {
        switch m {
        case .back, .approved: Theme.positive
        case .declined, .left: Theme.negative
        case .trying: Theme.text
        default: Theme.neutral
        }
    }
}

// MARK: Beside the list

/// The four numbers that matter at the step the list is on.
@MainActor private enum WinbackNumbers {
    struct Number: Identifiable {
        let label: String
        let value: String
        let detail: String
        /// Nothing to show yet ("Not counted"): said beside the list, left out of the one-line band.
        var empty = false
        var id: String { label }
    }

    static func all(model: AppModel, ws: Workspace, job: ListJob, round: WinbackRound?, facts: WinbackFacts) -> [Number] {
        let m = ws.meta
        let book = model.book(job)
        let drifting = job == .drifting
        guard let r = round else {
            let share = Int(((model.plan(job)?.controlShare ?? 0.2) * 100).rounded())
            let limit = m.budgets?[job.programID] ?? 0
            return [
                Number(label: drifting ? "Stopped coming in" : "Can be asked back",
                       value: model.members == nil ? "Not known" : Format.int(Double(model.pool(job)?.candidates.count ?? 0)),
                       detail: model.members == nil ? "Needs your member list." : drifting ? "Not in for a month or more." : "Left 30 days to a year ago.",
                       empty: model.members == nil),
                Number(label: "Kept on your usual offer", value: "\(share)%", detail: "Picked at random, so the gain is proven."),
                Number(label: "Needs a yes", value: "Over \(Format.usd(m.approvalOver))", detail: "\(m.approver ?? m.director) decides on a bigger offer."),
                Number(label: "Monthly limit", value: limit > 0 ? Format.usd(limit) : "No limit",
                       detail: drifting ? "On what these offers cost you." : "On what come-back offers cost you."),
            ]
        }
        let first = Number(label: "On list \(r.round)", value: Format.int(Double(facts.people)), detail: "Made \(WinbackWords.day(r.madeDay)) from \(r.membersFile).")
        let kept = Number(label: "Kept on your usual offer", value: Format.int(Double(facts.control)), detail: "Picked at random, so the gain is proven.")
        switch book.stage(r) {
        case .made:
            return [first, kept,
                    drifting
                        ? Number(label: "Likely to stay", value: "About \(Format.int(facts.likelyBack.rounded()))", detail: "Going by how long they’ve been members and been away.")
                        : Number(label: "Likely to come back", value: "About \(Format.int(facts.likelyBack.rounded()))", detail: "Going by when they left and how long they stayed."),
                    Number(label: "Likely cost", value: Format.usd(facts.likelyCost.rounded()),
                           detail: drifting ? "An offer costs you only for those who stay." : "Offers cost you only when people come back.")]
        case .sent:
            let c = book.counts[r.round]
            let counted = drifting
                ? Number(label: "Have left", value: c.map { Format.int(Double(r.entries.count - $0.back.count)) } ?? "Not counted",
                         detail: c.map { "As of \(WinbackWords.day($0.countedDay))." } ?? "Counted from a newer member list.", empty: c == nil)
                : Number(label: "Members again", value: c.map { Format.int(Double($0.back.count)) } ?? "Not counted",
                         detail: c.map { "As of \(WinbackWords.day($0.countedDay))." } ?? "Counted from a newer member list.", empty: c == nil)
            return [first, kept, counted,
                    Number(label: "Result settles", value: WinbackWords.day(book.settlesOn(r) ?? ""), detail: "\(r.rules.window) days after the list was saved.")]
        case .settled:
            func rate(_ a: Int, _ b: Int) -> String { WinbackWords.rate(a, of: b) }
            let verb = drifting ? "stayed" : "came back"
            // Over every settled list, not this one alone: a single small list proves nothing either way.
            let proof = model.program(job).flatMap { Winback.proof(book, value: $0.value) }
            let proven: Number
            if let p = proof, p.proven {
                proven = Number(label: "Proven gain so far", value: Format.usd(p.gain),
                                detail: "Ignitris’s fee is \(Format.pct(m.feeShare, 0)) of it: \(Format.usd(p.fee(share: m.feeShare))).")
            } else if let p = proof, p.enough {
                proven = Number(label: "Proven gain so far", value: "Not yet", detail: "The difference could still be chance. Nothing is owed.")
            } else {
                proven = Number(label: "Proven gain so far", value: "Not yet",
                                detail: drifting ? "Too few people have left to tell yet. Nothing is owed." : "Too few people back to tell yet. Nothing is owed.")
            }
            return [Number(label: verb.upperFirst, value: Format.int(Double(facts.back[0] + facts.back[1])), detail: "Of \(Format.plural(facts.people, "person", "people")) on list \(r.round)."),
                    Number(label: "With Ignitris’s offers", value: rate(facts.back[0], facts.ignitris), detail: "\(Format.int(Double(facts.back[0]))) of \(Format.int(Double(facts.ignitris))) \(verb)."),
                    Number(label: "On your usual offer", value: rate(facts.back[1], facts.control), detail: "\(Format.int(Double(facts.back[1]))) of \(Format.int(Double(facts.control))) \(verb)."),
                    proven]
        }
    }
}

/// The same numbers on one line, in a window too narrow for anything to stand beside the list.
private struct WinbackBand: View {
    let numbers: [WinbackNumbers.Number]
    var body: some View {
        ChipFlow(spacing: 8) {
            ForEach(numbers.filter { !$0.empty }) { n in StatChip(value: n.value, label: n.label.lowerFirst).help(n.detail) }
        }
    }
}

/// Beside the list: the offers, with how many people get each (or, for the person picked, their chance with
/// each), the four numbers that matter at the step the list is on, and the gym's lists once there are several.
private struct WinbackSide: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let job: ListJob
    let round: WinbackRound?
    let facts: WinbackFacts
    let picked: WinbackRow?

    var body: some View {
        let numbers = WinbackNumbers.all(model: model, ws: ws, job: job, round: round, facts: facts)
        VStack(spacing: 12) {
            if let plan = round.map({ (offers: $0.offers, today: $0.today, limit: $0.approvalOver) })
                ?? model.plan(job).map({ (offers: $0.rungs, today: min(max($0.current, 0), max($0.rungs.count - 1, 0)), limit: ws.meta.approvalOver) }) {
                WinbackOffers(job: job, offers: plan.offers, today: plan.today, limit: plan.limit, counts: round == nil ? nil : facts.byOffer,
                              people: facts.people, picked: round == nil ? nil : picked)
            }
            HStack(spacing: 12) { tile(numbers[0]); tile(numbers[1]) }.fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) { tile(numbers[2]); tile(numbers[3]) }.fixedSize(horizontal: false, vertical: true)
            if model.book(job).rounds.count > 1 { WinbackLists(job: job, shown: round?.round) }
        }
    }

    private func tile(_ n: WinbackNumbers.Number) -> some View {
        StatTile(label: n.label, value: n.value, detail: n.detail, tone: nil)
    }
}

/// The gym's lists, newest first. Click one to see it.
private struct WinbackLists: View {
    @Environment(AppModel.self) private var model
    let job: ListJob
    let shown: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                EyebrowTick()
                Text("Your lists").eyebrow(Theme.muted)
            }
            .padding(.horizontal, 8)
            VStack(spacing: 2) {
                ForEach(model.book(job).rounds.reversed()) { r in
                    WinbackListRow(round: r, state: state(r), on: r.round == shown) { model.shownLists[job] = r.round }
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    private func state(_ r: WinbackRound) -> String {
        let book = model.book(job)
        switch book.stage(r) {
        case .made: return "To check"
        case .sent:
            guard let c = book.counts[r.round] else { return "With your front desk" }
            return job == .drifting ? "\(r.entries.count - c.back.count) left so far" : "\(c.back.count) back so far"
        case .settled: return "\(book.back(r).count) \(job == .drifting ? "stayed" : "came back")"
        }
    }
}

private struct WinbackListRow: View {
    let round: WinbackRound
    let state: String
    let on: Bool
    let open: () -> Void
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("List \(round.round)").textStyle(.bodyStrong).foregroundStyle(Theme.text)
                Text("\(WinbackWords.day(round.madeDay)) · \(Format.plural(round.entries.count, "person", "people"))")
                    .textStyle(.small).foregroundStyle(Theme.muted)
                Spacer(minLength: 8)
                Text(state).textStyle(.label).foregroundStyle(on ? Theme.text : Theme.muted)
            }
            .lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 8)
            .background(on ? Ov.controlHover : hover ? Ov.control : .clear, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel("List \(round.round), \(state)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The offers a former member can get, smallest first. With a list on screen each shows how many people get it;
/// with a person picked, their chance of coming back with it, and why.
private struct WinbackOffers: View {
    let job: ListJob
    let offers: [Rung]
    let today: Int
    let limit: Double
    let counts: [Int]?
    let people: Int
    let picked: WinbackRow?
    @Environment(\.textScale) private var scale

    var body: some View {
        let top = picked.map { $0.chances.max() ?? 0 } ?? Double(counts?.max() ?? 0)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 9) {
                    EyebrowTick()
                    Text(picked == nil ? "The offers" : "Why this offer").eyebrow(Theme.muted)
                }
                Text(caption).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(offers.enumerated()), id: \.offset) { i, rung in
                    let value: Double? = picked.map { $0.chances[safe: i] ?? 0 } ?? counts.map { Double($0[safe: i] ?? 0) }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if let p = picked, p.given == i { StatusDot(color: Theme.text, size: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 } }
                            Text(rung.label).textStyle(.label).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            if let value {
                                Text(picked == nil ? Format.int(value) : Format.pct(value / 100, 0)).textStyle(.bodyStrong).monospacedDigit()
                                    .foregroundStyle(Theme.text).fixedSize()
                            } else {
                                Text(rung.cost > 0 ? Format.price(rung.cost) : "Free").textStyle(.bodyStrong).foregroundStyle(Theme.text).fixedSize()
                            }
                        }
                        if let value { LiveHairBar(share: top > 0 ? value / top : 0, tone: Theme.text.opacity(0.78), height: 6) }
                        Text(under(i, rung)).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if let p = picked {
                Rectangle().fill(Theme.line).frame(height: 1)
                VStack(alignment: .leading, spacing: 6) {
                    Text(job == .drifting ? "Last came in \(p.left)" + (p.stayed.isEmpty ? "" : ", a member for \(p.stayed)") + "."
                                          : "Left \(p.left)" + (p.stayed.isEmpty ? "" : ", after \(p.stayed) as a member") + ".")
                        .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    ForEach(Array(p.signals.enumerated()), id: \.offset) { _, s in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(s.text).textStyle(.label).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Text(s.points >= 0 ? "More likely" : "Less likely").textStyle(.small)
                                .foregroundStyle(s.points >= 0 ? Theme.positive : Theme.muted).fixedSize()
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    private var caption: String {
        if let p = picked { return "\(p.name)’s chance of \(job == .drifting ? "staying" : "coming back") with each offer. The marked one is theirs." }
        if counts != nil { return "How many of the \(Format.int(Double(people))) get each offer." }
        return job == .drifting ? "What a member who has stopped coming in can be offered, from your setup." : "What a former member can be offered, from your setup."
    }

    private func under(_ i: Int, _ rung: Rung) -> String {
        var parts = [rung.cost > 0 ? "Costs you \(Format.price(rung.cost)) \(job == .drifting ? "if they stay" : "when they come back")" : "Costs you nothing"]
        if i == today { parts.append("your usual offer") }
        if rung.cost > limit { parts.append("needs a yes") }
        return parts.joined(separator: " · ")
    }
}
