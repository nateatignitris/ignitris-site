import Foundation

// Who the gym has agreed to contact, and by what rules.
//
// There are three playbooks: inactive members, new members who are dropping off, and former members. Each has rules an
// owner can change, and an approval that covers the exact people the owner was shown and nobody else. What is approved
// is a message to one person, at one address, about one absence, with one offer: when any of those changes, that person
// waits until the owner has looked again. So does anyone the preview left out, whatever the reason was, so nobody can
// become eligible later without having been seen. Those left out at random to compare with are drawn when the owner
// approves and kept apart, so changing a setting afterwards never moves anyone from one group to the other.

public enum PlaybookKind: String, Codable, Sendable, CaseIterable, Identifiable {
    /// An active membership with no recent visit.
    case inactive
    /// The same, for one who joined in the last 90 days.
    case new
    /// Canceled in the past year.
    case former
    public var id: String { rawValue }

    public init(_ p: DailyPerson) { self = p.quit ? .former : p.isNew ? .new : .inactive }

    /// The people on the member list it is about.
    public var group: MemberGroup { switch self { case .inactive: .inactive; case .new: .new; case .former: .former } }
}

public struct PlaybookRules: Codable, Sendable, Hashable {
    /// Days without a visit, or since they canceled: at least this many, and no more than `maxDays`.
    public var minDays: Int
    public var maxDays: Int
    /// Locations left out of it.
    public var without: [String]

    public init(minDays: Int, maxDays: Int, without: [String] = []) { self.minDays = minDays; self.maxDays = maxDays; self.without = without }

    /// As wide as a playbook gets: everyone Ignitris counts. Rules only ever narrow it.
    public static func standard(_ k: PlaybookKind) -> PlaybookRules {
        switch k {
        case .inactive: .init(minDays: WinbackRules.drifting.minDays, maxDays: WinbackRules.drifting.maxDays)
        case .new: .init(minDays: WinbackRules.drifting.newMinDays ?? WinbackRules.drifting.minDays, maxDays: Drifting.newDays)
        case .former: .init(minDays: WinbackRules.standard.minDays, maxDays: WinbackRules.standard.maxDays)
        }
    }

    /// What can be picked for each end.
    public static func choices(_ k: PlaybookKind) -> (min: [Int], max: [Int]) {
        switch k {
        case .inactive: ([30, 45, 60, 90], [60, 90, 180, 365])
        case .new: ([14, 21, 30, 45], [30, 45, 60, 90])
        case .former: ([30, 60, 90, 180], [90, 180, 270, 365])
        }
    }

    public func allows(_ p: DailyPerson) -> Bool { p.days >= minDays && p.days <= maxDays && !without.contains(p.club) }
}

public struct Playbook: Codable, Sendable, Hashable, Identifiable {
    public struct Approval: Codable, Sendable, Hashable {
        /// "YYYY-MM-DD", and who said yes.
        public var day: String
        public var by: String
        /// The day of the member list they were looking at.
        public var list: String
        /// The people it covers, exactly as they were shown (see `Playbook.print`).
        public var people: [String]
        /// Those left out at random, drawn then. They are never contacted under this approval.
        public var aside: [String]
        /// Those left out because someone covered reads the same inbox. Nor are they.
        public var shared: [String]
        public init(day: String, by: String, list: String, people: [String], aside: [String] = [], shared: [String] = []) {
            self.day = day; self.by = by; self.list = list; self.people = people; self.aside = aside; self.shared = shared
        }
    }

    public var kind: PlaybookKind
    public var rules: PlaybookRules
    public var paused: Bool
    public var approval: Approval?
    public var id: PlaybookKind { kind }

    public init(kind: PlaybookKind, rules: PlaybookRules? = nil, paused: Bool = false, approval: Approval? = nil) {
        self.kind = kind; self.rules = rules ?? .standard(kind); self.paused = paused; self.approval = approval
    }

    static func mark(_ text: String) -> String { String(Shuffle.hash(text), radix: 36) }

    /// One person as an approval knows them: who they are, then everything the message to them hangs on. Where it goes,
    /// the visit or the cancellation it is about, the location that signs it, and what it offers.
    static func print(_ p: DailyPerson, _ s: DailySettings) -> String {
        let to = p.byEmail ? "e:" + p.address : "p:" + Identity.phone(p.phone)
        return mark(p.id) + "." + mark("\(p.id)|\(to)|\(p.since)|\(p.quit)|\(p.club)|\(DailyWords.agreed(p, s))")
    }

    /// Whether an approval covers someone, and as what.
    enum Cover: Equatable { case yes, aside, shared, changed, no }

    /// An approval, ready to be asked about one person after another.
    struct Covered: Sendable {
        var people = Set<String>(), aside = Set<String>(), shared = Set<String>(), known = Set<Substring>()
        init(_ a: Approval?) {
            guard let a else { return }
            people = Set(a.people); aside = Set(a.aside); shared = Set(a.shared)
            known = Set((a.people + a.aside).map { $0.prefix { $0 != "." } })
        }
        func of(_ print: String) -> Cover {
            if people.contains(print) { return .yes }
            if aside.contains(print) { return .aside }
            if shared.contains(print) { return .shared }
            return known.contains(print.prefix { $0 != "." }) ? .changed : .no
        }
    }
}

/// What a playbook would do, worked out by the same code that makes the outreach list.
public struct PlaybookPreview: Sendable {
    public let kind: PlaybookKind
    public let rules: PlaybookRules
    /// Everyone on the member list it is about.
    public let total: Int
    /// The exact people who would come up, today or later, best chances first.
    public let recipients: [DailyPerson]
    /// Everyone else, by the one reason that keeps them out.
    public let excluded: [(why: MemberStand, people: [DailyPerson], count: Int)]
    /// Those already contacted or skipped today.
    public let doneToday: Int
    /// Recipients the approval there is doesn't cover: they weren't shown then, or something about them has changed.
    public let added: Int
    public let changed: Int
    /// Who those are, new and changed, by id: the people a yes adds to those who have it.
    public let waiting: Set<String>
    /// Recipients the approval there is already covers.
    public var approved: Int { recipients.count - waiting.count }
    let aside: [DailyPerson]
    let shared: [DailyPerson]
}

public extension DailyBook {
    /// Who a playbook reaches under these rules and why the rest are left out. The counts add up to `total`.
    /// - Parameter settings: the offers being looked at, when they aren't the ones stored yet.
    func preview(_ k: PlaybookKind, rules: PlaybookRules? = nil, settings: DailySettings? = nil, pool: DailyPool, today: String, seed: String) -> PlaybookPreview {
        let rules = rules ?? playbook(k).rules
        let open = trying(k, rules: rules, settings: settings)
        // Everyone it reaches, today or later. Today's list may be drawn and full already, so it is let grow without
        // end here, on a copy: whoever is on it stays first, and the real one isn't touched.
        let plan = open.plan(pool, today: today, seed: seed, limit: .max, topUp: true)
        let mine = (k == .former ? pool.quit : pool.quiet).filter { PlaybookKind($0) == k }
        var out: [MemberStand: [DailyPerson]] = [:]
        let aside = plan.asidePeople.filter { PlaybookKind($0) == k }, shared = plan.sharedPeople.filter { PlaybookKind($0) == k }
        out[.leftOut] = aside
        out[.sharedInbox] = shared
        let drawn = Set(aside.map(\.id))
        for p in mine where !drawn.contains(p.id) { if let why = open.barred(p, on: today, list: pool.day) { out[why, default: []].append(p) } }
        let here = plan.people.filter { PlaybookKind($0) == k }, people = here.filter { touch(of: $0, on: today) == nil }
        var count = out.mapValues(\.count), total = 0
        for i in pool.counted where pool.everyone[i].group == k.group {
            total += 1
            if let h = pool.everyone[i].held { count[h.stand, default: 0] += 1 }
        }
        let covers = people.map { cover($0) }
        return PlaybookPreview(kind: k, rules: rules, total: total, recipients: people,
                               excluded: MemberStand.allCases.compactMap { s in count[s].flatMap { $0 > 0 ? (s, out[s] ?? [], $0) : nil } },
                               doneToday: here.count - people.count, added: covers.filter { $0 != .yes && $0 != .changed }.count, changed: covers.filter { $0 == .changed }.count,
                               waiting: Set(zip(people, covers).filter { $0.1 != .yes }.map(\.0.id)),
                               aside: aside, shared: shared)
    }

    /// The book as it would be with this playbook approved for everyone and running under `rules`.
    private func trying(_ k: PlaybookKind, rules: PlaybookRules, settings: DailySettings?) -> DailyBook {
        var open = self
        open.apply(DailyBatch(at: "", by: "", settings: settings, playbooks: [Playbook(kind: k, rules: rules)]), everyone: k)
        return open
    }

    /// The approval for exactly what a preview showed. Somebody already dealt with today keeps the approval they were
    /// contacted under, so taking that back puts them where they were; nobody else is carried over from an earlier one.
    func approving(_ v: PlaybookPreview, settings s: DailySettings? = nil, pool: DailyPool, today: String, by: String) -> Playbook {
        let s = s ?? settings
        let before = Set(playbook(v.kind).approval?.people ?? [])
        let dealt = (v.kind == .former ? pool.quit : pool.quiet).filter { PlaybookKind($0) == v.kind && touch(of: $0, on: today) != nil }
            .map { Playbook.print($0, s) }.filter(before.contains)
        func marks(_ p: [DailyPerson]) -> [String] { p.map { Playbook.print($0, s) } }
        return Playbook(kind: v.kind, rules: v.rules, approval: .init(day: today, by: by, list: pool.day, people: (marks(v.recipients) + dealt).sorted(),
                                                                      aside: marks(v.aside).sorted(), shared: marks(v.shared).sorted()))
    }

    /// The approval there is with one more person on it, for when the owner has looked at them and their message alone.
    /// Nil when anything but the missing approval keeps them away, or nobody has approved the playbook yet.
    func approvingAlso(_ p: DailyPerson, list: String, today: String) -> Playbook? {
        var k = playbook(PlaybookKind(p))
        guard var a = k.approval, barred(p, on: today, list: list) == .needsOK else { return nil }
        let mark = Playbook.print(p, settings), who = mark.prefix { $0 != "." }
        // Someone left out to compare with stays left out, even when their list entry has changed since.
        guard !a.aside.contains(where: { $0.prefix { $0 != "." } == who }) || !settings.compare else { return nil }
        a.people = (a.people.filter { $0.prefix { $0 != "." } != who } + [mark]).sorted()
        k.approval = a
        return k
    }

    /// People a running playbook would contact who wait for the owner: ones no approval has covered, and ones whose
    /// address, absence, location or offer has changed since it did. The same people its page shows as waiting. Anyone
    /// a yes would leave out, at random or because they share an inbox, isn't one of them.
    func waitingForOK(_ k: PlaybookKind, pool: DailyPool, today: String, seed: String) -> (new: Int, changed: Int) {
        guard !playbook(k).paused else { return (0, 0) }
        let v = preview(k, pool: pool, today: today, seed: seed)
        return (v.added, v.changed)
    }
}

/// Who came up on one day, kept once it is drawn. Choosing a location, changing a page or a setting, and opening the app
/// again all show these people. It only gets shorter, until the owner approves more.
public struct DailyCohort: Codable, Sendable, Hashable {
    public struct Seat: Codable, Sendable, Hashable {
        public var id: String
        public var slot: Int
        public init(id: String, slot: Int) { self.id = id; self.slot = slot }
    }
    public var day: String
    public var people: [Seat]
    /// Those left out at random who came up among them.
    public var alone: [Seat]
    /// Those of `people` someone put on the list by hand. They are left out of the comparison: they weren't drawn.
    public var added: [String]?
    public init(day: String, people: [Seat], alone: [Seat], added: [String]? = nil) { self.day = day; self.people = people; self.alone = alone; self.added = added }
}
