import SwiftUI
import IgnitrisCore

// What an owner looks up and decides around the outreach itself: who is behind a number, a note or a hold on one person,
// what a playbook may do, and what goes into a spreadsheet. It is all stored as a batch like everything else, and
// nothing here sends anything.

enum MemberOrder: String, Hashable { case name, club, since, stand }

extension GymDesk {
    // MARK: Counting

    /// The location chosen, or nil for the whole gym.
    var at: String? { place.isEmpty ? nil : place }

    /// Everyone on the newest list with where they stand. Made when first asked for after a change.
    var board: MemberBoard {
        _ = version
        if let b = kept.board { return b }
        let b = MemberBoard(pool: pool, book: book, plan: dayPlan, today: today, record: record, previews: PlaybookKind.allCases.filter { !book.playbook($0).paused }.map(stored))
        kept.board = b
        return b
    }

    /// What the newest list changed, for a list that came in since changes were kept.
    var record: ListRecord? { book.lists.last.flatMap { $0.day == read.day && $0.earlier != nil ? $0 : nil } }

    /// How many people a filter shows. What it opens is the same people, counted by the same rule.
    func count(_ f: MemberFilter) -> Int {
        _ = version
        if let n = kept.counts[f] { return n }
        let n = board.count(f)
        kept.counts[f] = n
        return n
    }

    /// The Members page's people, in the order chosen.
    var rows: [Int] {
        _ = version
        let f = filter.at(at)
        if let r = kept.rows, r.filter == f, r.order == order { return r.rows }
        let b = board
        var r = b.rows(f)
        switch order {
        case .name:
            r = r.map { (b.rank($0), $0) }.sorted { $0 < $1 }.map(\.1)
        case .club:
            var at: [String: Int] = [:]
            for (n, c) in Set(r.map { b.member($0).club }).sorted().enumerated() { at[c] = n }
            r = r.map { (at[b.member($0).club]!, b.rank($0), $0) }.sorted { $0 < $1 }.map(\.2)
        case .since:
            // Longest away last; without a day at the end.
            r = r.map { (b.member($0).since ?? "", $0) }.sorted { ($1.0, $0.1) < ($0.0, $1.1) }.map(\.1)
        case .stand:
            let at = Dictionary(uniqueKeysWithValues: MemberStand.allCases.enumerated().map { ($0.element, $0.offset) })
            r.sort { (at[b.stand($0)]!, $0) < (at[b.stand($1)]!, $1) }
        }
        kept.rows = (f, order, r)
        return r
    }

    /// Opens exactly the people behind a number.
    func open(_ f: MemberFilter, at club: String? = nil) {
        if let club { show(at: club) }
        ask = nil
        var g = f
        g.club = nil
        filter = g
        member = nil
        page = .members
    }

    /// Opens one person, with everyone in the group they are in around them.
    func open(member id: String) {
        guard let i = board.row(id: id) else { return }
        if !board.shows(i, filter.at(at)) { filter = MemberFilter(groups: [board.member(i).group]); show(at: "") }
        page = .members
        member = id
    }

    /// The days of the last so many, today included.
    func since(_ days: Int) -> String { DayNumber.of(today).map { DayNumber.text($0 - days + 1) } ?? today }

    func results(at club: String?, from day: String?) -> DailyResults {
        _ = version
        let key = "\(club ?? "*")|\(day ?? "")"
        if let r = kept.results[key] { return r }
        let r = book.results(at: club, from: day)
        kept.results[key] = r
        return r
    }

    // MARK: One person

    /// Someone on the member list as outreach knows them, when they are someone it is for.
    func outreach(_ m: RosterMember) -> DailyPerson? { pool.person(id: m.id) }

    @discardableResult
    func note(_ text: String, on m: RosterMember) -> Bool {
        let t = text.trimmed
        guard !t.isEmpty else { return false }
        let n = DailyNote(id: UUID().uuidString, day: today, by: actor, text: t, keys: m.keys, name: m.name, club: m.club)
        guard put(DailyBatch(at: stamp, by: actor, notes: [n])) else { return false }
        refresh()
        show(Note(text: "Note saved", back: .revert, revert: DailyBatch(at: "", by: actor, unnoted: [n.id])))
        return true
    }

    func remove(_ n: DailyNote) {
        guard put(DailyBatch(at: stamp, by: actor, unnoted: [n.id])) else { return }
        refresh()
        show(Note(text: "Note deleted", back: .revert, revert: DailyBatch(at: "", by: actor, notes: [n])))
    }

    /// Nobody contacts them until that day, one by one or in bulk, whatever a newer list or a playbook says. An email of
    /// theirs still in line doesn't go.
    @discardableResult
    func hold(_ m: RosterMember, until day: String, why: String) -> Bool {
        guard day > today, !why.trimmed.isEmpty else { return false }
        let old = book.followUp(of: m.keys)
        let f = DailyFollowUp(id: UUID().uuidString, made: today, due: day, what: why.trimmed, by: actor, keys: m.keys, name: m.name, club: m.club)
        guard put(DailyBatch(at: stamp, by: actor, followUps: [f], closed: old.map { [.init(id: $0.id, day: today, how: .moved)] })) else { return false }
        takeOutOfLine { !Set($0.keys).isDisjoint(with: m.keys) && !Identity.apart($0.keys, m.keys) }
        refresh()
        if person == nil { selected(nextOpen(after: nil)) }
        show(Note(text: "\(DailyWords.first(m.name)) is on hold until \(DailyWords.long(day))", back: .revert,
                  revert: DailyBatch(at: "", by: actor, closed: [.init(id: f.id, day: today, how: .canceled)], reopened: old.map { [$0.id] })))
        return true
    }

    /// The note was read and dealt with. They aren't contacted because of it: they stand wherever the rules put them.
    func done(_ f: DailyFollowUp) {
        guard put(DailyBatch(at: stamp, by: actor, closed: [.init(id: f.id, day: today, how: f.due > today ? .canceled : .done)])) else { return }
        refresh()
        let now = board.row(keys: f.keys).map { board.stand($0) }
        show(Note(text: (f.due > today ? "Hold ended" : "Follow-up done") + (now.map { DailySays.stand($0) }.flatMap { $0.isEmpty ? nil : ". Now: \($0.prefix(1).lowercased() + $0.dropFirst())" } ?? ""),
                  back: .revert, revert: DailyBatch(at: "", by: actor, reopened: [f.id])))
    }

    /// Puts someone on today's list by hand, closing a follow-up that is due. All of it is stored together or none of it:
    /// when they can't go on the list, the follow-up stays due and the reason is shown.
    /// - Parameter approve: the owner has just been shown this person's message and pressed the button that approves it.
    ///   Without it nobody is ever approved here.
    @discardableResult
    func putOnToday(_ m: RosterMember, approve: Bool = false) -> Bool {
        guard let p = outreach(m) else { return false }
        let (batch, why) = book.placing(p, in: pool, today: today, seed: seed, at: stamp, by: actor, approve: approve)
        guard let batch else {
            stuck = Stuck(title: "\(p.first) wasn’t put on today’s list", text: DailySays.because(why ?? MemberStand.none) + (book.followUp(of: m.keys) != nil ? " The follow-up is still open." : ""))
            return false
        }
        guard put(batch) else { return false }
        refresh()
        show(Note(text: "\(p.first) is on today’s list"))
        return true
    }

    /// Whether one person's message can be approved on its own: their playbook is approved, and only they aren't covered.
    func canApproveAlone(_ m: RosterMember) -> Bool { outreach(m).map { book.approvingAlso($0, list: pool.day, today: today) != nil } ?? false }

    func allowAgain(_ m: RosterMember) {
        let theirs = book.stops.filter { !Set($0.keys).isDisjoint(with: m.keys) && !Identity.apart($0.keys, m.keys) }
        guard !theirs.isEmpty, put(DailyBatch(at: stamp, by: actor, unstopped: theirs)) else { return }
        refresh()
        show(Note(text: "\(DailyWords.first(m.name)) can be contacted again", back: .revert, revert: DailyBatch(at: "", by: actor, stops: theirs)))
    }

    /// Whether the do-not-contact is this person's own, and not that of someone at the same address.
    func ownStop(_ m: RosterMember) -> DailyStop? { book.stops.last { !Set($0.keys).isDisjoint(with: m.keys) && !Identity.apart($0.keys, m.keys) } }

    // MARK: Playbooks

    func rules(_ k: PlaybookKind) -> PlaybookRules { trying[k] ?? book.playbook(k).rules }
    /// The offers on the playbook pages: the gym's, or what has been changed there and not approved.
    var offers: DailySettings { tryingOffers ?? settings }

    func change(_ k: PlaybookKind, _ r: PlaybookRules) {
        trying[k] = r == book.playbook(k).rules ? nil : r
        kept.previews[k] = nil
    }
    func change(offers s: DailySettings) {
        var s = s
        s.offersAgreed = true
        tryingOffers = s.offersSame(as: settings) ? nil : s
        kept.previews = [:]
    }

    /// Back to what was approved.
    func dropChanges(_ k: PlaybookKind) {
        trying[k] = nil
        tryingOffers = nil
        kept.previews = [:]
    }

    func preview(_ k: PlaybookKind) -> PlaybookPreview {
        _ = version; _ = trying; _ = tryingOffers
        guard edited(k) else { return stored(k) }
        if let v = kept.previews[k] { return v }
        let v = book.preview(k, rules: rules(k), settings: tryingOffers, pool: pool, today: today, seed: seed)
        kept.previews[k] = v
        return v
    }

    func waitingForOK(_ k: PlaybookKind) -> (new: Int, changed: Int) {
        _ = version
        guard !book.playbook(k).paused else { return (0, 0) }
        let v = stored(k)
        return (v.added, v.changed)
    }

    /// A playbook as it stands, without what is being tried out.
    func stored(_ k: PlaybookKind) -> PlaybookPreview {
        _ = version
        if let v = kept.stored[k] { return v }
        let v = book.preview(k, pool: pool, today: today, seed: seed)
        kept.stored[k] = v
        return v
    }

    /// How far a yes reaches: a playbook is always the whole gym's, whatever location is being looked at.
    func reach(_ k: PlaybookKind) -> String {
        let all = pool.clubs.count, on = pool.clubs.count { !rules(k).without.contains($0) }
        return all < 2 ? "" : on == all ? "at all \(all) locations" : "at \(on) of \(all) locations"
    }

    /// Something on the page isn't what was approved.
    func edited(_ k: PlaybookKind) -> Bool { trying[k] != nil || (tryingOffers != nil && k != .inactive) }

    /// The owner's yes to the people the page shows, with these rules and offers, and to nobody else. Nothing is sent:
    /// up to twenty a day come up on Today's outreach.
    @discardableResult
    func approve(_ k: PlaybookKind) -> Bool {
        guard !settings.offersUnconfirmed || k == .inactive else { ask = .offers; return false }
        let v = preview(k), had = edited(k) ? 0 : v.approved, offers = k == .inactive ? nil : tryingOffers
        let p = book.approving(v, settings: offers, pool: pool, today: today, by: actor)
        guard put(DailyBatch(at: stamp, by: actor, settings: offers, playbooks: [p])) else { return false }
        trying[k] = nil
        if offers != nil { tryingOffers = nil }
        refresh(topUp: true)
        if person == nil { selected(nextOpen(after: nil)) }
        show(Note(text: (had > 0 ? "Approved \(Format.int(Double(v.waiting.count))) more, \(Format.int(Double(v.recipients.count))) in all" : "Approved \(Format.plural(v.recipients.count, "person", "people"))") + (reach(k).isEmpty ? "" : " " + reach(k)) + ". Nothing was sent"))
        return true
    }

    func pause(_ k: PlaybookKind, _ on: Bool) {
        var p = book.playbook(k)
        p.paused = on
        guard put(DailyBatch(at: stamp, by: actor, playbooks: [p])) else { return }
        if on { takeOutOfLine { PlaybookKind($0) == k } }
        refresh(topUp: !on)
        if person == nil { selected(nextOpen(after: nil)) }
        show(Note(text: "\(DailySays.playbook(k)) \(on ? "paused" : "running again")"))
    }

    // MARK: Spreadsheets

    private func line(_ cells: [String]) -> String { cells.map { CSV.quoted(CSV.text($0)) }.joined(separator: ",") }

    /// Each location's numbers for the time Results shows. Counts only, so it can be passed on: nobody is named in it.
    func resultsCSV(from day: String?) -> String {
        var out = [line(["Gym", settings.gym]), line(["Time", day.map { "\($0) to \(today)" } ?? "Everything up to \(today)"]), line(["Newest member list", read.day]),
                   line(["Who is inactive", DailySays.whoIsInactive + " " + DailySays.whyAYear]),
                   line(["Share inactive", "Inactive members out of the members counted: not frozen, and with a visit date"]), "",
                   line(["Location", "All members", "Frozen", "No visit date", "Members counted", "Visiting", "Inactive", "Away over a year", "Share inactive", "Contacted", "Emails", "Calls", "Skipped", "Checked on a newer list", "Came back", "Share back"])]
        func row(_ name: String, _ t: ListRecord.Tally, _ r: DailyResults) -> String {
            line([name, "\(t.members)", "\(t.frozen)", "\(t.noVisit)", "\(t.known)", "\(t.visiting)", "\(t.quiet)", "\(t.overAYear)", DailySays.percent(t.quiet, of: t.known), "\(r.wroteEver)", "\(r.emailed)", "\(r.called)", "\(r.skippedEver)", "\(r.contacted)", "\(r.back)", DailySays.percent(r.back, of: r.contacted)])
        }
        let shown = place.isEmpty ? tallies : tallies.filter { $0.club == place }
        for t in shown { out.append(row(named(t.club), t, results(at: t.club, from: day))) }
        if place.isEmpty, tallies.count > 1 { out.append(row("All locations", ListRecord.sum(tallies), results(at: nil, from: day))) }
        return out.joined(separator: "\r\n") + "\r\n"
    }

    /// The people the Members page shows. What someone wrote about them, as a note or a reason to wait, isn't in it: that
    /// is left out on purpose, and the page says so.
    var membersCSV: String {
        let b = board
        var out = [line(["Name", "Location", "Email", "Phone", "Member number", "Status", "Joined", "Last visit", "Canceled", "Outreach", "Last contacted", "On hold until"])]
        for i in rows {
            let m = b.member(i)
            out.append(line([DailyWords.tidy(m.name), m.club, m.email, m.phone, m.number, DailySays.group(m.group), m.joined ?? "", m.lastVisit ?? "", m.ended ?? "", DailySays.stand(b.stand(i)),
                             b.contacts(i).first { $0.how == .sent || $0.how == .called }?.day ?? "", b.followUp(i)?.due ?? ""]))
        }
        return out.joined(separator: "\r\n") + "\r\n"
    }
}
