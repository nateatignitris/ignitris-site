import Foundation

// A made-up gym to try Ignitris on: Riverside Strength, six locations around Portland and one in Boise. Its member
// list is made here from fixed numbers and moved to end today, and goes through the same reading, lists and counting as a real
// one. Nothing is sent, and nothing about it is stored.

public enum PracticeGym {
    public static let name = "Riverside Strength"
    public static let clubs = ["Hawthorne", "Beaverton", "Mill Pond", "Water Ave", "Salem", "Boise"]
    static let members = [642, 538, 421, 377, 246, 188]
    static let quiet = [118, 92, 71, 64, 39, 28]
    static let quits = [52, 43, 31, 28, 19, 15]

    public static var settings: DailySettings {
        var s = DailySettings()
        s.gym = name
        s.dues = 59
        s.samePrice = true
        s.joiningFee = 49
        // The demo gym makes every offer, so each can be seen. A real one starts with none.
        s.half = true
        s.noFee = true; s.offersAgreed = true
        s.coach = true
        s.states = Dictionary(uniqueKeysWithValues: clubs.map { ($0, $0 == "Boise" ? "ID" : "OR") })
        s.signer = "Dana"
        s.signers = ["Hawthorne": "Dana", "Beaverton": "Marcus", "Mill Pond": "Priya", "Water Ave": "Theo", "Salem": "June", "Boise": "Alex"]
        s.from = "hello@riversidestrength.example"
        s.address = "1420 SE Water Ave, Portland, OR 97214"
        return s
    }

    /// The same numbers every time, from a word.
    private struct Draw {
        let seed: String
        var n = 0
        mutating func unit() -> Double { n += 1; return Shuffle.unit("\(seed)|\(n)") }
        mutating func int(_ r: ClosedRange<Int>) -> Int { r.lowerBound + min(r.count - 1, Int(unit() * Double(r.count))) }
        mutating func pick(_ a: [String]) -> String { a[int(0...(a.count - 1))] }
    }

    static let firsts = ["Ava", "Noah", "Mia", "Liam", "Rosa", "Ethan", "Ivy", "Owen", "Nora", "Caleb", "Ruth", "Hugo", "Tess", "Amir", "Lena", "Jude", "Maya", "Reid", "Elsa", "Dean", "Clara", "Felix", "Iris", "Omar", "Wren", "Simon", "Alma", "Kofi", "June", "Mateo", "Hana", "Cole", "Zoe", "Emil", "Priya", "Grant", "Sofia", "Leo", "Naomi", "Paul", "Vera", "Andre", "Greta", "Sam", "Yuki", "Marco", "Dina", "Troy", "Esme", "Kai", "Lucia", "Ben", "Anya", "Joel", "Fern", "Rafael", "Holly", "Dev", "Molly", "Quinn"]
    static let lasts = ["Lindgren", "Reyes", "Okafor", "Tanaka", "Brennan", "Silva", "Novak", "Hale", "Farah", "Park", "Kowalski", "Andersen", "Murphy", "Doyle", "Castillo", "Whitman", "Osei", "Larsen", "Moreno", "Ferris", "Nakamura", "Becker", "Abbott", "Vargas", "Sutton", "Ibarra", "Keller", "Mehta", "Rowe", "Falk", "Duarte", "Pruitt", "Yates", "Bello", "Conway", "Haddad", "Ingram", "Joshi", "Kerr", "Lund", "Mercer", "Nolan", "Ortega", "Pace", "Quist", "Ramos", "Shah", "Thorne", "Ueda", "Vance", "Weiss", "Yoon", "Zeller", "Barlow", "Crane", "Dunn", "Ellery", "Frost", "Gallo", "Hirsch"]

    /// The practice gym's member list as it stands on `today`.
    public static func list(today: String) -> MemberRead {
        let now = DayNumber.of(today) ?? 0
        var out: [ImportedMember] = []
        var draw = Draw(seed: "riverside")
        func add(_ club: String, _ status: MemberStatus, joined: Int, last: Int?, ended: Int?) {
            let i = out.count
            // Every pair of a first and a last name comes up once before any comes up again.
            let first = firsts[i % firsts.count], last_ = lasts[(i / firsts.count * 7 + i * 11 + i / firsts.count) % lasts.count]
            let noEmail = draw.unit() < 0.09
            out.append(ImportedMember(
                id: i + 2, name: "\(first) \(last_)", email: noEmail ? "" : "\(first.lowercased()).\(last_.lowercased())\(i)@example.com",
                phone: String(format: "(503) 555-%04d", 100 + i % 9900), club: club, status: status, plan: "Monthly",
                joined: DayNumber.text(now - joined), lastVisit: last.map { DayNumber.text(now - $0) }, ended: ended.map { DayNumber.text(now - $0) },
                number: String(100_000 + i)))
        }
        func howLong() -> Int { let u = draw.unit(); return 95 + Int(u * u * 2400) }
        for (c, club) in clubs.enumerated() {
            for k in 0..<quiet[c] {
                if k % 6 == 1 {
                    // Joined lately and already slipping.
                    let joined = draw.int(32...88)
                    add(club, .active, joined: joined, last: draw.int(14...max(15, joined - 14)), ended: nil)
                } else {
                    let u = draw.unit(), last = 31 + Int(u * u * 230)
                    add(club, .active, joined: max(howLong(), last + 40), last: last, ended: nil)
                }
            }
            for k in quiet[c]..<members[c] {
                let isNew = k % 12 == 0
                add(club, .active, joined: isNew ? draw.int(3...85) : howLong(), last: isNew ? draw.int(0...3) : draw.int(0...20), ended: nil)
            }
            for _ in 0..<quits[c] {
                let gone = draw.int(36...350)
                add(club, .ended, joined: gone + howLong(), last: gone + draw.int(5...50), ended: gone)
            }
        }
        return read(out, today: today)
    }

    private static func read(_ members: [ImportedMember], today: String) -> MemberRead {
        MemberRead(file: "Practice members.csv", readAt: "\(today)T09:00:00", system: "Mindbody",
                   columns: [:], rows: members.count, skippedNoName: 0, unreadableDates: 0, members: members)
    }

    /// Four weeks on: everyone on the list has been written to, twenty a day, and a new list has come in. About a
    /// third of the people written to have been back, and about a fifth of the people left alone.
    /// The owner approves all three playbooks on the first day. `perDay` is how many they get to, and on `workdays`
    /// nobody does it at the weekend.
    public static func ahead(_ read: MemberRead, book: DailyBook, from today: String, seed: String, days: Int = 28, perDay: Int = 20, workdays: Bool = false)
        -> (today: String, read: MemberRead, batches: [DailyBatch]) {
        let start = DayNumber.of(today) ?? 0
        var book = book, batches: [DailyBatch] = []
        let pool = DailyPool(read, states: book.settings.states)
        let yes = DailyBatch(at: "\(today)T09:00:00", by: book.settings.signer, playbooks: approvals(book, pool: pool, today: today, seed: seed))
        book.apply(yes)
        batches.append(yes)
        for d in 0..<days {
            // 1970-01-01 was a Thursday, so Saturdays are 2 past a multiple of seven and Sundays 3.
            if workdays, [2, 3].contains((start + d) % 7) { continue }
            let day = DayNumber.text(start + d)
            let plan = book.plan(pool, today: day, seed: seed, limit: perDay)
            let todo = plan.people.filter { book.touch(of: $0, on: day) == nil }
            guard !todo.isEmpty else { continue }
            let s = book.settings
            let touches = book.dealing(with: todo.map { p in
                // Part of the demo's own month: now and then the front desk knows better and skips someone.
                let how = workdays && Shuffle.unit("skip|\(p.id)") < 0.06 ? DailyHow.skipped : p.byEmail ? .sent : .called
                return (person: p, how: how, kind: DailyWords.kind(p, today: day),
                        subject: how == .sent ? DailyWords.subject(p, s, today: day) : nil, body: how == .sent ? DailyWords.body(p, s, today: day) : nil)
            }, in: plan, today: day)
            let b = DailyBatch(at: "\(day)T09:30:00", by: book.settings.signer, touches: touches)
            book.apply(b)
            batches.append(b)
        }

        let end = start + days
        var byKey: [String: DailyTouch] = [:]
        for t in book.touches { for k in t.keys { byKey[k] = t } }
        var draw = Draw(seed: "riverside later")
        // Spread evenly instead of by luck, so the practice gym shows an ordinary month whatever day it is opened.
        var owed: [String: Double] = [:]
        let later = read.members.map { m -> ImportedMember in
            var m = m
            let u = draw.unit(), when = draw.unit(), keys = Identity.keys(m)
            if let t = keys.lazy.compactMap({ byKey[$0] }).first, let day = DayNumber.of(t.day) {
                let wrote = t.how == .sent || t.how == .called
                let chance = t.kind == .quit ? (wrote ? 0.12 : 0.05) : (wrote ? 0.36 : 0.22)
                let group = "\(t.kind == .quit)\(wrote)"
                owed[group, default: 0.5] += chance
                guard owed[group]! >= 1 else { return m }
                owed[group]! -= 1
                let back = min(end, day + 1 + Int(when * Double(max(1, end - day - 1))))
                if t.kind == .quit { m.status = .active; m.joined = DayNumber.text(back); m.ended = nil }
                m.lastVisit = DayNumber.text(back)
            } else if m.status == .active, let last = m.lastVisit.flatMap(DayNumber.of), start - last <= 20, u < 0.94 {
                // Everyone else keeps coming in, but for a few who have just stopped.
                m.lastVisit = DayNumber.text(end - Int(when * 13))
            }
            return m
        }
        let on = DayNumber.text(end)
        var new = Self.read(later, today: on)
        new.file = "Practice members, four weeks later.csv"
        let returns = book.lookFor(in: new)
        batches.append(DailyBatch(at: "\(on)T09:00:00", by: book.settings.signer, returns: returns, looked: on))
        return (on, new, batches)
    }

    /// All three playbooks approved for the people they reach today, as an owner would from their pages.
    public static func approvals(_ book: DailyBook, pool: DailyPool, today: String, seed: String, by: String = PracticeGym.settings.signer) -> [Playbook] {
        PlaybookKind.allCases.map { book.approving(book.preview($0, pool: pool, today: today, seed: seed), pool: pool, today: today, by: by) }
    }

    // MARK: The demo as it opens

    /// The practice gym with a month behind it: a list four weeks ago, about eight people contacted each workday, and a
    /// newer list today that shows who came back, who has stopped since, and a few things that don't add up.
    public static func opened(today: String, seed: String) -> (read: MemberRead, pool: DailyPool, book: DailyBook) {
        let start = DayNumber.text((DayNumber.of(today) ?? 0) - 28)
        var first = list(today: start)
        longGone(&first, on: start)
        let states = settings.states, before = DailyPool(first, states: states)
        var book = DailyBook([DailyBatch(at: "\(start)T08:30:00", by: settings.signer, settings: settings, listed: .of(before, file: first.file))])
        let month = ahead(first, book: book, from: start, seed: seed, perDay: 8, workdays: true)
        for b in month.batches { book.apply(b) }
        var read = stirred(month.read, book: book, today: today)
        read.file = "Practice members, this week.csv"
        let pool = DailyPool(read, states: states)
        book.apply(DailyBatch(at: "\(today)T08:30:00", by: settings.signer, looked: today, listed: .of(pool, file: read.file, since: before)))
        for b in desk(book, pool: pool, today: today, seed: seed) { book.apply(b) }
        return (read, pool, book)
    }

    /// Four members who were last in close to a year before the first of the two lists, so that they pass it by the second.
    private static func longGone(_ read: inout MemberRead, on day: String) {
        let now = DayNumber.of(day) ?? 0
        func away(_ i: Int) -> Int { read.members[i].lastVisit.flatMap(DayNumber.of).map { now - $0 } ?? 0 }
        let long = read.members.indices.filter { read.members[$0].status == .active && (90...300).contains(away($0)) && read.members[$0].joined.flatMap(DayNumber.of).map { now - $0 > 420 } ?? false }
        for (n, i) in long.sorted(by: { (away($0), $0) > (away($1), $1) }).prefix(4).enumerated() { read.members[i].lastVisit = DayNumber.text(now - 340 - n * 5) }
    }

    /// What else happens in a month: people cancel, freeze and join, a few rows are missing something, one person is on
    /// it twice, one has a new surname, and two aren't there at all.
    private static func stirred(_ read: MemberRead, book: DailyBook, today: String) -> MemberRead {
        var out = read, draw = Draw(seed: "riverside month"), n = 0
        let now = DayNumber.of(today) ?? 0
        let contacted = Set(book.touches.flatMap(\.keys))
        var gone = Set<Int>(), twice: ImportedMember?
        for i in out.members.indices where out.members[i].status == .active && contacted.isDisjoint(with: Identity.keys(out.members[i])) {
            let u = draw.unit(), late = draw.int(1...26)
            guard let last = out.members[i].lastVisit.flatMap(DayNumber.of), now - last < 25 else { continue }
            n += 1
            if u < 0.016 { out.members[i].status = .ended; out.members[i].ended = DayNumber.text(now - late); out.members[i].lastVisit = DayNumber.text(min(last, now - late)) }
            else if u < 0.020 { out.members[i].status = .frozen }
            else if u > 0.997 { out.members[i].lastVisit = nil }
            else if n == 40 || n == 900 { gone.insert(i) }
            else if n == 300 { out.members[i].name = (out.members[i].name.split(separator: " ").first.map(String.init) ?? "") + " Marsh" }
            else if n == 520 { twice = out.members[i] }
        }
        out.members = out.members.indices.filter { !gone.contains($0) }.map { out.members[$0] }
        for k in 0..<46 {
            let club = clubs[[0, 1, 2, 3, 0, 1, 4, 5][k % 8]], first = firsts[(k * 13 + 5) % firsts.count], last = lasts[(k * 17 + 3) % lasts.count], joined = draw.int(1...26)
            out.members.append(ImportedMember(id: 9000 + k, name: "\(first) \(last)", email: "\(first.lowercased()).\(last.lowercased()).new\(k)@example.com",
                                              phone: String(format: "(503) 556-%04d", 200 + k), club: club, status: .active, plan: "Monthly",
                                              joined: DayNumber.text(now - joined), lastVisit: DayNumber.text(now - draw.int(0...min(joined, 12))), number: String(109_000 + k)))
        }
        // The same person on a second row, typed in again without a number or an email address.
        if var t = twice { t.id = 9100; t.number = nil; t.email = ""; t.plan = "Class pack"; out.members.append(t) }
        out.rows = out.members.count
        return out
    }

    /// What the front desk has written down, and who is being left until a day.
    private static func desk(_ book: DailyBook, pool: DailyPool, today: String, seed: String) -> [DailyBatch] {
        let now = DayNumber.of(today) ?? 0
        func day(_ d: Int) -> String { DayNumber.text(now + d) }
        let plan = book.plan(pool, today: today, seed: seed), later = plan.laterPeople
        func who(_ club: String, _ n: Int) -> DailyPerson? { later.filter { $0.club == club && !$0.quit }.dropFirst(n).first }
        var notes: [DailyNote] = [], ups: [DailyFollowUp] = []
        func wait(_ p: DailyPerson?, _ made: Int, _ due: Int, _ what: String) {
            guard let p else { return }
            ups.append(DailyFollowUp(id: "f\(ups.count)", made: day(made), due: day(due), what: what, by: settings.signers[p.club] ?? settings.signer, keys: p.keys, name: p.name, club: p.club))
        }
        func note(_ keys: [String], _ name: String, _ club: String, _ made: Int, _ text: String) {
            notes.append(DailyNote(id: "n\(notes.count)", day: day(made), by: settings.signers[club] ?? settings.signer, text: text, keys: keys, name: name, club: club))
        }
        wait(plan.people.first { !$0.quit && $0.club == "Beaverton" }, -14, 0, "Was on vacation. Asked us to check in once they’re back.")
        wait(who("Hawthorne", 1), -9, -1, "Said work is busy until the holidays. Call about the 6 am class.")
        wait(who("Salem", 0), -5, 9, "Away until January.")
        wait(who("Mill Pond", 1), -3, 19, "Knee surgery. Doctor cleared them for mid-January.")
        for (i, t) in book.touches.filter({ $0.how == .called }).prefix(4).enumerated() {
            note(t.keys, t.name, t.club, (DayNumber.of(t.day) ?? now) - now, ["Left a voicemail.", "Wants to know about childcare hours.", "Moved to nights at work. Likes the 9 pm open gym.", "Happy with us, just had a new baby."][i])
        }
        let replied = book.touches.filter { $0.how == .sent && book.returns[$0.id] == nil }.dropFirst(11).prefix(2)
        return [DailyBatch(at: "\(today)T08:40:00", by: settings.signer, stops: replied.map { DailyStop(day: day(-6), name: $0.name, keys: $0.keys) }, notes: notes, followUps: ups)]
    }
}
