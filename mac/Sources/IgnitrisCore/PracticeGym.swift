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
    public static func ahead(_ read: MemberRead, book: DailyBook, from today: String, seed: String, days: Int = 28)
        -> (today: String, read: MemberRead, batches: [DailyBatch]) {
        let start = DayNumber.of(today) ?? 0
        var book = book, batches: [DailyBatch] = []
        let pool = DailyPool(read, states: book.settings.states)
        for d in 0..<days {
            let day = DayNumber.text(start + d)
            let plan = book.plan(pool, today: day, seed: seed)
            let todo = plan.people.filter { book.touch(of: $0, on: day) == nil }
            guard !todo.isEmpty else { continue }
            let s = book.settings
            let touches = book.dealing(with: todo.map { p in
                (person: p, how: p.byEmail ? DailyHow.sent : .called, kind: DailyWords.kind(p, today: day),
                 subject: p.byEmail ? DailyWords.subject(p, s, today: day) : nil, body: p.byEmail ? DailyWords.body(p, s, today: day) : nil)
            }, in: plan, today: day)
            let b = DailyBatch(at: "\(day)T09:30:00", by: "Practice", touches: touches)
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
        batches.append(DailyBatch(at: "\(on)T09:00:00", by: "Practice", returns: returns, looked: on))
        return (on, new, batches)
    }
}
