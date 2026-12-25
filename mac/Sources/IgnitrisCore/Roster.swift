import Foundation

// Everyone on the newest member list, each once, with where they stand and what has been done about them.
//
// The home page, the member list, the location table and the playbooks all count with `MemberBoard.count(filter)` and
// open `MemberBoard.rows(filter)`, so a number and the people behind it can't disagree. And where someone stands for
// outreach comes from the same rules that make today's list (see DailyBook.barred), so nobody shown as left out can
// be sent anything.

/// What the member list says about someone.
public enum MemberGroup: String, Sendable, CaseIterable, Hashable {
    /// An active membership, and in lately.
    case visiting
    /// An active membership with no recent visit.
    case inactive
    /// The same, for one who joined in the last 90 days.
    case new
    /// An active membership with no visit in over a year.
    case overAYear
    /// An active membership whose last visit the list doesn't give.
    case noVisit
    /// An active membership on hold.
    case frozen
    /// Canceled in the past year.
    case former
    /// Canceled longer ago than that.
    case formerOld
    /// Canceled, with no day for it or one still to come.
    case formerNoDate
    /// The list doesn't say whether they are a member.
    case unknown
    /// Another row for someone already counted, or one that could be either of two people. Never contacted.
    case again
    /// Not on the newest list, but on the one before it, or contacted, written about or stopped before.
    case gone

    /// Still a member.
    public static let members: Set<MemberGroup> = [.visiting, .inactive, .new, .overAYear, .noVisit, .frozen]
    public static let quiet: Set<MemberGroup> = [.inactive, .new]
}

/// Where someone stands for outreach: the one thing that is true of them today.
public enum MemberStand: String, Sendable, CaseIterable, Hashable {
    /// On today's list, still to do.
    case today
    case contactedToday, skippedToday
    /// To come up on a later day.
    case later
    /// The owner hasn't approved a message to them as they are now.
    case needsOK
    case paused
    /// The playbook's rules leave them out.
    case outsideRules
    /// The member list is too old to go by.
    case staleList
    /// To be left alone until a day someone chose.
    case followUp
    /// That day has come. They wait for someone to look at the note.
    case followUpDue
    /// Left out at random, to compare with.
    case leftOut
    /// Contacted lately, or once already since they canceled.
    case contacted
    case skipped
    case doNotContact
    case noContact
    case sharedInbox
    case justLeft, noState, stateRules
    /// Not someone outreach is for.
    case none

    /// Can be contacted, today or later.
    public static let ready: Set<MemberStand> = [.today, .later]
}

/// One row of the member list, as read, and what it means.
public struct RosterMember: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let email: String
    public let phone: String
    public let club: String
    public let plan: String
    public let number: String
    public let group: MemberGroup
    public let joined: String?
    public let lastVisit: String?
    public let ended: String?
    public let keys: [String]
    /// The address the way Identity writes one.
    let address: String
    /// The address is one the front desk types for many people, not theirs.
    public let standIn: Bool
    /// Why they can't come up, when that is known from the list alone.
    let held: DailyPool.Held?

    init(id: String, name: String, email: String = "", phone: String = "", club: String = "", plan: String = "", number: String = "", group: MemberGroup,
         joined: String? = nil, lastVisit: String? = nil, ended: String? = nil, keys: [String], standIn: Bool = false, held: DailyPool.Held? = nil) {
        self.id = id; self.name = name; self.email = email; self.phone = phone; self.club = club; self.plan = plan; self.number = number
        self.group = group; self.joined = joined; self.lastVisit = lastVisit; self.ended = ended; self.keys = keys
        self.address = email.trimmed.lowercased(); self.standIn = standIn; self.held = held
    }

    /// The day the member list is about for them: when they canceled, or last came in.
    public var since: String? { switch group { case .former, .formerOld, .formerNoDate: ended ?? lastVisit; default: lastVisit } }
}

/// Which people to show. Everything in it has to be true of them.
public struct MemberFilter: Sendable, Hashable {
    public enum Mark: Sendable, Hashable {
        /// A follow-up is due today or before.
        case followUpDue
        case followUp
        case notes
        case doNotContact
        /// Emailed or called on these days.
        case contacted(from: String, to: String)
        case emailed(from: String, to: String)
        case called(from: String, to: String)
        case skipped(from: String, to: String)
        /// Contacted on these days, and seen on a newer list to have come in or joined again since.
        case back(from: String, to: String)
        /// Canceled on these days.
        case canceled(from: String, to: String)
        case joined(from: String, to: String)
        case noVisitDate, noJoinDate, noEndDate, noWayToReach, noLocation
        /// What the newest list changed about them.
        case changed(ListRecord.Kind)
        /// The approval they had no longer fits: a new address, absence, location or offer.
        case changedSinceOK
    }
    /// One location, or nil for the whole gym.
    public var club: String?
    public var text = ""
    public var groups: Set<MemberGroup> = []
    public var stands: Set<MemberStand> = []
    public var marks: Set<Mark> = []
    public init(groups: Set<MemberGroup> = [], stands: Set<MemberStand> = [], marks: Set<Mark> = [], text: String = "", club: String? = nil) {
        self.groups = groups; self.stands = stands; self.marks = marks; self.text = text; self.club = club
    }
    /// The same people, at one location.
    public func at(_ club: String?) -> MemberFilter { var f = self; f.club = club; return f }
    /// Nothing asked of them but, perhaps, where they are.
    public var isEmpty: Bool { text.trimmed.isEmpty && groups.isEmpty && stands.isEmpty && marks.isEmpty }

    public static let members = MemberFilter(groups: MemberGroup.members)
    public static let inactive = MemberFilter(groups: MemberGroup.quiet)
    public static let new = MemberFilter(groups: [.new])
    public static let former = MemberFilter(groups: [.former])
    public static let overAYear = MemberFilter(groups: [.overAYear])
    public static let frozen = MemberFilter(groups: [.frozen])
    public static let noVisit = MemberFilter(groups: [.noVisit])
    /// Those the share inactive is a share of (see ListRecord.Tally.known).
    public static let counted = MemberFilter(groups: [.visiting, .inactive, .new, .overAYear])
    public static let ready = MemberFilter(stands: MemberStand.ready)
    public static let today = MemberFilter(stands: [.today])
    public static let followUpsDue = MemberFilter(marks: [.followUpDue])
}

/// The same people, ready to be searched and put in order. Made once with the list, so typing a name or turning a page
/// doesn't go through tens of thousands of names again.
final class MemberIndex: Sendable {
    /// Rows by name, and where each row comes in that order.
    let byName: [Int], rank: [Int]
    let rowOf: [String: Int]
    /// Rows with a day they canceled.
    let left: [Int]
    private let words: Lines, digits: Lines

    /// One line for each row, back to back.
    private struct Lines: Sendable {
        var text: [UInt8] = [], ends: [Int] = []
        mutating func add(_ s: String) { text.append(contentsOf: s.utf8); ends.append(text.count) }
        func has(_ i: Int, _ w: [UInt8]) -> Bool {
            let from = i == 0 ? 0 : ends[i - 1]
            return text.withUnsafeBytes { t in w.withUnsafeBytes { w in memmem(t.baseAddress.map { $0 + from }, ends[i] - from, w.baseAddress, w.count) != nil } }
        }
    }

    init(_ people: [RosterMember]) {
        let names = people.map { $0.name.lowercased() }
        byName = people.indices.sorted { (names[$0], $0) < (names[$1], $1) }
        var r = [Int](repeating: 0, count: people.count), at = [String: Int](minimumCapacity: people.count), w = Lines(), d = Lines(), l: [Int] = []
        for (n, i) in byName.enumerated() { r[i] = n }
        for (i, m) in people.enumerated() {
            if at[m.id] == nil { at[m.id] = i }
            if m.ended != nil { l.append(i) }
            w.add(Self.plain("\(m.name) \(m.email) \(m.club) \(m.number)"))
            d.add(Identity.phone(m.phone))
        }
        rank = r; rowOf = at; left = l; words = w; digits = d
    }

    private static func plain(_ s: String) -> String { s.lowercased().precomposedStringWithCanonicalMapping }

    /// Something typed in the search, word by word. Every word has to be found, in any order.
    struct Search {
        fileprivate let words: [(all: [UInt8], digits: [UInt8]?)]
        init(_ text: String) {
            words = MemberIndex.plain(text).split(whereSeparator: \.isWhitespace).map { w in
                let number = w.filter(\.isNumber)
                return (Array(w.utf8), w.count >= 3 && !number.isEmpty && w.allSatisfy { $0.isNumber || "()-+.".contains($0) } ? Array(number.utf8) : nil)
            }
        }
        var isEmpty: Bool { words.isEmpty }
    }
    func matches(_ i: Int, _ s: Search) -> Bool { s.words.allSatisfy { w in words.has(i, w.all) || w.digits.map { digits.has(i, $0) } ?? false } }
}

/// Everyone, as things stand today. One for the whole gym: a location is a filter on it, like any other.
public struct MemberBoard: Sendable {
    public let today: String
    private let everyone: [RosterMember]
    /// People who were contacted, noted or stopped and aren't on the newest list.
    private let gone: [RosterMember]
    private var stands: [MemberStand]
    private var contacts: [Int: [DailyTouch]] = [:]
    private var back: [Int: [DailyReturn]] = [:]
    private var notesAt: [Int: [DailyNote]] = [:]
    private var openAt: [Int: DailyFollowUp] = [:]
    private var closedAt: [Int: [DailyFollowUp]] = [:]
    private var stopped = Set<Int>()
    private var changes: [Int: ListRecord.Change] = [:]
    private var changedSinceOK = Set<Int>()
    private let index: MemberIndex, goneIndex: MemberIndex
    /// How many there are of each kind at each location, so a number doesn't take a walk through everyone.
    private struct Cell: Hashable { let club: String, group: MemberGroup, stand: MemberStand }
    private var cells: [Cell: Int] = [:]

    /// Where someone comes when everyone is put in order of name.
    public func rank(_ i: Int) -> Double {
        if i < everyone.count { return Double(index.rank[i]) }
        let name = gone[i - everyone.count].name.lowercased()
        var a = 0, b = index.byName.count
        while a < b { let m = (a + b) / 2; if everyone[index.byName[m]].name.lowercased() < name { a = m + 1 } else { b = m } }
        return Double(a) - 0.5
    }

    public var indexes: Range<Int> { 0..<(everyone.count + gone.count) }
    public func member(_ i: Int) -> RosterMember { i < everyone.count ? everyone[i] : gone[i - everyone.count] }
    public func stand(_ i: Int) -> MemberStand { stands[i] }
    /// Emails, calls and skips, newest first. Being left out at random is not one.
    public func contacts(_ i: Int) -> [DailyTouch] { (contacts[i] ?? []).filter { $0.how != .alone }.reversed() }
    public func leftOutOn(_ i: Int) -> String? { contacts[i]?.last { $0.how == .alone }?.day }
    public func returns(_ i: Int) -> [DailyReturn] { back[i] ?? [] }
    public func notes(_ i: Int) -> [DailyNote] { (notesAt[i] ?? []).reversed() }
    public func followUp(_ i: Int) -> DailyFollowUp? { openAt[i] }
    public func followUpsDone(_ i: Int) -> [DailyFollowUp] { (closedAt[i] ?? []).reversed() }
    /// What the newest list changed about them.
    public func change(_ i: Int) -> ListRecord.Change? { changes[i] }
    /// They, or someone who reads the same inbox, asked for no more.
    public func isStopped(_ i: Int) -> Bool { stopped.contains(i) }

    /// - Parameters:
    ///   - pool: the whole gym.
    ///   - plan: today's list for all of it.
    ///   - record: what the newest list changed.
    ///   - previews: each playbook as it stands. Someone not approved yet whom a yes would still leave out is said to be
    ///     left out, so those who need approval here are the same people as on the playbook's page.
    public init(pool: DailyPool, book: DailyBook, plan: DailyPlan, today: String, record: ListRecord? = nil, previews: [PlaybookPreview] = []) {
        self.today = today
        everyone = pool.everyone
        index = pool.index
        var lost: [RosterMember] = [], lostAt: [String: Int] = [:]
        let base = pool.everyone.count
        // What two people share is no way to tell whose a note or an email was, even once a newer list has only one of them.
        let mixed = book.mixed.union(Identity.shared(pool.everyone.map(\.keys), oneList: true)).union(Identity.shared(pool.everyone.map(\.keys) + book.touches.map(\.keys) + book.notes.map(\.keys) + book.followUps.map(\.keys) + book.stops.map(\.keys)))
        /// Whose row this is. Surest way to recognise them first, and never a row that is plainly someone else.
        func row(_ keys: [String], name: String, club: String) -> Int {
            if let i = pool.row(of: keys, but: mixed) { return i }
            for k in keys where !mixed.contains(k) { if let i = lostAt[k], !Identity.apart(keys, lost[i].keys) { for k in keys where lostAt[k] == nil { lostAt[k] = i }; return base + i } }
            let i = lost.count
            lost.append(RosterMember(id: "gone|\(keys.first ?? name)|\(i)", name: name, email: keys.lazy.compactMap(Identity.address).first ?? "", club: club, group: .gone, keys: keys))
            for k in keys where lostAt[k] == nil { lostAt[k] = i }
            return base + i
        }
        for t in book.touches {
            // Someone only ever left out, and gone since, has nothing to show.
            if t.how == .alone, pool.row(of: t.keys, but: mixed) == nil { continue }
            let i = row(t.keys, name: t.name, club: t.club)
            contacts[i, default: []].append(t)
            if let r = book.returns[t.id] { back[i, default: []].append(r) }
        }
        for n in book.notes { notesAt[row(n.keys, name: n.name, club: n.club), default: []].append(n) }
        for f in book.followUps {
            let i = row(f.keys, name: f.name, club: f.club)
            if f.closed == nil { openAt[i] = f } else if f.closed?.how != .moved { closedAt[i, default: []].append(f) }
        }
        for s in book.stops { stopped.insert(row(s.keys, name: s.name, club: "")) }
        for c in record?.changes ?? [] { let i = row(c.keys, name: c.name, club: c.club); if changes[i] == nil { changes[i] = c } }
        gone = lost
        goneIndex = MemberIndex(lost)
        if !book.stops.isEmpty {
            for (i, m) in pool.everyone.enumerated() where !stopped.contains(i) && (book.hasStopped(m.keys) || (!m.address.isEmpty && !m.standIn && book.hasStopped(address: m.address))) { stopped.insert(i) }
        }

        var s = [MemberStand](repeating: .none, count: base + lost.count)
        let later = Set(plan.laterPeople.map(\.id)), aside = Set(plan.asidePeople.map(\.id)), shared = Set(plan.sharedPeople.map(\.id))
        var listed: [String: MemberStand] = [:], wouldStay: [String: MemberStand] = [:]
        for v in previews { for p in v.aside { wouldStay[p.id] = .leftOut }; for p in v.shared { wouldStay[p.id] = .sharedInbox } }
        for p in plan.people {
            switch book.touch(of: p, on: today)?.how {
            case .sent, .called: listed[p.id] = .contactedToday
            case .skipped: listed[p.id] = .skippedToday
            case .alone, nil: listed[p.id] = .today
            }
        }
        for i in pool.counted {
            let m = pool.everyone[i]
            if let h = m.held { s[i] = h.stand; continue }
            guard let p = pool.person(i) else { s[i] = .noContact; continue }
            if let on = listed[m.id] { s[i] = on; continue }
            if let why = book.barred(p, on: today, list: pool.day) {
                s[i] = why == .needsOK ? wouldStay[m.id] ?? why : why
                if s[i] == .needsOK, book.cover(p) == .changed { changedSinceOK.insert(i) }
                continue
            }
            s[i] = later.contains(m.id) ? .later : aside.contains(m.id) ? .leftOut : shared.contains(m.id) ? .sharedInbox : .none
        }
        stands = s
        for i in indexes { cells[Cell(club: club(i), group: group(i), stand: s[i]), default: 0] += 1 }
    }

    private func club(_ i: Int) -> String { i < everyone.count ? everyone[i].club : gone[i - everyone.count].club }
    private func group(_ i: Int) -> MemberGroup { i < everyone.count ? everyone[i].group : gone[i - everyone.count].group }

    // MARK: Who a filter shows

    public func shows(_ i: Int, _ f: MemberFilter) -> Bool {
        guard fits(Cell(club: club(i), group: group(i), stand: stands[i]), f) else { return false }
        if f.marks.isEmpty { return true }
        let m = member(i)
        return f.marks.allSatisfy { has(i, m, $0) }
    }

    private func fits(_ c: Cell, _ f: MemberFilter) -> Bool {
        if let club = f.club, c.club != club { return false }
        // Second rows and people no longer listed are there to be found, not to be counted with everyone.
        if f.groups.isEmpty { if c.group == .gone || c.group == .again, f.marks.isEmpty, f.text.trimmed.isEmpty { return false } } else if !f.groups.contains(c.group) { return false }
        return f.stands.isEmpty || f.stands.contains(c.stand)
    }

    /// Everyone a filter could show, where one of its marks says who that is at most.
    private func candidates(_ f: MemberFilter) -> [Int]? {
        var out: [Int]?
        for k in f.marks {
            let c: [Int]? = switch k {
            case .followUpDue, .followUp: Array(openAt.keys)
            case .notes: Array(notesAt.keys)
            case .doNotContact: Array(stopped)
            case .contacted, .emailed, .called, .skipped: Array(contacts.keys)
            case .back: Array(back.keys)
            case .canceled: index.left
            case .changed: Array(changes.keys)
            case .changedSinceOK: Array(changedSinceOK)
            case .joined, .noVisitDate, .noJoinDate, .noEndDate, .noWayToReach, .noLocation: nil
            }
            if let c, c.count < out?.count ?? .max { out = c }
        }
        return out
    }

    private func has(_ i: Int, _ m: RosterMember, _ k: MemberFilter.Mark) -> Bool {
        func on(_ day: String?, _ a: String, _ b: String) -> Bool { day.map { $0 >= a && $0 <= b } ?? false }
        func did(_ a: String, _ b: String, _ how: (DailyHow) -> Bool) -> Bool { (contacts[i] ?? []).contains { how($0.how) && on($0.day, a, b) } }
        switch k {
        case .followUpDue: return openAt[i].map { $0.due <= today } ?? false
        case .followUp: return openAt[i] != nil
        case .notes: return !(notesAt[i] ?? []).isEmpty
        case .doNotContact: return stopped.contains(i)
        case .contacted(let a, let b): return did(a, b) { $0 == .sent || $0 == .called }
        case .emailed(let a, let b): return did(a, b) { $0 == .sent }
        case .called(let a, let b): return did(a, b) { $0 == .called }
        case .skipped(let a, let b): return did(a, b) { $0 == .skipped }
        case .back(let a, let b):
            guard let r = back[i] else { return false }
            let ids = Set(r.map(\.touch))
            return (contacts[i] ?? []).contains { ($0.how == .sent || $0.how == .called) && on($0.day, a, b) && ids.contains($0.id) }
        case .canceled(let a, let b): return m.group != .gone && on(m.ended, a, b) && !MemberGroup.members.contains(m.group)
        case .joined(let a, let b): return MemberGroup.members.contains(m.group) && on(m.joined, a, b)
        case .noVisitDate: return m.group == .noVisit
        case .noJoinDate: return m.joined == nil && MemberGroup.members.contains(m.group)
        case .noEndDate: return m.group == .formerNoDate
        case .noWayToReach: return stands[i] == .noContact
        case .noLocation: return m.club.isEmpty && m.group != .gone
        case .changed(let k): return changes[i]?.kind == k
        case .changedSinceOK: return changedSinceOK.contains(i)
        }
    }

    public func count(_ f: MemberFilter) -> Int {
        if !f.text.trimmed.isEmpty { return rows(f).count }
        if f.marks.isEmpty { return cells.reduce(0) { $0 + (fits($1.key, f) ? $1.value : 0) } }
        return candidates(f)?.count { shows($0, f) } ?? indexes.count { shows($0, f) }
    }

    /// The people it shows, in the order of the member list.
    public func rows(_ f: MemberFilter) -> [Int] {
        let s = MemberIndex.Search(f.text)
        func found(_ i: Int) -> Bool { s.isEmpty || (i < everyone.count ? index.matches(i, s) : goneIndex.matches(i - everyone.count, s)) }
        if let c = candidates(f) { return c.filter { shows($0, f) && found($0) }.sorted() }
        return indexes.filter { found($0) && shows($0, f) }
    }

    public func row(id: String) -> Int? { index.rowOf[id] ?? goneIndex.rowOf[id].map { everyone.count + $0 } }
    /// The row of someone on the outreach list, or named by their keys.
    public func row(keys: [String]) -> Int? { indexes.first { i in
        let own = i < everyone.count ? everyone[i].keys : gone[i - everyone.count].keys
        return own.contains(where: keys.contains) && !Identity.apart(own, keys)
    } }
}
