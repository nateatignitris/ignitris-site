import Foundation
import IgnitrisCore
import IgnitrisStore

// Who an approval covers and what ends it, the day's one list, leaving someone until a day, two people who look like
// one, and what two member lists say changed. Everything here goes through the same reading of a CSV a gym's own file does.

private let head = "Client ID,First Name,Last Name,Email,Phone,Home Location,Status,Join Date,Last Visit,Cancel Date"

/// A CSV as a gym would export it, read the way the app reads it.
private func file(_ rows: [String], on day: String, after earlier: MemberRead? = nil) throws -> MemberRead {
    let t = try MemberTable(fileName: "Members.csv", data: Data(([head] + rows).joined(separator: "\n").utf8))
    var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
    let p = day.split(separator: "-").compactMap { Int($0) }
    let now = cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 9))!
    return t.read(mapping: t.guessMapping(), system: "", now: now, calendar: cal).leavingDated(after: earlier)
}

private func settings(_ clubs: [String] = ["North", "South"], compare: Bool = false) -> DailySettings {
    var s = DailySettings()
    s.gym = "Two Clubs"; s.dues = 60; s.samePrice = true; s.signer = "Dana"; s.from = "desk@example.com"; s.address = "1 Main St, Portland"
    s.states = Dictionary(uniqueKeysWithValues: clubs.map { ($0, "OR") })
    s.compare = compare; s.checked = true; s.offersAgreed = true
    return s
}

private extension DailyBook {
    /// The owner opens each playbook, sees who is in it, and approves it.
    mutating func approve(_ pool: DailyPool, _ day: String, _ kinds: [PlaybookKind] = PlaybookKind.allCases, seed: String = "t") {
        for k in kinds {
            let v = preview(k, pool: pool, today: day, seed: seed)
            apply(DailyBatch(at: "", by: "Dana", playbooks: [approving(v, pool: pool, today: day, by: "Dana")]))
        }
    }
    /// The day's list, kept as the app keeps it.
    mutating func draw(_ pool: DailyPool, _ day: String, seed: String = "t", topUp: Bool = false) -> DailyPlan {
        let p = plan(pool, today: day, seed: seed, topUp: topUp)
        apply(DailyBatch(at: "", by: "", cohort: cohort(of: p, on: day)))
        return p
    }
    mutating func send(_ p: DailyPerson, _ plan: DailyPlan, _ day: String, _ how: DailyHow = .sent) {
        apply(DailyBatch(at: "", by: "", touches: dealing(with: [(person: p, how: how, kind: DailyWords.kind(p, today: day), subject: nil, body: nil)], in: plan, today: day)))
    }
}

/// Stored and read back, as after closing the app.
private func relaunched(_ batches: [DailyBatch]) throws -> DailyBook {
    DailyBook(try batches.map { try JSONDecoder().decode(DailyBatch.self, from: JSONEncoder().encode($0)) })
}

@MainActor func deskChecks() throws {
    let day = "2026-12-24", next = "2026-12-25"
    func names(_ p: [DailyPerson]) -> [String] { p.map(\.name).sorted() }

    // MARK: Looking at a playbook shows everyone it reaches, whether or not today's list is drawn

    do {
        let pool = DailyPool(PracticeGym.list(today: day), states: PracticeGym.settings.states)
        for compare in [true, false] {
            var s = PracticeGym.settings; s.compare = compare
            var log = [DailyBatch(at: "", by: "", settings: s)], book = DailyBook(log)
            func keep(_ b: DailyBatch) { log.append(b); book.apply(b) }
            func look(_ k: PlaybookKind, _ b: DailyBook? = nil) -> PlaybookPreview { (b ?? book).preview(k, pool: pool, today: day, seed: "t") }
            func same(_ a: PlaybookPreview, _ b: PlaybookPreview) -> Bool {
                Set(a.recipients.map(\.id)) == Set(b.recipients.map(\.id)) && a.total == b.total && a.excluded.map(\.count) == b.excluded.map(\.count)
            }
            func adds(_ v: PlaybookPreview) -> Bool { v.recipients.count + v.excluded.map(\.count).reduce(0, +) + v.doneToday == v.total }
            let first = PlaybookKind.allCases.map { look($0) }
            check(first.allSatisfy(adds), "who a playbook reaches and who it leaves out add up")
            keep(DailyBatch(at: "", by: "", playbooks: [book.approving(first[0], pool: pool, today: day, by: "Dana")]))
            let plan = book.plan(pool, today: day, seed: "t")
            keep(DailyBatch(at: "", by: "", cohort: book.cohort(of: plan, on: day)))
            let twenty = plan.people.map(\.id)
            check(twenty.count == 20 && plan.people.allSatisfy { PlaybookKind($0) == .inactive }, "the first playbook fills today's list")
            check(same(look(.inactive), first[0]) && first[0].recipients.count > 200, "looked at again with today's list drawn, it still shows everyone: \(look(.inactive).recipients.count) of \(first[0].recipients.count)")
            check(same(look(.new), first[1]) && same(look(.former), first[2]), "and so do the ones not approved yet: \(look(.former).recipients.count) of \(first[2].recipients.count)")
            check(book.plan(pool, today: day, seed: "t").people.map(\.id) == twenty && book.cohort(on: day)?.people.count == 20, "looking changes nothing on today's list")
            // Approved again as it stands, nobody loses their approval.
            let again = book.approving(look(.inactive), pool: pool, today: day, by: "Dana")
            check(again.approval?.people == book.playbook(.inactive).approval?.people && again.approval?.aside == book.playbook(.inactive).approval?.aside, "approving again covers the same people")
            keep(DailyBatch(at: "", by: "", playbooks: [again]))
            keep(DailyBatch(at: "", by: "", playbooks: [book.approving(look(.former), pool: pool, today: day, by: "Dana")]))
            check(book.playbook(.former).approval?.people.count == first[2].recipients.count, "a second playbook covers everyone it showed")
            let both = book.plan(pool, today: day, seed: "t")
            check(both.people.map(\.id) == twenty && both.later == first[0].recipients.count - 20 + first[2].recipients.count, "today's twenty stay, and everyone else is still to come: \(both.later)")
            // The app closed and opened again the same day.
            let back = try relaunched(log)
            check(back.plan(pool, today: day, seed: "t").people.map(\.id) == twenty && same(look(.inactive, back), look(.inactive)) && same(look(.new, back), first[1]), "the same after opening the app again")
            // Some of them dealt with, looked at and approved once more: whoever was contacted keeps the approval they went under.
            for p in plan.people.prefix(3) { book.send(p, plan, day) }
            let v = look(.inactive)
            check(v.doneToday == 3 && v.recipients.count == first[0].recipients.count - 3 && adds(v), "contacted today is said apart: \(v.doneToday)")
            var after = book
            after.apply(DailyBatch(at: "", by: "", playbooks: [after.approving(v, pool: pool, today: day, by: "Dana")]))
            let sent = after.touches.filter { $0.how == .sent }.map(\.id)
            after.apply(DailyBatch(at: "", by: "", undone: after.touches.map(\.id)))
            check(sent.count == 3 && after.plan(pool, today: day, seed: "t").people.map(\.id) == twenty, "taken back, they are on today's list again")
            if compare { check(!first[0].excluded.filter { $0.why == .leftOut }.isEmpty && plan.aside > 40, "some are left out at random, and said to be") }
        }
    }

    // MARK: What an approval covers

    // Ana and Bea read one inbox. Cal is on his own.
    let ana = "A1,Ana,Diaz,home@x.com,503-555-0101,North,Active,2024-01-05,2026-11-10,"
    let bea = "B1,Bea,Diaz,home@x.com,503-555-0102,South,Active,2024-01-05,2026-10-01,"
    let cal = "C1,Cal,Roe,cal@x.com,503-555-0103,North,Active,2024-01-05,2026-11-01,"
    let seen = "Z1,Zed,Poe,zed@x.com,503-555-0109,South,Active,2024-01-05,2026-12-23,"
    do {
        let read = try file([ana, bea, cal, seen], on: day), s = settings(), pool = DailyPool(read, states: s.states)
        var book = DailyBook([DailyBatch(at: "", by: "", settings: s)])
        let v = book.preview(.inactive, pool: pool, today: day, seed: "t")
        check(names(v.recipients) == ["Ana Diaz", "Cal Roe"] && v.excluded.map(\.why) == [.sharedInbox] && v.excluded[0].people.map(\.name) == ["Bea Diaz"], "one of two at an inbox is shown, and the other is said to share it: \(names(v.recipients))")
        book.approve(pool, day, [.inactive])
        let plan = book.draw(pool, day)
        let a = plan.people.first { $0.name == "Ana Diaz" }!, b = pool.quiet.first { $0.name == "Bea Diaz" }!, c = plan.people.first { $0.name == "Cal Roe" }!
        func left(_ b: DailyBook, _ p: DailyPool? = nil, _ on: String = day, topUp: Bool = false) -> [String] { names(b.plan(p ?? pool, today: on, seed: "t", topUp: topUp).people) }

        // Whatever takes Ana away, Bea was never shown, so she never takes her place.
        var held = book
        held.apply(DailyBatch(at: "", by: "", followUps: [DailyFollowUp(id: "f", made: day, due: "2027-01-10", what: "On vacation", by: "Dana", keys: a.keys, name: a.name, club: a.club)]))
        var stop = book
        stop.apply(DailyBatch(at: "", by: "", stops: [DailyStop(day: day, name: a.name, keys: a.keys)]))
        var skip = book
        skip.send(a, plan, day, .skipped)
        for (what, x) in [("held off", held), ("stopped", stop), ("skipped", skip)] {
            check(!left(x, nil, day, topUp: true).contains("Bea Diaz") && !left(x, nil, next, topUp: true).contains("Bea Diaz") && !x.mayEmail(b, in: pool, on: day) && !x.mayEmail(b, in: pool, on: next), "with one of them \(what), the other at that inbox still isn't written to")
        }
        let gone = try file([bea, cal, seen], on: next), poolGone = DailyPool(gone, states: s.states)
        check(!left(book, poolGone, next, topUp: true).contains("Bea Diaz") && !book.mayEmail(poolGone.quiet.first { $0.name == "Bea Diaz" }!, in: poolGone, on: next), "nor when the first is gone from a newer list")
        check(!book.mayEmail(a, in: poolGone, on: next), "and someone gone from the list gets nothing")
        var alone = book
        var on = s; on.compare = true
        alone.apply(DailyBatch(at: "", by: "", settings: on))
        check(left(alone) == ["Ana Diaz", "Cal Roe"] && left(alone, nil, next) == ["Ana Diaz", "Cal Roe"], "switching the comparison on moves nobody who was approved")

        // Someone left out to compare with isn't let in by switching it off.
        var many: [String] = []
        for i in 0..<60 { many.append("M\(i),Mia,Person\(i),m\(i)@x.com,503-555-2\(100 + i),North,Active,2024-01-05,2026-11-\(String(format: "%02d", 1 + i % 20)),") }
        let big = DailyPool(try file(many, on: day), states: s.states)
        var test = DailyBook([DailyBatch(at: "", by: "", settings: on)])
        test.approve(big, day, [.inactive])
        let out = test.plan(big, today: day, seed: "t", limit: 100), asides = Set(out.asidePeople.map(\.id))
        check(asides.count > 4 && out.people.count + asides.count == 60, "about one in five left out: \(asides.count) of 60")
        test.apply(DailyBatch(at: "", by: "", settings: s))
        let off = test.plan(big, today: day, seed: "t", limit: 100, topUp: true)
        check(off.people.count == out.people.count && Set(off.people.map(\.id)).isDisjoint(with: asides) && big.quiet.filter { asides.contains($0.id) }.allSatisfy { test.barred($0, on: day, list: day) == .needsOK && !test.mayEmail($0, in: big, on: day) },
              "with the comparison off, those left out wait for the owner like anyone who wasn't approved")
        test.apply(DailyBatch(at: "", by: "", settings: on))
        check(Set(test.plan(big, today: next, seed: "another", limit: 100).asidePeople.map(\.id)) == asides, "the two groups never change places, whatever the draw would be today")

        // The approval is for this address, this absence, this location and this offer.
        func after(_ row: String, on d: String = next) throws -> (DailyPool, DailyPerson?) {
            let p = DailyPool(try file([row, seen], on: d), states: s.states)
            return (p, (p.quiet + p.quit).first { $0.name == "Cal Roe" })
        }
        for (what, row, d) in [("a new address", "C1,Cal,Roe,calvin@x.com,503-555-0103,North,Active,2024-01-05,2026-11-01,", next),
                               ("another location", "C1,Cal,Roe,cal@x.com,503-555-0103,South,Active,2024-01-05,2026-11-01,", next),
                               ("been in and stopped again", "C1,Cal,Roe,cal@x.com,503-555-0103,North,Active,2024-01-05,2026-12-26,", "2027-02-10"),
                               ("canceled", "C1,Cal,Roe,cal@x.com,503-555-0103,North,Canceled,2024-01-05,2026-11-01,2026-11-20", next)] {
            let (p, new) = try after(row, on: d)
            check(new.map { book.barred($0, on: d, list: p.day) == .needsOK && !book.mayEmail($0, in: p, on: d) } ?? false && !book.mayEmail(c, in: p, on: d), "\(what) ends the approval, and the email already written doesn't go")
            if let new { check(PlaybookKind(new) == .inactive ? book.waitingForOK(.inactive, pool: p, today: d, seed: "t") == (d == next ? 0 : 1, 1) : book.waitingForOK(.former, pool: p, today: d, seed: "t") == (1, 0), "\(what): the owner is told to look again") }
        }
        // Back in, or frozen, on a fresh list: the message approved and in line doesn't go.
        for (what, row) in [("been back in", "C1,Cal,Roe,cal@x.com,503-555-0103,North,Active,2024-01-05,2026-12-24,"), ("frozen their membership", "C1,Cal,Roe,cal@x.com,503-555-0103,North,Frozen,2024-01-05,2026-11-01,")] {
            let (p, new) = try after(row)
            check(book.mayEmail(c, in: pool, on: day) && new == nil && !book.mayEmail(c, in: p, on: next), "someone who has \(what) isn't sent the old message")
        }
        let (still, same) = try after(cal)
        check(book.mayEmail(same!, in: still, on: next), "nothing changed on a newer list, and the approval holds")
        // Offers: a check-in makes none, so a new price ends nothing there; it does for a former member.
        let quits = DailyPool(try file([cal, seen, "Q1,Quin,Fox,quin@x.com,503-555-0110,North,Canceled,2024-01-05,2026-10-01,2026-10-10"], on: day), states: s.states)
        var half = s; half.half = true
        var offer = DailyBook([DailyBatch(at: "", by: "", settings: half)])
        offer.approve(quits, day)
        let quin = quits.quit[0]
        check(offer.mayEmail(quin, in: quits, on: day) && offer.mayEmail(quin, in: quits, on: "2027-01-10"), "an approved offer holds, though the day it is good through moves")
        half.dues = 75
        offer.apply(DailyBatch(at: "", by: "", settings: half))
        check(!offer.mayEmail(quin, in: quits, on: day) && offer.barred(quin, on: day, list: day) == .needsOK && offer.mayEmail(quits.quiet[0], in: quits, on: day), "a new price has to be approved for former members, and only for them")
        // One person looked at alone.
        if let one = offer.approvingAlso(quin, list: day, today: day) {
            offer.apply(DailyBatch(at: "", by: "", playbooks: [one]))
            check(offer.mayEmail(quin, in: quits, on: day) && one.approval?.people.count == 1, "one person can be approved on their own, in place of what they had")
        } else { check(false, "one person can be approved on their own") }
        check(test.approvingAlso(big.quiet.first { asides.contains($0.id) }!, list: day, today: day) == nil, "but not someone left out to compare with")

        // Paused, narrower rules, and a list too old to go by.
        var paused = book.playbook(.inactive); paused.paused = true
        var quietly = book; quietly.apply(DailyBatch(at: "", by: "", playbooks: [paused]))
        check(left(quietly).isEmpty && !quietly.mayEmail(c, in: pool, on: day) && quietly.barred(c, on: day, list: day) == .paused, "a paused playbook sends nothing, one by one or all at once")
        var narrow = book.playbook(.inactive); narrow.rules.minDays = 60
        var fewer = book; fewer.apply(DailyBatch(at: "", by: "", playbooks: [narrow]))
        check(!fewer.mayEmail(c, in: pool, on: day) && fewer.barred(c, on: day, list: day) == .outsideRules, "nor does one whose rules leave them out")
        check(book.barred(c, on: "2027-01-23", list: day) == nil && book.barred(c, on: "2027-01-24", list: day) == .staleList && !book.mayEmail(c, in: pool, on: "2027-01-24") && left(book, nil, "2027-01-24").isEmpty, "a list over 30 days old sends nothing")
    }

    // MARK: One list a day for the whole gym

    do {
        let pool = DailyPool(PracticeGym.list(today: day), states: PracticeGym.settings.states)
        var book = DailyBook([DailyBatch(at: "", by: "", settings: PracticeGym.settings)])
        book.approve(pool, day)
        let plan = book.draw(pool, day)
        let base = Set(plan.people.map(\.id))
        func clubs(_ p: DailyPlan) -> Set<String> { Set(PracticeGym.clubs.flatMap { p.at($0).people.map(\.id) }) }
        check(base.count == 20 && clubs(plan) == base, "choosing locations one after another shows the same twenty and nobody else")
        // Someone deferred leaves it. Nobody is brought in for them, at their location or any other.
        let p = plan.people[4]
        book.apply(DailyBatch(at: "", by: "", followUps: [DailyFollowUp(id: "f1", made: day, due: "2027-01-04", what: "On vacation until the new year", by: "Dana", keys: p.keys, name: p.name, club: p.club)]))
        let less = book.plan(pool, today: day, seed: "t")
        check(Set(less.people.map(\.id)) == base.subtracting([p.id]) && clubs(less) == base.subtracting([p.id]), "one put off leaves nineteen")
        check(less.people.map(\.id) == plan.people.map(\.id).filter { $0 != p.id }, "in the same order")
        // A changed setting doesn't deal it again, the owner topping it up does, and tomorrow is a new list.
        var off = PracticeGym.settings; off.compare = false
        book.apply(DailyBatch(at: "", by: "", settings: off))
        check(Set(book.plan(pool, today: day, seed: "t").people.map(\.id)) == base.subtracting([p.id]), "nor does a changed setting")
        check(book.plan(pool, today: day, seed: "t", topUp: true).people.count == 20, "the owner can fill it up again")
        check(book.plan(pool, today: next, seed: "t").people.count == 20 && !book.plan(pool, today: next, seed: "t").people.contains { $0.id == p.id }, "tomorrow has twenty of its own, without them")

        // Until the day: kept out everywhere. On it: due, said so everywhere, and still nothing goes until someone looks.
        func stands(_ d: String) -> (MemberStand?, Bool, MemberStand, Int, Int) {
            let plan = book.plan(pool, today: d, seed: "t", limit: 1000), board = MemberBoard(pool: pool, book: book, plan: plan, today: d), i = board.row(keys: p.keys)!
            let c = book.standing(pool, plan: plan, today: d)
            return (book.barred(p, on: d, list: pool.day), book.mayEmail(p, in: pool, on: d) || plan.people.contains { $0.id == p.id }, board.stand(i), c.followUp, c.followUpDue)
        }
        let wait = stands("2027-01-03"), due = stands("2027-01-04"), late = stands("2027-01-09")
        check(wait.0 == .followUp && !wait.1 && wait.2 == .followUp && wait.3 == 1 && wait.4 == 0, "on hold until the day: \(wait)")
        check(due.0 == .followUpDue && !due.1 && due.2 == .followUpDue && due.3 == 0 && due.4 == 1, "due on the day, and not sent anything: \(due)")
        check(late.0 == .followUpDue && !late.1 && late.4 == 1, "and it stays due until someone looks")
        // Looked at: moved to a later day, or closed and put back on the list by hand.
        var moved = book
        moved.apply(DailyBatch(at: "", by: "", followUps: [DailyFollowUp(id: "f2", made: "2027-01-04", due: "2027-02-01", what: "Longer trip", by: "Dana", keys: p.keys, name: p.name, club: p.club)], closed: [.init(id: "f1", day: "2027-01-04", how: .moved)]))
        check(moved.barred(p, on: "2027-01-10", list: pool.day) == .followUp && moved.followUp(of: p.keys)?.id == "f2", "moved to a later day")
        var closed = book
        let drawnThen = closed.draw(pool, "2027-01-04")
        closed.apply(DailyBatch(at: "", by: "", closed: [.init(id: "f1", day: "2027-01-04", how: .done)]))
        let ready = closed.plan(pool, today: "2027-01-04", seed: "t")
        check(ready.people.map(\.id) == drawnThen.people.map(\.id) && ready.laterPeople.contains { $0.id == p.id }, "closed, they can come up again and don't push in by themselves")
        if let c = closed.adding(p, to: ready, on: "2027-01-04") {
            closed.apply(DailyBatch(at: "", by: "", cohort: c))
            let with = closed.plan(pool, today: "2027-01-04", seed: "t")
            check(with.people.count == drawnThen.people.count + 1 && with.people.last?.id == p.id && closed.mayEmail(p, in: pool, on: "2027-01-04"), "and are put on today's list when someone says so")
            closed.send(p, with, "2027-01-04")
            check(closed.touches.last?.picked == true && !closed.touches.contains { $0.how == .alone }, "someone put there by hand is left out of the comparison")
        } else { check(false, "they can be put on today's list") }
        // Asking for no more is something else: neither one ends the other.
        var both = book
        both.apply(DailyBatch(at: "", by: "", stops: [DailyStop(day: day, name: p.name, keys: p.keys)]))
        both.apply(DailyBatch(at: "", by: "", closed: [.init(id: "f1", day: "2027-01-04", how: .done)]))
        check(both.barred(p, on: "2027-01-05", list: pool.day) == .doNotContact, "closing a follow-up doesn't end a do-not-contact")
        both.apply(DailyBatch(at: "", by: "", reopened: ["f1"], unstopped: [DailyStop(day: day, name: p.name, keys: p.keys)]))
        check(both.barred(p, on: "2027-01-03", list: pool.day) == .followUp, "nor the other way round")
    }

    // MARK: Two people who look like one

    do {
        // A mother and daughter, both Ana Ruiz, with one phone and one location; a couple on one address; and the same
        // name twice at two locations.
        let rows = ["R1,Ana,Ruiz,ana.senior@x.com,503-555-0142,North,Active,2020-01-05,2026-11-10,",
                    "R2,Ana,Ruiz,ana.junior@x.com,503-555-0142,North,Active,2025-06-05,2026-11-02,",
                    "K1,Kim,Lee,lee@x.com,503-555-0150,South,Active,2022-01-05,2026-11-03,", "K2,Jon,Lee,lee@x.com,503-555-0150,South,Active,2022-01-05,2026-11-04,",
                    "S1,Sam,Hall,sam.n@x.com,503-555-0161,North,Active,2022-01-05,2026-11-05,", "S2,Sam,Hall,sam.s@x.com,503-555-0162,South,Active,2022-01-05,2026-11-06,", seen]
        let first = try file(rows, on: day), pool = DailyPool(first, states: settings().states)
        check(first.members.count == 7 && first.merged == 0 && pool.members == 7 && pool.quietCount == 6, "seven rows are seven people, read from the file: \(first.members.count), \(pool.members)")
        let senior = pool.everyone.first { $0.number == "R1" }!, junior = pool.everyone.first { $0.number == "R2" }!
        var log = [DailyBatch(at: "", by: "", settings: settings()),
                   DailyBatch(at: "", by: "", notes: [DailyNote(id: "n1", day: day, by: "Dana", text: "Bad knee", keys: senior.keys, name: senior.name, club: senior.club),
                                                      DailyNote(id: "n2", day: day, by: "Dana", text: "Exams until June", keys: junior.keys, name: junior.name, club: junior.club)]),
                   DailyBatch(at: "", by: "", stops: [DailyStop(day: day, name: junior.name, keys: junior.keys)])]
        var book = try relaunched(log)
        func said(_ p: DailyPool, _ d: String, _ number: String) -> ([String], Bool, Int) {
            let b = MemberBoard(pool: p, book: book, plan: book.plan(p, today: d, seed: "t"), today: d)
            guard let i = b.indexes.first(where: { b.member($0).number == number }) else { return ([], false, -1) }
            return (b.notes(i).map(\.text), b.isStopped(i), b.contacts(i).count)
        }
        check(said(pool, day, "R1") == (["Bad knee"], false, 0) && said(pool, day, "R2") == (["Exams until June"], true, 0), "each has their own note, and only the one who asked is stopped")
        check(said(pool, day, "S1").0.isEmpty && Set(pool.everyone.filter { $0.name == "Sam Hall" }.map(\.id)).count == 2, "two of one name are two people")
        // The next file, in another order, with one of them moved to a new address and another on a second row.
        let second = try file([rows[1], "R1,Ana,Ruiz,ana.new@x.com,503-555-0142,North,Active,2020-01-05,2026-12-20,", rows[3], rows[2], rows[5], rows[4],
                               "R2,Ana,Ruiz,ana.junior@x.com,503-555-0142,North,Active,2025-06-05,2026-12-01,", "Z1,Zed,Poe,zed@x.com,503-555-0109,South,Active,2024-01-05,2026-12-30,"], on: "2026-12-31", after: first)
        let pool2 = DailyPool(second, states: settings().states)
        check(second.members.count == 7 && second.merged == 1 && pool2.members == 7, "read again: still seven people, one of them on two rows: \(second.members.count), \(second.merged)")
        check(said(pool2, "2026-12-31", "R1") == (["Bad knee"], false, 0) && said(pool2, "2026-12-31", "R2") == (["Exams until June"], true, 0), "the notes stay with whoever they were about")
        let r = ListRecord.of(pool2, file: "b.csv", since: pool)
        check(r.count(.backIn) == 1 && r.changes.first { $0.kind == .backIn }?.keys.first == pool2.everyone.first { $0.number == "R1" }!.keys.first && r.count(.missing) == 0 && r.count(.joined) == 0 && r.count(.unclear) == 0, "only the one who came in is back in: \(r.changes.map { ($0.kind, $0.name) })")
        // Contacting one of them is contacting one of them, and she who came back is the one counted.
        book.approve(pool, day)
        let plan = book.plan(pool, today: day, seed: "t")
        check(plan.people.contains { $0.id == senior.id } && !plan.people.contains { $0.id == junior.id }, "one comes up and the other doesn't")
        if let p = plan.people.first(where: { $0.id == senior.id }) { book.send(p, plan, day) }
        check(said(pool, day, "R1").2 == 1 && said(pool, day, "R2").2 == 0, "the email is in one history")
        let third = try file(["R2,Ana,Ruiz,ana.junior@x.com,503-555-0142,North,Active,2025-06-05,2026-12-30,", rows[0], seen], on: "2026-12-31")
        check(book.lookFor(in: third).isEmpty && book.lookFor(in: second).isEmpty, "the other one coming in isn't a return, nor is a visit before the email")
        log.removeAll()

        // Numbers and addresses that disagree. A row with one person's number and the other's address is neither.
        let mixed = try file(["R1,Ana,Ruiz,ana.senior@x.com,503-555-0142,North,Active,2020-01-05,2026-11-10,", "R2,Ana,Ruiz,ana.junior@x.com,503-555-0142,North,Active,2025-06-05,2026-11-02,",
                              "R1,Ana,Ruiz,ana.junior@x.com,503-555-0142,North,Active,2020-01-05,2026-11-20,", ",Ana,Ruiz,,503-555-0142,North,Active,2020-01-05,2026-11-21,"], on: day)
        let p3 = DailyPool(mixed, states: settings().states)
        check(p3.quiet.count == 2 && Set(p3.quiet.map(\.id)).count == 2, "conflicting numbers and addresses never make two people one: \(p3.quiet.map(\.keys))")
        check(p3.unclear.count == 1 && p3.everyone.filter { $0.group == .again }.count >= 1, "a row that could be either is kept out of outreach: \(p3.everyone.map(\.group))")
        // One name and phone under two numbers, with an email address for one of them or neither: two people, or one
        // person's old membership and new one. Never made into one, and nobody is written to on a guess.
        for (e1, e2) in [("old@x.com", ""), ("", ""), ("", "new@x.com")] {
            let f = try file(["U1,Uma,Vance,\(e1),503-555-0180,North,Canceled,2020-01-05,2026-08-10,2026-09-01", "U2,Uma,Vance,\(e2),503-555-0180,North,Active,2026-10-05,2026-11-10,", seen], on: day), p = DailyPool(f, states: settings().states)
            check(f.members.count == 3 && p.quiet.isEmpty && p.quit.isEmpty && p.unclear.count == 2 && ListCheck(f, pool: p).issues.contains(.unclear(2)), "two numbers are never made one person, and nobody is contacted on a guess: \(f.members.count), \(p.unclear.count)")
            let b = DailyBook([DailyBatch(at: "", by: "", notes: [DailyNote(id: "n", day: day, by: "Dana", text: "Moved", keys: p.everyone[1].keys, name: "Uma Vance", club: "North")])])
            let board = MemberBoard(pool: p, book: b, plan: DailyPlan(), today: day)
            check(board.notes(0).isEmpty && board.notes(1).count == 1, "and a note on one isn't on the other")
        }
        // A list of people and a list of memberships, each with numbers of its own: still one person each.
        let people = "Client ID,Name,Email,Phone,Last Visit\n11,Uma Vance,uma@x.com,503-555-0180,2026-11-10\n12,Vic Webb,vic@x.com,503-555-0181,2026-12-20\n"
        let plans = "Membership ID,Name,Phone,Status,Cancel Date\n901,Uma Vance,503-555-0180,Active,\n902,Vic Webb,503-555-0181,Canceled,2026-12-01\n"
        let both = try MemberTable.combining([("People.csv", Data(people.utf8)), ("Memberships.csv", Data(plans.utf8))], now: Date(timeIntervalSince1970: 1_798_100_000)).table
        let joined = both.read(mapping: both.guessMapping(), system: "", now: Date(timeIntervalSince1970: 1_798_100_000)).members
        check(joined.count == 2 && joined.map(\.number) == ["11", "12"] && joined.map(\.status) == [.active, .ended], "two files with numbers of their own still make one person of each: \(joined.map { ($0.name, $0.number ?? "", $0.status) })")
        let moved = try file(["U1,Uma,Vance,uma@x.com,503-555-0180,North,Canceled,2020-01-05,2026-08-10,2026-09-01", "U2,Uma,Vance,uma@x.com,503-555-0180,North,Active,2026-10-05,2026-11-10,"], on: day)
        check(moved.members.count == 1 && moved.members[0].status == .active, "with one email address on both, they are one person")
        // One person on two rows with the same number is still one.
        let one = try file(["T1,Tia,Moss,tia@x.com,503-555-0170,North,Canceled,2020-01-05,2026-05-10,2026-06-01", "T1,Tia,Moss,tia.moss@work.com,503-555-0170,North,Active,2026-07-05,2026-12-10,"], on: day)
        check(one.members.count == 1 && one.members[0].status == .active, "the same number and name is one person, whatever the address")
    }

    // MARK: What changed between two lists

    do {
        func m(_ id: String, _ first: String, _ club: String, _ status: String, _ last: String, _ cancel: String = "", joined: String = "2024-01-05", last name: String? = nil) -> String {
            "\(id),\(first),\(name ?? "P\(id)"),\(id.lowercased())@x.com,503-555-\(1000 + abs(id.hashValueStable) % 9000),\(club),\(status),\(joined),\(last),\(cancel)"
        }
        let one = [m("N1", "Al", "North", "Active", "2026-12-20"), m("N2", "Bo", "North", "Active", "2026-11-10"), m("N3", "Cy", "North", "Active", "2026-11-25"), m("N4", "Di", "North", "Active", "2026-12-20"),
                   m("S1", "Ed", "South", "Active", "2026-12-20"), m("S2", "Fay", "South", "Canceled", "2026-08-01", "2026-08-10"), m("S3", "Gus", "South", "Active", "2026-12-01"), m("S4", "Hal", "South", "Active", "2026-12-20")]
        let two = [m("N1", "Al", "North", "Active", "2027-01-20"), m("N2", "Bo", "North", "Active", "2027-01-10"), m("N3", "Cy", "North", "Active", "2026-11-25"), m("N4", "Di", "North", "Canceled", "2026-12-20", "2027-01-05"),
                   m("S1", "Ed", "South", "Frozen", "2026-12-20"), m("S2", "Fay", "South", "Active", "2027-01-15", joined: "2027-01-12"), m("S4", "Hal", "South", "Active", "2027-01-19", last: "Newname"),
                   m("S5", "Ida", "South", "Active", "2027-01-18", joined: "2027-01-08")]
        let s = settings(), r1 = try file(one, on: day), r2 = try file(two, on: "2027-01-21", after: r1)
        let p1 = DailyPool(r1, states: s.states), p2 = DailyPool(r2, states: s.states), r = ListRecord.of(p2, file: "two.csv", since: p1)
        func who(_ k: ListRecord.Kind) -> [String] { r.changes.filter { $0.kind == k }.map { String($0.name.split(separator: " ")[0]) }.sorted() }
        check(who(.nowInactive) == ["Cy"] && who(.backIn) == ["Bo"] && who(.canceled) == ["Di"] && who(.rejoined) == ["Fay"] && who(.froze) == ["Ed"] && who(.joined) == ["Ida"], "who changed and how: \(r.changes.map { "\($0.kind) \($0.name)" })")
        check(who(.missing) == ["Gus"] && who(.unclear) == ["Hal"] && r.changes.first { $0.kind == .unclear }?.other == "Hal Newname", "someone missing isn't said to have left, nor someone with a new surname")
        check(r.count(.nowInactive, at: "North") == 1 && r.count(.nowInactive, at: "South") == 0 && r.count(.missing, at: "South") == 1, "by location")
        let north = r.clubs.first { $0.club == "North" }!, south = r.clubs.first { $0.club == "South" }!
        check(north.members == 3 && north.quiet == 1 && north.known == 3 && north.former == 1 && north.canceled30 == 1 && south.members == 4 && south.frozen == 1 && south.known == 3 && south.quiet == 0, "each location's own numbers: \(north) \(south)")
        let old = ListRecord.of(p1, file: "one.csv")
        check(old.earlier == nil && old.changes.isEmpty && old.all.members == 7, "a first list changes nothing")
        // The board opens the same people, and those missing are still there to be found.
        var book = DailyBook([DailyBatch(at: "", by: "", settings: s)])
        let board = MemberBoard(pool: p2, book: book, plan: book.plan(p2, today: "2027-01-21", seed: "t"), today: "2027-01-21", record: r)
        for k in ListRecord.Kind.allCases { check(board.count(MemberFilter(marks: [.changed(k)])) == r.count(k), "\(k) opens its \(r.count(k)): \(board.count(MemberFilter(marks: [.changed(k)])))") }

        // A list one location is missing from doesn't count its people as not having come back.
        book.approve(p1, day)
        let plan = book.plan(p1, today: day, seed: "t")
        for p in plan.people { book.send(p, plan, day) }
        let part = try file(two.filter { $0.contains(",North,") }, on: "2027-01-21", after: r1), pp = DailyPool(part, states: s.states)
        check(ListRecord.of(pp, file: "n.csv", since: p1).lost(since: old.clubs) == ["South"], "the location that is missing is named")
        let sentSouth = plan.people.filter { $0.club == "South" }.count, sentNorth = plan.people.filter { $0.club == "North" }.count
        var whole = book, half = book
        whole.apply(DailyBatch(at: "", by: "", returns: whole.lookFor(in: part), looked: part.day))
        half.apply(DailyBatch(at: "", by: "", returns: half.lookFor(in: part), looked: part.day, lookedAt: pp.clubs))
        check(sentSouth > 0 && sentNorth > 0 && half.results().contacted == sentNorth && whole.results().contacted == sentNorth + sentSouth && half.results(at: "South").contacted == 0, "only the locations on the list are counted: \(half.results().contacted) of \(sentNorth + sentSouth)")

        // The same list again, an older one, and an old export saved today are turned away or put on their own day.
        let twice = try file(two, on: "2027-01-25")
        check(r1.notNewer(than: r2) != nil && twice.notNewer(than: r2) == .same(earlier: "2027-01-21"), "the same list twice, or an older one, is turned away")
        var rest = two; rest.removeLast()
        let nothing = try file(rest, on: "2027-02-20"), many = one + (0..<30).map { m("X\($0)", "Pat", "North", "Active", "2026-12-0\(1 + $0 % 9)") }
        let late = try file(many, on: "2027-03-01"), fresh = try file(many, on: "2026-12-22"), handful = try file(one, on: "2027-03-01")
        check(nothing.notNewer(than: r2) == .nothingNew(visit: "2027-01-20"), "so is one with nothing new in it a month later")
        check(late.trueDay == "2026-12-20" && fresh.trueDay == "2026-12-22" && handful.trueDay == "2027-03-01", "an old export saved today stands for the newest day in it")
    }

    // MARK: Two people with one name and one phone, both contacted, one back

    do {
        let s = settings(), a = "100,Sam,Lee,sam.a@x.com,503-555-0100,North,Active,2024-01-05,2026-10-01,", b = "200,Sam,Lee,sam.b@x.com,503-555-0100,North,Active,2024-02-05,2026-10-03,"
        let others = (0..<30).map { "9\($0),Pat,Other\($0),,,North,Active,2024-01-05,2026-12-2\($0 % 4)," }
        let r1 = try file([a, b] + others, on: day), pool = DailyPool(r1, states: s.states)
        var log = [DailyBatch(at: "", by: "", settings: s)], book = DailyBook(log)
        check(r1.members.filter { $0.name == "Sam Lee" }.count == 2 && pool.quietCount == 2, "two rows, two people, through the import: \(r1.members.filter { $0.name == "Sam Lee" }.count)")
        for k in PlaybookKind.allCases { log.append(DailyBatch(at: "", by: "", playbooks: [book.approving(book.preview(k, pool: pool, today: day, seed: "t"), pool: pool, today: day, by: "Dana")])); book.apply(log.last!) }
        let plan = book.plan(pool, today: day, seed: "t")
        log.append(DailyBatch(at: "", by: "", touches: book.dealing(with: plan.people.map { (person: $0, how: $0.email == "sam.a@x.com" ? .sent : .called, kind: .checkIn, subject: nil, body: nil) }, in: plan, today: day))); book.apply(log.last!)
        check(book.results().wroteEver == 2 && book.touches.count == 2, "both contacted, two people: \(book.results().wroteEver)")

        func after(_ rows: [String], _ why: String, back: [String], on: String = "2027-01-21") throws {
            let r2 = try file(rows + others.map { $0.replacingOccurrences(of: "2026-12-2", with: "2027-01-1") }, on: on, after: r1), p2 = DailyPool(r2, states: s.states)
            var x = try relaunched(log)
            x.apply(DailyBatch(at: "", by: "", returns: x.lookFor(in: r2), looked: r2.day, lookedAt: p2.clubs, listed: ListRecord.of(p2, file: "two.csv", since: pool)))
            let r = x.results(), north = x.results(at: "North"), board = MemberBoard(pool: p2, book: x, plan: x.plan(p2, today: on, seed: "t"), today: on)
            let ever = MemberFilter(marks: [.contacted(from: "0001-01-01", to: on)]), came = MemberFilter(marks: [.back(from: "0001-01-01", to: on)])
            let who = board.rows(came).map { board.member($0).number }
            check(r.contacted == 2 && r.wroteEver == 2 && r.back == back.count && r.latest.count == back.count && r.emailed == 1 && r.called == 1 && north.contacted == 2 && north.back == back.count,
                  "\(why): 2 contacted, \(back.count) back: \(r.contacted), \(r.back)")
            check(board.count(ever) == 2 && board.count(came) == back.count && who == back, "\(why): the numbers open those people: \(board.count(ever)) and \(who)")
            check(x.weeks(until: on).map(\.contacted).reduce(0, +) == 2 && x.weeks(until: on).map(\.back).reduce(0, +) == back.count, "\(why): and so do the weeks")
        }
        let aBack = a.replacingOccurrences(of: "2026-10-01", with: "2027-01-10"), bBack = b.replacingOccurrences(of: "2026-10-03", with: "2027-01-12")
        try after([aBack, b], "the first is back", back: ["100"])
        try after([b, aBack], "in the other order", back: ["100"])
        try after([a, bBack], "the second is back", back: ["200"])
        try after([aBack, bBack], "both are back", back: ["100", "200"])
        try after([a, b], "neither is back", back: [])
        try after([aBack], "the second is missing", back: ["100"])
        try after([bBack.replacingOccurrences(of: "sam.b@x.com", with: ""), a], "the second came back with no email on the new list", back: ["200"])
        try after([bBack.replacingOccurrences(of: "sam.b@x.com", with: "")], "that, with the first missing", back: ["200"])
        try after([",Sam,Lee,,503-555-0100,North,Active,,2027-01-15,"], "one row that could be either", back: [])
    }

    // MARK: What counts when: the first and last day, people contacted twice, and days not over yet

    do {
        let s = settings(compare: true)
        func at(_ n: Int) -> String { DayNumber.text(DayNumber.of(day)! + n) }
        func t(_ who: String, _ d: Int, _ how: DailyHow = .sent, picked: Bool? = nil) -> DailyTouch {
            DailyTouch(id: "\(who)|\(d)", day: at(d), how: how, kind: .checkIn, keys: ["#\(who)|~x\(who)", "e:\(who)@x.com|x\(who)"], name: "X \(who)", club: "North", since: at(d - 40), subject: nil, body: nil, picked: picked)
        }
        func book(_ ts: [DailyTouch], back: [(String, Int)] = [], looked: Int) -> DailyBook {
            DailyBook([DailyBatch(at: "", by: "", settings: s), DailyBatch(at: "", by: "", touches: ts), DailyBatch(at: "", by: "", returns: back.map { DailyReturn(touch: $0.0, day: at($0.1), list: at(looked)) }, looked: at(looked))])
        }
        // From a day on: that day counts, the day before doesn't.
        let edge = book([t("a", 0), t("b", 1), t("c", 2), t("d", 30)], looked: 30)
        check(edge.results(from: at(1)).wroteEver == 3 && edge.results(from: at(2)).wroteEver == 2 && edge.results(from: at(0)).wroteEver == 4 && edge.results(from: at(31)).wroteEver == 0, "a stretch of time starts with its first day")
        check(edge.results().contacted == 3 && edge.results().wroteEver == 4, "someone contacted the day the list was made hasn't been checked yet")
        // A visit counts from the day of the message to the sixtieth day after.
        for (n, counts) in [(-1, false), (0, true), (1, true), (60, true), (61, false)] {
            let r = try file(["a,X,A,a@x.com,,North,Active,2024-01-05,\(at(n)),"], on: at(70))
            let one = DailyBook([DailyBatch(at: "", by: "", touches: [DailyTouch(id: "1", day: day, how: .sent, kind: .checkIn, keys: Identity.keys(r.members[0]), name: "X A", club: "North", since: at(-40), subject: nil, body: nil)])])
            check(one.lookFor(in: r).count == (counts ? 1 : 0), "a visit \(n) days after the message \(counts ? "counts" : "doesn't")")
        }
        // Compared from a week on.
        check(book([t("a", 0)], looked: 6).results().wrote == 0 && book([t("a", 0)], looked: 7).results().wrote == 1, "compared from the seventh day")
        // Contacted twice: one person, whose second message can be the one that worked, and one draw in the comparison.
        let twice = book([t("a", 0), t("a", 95), t("b", 0, .alone), t("b", 95, .alone)], back: [("a|95", 100)], looked: 110)
        let r = twice.results()
        check(r.wroteEver == 1 && r.contacted == 1 && r.back == 1 && r.emailed == 2 && r.latest.count == 1 && r.latest[0].contacted == at(95), "emailed twice is one person contacted, and back once: \(r.wroteEver), \(r.back)")
        check(r.wrote == 1 && r.alone == 1 && twice.results(from: at(90)).wrote == 1 && twice.results(from: at(90)).wroteBack == 1, "and once in the comparison, on both sides: \(r.wrote) and \(r.alone)")
        check(book([t("a", 0, picked: true)], looked: 90).results().wrote == 0, "someone put on the list by hand isn't compared: they weren't drawn")

        // Days still running. 100 picked and 40 left out on day 0, and 20 more later.
        let early = (0..<100).map { t("p\($0)", 0) } + (0..<40).map { t("q\($0)", 0, .alone) }, late = (0..<20).map { t("r\($0)", 40) }
        let came = (0..<40).map { ("p\($0)|0", 10) } + (0..<6).map { ("q\($0)|0", 10) }
        let soon = book(early + late, back: came, looked: 59).results(), over = book(early + late, back: came, looked: 60).results()
        check(soon.early && soon.unfinished == 160 && soon.wrote == 120 && DailySays.answer(soon).hasPrefix("So far") && !DailySays.answer(soon).contains("Estimate") && DailySays.method(soon).contains("All 160 still have"), "a day short of sixty nothing is estimated: \(DailySays.answer(soon)) \(DailySays.method(soon))")
        check(!over.early && over.unfinished == 20 && over.wrote == 100 && over.alone == 40 && over.wroteBack == 40 && DailySays.answer(over).hasPrefix("Estimate: about 25 more") && DailySays.method(over).contains("20 more are still in theirs"), "on the sixtieth day those whose days are over are compared, and nobody else: \(DailySays.answer(over)) \(DailySays.method(over))")
        check(over.contacted == 120 && over.back == 40, "who was contacted and came back still counts everyone")
    }

    // MARK: Put on today's list: all of it or none

    do {
        let s = settings(), read = try file([ana, bea, cal, seen], on: day), pool = DailyPool(read, states: s.states)
        func who(_ n: String) -> DailyPerson { pool.quiet.first { $0.name == n }! }
        func due(_ p: DailyPerson) -> DailyBatch { DailyBatch(at: "", by: "", followUps: [DailyFollowUp(id: "f", made: "2026-12-10", due: day, what: "Back from vacation", by: "Dana", keys: p.keys, name: p.name, club: p.club)]) }
        /// Refused, and everything as it was: the follow-up still due, nobody approved, the list the same.
        func refused(_ b: DailyBook, _ p: DailyPerson, _ why: MemberStand, _ what: String, on: String = day, approve: Bool = false) {
            var x = b
            let list = x.plan(pool, today: on, seed: "t").people.map(\.id), yes = PlaybookKind.allCases.map { x.playbook($0).approval }, o = x.placing(p, in: pool, today: on, seed: "t", at: "", by: "Dana", approve: approve)
            check(o.batch == nil && o.why == why, "\(what): refused, and it says why: \(o.why.map { "\($0)" } ?? "nothing")")
            if let b = o.batch { x.apply(b) }
            check(x.followUp(of: p.keys)?.closed == nil && x.followUp(of: p.keys) != nil && PlaybookKind.allCases.map { x.playbook($0).approval } == yes && x.plan(pool, today: on, seed: "t").people.map(\.id) == list && !x.mayEmail(p, in: pool, on: on),
                  "\(what): the follow-up is still due and nobody was approved")
            check(!DailySays.because(why).isEmpty, "\(what): in words")
        }
        // Nobody approved yet.
        var none = DailyBook([DailyBatch(at: "", by: "", settings: s)])
        none.apply(due(who("Cal Roe")))
        refused(none, who("Cal Roe"), .needsOK, "not approved")
        refused(none, who("Cal Roe"), .needsOK, "not approved, with a yes to one message", approve: true)
        // The playbook approved before Cal was on the list: the owner reads their message and says yes to them alone.
        let before = DailyPool(try file([ana, bea, seen], on: day), states: s.states)
        var first = DailyBook([DailyBatch(at: "", by: "", settings: s)])
        first.approve(before, day)
        first.apply(due(who("Cal Roe")))
        refused(first, who("Cal Roe"), .needsOK, "new since the approval")
        let had = first.playbook(.inactive).approval!.people
        var yes = first
        if let b = first.placing(who("Cal Roe"), in: pool, today: day, seed: "t", at: "", by: "Dana", approve: true).batch { yes.apply(b) }
        check(yes.plan(pool, today: day, seed: "t").people.contains { $0.name == "Cal Roe" } && Set(yes.playbook(.inactive).approval!.people).subtracting(had).count == 1 && Set(had).isSubset(of: yes.playbook(.inactive).approval!.people)
              && yes.followUp(of: who("Cal Roe").keys) == nil && yes.mayEmail(who("Cal Roe"), in: pool, on: day) && !yes.mayEmail(who("Bea Diaz"), in: pool, on: day), "approved one by one, only that one is")
        // Approved and due: on the list, and the follow-up done.
        var ok = DailyBook([DailyBatch(at: "", by: "", settings: s)])
        ok.approve(pool, day)
        ok.apply(due(who("Cal Roe")))
        check(!ok.plan(pool, today: day, seed: "t").people.contains { $0.name == "Cal Roe" } && ok.barred(who("Cal Roe"), on: day, list: pool.day) == .followUpDue, "due, they wait")
        var put = ok
        if let b = ok.placing(who("Cal Roe"), in: pool, today: day, seed: "t", at: "", by: "Dana").batch { put.apply(b) }
        check(put.plan(pool, today: day, seed: "t").people.contains { $0.name == "Cal Roe" } && put.followUp(of: who("Cal Roe").keys) == nil && put.playbook(.inactive).approval == ok.playbook(.inactive).approval, "put on today's list, the follow-up is done and no approval changed")
        // Paused, even with a yes.
        var rest = ok.playbook(.inactive); rest.paused = true
        var paused = ok
        paused.apply(DailyBatch(at: "", by: "", playbooks: [rest]))
        refused(paused, who("Cal Roe"), .paused, "paused")
        refused(paused, who("Cal Roe"), .paused, "paused, with a yes", approve: true)
        // A list over thirty days old.
        refused(ok, who("Cal Roe"), .staleList, "an old list", on: "2027-01-25")
        refused(ok, who("Cal Roe"), .staleList, "an old list, with a yes", on: "2027-01-25", approve: true)
        // Someone at the same inbox is on the list already.
        var shared = DailyBook([DailyBatch(at: "", by: "", settings: s)])
        shared.approve(pool, day)
        _ = shared.draw(pool, day)
        shared.apply(due(who("Bea Diaz")))
        refused(shared, who("Bea Diaz"), .sharedInbox, "one inbox, the other on the list")
        let forced = shared.placing(who("Bea Diaz"), in: pool, today: day, seed: "t", at: "", by: "Dana", approve: true)
        check(forced.batch == nil && forced.why == .sharedInbox, "even with a yes, an inbox gets one: \(forced.why.map { "\($0)" } ?? "let in")")
        // Someone who asked for no more.
        var stop = ok
        stop.apply(DailyBatch(at: "", by: "", stops: [DailyStop(day: day, name: "Cal Roe", keys: who("Cal Roe").keys)]))
        refused(stop, who("Cal Roe"), .doNotContact, "asked for no more", approve: true)
    }

    // MARK: Where inactive stops, and what a share is a share of

    do {
        // Days since a visit on December 24, 2026, on both sides of every line.
        func ago(_ n: Int) -> String { DayNumber.text(DayNumber.of(day)! - n) }
        func row(_ n: Int, _ who: String, _ status: String, joined: Int = 900, last: Int?) -> String { "\(n),\(who),Lee,\(who.lowercased())@x.com,,North,\(status),\(ago(joined)),\(last.map(ago) ?? ""),\(status == "Cancelled" ? ago(40) : "")" }
        let rows = [row(1, "In", "Active", last: 29), row(2, "Thirty", "Active", last: 30), row(3, "Year", "Active", last: 365), row(4, "Over", "Active", last: 366), row(5, "Newin", "Active", joined: 60, last: 13),
                    row(6, "Newout", "Active", joined: 60, last: 14), row(7, "Froze", "Frozen", last: 50), row(8, "Nodate", "Active", last: nil), row(9, "Left", "Cancelled", last: 60), row(10, "Today", "Active", last: 0)]
        let read = try file(rows, on: day), pool = DailyPool(read, states: settings().states), t = ListRecord.sum(ListRecord.tallies(pool)), board = MemberBoard(pool: pool, book: DailyBook(), plan: DailyPlan(), today: day)
        func who(_ f: MemberFilter) -> [String] { board.rows(f).map { String(board.member($0).name.split(separator: " ")[0]) }.sorted() }
        check(who(.inactive) == ["Newout", "Thirty", "Year"] && who(.overAYear) == ["Over"], "a year to the day is still inactive, a day more isn't: \(who(.inactive)), \(who(.overAYear))")
        check(who(.frozen) == ["Froze"] && who(.noVisit) == ["Nodate"] && who(.counted) == ["In", "Newin", "Newout", "Over", "Thirty", "Today", "Year"], "who a share is a share of: \(who(.counted))")
        check(t.members == 9 && t.known == 7 && t.known + t.frozen + t.noVisit == t.members && t.visiting + t.quiet + t.overAYear == t.known, "and the groups add up: \(t)")
        check(DailySays.groups(t).map(\.count).reduce(0, +) == t.members && DailySays.groups(t).allSatisfy { board.count($0.filter) == $0.count }, "each one opens its own people: \(DailySays.groups(t).map { "\($0.count) \($0.name)" })")
        check(DailySays.share(t) == "43% is 3 of 7 members. The other 2 aren’t in that: 1 frozen and 1 with no visit date.", DailySays.share(t) ?? "nothing")
        // On the next list the one at a year to the day has passed it. They leave "inactive", and that is said.
        let next = try file(rows, on: "2026-12-31", after: read), later = DailyPool(next, states: settings().states), r = ListRecord.of(later, file: "b", since: pool)
        check(r.changes.filter { $0.kind == .overAYear }.map(\.name) == ["Year Lee"] && DailyPool(next).quiet.allSatisfy { $0.name != "Year Lee" }, "passing a year is one of the changes: \(r.changes.map { "\($0.kind) \($0.name)" })")
    }

    // Numbers are counted without going through everyone. They are the same numbers.
    do {
        let demo = PracticeGym.opened(today: day, seed: "practice"), plan = demo.book.plan(demo.pool, today: day, seed: "practice"), b = MemberBoard(pool: demo.pool, book: demo.book, plan: plan, today: day, record: demo.book.lists.last)
        var tried = 0, wrong: [String] = []
        let marks: [[MemberFilter.Mark]] = [[], [.followUpDue], [.followUp], [.notes], [.doNotContact], [.contacted(from: "2026-11-25", to: day)], [.back(from: "2026-10-01", to: day)], [.skipped(from: "0001-01-01", to: day)],
                                            [.canceled(from: "2026-11-24", to: day)], [.joined(from: "2026-11-24", to: day)], [.noVisitDate], [.noWayToReach], [.changed(.backIn)], [.changedSinceOK], [.contacted(from: "2026-11-25", to: day), .changed(.backIn)]]
        for g in [Set<MemberGroup>(), MemberGroup.members, [.inactive], [.former], [.gone], [.again]] { for s in [Set<MemberStand>(), [.today], [.needsOK, .later]] { for m in marks { for c in [nil, "Salem"] as [String?] {
            let f = MemberFilter(groups: g, stands: s, marks: Set(m), club: c), slow = b.indexes.filter { b.shows($0, f) }
            tried += 1
            if b.count(f) != slow.count || b.rows(f) != slow { wrong.append("\(f)") }
        } } } }
        check(wrong.isEmpty, "\(tried) filters count as many as they show: \(wrong.prefix(2))")
        for q in ["ann", "AN sa", "@example.com hawthorne", "555-01", "(503)", "100105", "zzz", "é", "5", " "] {
            let words = q.lowercased().split(separator: " ").map(String.init)
            let slow = b.indexes.filter { i in
                let m = b.member(i), all = "\(m.name) \(m.email) \(m.club) \(m.number)".lowercased(), phone = m.phone.filter(\.isNumber)
                return b.shows(i, MemberFilter(text: q)) && words.allSatisfy { w in all.contains(w) || (w.count >= 3 && w.allSatisfy { $0.isNumber || "()-+.".contains($0) } && phone.contains(w.filter(\.isNumber))) }
            }
            check(b.rows(MemberFilter(text: q)) == slow, "searching “\(q)” finds the same \(slow.count): \(b.rows(MemberFilter(text: q)).count)")
        }
        let byName = b.indexes.sorted { b.rank($0) < b.rank($1) }.map { b.member($0).name.lowercased() }
        check(byName == byName.sorted(), "and by name is by name")
    }

    // MARK: What a file is said to be missing, and what goes in a spreadsheet

    do {
        let s = settings()
        let rows = ["1,Ann,Ode,ann@x.com,503-555-0201,North,Active,2024-01-05,2026-11-01,", "1,Ann,Ode,ann@x.com,503-555-0201,North,Active,2024-01-05,2026-11-01,", "2,Bo,Pim,bo@x.com,,North,Active,,,",
                    "3,Cy,Rae,,,South,Active,2024-01-05,2026-10-01,", "4,Di,Sol,di@x.com,,South,Cancelled,2023-01-05,2026-09-01,", "5,Ed,Tam,ed@x.com,,,Active,2024-02-01,2026-12-20,"]
        let read = try file(rows, on: day), pool = DailyPool(read, states: s.states), c = ListCheck(read, pool: pool)
        func n(_ f: (ListCheck.Issue) -> Int?) -> Int { c.issues.lazy.compactMap(f).first ?? 0 }
        check(n { if case .noVisit(let n) = $0 { n } else { nil } } == 1 && n { if case .noEndDate(let n) = $0 { n } else { nil } } == 1 && n { if case .noJoinDate(let n) = $0 { n } else { nil } } == 1
              && n { if case .noWayToReach(let n) = $0 { n } else { nil } } == 1 && n { if case .merged(let n) = $0 { n } else { nil } } == 1 && n { if case .noLocation(let n) = $0 { n } else { nil } } == 1, "every gap in a file is counted: \(c.issues.map(\.title))")
        check(c.issues.first?.serious ?? false && c.issues.allSatisfy { !$0.title.isEmpty && !$0.meaning.isEmpty }, "the ones that matter most first")
        let whole = try file(["1,Ann,Ode,ann@x.com,503-555-0201,North,Active,2024-01-05,2026-12-20,"], on: day)
        check(ListCheck(whole, pool: DailyPool(whole, states: s.states)).issues.isEmpty, "a whole file has nothing said about it: \(ListCheck(whole, pool: DailyPool(whole, states: s.states)).issues.map(\.title))")
        let next = try file([rows[0], "7,Gus,Ulm,gus@x.com,,West,Active,2024-01-05,2027-01-19,"], on: "2027-01-20", after: read), lost = ListCheck(next, pool: DailyPool(next, states: s.states), since: pool)
        check(lost.issues.contains { if case .lostClubs(let c) = $0 { c == ["South"] } else { false } } && lost.issues.contains { if case .newClubs(let c) = $0 { c == ["West"] } else { false } }, "a location missing, and a new one, are named: \(lost.issues.map(\.title))")

        for bad in ["=1+1", "+15035550100", "-2", "@SUM(A1)", "\t=1+1", "\r=1", "  =cmd|' /C calc'!A0", "\u{FEFF}=1", "＝1", "00417", "123456789012345"] {
            check(CSV.text(bad) == "'" + bad, "kept as text in a spreadsheet: \(bad.debugDescription)")
        }
        for good in ["Ann Ode", "O’Neil", "ann@x.com", "(503) 555-0100", "417", "2026-12-24", "", "a=b", "0"] { check(CSV.text(good) == good, "left as it is: \(good)") }
        check(CSV.quoted(CSV.text("=HYPERLINK(\"x\",\"y\")")) == "\"'=HYPERLINK(\"\"x\"\",\"\"y\"\")\"", "and still one cell: \(CSV.quoted(CSV.text("=HYPERLINK(\"x\",\"y\")")))")
    }

    // MARK: The demo as it opens, and a big gym

    do {
        let start = Date()
        let demo = PracticeGym.opened(today: day, seed: "practice"), plan = demo.book.plan(demo.pool, today: day, seed: "practice")
        let record = demo.book.lists.last!, board = MemberBoard(pool: demo.pool, book: demo.book, plan: plan, today: day, record: record), r = demo.book.results()
        let due = board.count(.followUpsDue)
        check(demo.book.lists.count == 2 && record.earlier == "2026-11-26" && ListRecord.Kind.allCases.allSatisfy { record.count($0) > 0 }, "two lists, and something of every kind changed: \(ListRecord.Kind.allCases.map { "\($0) \(record.count($0))" })")
        check(plan.people.count == 20 && r.wroteEver > 100 && r.back > 20 && due == 2 && board.count(MemberFilter(marks: [.followUp])) == 4 && board.count(MemberFilter(marks: [.doNotContact])) == 2, "a month of outreach behind it: \(plan.people.count) today, \(r.wroteEver) contacted, \(r.back) back, \(due) due")
        check(plan.people.allSatisfy { demo.book.followUp(of: $0.keys) == nil } && r.alone > 20, "nobody on hold is on today's list: \(r.alone) left out")
        let wait = PlaybookKind.allCases.map { demo.book.waitingForOK($0, pool: demo.pool, today: day, seed: "practice") }
        check(wait[0].new > 5 && wait.allSatisfy { $0.new + $0.changed < 140 }, "some have become inactive since and wait to be looked at: \(wait)")
        // Every number about approval is about the same people: Home, the playbook's page, and the Members it opens.
        let views = PlaybookKind.allCases.map { demo.book.preview($0, pool: demo.pool, today: day, seed: "practice") }
        let said = MemberBoard(pool: demo.pool, book: demo.book, plan: plan, today: day, record: record, previews: views)
        for (v, w) in zip(views, wait) {
            let needs = said.rows(MemberFilter(groups: [v.kind.group], stands: [.needsOK])).map { said.member($0).id }, has = said.count(MemberFilter(groups: [v.kind.group], stands: [.today, .later]))
            check(Set(needs) == v.waiting && v.waiting.count == w.new + w.changed && v.approved == has && v.approved + v.waiting.count == v.recipients.count, "\(v.kind): \(v.waiting.count) waiting and \(v.approved) approved, the same everywhere: \(needs.count), \(has)")
            check(v.excluded.allSatisfy { e in said.count(MemberFilter(groups: [v.kind.group], stands: [e.why])) == e.count } && v.approved + v.waiting.count + v.doneToday + v.excluded.map(\.count).reduce(0, +) == v.total, "\(v.kind): and everyone else, by reason, up to \(v.total)")
            var after = demo.book
            after.apply(DailyBatch(at: "", by: "", playbooks: [after.approving(v, pool: demo.pool, today: day, by: "Dana")]))
            let now = after.preview(v.kind, pool: demo.pool, today: day, seed: "practice")
            check(now.waiting.isEmpty && now.approved == v.recipients.count && Set(now.recipients.map(\.id)) == Set(v.recipients.map(\.id)), "\(v.kind): approving adds just those \(v.waiting.count)")
        }
        for other in ["2026-12-29", "2027-02-27", "2027-07-05"] {
            let o = PracticeGym.opened(today: other, seed: "practice"), p = o.book.plan(o.pool, today: other, seed: "practice")
            check(p.people.count == 20 && o.book.results().back > 15 && ListRecord.Kind.allCases.allSatisfy { o.book.lists.last!.count($0) > 0 }, "the demo is whole on \(other) too: \(p.people.count) today, \(o.book.results().back) back")
        }
        print("  demo: \(plan.people.count) today, \(r.wroteEver) contacted, \(r.back) back, \(r.alone) left out; changed \(ListRecord.Kind.allCases.map { "\($0.rawValue) \(record.count($0))" }.joined(separator: ", ")); made in \(String(format: "%.2f", Date().timeIntervalSince(start))) s with three more")
    }
}

private extension String {
    /// The same every run, unlike `hashValue`.
    var hashValueStable: Int { utf8.reduce(7) { ($0 * 31 + Int($1)) % 1_000_003 } }
}

@MainActor
/// Prints what this build makes of a gym saved by another one.
func openDesk(_ url: URL) throws {
    let store = try Store(url: url), dec = JSONDecoder()
    guard let rec = try store.activeWorkspace(), let last = try store.latestRead(for: rec, source: "members") else { print("no gym in it"); return }
    let read = try dec.decode(MemberRead.self, from: last.1)
    let batches = try store.allReads(for: rec, source: DailyBatch.source).map { try dec.decode(DailyBatch.self, from: $0.1) }
    let book = DailyBook(batches), pool = DailyPool(read, states: book.settings.states), t = ListRecord.of(pool, file: read.file).all, r = book.results()
    print("\(rec.name): \(batches.count) saved steps, all read; its records check out: \(try store.verify(rec).isIntact)")
    print("settings: gym \(book.settings.gym), dues \(book.settings.dues), from \(book.settings.from), address kept \(!book.settings.address.isEmpty)")
    print("list of \(read.day): \(t)")
    print("contacted \(r.contacted), skipped \(r.skippedEver), came back \(r.back)")
    print("asked to stop: \(book.stops.count)")
    let day = read.day, plan = book.plan(pool, today: day, seed: rec.id)
    print("on today's list before anyone is approved: \(plan.people.count)")
    for k in PlaybookKind.allCases { let v = book.preview(k, pool: pool, today: day, seed: rec.id); print("  \(k): approved \(book.playbook(k).approval != nil), would be contacted \(v.recipients.count)") }
}
