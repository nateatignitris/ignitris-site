import Foundation

// What each member list showed, and what had changed since the one before it.
//
// Two lists are compared person by person, by the ways a person is recognised (see Identity) and never by name alone.
// Someone the newer list doesn't have isn't taken to have left, and someone who looks like a person from the earlier
// list but can't be shown to be them is said to be unclear and left for the gym to sort out.

public struct ListRecord: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Hashable {
        /// Came in before, and hasn't lately.
        case nowInactive
        /// Was inactive, and hasn't been in for over a year now. They leave that number, so it is said.
        case overAYear
        /// Hadn't been coming in, and has now.
        case backIn
        case canceled
        /// Had canceled, and is a member again.
        case rejoined
        case froze
        case joined
        /// On the earlier list as a member, and not on this one at all.
        case missing
        /// Not found, but someone with the same member number or email is there under another name.
        case unclear
    }

    public struct Change: Codable, Sendable, Hashable {
        public var kind: Kind
        public var keys: [String]
        public var name: String
        public var club: String
        /// For someone unclear: the name now beside their number or address.
        public var other: String?
        public init(kind: Kind, keys: [String], name: String, club: String, other: String? = nil) {
            self.kind = kind; self.keys = keys; self.name = name; self.club = club; self.other = other
        }
    }

    /// One location on one list.
    public struct Tally: Codable, Sendable, Hashable, Identifiable {
        public var club: String
        public var members = 0
        public var visiting = 0
        public var inactive = 0
        /// New members who stopped coming, and everyone who joined in the last 90 days and has a visit date.
        public var newQuiet = 0
        public var newAll = 0
        public var overAYear = 0
        public var noVisit = 0
        public var frozen = 0
        /// Canceled in the past year, and in the 30 days before the list.
        public var former = 0
        public var canceled30 = 0
        public var id: String { club }
        public init(club: String) { self.club = club }

        /// Members it can be said of whether they come in: a membership that isn't on hold, and a visit date. Every share
        /// inactive is a share of these. With `frozen` and `noVisit` they are all of `members`.
        public var known: Int { visiting + inactive + newQuiet + overAYear }
        /// Members with no recent visit, new ones included. Those away over a year are in `known` and not in this.
        public var quiet: Int { inactive + newQuiet }
    }

    public var day: String
    public var file: String
    /// The day of the list it was compared with. Nil for a gym's first.
    public var earlier: String?
    public var clubs: [Tally]
    public var changes: [Change]

    public init(day: String, file: String, earlier: String?, clubs: [Tally], changes: [Change]) {
        self.day = day; self.file = file; self.earlier = earlier; self.clubs = clubs; self.changes = changes
    }

    public func count(_ k: Kind, at club: String? = nil) -> Int { changes.reduce(0) { $0 + ($1.kind == k && (club == nil || $1.club == club) ? 1 : 0) } }

    /// The whole gym.
    public var all: Tally { Self.sum(clubs) }
    public static func sum(_ t: [Tally]) -> Tally {
        t.reduce(into: Tally(club: "")) { a, b in
            a.members += b.members; a.visiting += b.visiting; a.inactive += b.inactive; a.newQuiet += b.newQuiet; a.newAll += b.newAll
            a.overAYear += b.overAYear; a.noVisit += b.noVisit; a.frozen += b.frozen; a.former += b.former; a.canceled30 += b.canceled30
        }
    }

    /// Locations the earlier list had members at and this one has nobody from.
    public func lost(since before: [Tally]) -> [String] {
        let now = Set(clubs.filter { $0.members + $0.former > 0 }.map(\.club))
        return before.filter { $0.members > 0 && !now.contains($0.club) && !$0.club.isEmpty }.map(\.club)
    }
}

public extension ListRecord {
    static func tallies(_ pool: DailyPool) -> [Tally] {
        var by: [String: Tally] = [:]
        let now = DayNumber.of(pool.day) ?? 0
        for m in pool.everyone {
            func add(_ change: (inout Tally) -> Void) { change(&by[m.club, default: Tally(club: m.club)]) }
            if MemberGroup.members.contains(m.group) { add { $0.members += 1 } }
            let isNew = m.joined.flatMap(DayNumber.of).map { now - $0 >= 0 && now - $0 < Drifting.newDays } ?? false
            switch m.group {
            case .visiting: add { $0.visiting += 1; if isNew { $0.newAll += 1 } }
            case .inactive: add { $0.inactive += 1 }
            case .new: add { $0.newQuiet += 1; $0.newAll += 1 }
            case .overAYear: add { $0.overAYear += 1 }
            case .noVisit: add { $0.noVisit += 1 }
            case .frozen: add { $0.frozen += 1 }
            case .former:
                let late = m.ended.flatMap(DayNumber.of).map { now - $0 <= 30 } ?? false
                add { $0.former += 1; if late { $0.canceled30 += 1 } }
            case .formerOld, .formerNoDate, .unknown, .again, .gone: break
            }
        }
        return by.values.sorted { $0.club < $1.club }
    }

    /// What `new` shows, and what changed in it since `old`.
    static func of(_ new: DailyPool, file: String, since old: DailyPool? = nil) -> ListRecord {
        var out = ListRecord(day: new.day, file: file, earlier: old?.day, clubs: tallies(new), changes: [])
        guard let old else { return out }
        var met = Set<Int>(), lost: [RosterMember] = []
        func say(_ k: Kind, _ m: RosterMember, _ other: String? = nil) { out.changes.append(Change(kind: k, keys: m.keys, name: m.name, club: m.club, other: other)) }
        let coming: Set<MemberGroup> = [.visiting], away: Set<MemberGroup> = [.inactive, .new, .overAYear], left: Set<MemberGroup> = [.former, .formerOld, .formerNoDate]
        for was in old.everyone where was.group != .again && was.group != .unknown {
            guard let i = new.row(of: was.keys) else { if MemberGroup.members.contains(was.group) { lost.append(was) }; continue }
            met.insert(i)
            let m = new.everyone[i]
            if MemberGroup.members.contains(was.group) {
                if left.contains(m.group) { say(.canceled, m) }
                else if m.group == .frozen { if was.group != .frozen { say(.froze, m) } }
                else if coming.contains(m.group) { if away.contains(was.group) { say(.backIn, m) } }
                else if MemberGroup.quiet.contains(m.group), !away.contains(was.group) { say(.nowInactive, m) }
                else if m.group == .overAYear, was.group != .overAYear { say(.overAYear, m) }
            } else if left.contains(was.group), MemberGroup.members.contains(m.group) { say(.rejoined, m) }
        }
        // People only the newer list has, by the number or address alone: a new surname looks like this.
        var byNumber: [String: Int] = [:], byEmail: [String: Int] = [:], fresh: [Int] = []
        for (i, m) in new.everyone.enumerated() where !met.contains(i) && m.group != .again && m.group != .unknown {
            fresh.append(i)
            if !m.number.isEmpty { byNumber[Identity.fold(m.number)] = i }
            if !m.address.isEmpty, !m.standIn { byEmail[m.address] = i }
        }
        var unsure = Set<Int>()
        for m in lost {
            let i = (m.number.isEmpty ? nil : byNumber[Identity.fold(m.number)]) ?? (m.address.isEmpty || m.standIn ? nil : byEmail[m.address])
            if let i { unsure.insert(i); say(.unclear, m, new.everyone[i].name) } else { say(.missing, m) }
        }
        for i in fresh where !unsure.contains(i) && MemberGroup.members.contains(new.everyone[i].group) { say(.joined, new.everyone[i]) }
        return out
    }
}
