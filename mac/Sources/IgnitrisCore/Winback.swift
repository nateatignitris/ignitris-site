import Foundation

// Win-backs for a gym's own data, worked from its member lists alone. No connection and no server.
//
// 1. A list. Every former member who can be asked back goes on a come-back list once for each time they leave.
//    A share of the list, drawn by a fixed shuffle nobody can steer, stays on the offer the gym makes today: the
//    comparison group. For everyone else Ignitris chooses the offer with the most value after its cost, inside the
//    gym's limits. The list is stored whole, fingerprinted and entered in the ledger before anyone on it has been
//    contacted, so the groups can't be redrawn once results are known.
// 2. A hand-over. The list is saved as a file for the front desk or the gym's own email tool. What each person was
//    finally given (after a manager's yes or no) is stored the same way, and the list's clock starts.
// 3. A count. When a newer member list comes in, the people on each handed-over list are looked up in it. A list's
//    result is settled by the first member list read 30 days or more after its hand-over: whoever was seen as a
//    member again by then came back. Both groups are counted by the same list on the same day.
//
// The proof is the one the sample gym shows: net value per person in the Ignitris group against the comparison
// group (see Stats.swift), from settled lists only.

// MARK: Small tools

/// A fixed shuffle: the same text gives the same number on every Mac and in every version.
public enum Shuffle {
    /// FNV-1a over the text's bytes, then the splitmix64 finish so nearby texts land far apart.
    public static func hash(_ text: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in text.utf8 { h ^= UInt64(b); h = h &* 0x0000_0100_0000_01b3 }
        h ^= h >> 30; h = h &* 0xbf58_476d_1ce4_e5b9
        h ^= h >> 27; h = h &* 0x94d0_49bb_1331_11eb
        h ^= h >> 31
        return h
    }

    /// A number from 0 up to, not including, 1.
    public static func unit(_ text: String) -> Double { Double(hash(text) >> 11) / 9_007_199_254_740_992 }
}

/// Calendar days as whole numbers, so two days can be told apart without a clock or a time zone.
public enum DayNumber {
    /// Days since 1970-01-01 for "YYYY-MM-DD" (or the day at the start of a longer time).
    public static func of(_ text: String) -> Int? {
        let p = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]), (1...31).contains(p[2]) else { return nil }
        let y = p[0] - (p[1] <= 2 ? 1 : 0), m = p[1], d = p[2]
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    public static func text(_ n: Int) -> String {
        let z = n + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return String(format: "%04d-%02d-%02d", yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    /// Whole days from one day to a later one.
    public static func between(_ a: String, _ b: String) -> Int? {
        guard let x = of(a), let y = of(b) else { return nil }
        return y - x
    }
}

/// Telling one person from another across member lists. A row number means nothing in the next file, so a person
/// is known by their member number, by their email with their name, or by their phone with their name.
public enum Identity {
    static func fold(_ s: String) -> String {
        String(String.UnicodeScalarView(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }

    /// The last ten digits, so +1 (415) 555-0134 and 415.555.0134 are one number.
    static func phone(_ s: String) -> String {
        let digits = s.unicodeScalars.filter { ("0"..."9").contains($0) }
        return String(String.UnicodeScalarView(digits.suffix(10)))
    }

    /// The name's words in alphabetical order, so "Ruiz, Ana" from one export and "Ana Ruiz" from another are one name.
    static func anyOrder(_ s: String) -> String {
        s.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { fold(String($0)) }.filter { !$0.isEmpty }.sorted().joined()
    }

    /// Every way this person can be recognised, surest first. Empty when the list gives no way at all.
    /// The keys that ignore the name's word order come last: lists made before they existed still match on the others.
    /// A member number counts only with the name: some systems give a whole household one account number, and
    /// a partner joining on it is not the person who left.
    public static func keys(_ m: ImportedMember) -> [String] {
        let name = fold(m.name), loose = "~" + anyOrder(m.name)
        var out: [String] = [], more: [String] = []
        if let n = m.number.map(fold), !n.isEmpty { out.append("#\(n)|\(loose)") }
        let email = m.email.trimmed.lowercased()
        if !email.isEmpty { out.append("e:\(email)|\(name)"); more.append("e:\(email)|\(loose)") }
        let p = phone(m.phone)
        if p.count >= 7 { out.append("p:\(p)|\(name)"); more.append("p:\(p)|\(loose)") }
        return out + more
    }

    /// Two people who share a name and a phone number but have an account number and an email address of their own
    /// each are two people: a parent and a child, most often. Nothing about one is shown with the other, or done to them.
    public static func apart(_ a: [String], _ b: [String]) -> Bool {
        func some(_ keys: [String], _ prefix: String) -> [Substring] {
            keys.lazy.filter { $0.hasPrefix(prefix) }.map { $0.prefix(upTo: $0.lastIndex(of: "|") ?? $0.endIndex) }
        }
        let na = some(a, "#"), ea = some(a, "e:")
        guard !na.isEmpty, !ea.isEmpty else { return false }
        let nb = some(b, "#"), eb = some(b, "e:")
        return !nb.isEmpty && !eb.isEmpty && !na.contains(where: nb.contains) && !ea.contains(where: eb.contains)
    }

    /// Two rows of one list with a member number each, and no email address in common. A gym gives one person one number,
    /// so inside one list that is reason enough not to make them one. Between two lists it isn't: numbers change when a
    /// gym changes systems, and someone who asked for no more email has to be known whatever their number is.
    static func differ(_ a: [String], _ b: [String]) -> Bool {
        func some(_ keys: [String], _ prefix: String) -> [Substring] {
            keys.lazy.filter { $0.hasPrefix(prefix) }.map { $0.prefix(upTo: $0.lastIndex(of: "|") ?? $0.endIndex) }
        }
        let na = some(a, "#"), nb = some(b, "#"), ea = some(a, "e:")
        return !na.isEmpty && !nb.isEmpty && !na.contains(where: nb.contains) && !some(b, "e:").contains(where: ea.contains)
    }

    /// Keys that belong to two people who are apart. They tell nobody apart, so nothing goes by them alone.
    /// - Parameter oneList: whether these are the rows of one list, where two numbers are two people.
    static func shared(_ rows: [[String]], oneList: Bool = false) -> Set<String> {
        var seen: [String: [Int]] = [:], out = Set<String>()
        for (i, keys) in rows.enumerated() {
            for k in keys where k.hasPrefix("p:") && !out.contains(k) {
                guard let others = seen[k] else { seen[k] = [i]; continue }
                if others.contains(where: { oneList ? differ(rows[$0], keys) : apart(rows[$0], keys) }) { out.insert(k); seen[k] = nil }
                else if others.count < 8, !others.contains(where: { rows[$0] == keys }) { seen[k]!.append(i) }
            }
        }
        return out
    }

    /// Sorts what is known about people into people, each once. Two who share a name and a phone stay two, and something
    /// known only by what two of them share is put down to neither.
    struct People {
        let mixed: Set<String>
        private var at: [String: [Int]] = [:], known: [[String]] = []
        init(mixed: Set<String>) { self.mixed = mixed }
        /// Whose this is, by number.
        mutating func of(_ keys: [String]) -> Int {
            for k in keys where !mixed.contains(k) {
                for n in at[k] ?? [] where !apart(keys, known[n]) {
                    for k in keys where !known[n].contains(k) { known[n].append(k); at[k, default: []].append(n) }
                    return n
                }
            }
            known.append(keys)
            for k in keys { at[k, default: []].append(known.count - 1) }
            return known.count - 1
        }
    }

    /// The email address in one of those keys, on its own: a household shares one, and whoever reads it reads for all.
    public static func address(_ key: String) -> String? {
        guard key.hasPrefix("e:"), let bar = key.lastIndex(of: "|") else { return nil }
        return String(key[key.index(key.startIndex, offsetBy: 2)..<bar])
    }
}

// MARK: What is stored

public struct WinbackRules: Codable, Sendable, Hashable {
    /// Gone at least this long. Sooner, and a member could cancel just to be offered a deal to return.
    public var minDays = 30
    /// Gone no longer than this.
    public var maxDays = 365
    /// Days after the hand-over before a list's result counts.
    public var window = 30
    /// On a drifting list: days without a visit before a member in their first 90 days is listed, sooner than
    /// everyone else's `minDays`. Nil on a come-back list.
    public var newMinDays: Int?

    public init() {}
    public init(minDays: Int, maxDays: Int, window: Int, newMinDays: Int? = nil) {
        self.minDays = minDays; self.maxDays = maxDays; self.window = window; self.newMinDays = newMinDays
    }
    public static let standard = WinbackRules()
}

/// One person on a come-back list, exactly as chosen when the list was made.
public struct WinbackEntry: Codable, Sendable, Hashable, Identifiable {
    /// "w2-17": list 2, person 17. Approvals and changes in the ledger name the person by it.
    public var id: String
    /// The ways to recognise them in a later member list.
    public var keys: [String]
    public var name: String
    public var email: String
    public var phone: String
    public var club: String
    public var plan: String
    /// The day they left. On a drifting list, the day they last came in.
    public var left: String
    public var joined: String?
    public var lastVisit: String?
    /// Kept on today's offer, so the gain can be measured.
    public var control: Bool
    /// The chance of coming back under each offer, in %, as it stood when the list was made.
    public var chances: [Double]
    /// The offer with the most value after its cost.
    public var best: Int
    /// The offer chosen for them.
    public var given: Int
    /// Given to find out how well the offer works at this gym, rather than because it was expected to be best.
    public var trying: Bool
    public var signals: [Signal]
}

/// A come-back list as made. Stored whole as a read, never edited.
public struct WinbackRound: Codable, Sendable, Identifiable {
    public var format = "ignitris-winback-list-v1"
    public var round: Int
    /// Local time the list was made.
    public var madeAt: String
    /// The member list it was made from.
    public var membersFile: String
    public var membersSHA256: String
    /// The offers and limits in force at that moment.
    public var offers: [Rung]
    public var today: Int
    public var value: Double
    public var approvalOver: Double
    public var controlShare: Double
    public var rules: WinbackRules
    /// How each offer had done against what was first expected, when the list was made. All 1 before any results.
    public var learned: [Double]
    /// The price put on spending to keep the list inside the month's limit. 0 when the limit didn't bind.
    public var lambda: Double
    public var entries: [WinbackEntry]
    /// What the list is for. Missing on a come-back list, the only kind there was at first.
    public var job: ListJob? = nil

    public var id: Int { round }
    public var kind: ListJob { job ?? .winback }
    public var madeDay: String { String(madeAt.prefix(10)) }
    public var controls: Int { entries.reduce(0) { $0 + ($1.control ? 1 : 0) } }

    /// Whether an offer is big enough to need a manager's yes. The comparison group never does: it gets what the
    /// gym already gives today.
    public func needsYes(_ e: WinbackEntry) -> Bool { !e.control && (offers[safe: e.given]?.cost ?? 0) > approvalOver }

    /// The best offer under the approval limit: what goes out when a manager says no, or nobody decides.
    public func fallback(_ e: WinbackEntry) -> Int {
        var best = 0, bv = -Double.infinity
        for (k, r) in offers.enumerated() where r.cost <= approvalOver && k < e.chances.count {
            let v = e.chances[k] / 100 * (value - r.cost)
            if v > bv + 1e-9 { bv = v; best = k }
        }
        return best
    }
}

/// A list handed over: what each person was finally given. Stored whole as a read.
public struct WinbackSent: Codable, Sendable {
    public var format = "ignitris-winback-sent-v1"
    public var round: Int
    public var sentAt: String
    /// The file it was saved as.
    public var file: String
    /// Person → the offer that went out.
    public var given: [String: Int]
    /// The manager's answers that had been given by then: true for yes. Anyone who needed a yes and isn't here
    /// was not decided in time and got the best offer under the limit.
    public var decided: [String: Bool]

    public var sentDay: String { String(sentAt.prefix(10)) }

    public init(round: Int, sentAt: String, file: String, given: [String: Int], decided: [String: Bool]) {
        self.round = round; self.sentAt = sentAt; self.file = file; self.given = given; self.decided = decided
    }
}

/// A list looked up in a newer member list. Stored whole as a read.
public struct WinbackCount: Codable, Sendable {
    public var format = "ignitris-winback-count-v1"
    public var round: Int
    /// When the member list was read.
    public var countedAt: String
    public var membersFile: String
    public var membersSHA256: String
    /// Everyone on the list seen as a member again, in this member list or an earlier one.
    public var back: [String]
    /// True when this member list was read a full window after the hand-over: it settles the list's result.
    public var final: Bool

    public var countedDay: String { String(countedAt.prefix(10)) }

    public init(round: Int, countedAt: String, membersFile: String, membersSHA256: String, back: [String], final: Bool) {
        self.round = round; self.countedAt = countedAt; self.membersFile = membersFile; self.membersSHA256 = membersSHA256
        self.back = back; self.final = final
    }
}

/// Everything stored about a gym's come-back lists.
public struct WinbackBook: Sendable {
    public var rounds: [WinbackRound] = []
    public var sent: [Int: WinbackSent] = [:]
    /// The newest count of each list. A count holds everyone seen back so far, so the newest is the whole story.
    public var counts: [Int: WinbackCount] = [:]
    /// The highest list number ever given out, counting lists set aside before they were handed over (which are
    /// not in `rounds`). A number is never used twice, so a decision in the ledger always means one person.
    public var numbered = 0

    public init() {}

    /// The book with one more list in it.
    public func with(_ r: WinbackRound) -> WinbackBook {
        var b = self
        b.rounds.append(r)
        b.numbered = max(b.numbered, r.round)
        return b
    }

    public enum Stage: Sendable { case made, sent, settled }

    public func stage(_ r: WinbackRound) -> Stage {
        guard sent[r.round] != nil else { return .made }
        return counts[r.round]?.final == true ? .settled : .sent
    }

    /// The list made but not yet handed over, if there is one. There is never more than one.
    public var waiting: WinbackRound? { rounds.last { sent[$0.round] == nil } }

    public func back(_ r: WinbackRound) -> Set<String> { Set(counts[r.round]?.back ?? []) }

    /// What a person on a list was finally given: as handed over, or as chosen while the list still waits.
    public func given(_ e: WinbackEntry, in r: WinbackRound) -> Int { sent[r.round]?.given[e.id] ?? e.given }

    /// The day a handed-over list's result can first be settled.
    public func settlesOn(_ r: WinbackRound) -> String? {
        guard let s = sent[r.round], let d = DayNumber.of(s.sentDay) else { return nil }
        return DayNumber.text(d + r.rules.window)
    }
}

// MARK: Who can go on a list

/// Who the newest member list lets Ignitris ask back, and who it leaves out and why.
public struct WinbackPool: Sendable {
    /// One former member who can go on the next list.
    public struct Candidate: Sendable {
        public let member: ImportedMember
        public let keys: [String]
        public let left: String
        public let daysGone: Int
    }

    public var candidates: [Candidate] = []
    /// Everyone the list marks as having left.
    public var former = 0
    public var noDate = 0
    public var tooSoon = 0
    /// In a file with no leaving dates: last came in too lately to be sure they left long enough ago.
    public var visitTooSoon = 0
    public var tooLong = 0
    public var noContact = 0
    /// Already on an earlier list for this leaving.
    public var listed = 0
    /// Left one membership but still hold another (a file with a row for each membership).
    public var stillMember = 0
    /// At a location in a state whose law may bar a discount chosen for one person, by state.
    public var byLaw: [String: Int] = [:]
    /// What the pool is for. On a drifting pool `former` counts the members, `tooSoon` those still coming in, and
    /// `noDate` those with no last visit.
    public var job: ListJob = .winback
    /// Drifting: members on hold.
    public var onHold = 0

    public init() {}

    /// The same, in plain words: only the reasons that apply. A drifting pool doesn't count members still coming
    /// in as left out.
    public func leftOut(rules: WinbackRules? = nil) -> [(count: Int, why: String)] {
        let rules = rules ?? job.rules
        switch job {
        case .winback:
            return [(byLaw.values.reduce(0, +), "at locations in \(StateRules.list(byLaw.keys.sorted())), where a gym’s discounts must be open to everyone"),
                    (stillMember, "still a member on another membership"),
                    (listed, "already on an earlier list"),
                    (tooSoon, "left less than \(rules.minDays) days ago"),
                    (visitTooSoon, "came in less than \(rules.minDays * 2) days ago, and the file has no leaving dates"),
                    (tooLong, "left over a year ago"),
                    (noDate, "no leaving date in the file"),
                    (noContact, "no email or phone")].filter { $0.0 > 0 }
        case .drifting:
            return [(listed, "on a list in the last \(Drifting.gap) days"),
                    (onHold, "on hold"),
                    (tooLong, "not seen in over a year"),
                    (noDate, "no last visit in the file"),
                    (noContact, "no email or phone")].filter { $0.0 > 0 }
        }
    }
}

// MARK: How likely someone is to come back

/// The chance a former member rejoins under each offer.
///
/// With no results of its own yet, a gym starts from what come-back emails usually bring: about 3 or 4 in 100 with
/// no offer, more for people who left lately, stayed long or were still coming in, and more again the bigger the
/// offer. Once lists settle, each offer is scaled by how it actually did here against that starting point, held
/// close to 1 until there are enough results to trust.
public struct WinbackModel: Sendable {
    public static let baseChance = 0.035
    /// A come-back result is worth trusting once about this many people have returned on an offer.
    static let trust = 4.0
    /// How much an offer lifts the odds, for an offer worth one month's dues.
    static let liftPerMonth = 0.5

    public let costs: [Double]
    public let dues: Double
    public let learned: [Double]

    public init(costs: [Double], dues: Double, learned: [Double]? = nil) {
        self.costs = costs
        self.dues = dues
        self.learned = learned.flatMap { $0.count == costs.count ? $0 : nil } ?? Array(repeating: 1, count: costs.count)
    }

    public struct Reading: Sendable {
        /// The chance under each offer, 0 to 1.
        public let chances: [Double]
        /// What moved the chance with no offer, and by how many points.
        public let signals: [Signal]
    }

    static func sigmoid(_ z: Double) -> Double { 1 / (1 + exp(-z)) }

    /// - Parameters:
    ///   - daysGone: days since they left.
    ///   - tenure: days they were a member, when the join date is known.
    ///   - idle: days between their last visit and leaving, when the last visit is known.
    public func read(daysGone: Int, tenure: Int?, idle: Int?, learning: Bool = true) -> Reading {
        var z = log(Self.baseChance / (1 - Self.baseChance))
        var p = Self.baseChance
        var signals: [Signal] = []
        func move(_ dz: Double, _ text: String) {
            z += dz
            let q = Self.sigmoid(z)
            signals.append(Signal(text: text, points: (q - p) * 100))
            p = q
        }
        if daysGone <= 90 { move(0.45, "Left \(Self.ago(daysGone))") }
        else if daysGone > 180 { move(-0.45, "Left \(Self.ago(daysGone))") }
        if let t = tenure {
            if t >= 365 { move(0.35, "Was a member for \(Self.span(t))") }
            else if t < 90 { move(-0.35, "Was a member for only \(Self.span(t))") }
        }
        if let i = idle {
            if i <= 30 { move(0.35, "Was still coming in when they left") }
            else if i > 90 { move(-0.3, "Had stopped coming in \(Self.span(i)) before they left") }
        }
        let chances = costs.indices.map { k -> Double in
            let lift = dues > 0 ? Self.liftPerMonth * (costs[k] / dues).squareRoot() : Self.liftPerMonth * Double(k).squareRoot()
            let prior = Self.sigmoid(z + lift)
            return min(0.9, max(0, prior * (learning ? learned[k] : 1)))
        }
        return Reading(chances: chances, signals: signals)
    }

    /// The offer with the most value after its cost. `lambda` is a price on spending, used to keep a list inside a
    /// month's limit. Ties go to the cheaper offer.
    public static func best(_ chances: [Double], costs: [Double], value: Double, lambda: Double = 0) -> Int {
        var best = 0, bv = -Double.infinity
        for k in costs.indices where k < chances.count {
            let v = chances[k] * (value - costs[k]) - lambda * chances[k] * costs[k]
            if v > bv + 1e-9 { bv = v; best = k }
        }
        return best
    }

    /// "45 days ago", "5 months ago", "a year ago".
    static func ago(_ days: Int) -> String { "\(span(days)) ago" }

    static func span(_ days: Int) -> String {
        if days < 14 { return Format.plural(max(days, 0), "day", "days") }
        if days < 60 { return Format.plural(days / 7, "week", "weeks") }
        if days < 345 { return Format.plural(Int((Double(days) / 30.4).rounded()), "month", "months") }
        let years = Int((Double(days) / 365).rounded())
        return years <= 1 ? "a year" : "\(years) years"
    }
}

// MARK: Making a list, and counting it

public enum Winback {
    public static let programID = "winback"
    /// What each kind of stored read is filed under.
    public static let listSource = "winback.list", sentSource = "winback.sent", countSource = "winback.count"
    /// The share of the Ignitris group that gets an offer picked by the shuffle, so every offer is tried here.
    public static let tryingShare = 0.3
    /// Once every offer has this many settled results, less trying is needed.
    public static let enoughTries = 200
    public static let tryingShareLater = 0.1

    static func isMember(_ s: MemberStatus) -> Bool { s == .active || s == .frozen }

    /// The text the shuffle draws on for one person: the gym's own seed, what is drawn, who, and since when.
    static func mark(seed: String, _ c: WinbackPool.Candidate, _ what: String) -> String {
        "\(seed)|\(what)|\(c.keys.first ?? c.member.name)|\(c.left)"
    }

    /// How many of a list's people the shuffle will keep on the gym's usual offer, as `make` draws them.
    public static func heldBack(_ pool: WinbackPool, share: Double, seed: String) -> Int {
        pool.candidates.filter { Shuffle.unit(mark(seed: seed, $0, "group")) < share }.count
    }

    /// Former members the newest list lets Ignitris ask back.
    ///
    /// - Parameter offLimits: locations where Ignitris chooses no come-back offers, by lower-case name, with the
    ///   state each is in (see StateRules). Nobody there goes on a list.
    public static func pool(_ read: MemberRead, today: String, book: WinbackBook = WinbackBook(), rules: WinbackRules = .standard,
                            offLimits: [String: String] = [:]) -> WinbackPool {
        var pool = WinbackPool()
        guard let now = DayNumber.of(today) else { return pool }
        // The latest day each known person went on a list, and the latest list they were seen back from.
        var listedOn: [String: Int] = [:], backFrom: [String: Int] = [:]
        for r in book.rounds {
            guard let d = DayNumber.of(r.madeDay) else { continue }
            let back = book.back(r)
            for e in r.entries {
                for k in e.keys {
                    listedOn[k] = max(listedOn[k] ?? d, d)
                    if back.contains(e.id) { backFrom[k] = max(backFrom[k] ?? d, d) }
                }
            }
        }
        // A file with no leaving dates gives each former member's last visit as the day they left, so the gap
        // between the two says nothing.
        let visitIsLeaving = read.columns[MemberRead.endedFromVisit] != nil
        // A file can have a row for each membership. Someone who still holds one has not left, and someone who
        // left more than one is counted once, for the latest leaving.
        var current = Set<String>()
        for m in read.members where m.status != .ended { current.formUnion(Identity.keys(m)) }
        var seen = Set<String>()
        let leavers = read.members.filter { $0.status == .ended }.sorted { ($0.ended ?? "") > ($1.ended ?? "") }
        for m in leavers {
            let ids = Identity.keys(m)
            if ids.contains(where: seen.contains) { continue }
            seen.formUnion(ids)
            pool.former += 1
            if ids.contains(where: current.contains) { pool.stillMember += 1; continue }
            guard let leftText = m.ended, let left = DayNumber.of(leftText), left <= now else { pool.noDate += 1; continue }
            if let state = offLimits[m.club.trimmed.lowercased()] { pool.byLaw[state, default: 0] += 1; continue }
            let keys = Identity.keys(m)
            if let d = keys.compactMap({ listedOn[$0] }).max() {
                // A list made on or after the day they left was about this leaving. One made before it was about an
                // earlier leaving only if they have been a member again since: seen back, or joined again. Otherwise
                // it is the same leaving, with a day the file has moved (a visit since, a later status change).
                let againSince = keys.contains { (backFrom[$0] ?? Int.min) >= d } || (m.joined.flatMap(DayNumber.of).map { $0 > d } ?? false)
                if d >= left || !againSince { pool.listed += 1; continue }
            }
            let gone = now - left
            if gone < rules.minDays { pool.tooSoon += 1; continue }
            // A last visit standing for the leaving day can come weeks before the cancelling itself: with nothing
            // closer to go on, the wait is doubled, so someone who cancelled lately isn't asked back at once.
            if visitIsLeaving, m.ended == m.lastVisit, gone < rules.minDays * 2 { pool.visitTooSoon += 1; continue }
            if gone > rules.maxDays { pool.tooLong += 1; continue }
            // Someone to write to or call, and a way to know them again in the next list.
            guard !keys.isEmpty, !(m.email.trimmed.isEmpty && Identity.phone(m.phone).count < 7) else { pool.noContact += 1; continue }
            var who = m
            if visitIsLeaving { who.lastVisit = nil }
            pool.candidates.append(.init(member: who, keys: keys, left: leftText, daysGone: gone))
        }
        return pool
    }

    static func facts(left: String, joined: String?, lastVisit: String?) -> (tenure: Int?, idle: Int?) {
        (joined.flatMap { DayNumber.between($0, left) }.flatMap { $0 >= 0 ? $0 : nil },
         lastVisit.flatMap { DayNumber.between($0, left) }.map { max(0, $0) })
    }

    /// How each offer has done at this gym against the starting point, from settled lists, and how many settled
    /// results each offer has. Both groups count: the comparison group teaches about today's offer.
    ///
    /// On a drifting list it is leaving that is learned: how many left on each offer against how many were expected to.
    public static func learning(_ book: WinbackBook, costs: [Double], dues: Double, job: ListJob = .winback) -> (learned: [Double], tries: [Int]) {
        var expected = Array(repeating: 0.0, count: costs.count), came = expected
        var tries = Array(repeating: 0, count: costs.count)
        for r in book.rounds where book.stage(r) == .settled && r.offers.map(\.cost) == costs {
            let back = book.back(r)
            guard let made = DayNumber.of(r.madeDay) else { continue }
            for e in r.entries {
                let k = book.given(e, in: r)
                guard costs.indices.contains(k), let left = DayNumber.of(e.left) else { continue }
                let chance = reading(job, costs: costs, dues: dues, learned: nil, since: e.left, daysSince: made - left,
                                     joined: e.joined, lastVisit: e.lastVisit, learning: false).chances[k]
                tries[k] += 1
                switch job {
                case .winback:
                    expected[k] += chance
                    if back.contains(e.id) { came[k] += 1 }
                case .drifting:
                    expected[k] += 1 - chance
                    if !back.contains(e.id) { came[k] += 1 }
                }
            }
        }
        let w = job == .winback ? WinbackModel.trust : DriftModel.trust
        return (costs.indices.map { min(4, max(0.25, (w + came[$0]) / (w + expected[$0]))) }, tries)
    }

    /// Makes the next list from the newest member list.
    ///
    /// - Parameters:
    ///   - seed: fixed for the gym (its workspace's id), so the shuffle is the gym's own and can be redone by anyone.
    ///   - budgetLeft: what is left of the month's offer limit; nil for no limit.
    ///   - job: what the list is for. A drifting list is made from the members still on the list, and nobody on it is
    ///     left off for the state rules on discounts, which cover people who might join.
    public static func make(from read: MemberRead, sha256: String, program: Program, approvalOver: Double, dues: Double,
                            budgetLeft: Double? = nil, seed: String, now: Date, book: WinbackBook = WinbackBook(),
                            rules: WinbackRules? = nil, offLimits: [String: String] = [:], job: ListJob = .winback,
                            calendar: Calendar = WallClock.localCalendar) -> WinbackRound {
        let rules = rules ?? job.rules
        let today = DateText.iso(now, calendar: calendar)
        let number = max(book.rounds.map(\.round).max() ?? 0, book.numbered) + 1
        // A program always has the offer of nothing; one with no offers at all is read as that alone.
        var program = program
        if program.rungs.isEmpty { program.rungs = [Rung(label: "No offer", cost: 0, note: "")] }
        program.current = min(max(program.current, 0), program.rungs.count - 1)
        let costs = program.rungs.map(\.cost)
        let learnt = learning(book, costs: costs, dues: dues, job: job)
        let pool = job == .winback ? Self.pool(read, today: today, book: book, rules: rules, offLimits: offLimits)
                                   : Drifting.pool(read, today: today, book: book, rules: rules)

        // The comparison group: each person drawn on their own by the shuffle, at the program's share. A count fixed for
        // each list held back a different share of a small one (one of three, or nobody from a list of one), and
        // lists added together are only fair to compare when each holds back the same share.
        func mark(_ c: WinbackPool.Candidate, _ what: String) -> String { Self.mark(seed: seed, c, what) }
        let order = pool.candidates.sorted {
            let a = Shuffle.hash(mark($0, "group")), b = Shuffle.hash(mark($1, "group"))
            return a != b ? a < b : $0.member.id < $1.member.id
        }
        let trying = learnt.tries.contains { $0 < enoughTries } ? tryingShare : tryingShareLater

        struct Draft { let c: WinbackPool.Candidate; let control: Bool; let reading: WinbackModel.Reading; var trying = false; var given = 0 }
        var drafts: [Draft] = order.enumerated().map { i, c in
            Draft(c: c, control: Shuffle.unit(mark(c, "group")) < program.controlShare, reading: reading(job, costs: costs, dues: dues, learned: learnt.learned, since: c.left,
                                                                daysSince: c.daysGone, joined: c.member.joined, lastVisit: c.member.lastVisit))
        }
        func choose(_ lambda: Double, tryOffers: Bool) -> Double {
            var spend = 0.0
            for i in drafts.indices {
                let d = drafts[i]
                if d.control { drafts[i].given = min(program.current, costs.count - 1); drafts[i].trying = false; continue }
                let best = WinbackModel.best(d.reading.chances, costs: costs, value: program.value, lambda: lambda)
                if tryOffers, costs.count > 1, Shuffle.unit(mark(d.c, "try")) < trying {
                    let k = min(costs.count - 1, Int(Shuffle.unit(mark(d.c, "which")) * Double(costs.count)))
                    drafts[i].given = k
                    drafts[i].trying = k != best
                } else {
                    drafts[i].given = best
                    drafts[i].trying = false
                }
                spend += d.reading.chances[drafts[i].given] * costs[drafts[i].given]
            }
            return spend
        }
        // An offer costs the gym only when the person comes back, so a list's spend is what it is expected to cost.
        var lambda = 0.0
        let spend = choose(0, tryOffers: true)
        if let limit = budgetLeft, spend > limit {
            // Over the month's limit: no more trying, and a price on spending, raised until the list fits.
            var lo = 0.0, hi = 1.0
            while choose(hi, tryOffers: false) > limit, hi < 1e6 { hi *= 2 }
            for _ in 0..<40 {
                let mid = (lo + hi) / 2
                if choose(mid, tryOffers: false) > limit { lo = mid } else { hi = mid }
            }
            lambda = hi
            _ = choose(hi, tryOffers: false)
        }

        // Stored in name order, so the list reads the same on screen, in the file and in the ledger's copy.
        let sorted = drafts.sorted {
            let a = $0.c.member.name.localizedCaseInsensitiveCompare($1.c.member.name)
            return a != .orderedSame ? a == .orderedAscending : $0.c.member.id < $1.c.member.id
        }
        let entries = sorted.enumerated().map { i, d -> WinbackEntry in
            let m = d.c.member
            return WinbackEntry(id: "\(job.idPrefix)\(number)-\(i + 1)", keys: d.c.keys, name: m.name, email: m.email.trimmed, phone: m.phone.trimmed,
                                club: m.club, plan: m.plan, left: d.c.left, joined: m.joined, lastVisit: m.lastVisit, control: d.control,
                                chances: d.reading.chances.map { ($0 * 1000).rounded() / 10 },
                                best: WinbackModel.best(d.reading.chances, costs: costs, value: program.value),
                                given: d.given, trying: d.trying, signals: d.reading.signals)
        }
        return WinbackRound(round: number, madeAt: DateText.isoTime(now, calendar: calendar), membersFile: read.file, membersSHA256: sha256,
                            offers: program.rungs, today: min(program.current, costs.count - 1), value: program.value,
                            approvalOver: approvalOver, controlShare: program.controlShare, rules: rules, learned: learnt.learned,
                            lambda: lambda, entries: entries, job: job == .winback ? nil : job)
    }

    /// Looks a handed-over list up in a newer member list. Nil when the member list says nothing new about it: its
    /// file was saved, or it was read, before the hand-over or on the same day, or the list's result is already settled.
    public static func count(_ r: WinbackRound, book: WinbackBook, in read: MemberRead, sha256: String) -> WinbackCount? {
        // The list is as of the day its file was saved, if that came before the day it was read: a file exported
        // before the hand-over says nothing about who came back after it, whenever it is brought in.
        guard let sent = book.sent[r.round], book.stage(r) == .sent,
              let from = DayNumber.of(sent.sentDay), let at = DayNumber.of(read.day), at > from else { return nil }
        // Every way a current member of the new list can be recognised.
        var members = Set<String>()
        for m in read.members where isMember(m.status) { members.formUnion(Identity.keys(m)) }
        // Someone who came back counts as back from then on. A drifting member stayed only if they are a member
        // still: each newer list says afresh who is (anyone it shows, unless it shows them as having left, or on
        // their way out: cancelling, sent to collections, off their membership).
        var back = r.kind == .winback ? book.back(r) : []
        if r.kind == .drifting {
            members = []
            for m in read.members where m.status != .ended && m.leaving != true { members.formUnion(Identity.keys(m)) }
        }
        for e in r.entries where e.keys.contains(where: members.contains) { back.insert(e.id) }
        // In list order, so the stored copy is the same however the set happened to be walked.
        let ordered = r.entries.map(\.id).filter(back.contains)
        return WinbackCount(round: r.round, countedAt: read.readAt, membersFile: read.file, membersSHA256: sha256,
                            back: ordered, final: at - from >= r.rules.window)
    }

    /// A list's totals for the proof: people, returns, and the cost of the offers the returning people used, each
    /// for the Ignitris group (index 0) and the comparison group (index 1).
    public static func totals(_ r: WinbackRound, book: WinbackBook, club: String? = nil) -> DayTotals {
        let back = book.back(r)
        var n = [0.0, 0.0], s = n, c = n, c2 = n
        for e in r.entries where club == nil || e.club == club {
            let g = e.control ? 1 : 0
            n[g] += 1
            guard back.contains(e.id) else { continue }
            let cost = r.offers[safe: book.given(e, in: r)]?.cost ?? 0
            s[g] += 1; c[g] += cost; c2[g] += cost * cost
        }
        return DayTotals(d: book.sent[r.round]?.sentDay ?? r.madeDay, n: n, s: s, c: c, c2: c2, mature: book.stage(r) == .settled)
    }

    /// The comparison over every settled list, made safe for small groups (see `Estimate.cautious`).
    public static func estimate(_ book: WinbackBook, value: Double) -> Estimate? { proof(book, value: value)?.estimate }

    /// The proof over every settled list: the comparison, and whether there are enough results yet to call it.
    public static func proof(_ book: WinbackBook, value: Double) -> WinbackProof? {
        var n = [0.0, 0.0], s = n, c = n, c2 = n
        for r in book.rounds where book.stage(r) == .settled {
            let t = totals(r, book: book)
            for g in 0..<2 { n[g] += t.n[g]; s[g] += t.s[g]; c[g] += t.c[g]; c2[g] += t.c2[g] }
        }
        guard let e = Estimate.cautious(n: n, s: s, c: c, c2: c2, value: value) else { return nil }
        return WinbackProof(estimate: e, enough: enough(n: n, s: s))
    }

    /// The range is only to be trusted once each group would have seen a handful come back at the rate both groups
    /// share. Before that a group with nobody back looks certain when it is only small.
    public static func enough(n: [Double], s: [Double]) -> Bool {
        let all = n[0] + n[1]
        guard all > 0 else { return false }
        // Whichever outcome is rarer: coming back on a come-back list, leaving on a drifting one.
        let S = s[0] + s[1]
        return min(n[0], n[1]) * min(S, all - S) / all >= WinbackProof.fewest
    }

    /// About how many people have to be on the lists, split as they are now, before each group would have seen a
    /// handful come back at the rate both groups share. Rounded up to a round number, since it is only a guide.
    public static func peopleNeeded(_ e: Estimate) -> Int? {
        let all = e.nt + e.nc, successes = e.ignitris.successes + e.control.successes
        // The rarer outcome: coming back, or (on a drifting list) leaving.
        let back = min(successes, all - successes)
        guard all > 0, back > 0 else { return nil }
        let likely = min(e.nt, e.nc) * back / all
        guard likely > 0 else { return nil }
        let raw = all * WinbackProof.fewest / likely
        let step: Double = raw < 1_000 ? 10 : 100
        return Int((raw / step).rounded(.up) * step)
    }

    /// The proof as it stood each time a list's result settled, oldest first. Lists settled by the same member list
    /// make one point.
    public static func proofs(_ book: WinbackBook, value: Double) -> [ProofPoint] {
        let settled = book.rounds.filter { book.stage($0) == .settled }
            .sorted { (book.counts[$0.round]?.countedAt ?? "", $0.round) < (book.counts[$1.round]?.countedAt ?? "", $1.round) }
        var n = [0.0, 0.0], s = n, c = n, c2 = n
        var out: [ProofPoint] = []
        for r in settled {
            let t = totals(r, book: book)
            for g in 0..<2 { n[g] += t.n[g]; s[g] += t.s[g]; c[g] += t.c[g]; c2[g] += t.c2[g] }
            guard let e = Estimate.cautious(n: n, s: s, c: c, c2: c2, value: value) else { continue }
            let point = ProofPoint(at: book.counts[r.round]?.countedAt ?? r.madeAt, estimate: e, enough: enough(n: n, s: s))
            if out.last?.at == point.at { out[out.count - 1] = point } else { out.append(point) }
        }
        return out
    }

    /// Where a gym's lists stand, for the pages that sum them up.
    public static func summary(_ book: WinbackBook, pool: WinbackPool?) -> ListsSummary {
        var out = ListsSummary()
        out.made = book.rounds.count
        out.canAsk = pool?.candidates.count ?? 0
        for r in book.rounds {
            let stage = book.stage(r)
            let back = book.back(r)
            out.people += r.entries.count
            // On a drifting list `back` is who stayed, known only once the result settles; who has left shows at
            // the first newer member list.
            let drifting = r.kind == .drifting
            let counted = book.counts[r.round] != nil
            for e in r.entries {
                let isBack = back.contains(e.id) && (!drifting || stage == .settled)
                let isGone = drifting ? counted && !back.contains(e.id) : stage == .settled && !back.contains(e.id)
                if e.control {
                    out.kept += 1
                    if isBack { out.keptBack += 1 }
                } else if stage != .made {
                    if isBack { out.back += 1 } else if isGone { out.notBack += 1 } else { out.asked += 1 }
                }
            }
            if let sent = book.sent[r.round] { out.lastSent = max(out.lastSent ?? "", sent.sentDay) }
            switch stage {
            case .made:
                out.toCheck = ListsSummary.ToCheck(round: r.round, people: r.entries.count, kept: r.entries.filter(\.control).count,
                                                   needYes: r.entries.filter { r.needsYes($0) }.count)
            case .sent:
                out.out += 1
                if out.waiting == nil, let sent = book.sent[r.round], let settles = book.settlesOn(r) {
                    out.waiting = ListsSummary.Out(round: r.round, people: r.entries.count, sent: sent.sentDay, settles: settles,
                                                   backSoFar: book.counts[r.round].map { $0.back.count })
                }
            case .settled:
                out.out += 1; out.settled += 1
                if let at = book.counts[r.round]?.countedAt { out.lastCounted = max(out.lastCounted ?? "", String(at.prefix(10))) }
            }
        }
        return out
    }

    /// What a list is expected to cost the gym: each offer's cost times the chance its person comes back.
    public static func expectedSpend(_ r: WinbackRound, book: WinbackBook) -> Double {
        r.entries.reduce(0) { sum, e in
            let k = book.given(e, in: r)
            return sum + (e.chances[safe: k] ?? 0) / 100 * (r.offers[safe: k]?.cost ?? 0)
        }
    }

    /// Expected spend of the lists handed over in the same calendar month as `today`.
    public static func spentThisMonth(_ book: WinbackBook, today: String) -> Double {
        book.rounds.reduce(0) { sum, r in
            guard let s = book.sent[r.round], s.sentDay.prefix(7) == today.prefix(7) else { return sum }
            return sum + expectedSpend(r, book: book)
        }
    }

    // MARK: The file for the front desk

    /// The list as a file a front desk, or the gym's own email tool, can use: one row per person with the offer to
    /// make them. People on no offer are there too, last, for a gym that writes to everyone. Nothing in the file
    /// says who is in the comparison group: everyone is treated by what their row says.
    ///
    /// - Parameter notices: the sentence a location's state requires beside an offer chosen for one person, by
    ///   lower-case location name. When anyone on the list needs one, the file gains a column for it.
    public static func handover(_ r: WinbackRound, given: [String: Int], notices: [String: String] = [:]) -> String {
        func cell(_ raw: String) -> String {
            // A cell that starts like a formula would run in a spreadsheet: a leading apostrophe makes it plain text.
            var s = raw
            if let f = s.first, "=+-@\t\r".contains(f) { s = "'" + s }
            return s.contains(where: { ",\"\n\r".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        // An offer from the comparison group is the gym's usual one, not chosen for the person: it needs no notice.
        func notice(_ e: WinbackEntry, _ offer: Rung) -> String {
            e.control || offer.cost <= 0 ? "" : notices[e.club.trimmed.lowercased()] ?? ""
        }
        let noticed = r.entries.contains { e in !notice(e, r.offers[safe: given[e.id] ?? e.given] ?? Rung(label: "", cost: 0, note: "")).isEmpty }
        let severalPlaces = Set(r.entries.map { $0.club.trimmed.lowercased() }).count > 1
        let rows = r.entries.map { e -> (cost: Double, name: String, club: String, line: String) in
            let k = given[e.id] ?? e.given
            let offer = r.offers[safe: k] ?? Rung(label: "No offer", cost: 0, note: "")
            var cells = [e.name, e.email, e.phone, e.club, e.left, offer.label, offer.cost > 0 ? Format.price(offer.cost) : ""]
            if noticed { cells.append(notice(e, offer)) }
            return (offer.cost, e.name, e.club.trimmed, cells.map(cell).joined(separator: ","))
        }
        // A group's list goes location by location, so each front desk finds its own people together.
        .sorted { a, b in
            if severalPlaces, a.club != b.club {
                return a.club.isEmpty != b.club.isEmpty ? !a.club.isEmpty : a.club.localizedCaseInsensitiveCompare(b.club) == .orderedAscending
            }
            return a.cost != b.cost ? a.cost > b.cost : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        let head = "Name,Email,Phone,Location,\(r.kind == .winback ? "Left on" : "Last came in"),Offer,Offer worth" + (noticed ? ",Show with the offer" : "")
        return ([head] + rows.map(\.line)).joined(separator: "\r\n") + "\r\n"
    }

    public static func fileName(_ r: WinbackRound, day: String) -> String { "\(r.kind == .winback ? "Come-back" : "Drifting members") list \(r.round) (\(day)).csv" }
}

// MARK: The proof, for small groups

/// A gym's come-back result so far, and whether it can be called yet.
public struct WinbackProof: Sendable {
    /// Each group needs to have been likely to see at least this many people come back.
    public static let fewest = 5.0

    public let estimate: Estimate
    /// False while the groups are too small for the range to mean anything.
    public let enough: Bool

    /// Proven: enough results, and the whole range above zero.
    public var proven: Bool { enough && estimate.lo > 0 }
    /// The extra money proven so far: the low end of the range, for everyone Ignitris chose an offer for.
    public var gain: Double { proven ? estimate.lo * estimate.nt : 0 }
    /// Ignitris's fee so far. Nothing unless a gain is proven.
    public func fee(share: Double) -> Double { share * gain }
}

public extension Estimate {
    /// The comparison of `compare`, made safe for the small groups a single gym has.
    ///
    /// `compare` takes each group's spread from that group alone, which is right for thousands of people and wrong
    /// for a few: a comparison group of 11 in which nobody came back has no spread at all, and anything would look
    /// proven against it. Here a group's own spread is trusted only once it was likely to see plenty of people come
    /// back; until then the spread both groups share stands in for it, in full for a group likely to see five or
    /// fewer. The range is also a little wider the fewer people there are (Student's t in place of 1.96).
    ///
    /// And it is wide enough to stay right however often it is looked at. The result is worked out again with every
    /// member list, so a range made for a single look would, over a year of lists, call a gain that isn't there
    /// about one time in ten. This one reaches `Stats.anytimeReach` standard errors in place of 1.96, so the chance
    /// of that stays about 1 in 40 at most, however many lists there are.
    ///
    /// Last, each end of the range takes the spread the two groups would have if the gain were that end: both groups'
    /// results moved apart by it around the result of everyone together, each group at its own value a person back
    /// (the member's value less that group's offer). So whether the range clears zero is judged by the spread the
    /// groups would have if Ignitris added nothing. Taking each group's spread from its own people instead called an
    /// offer that costs real money, and brings back just enough people to pay for itself, a gain for as many as one
    /// gym in eight: the usual group, with fewer people back, looked steadier than it was.
    static func cautious(n: [Double], s: [Double], c: [Double], c2: [Double], value V: Double) -> Estimate? {
        guard let e = compare(n: n, s: s, c: c, c2: c2, value: V) else { return nil }
        let N = n[0] + n[1], S = s[0] + s[1], C = c[0] + c[1], C2 = c2[0] + c2[1]
        let mean = (S * V - C) / N
        let shared = max(0, (V * V * S - 2 * V * C + C2) / N - mean * mean)
        // The rarer outcome sets how far a group's own spread can be trusted: coming back, or (on a drifting list) leaving.
        let rate = min(S, N - S) / N
        func spread(_ g: GroupStats) -> Double {
            let likely = g.n * rate
            return max(g.variance, shared * (likely > 0 ? min(1, WinbackProof.fewest / likely) : 1))
        }
        let own = spread(e.ignitris) / n[0] + spread(e.control) / n[1]
        // The spread if the gain were `gain`. A group with nobody back is taken at the full value, which gives it the
        // most spread.
        let together = (e.ignitris.mean * n[0] + e.control.mean * n[1]) / N
        let each = (0..<2).map { s[$0] > 0 ? V - c[$0] / s[$0] : V }
        func se(at gain: Double) -> Double {
            var moved = 0.0
            for g in 0..<2 where each[g] != 0 {
                let mean = together + (g == 0 ? n[1] : -n[0]) / N * gain
                let p = min(1, max(0, mean / each[g]))
                moved += p * (1 - p) * each[g] * each[g] / n[g]
            }
            return max(own, moved).squareRoot()
        }
        let df = max(1, N - 2)
        let t = 1.96 + 2.372 / df + 2.82 / (df * df)
        let reach = Stats.anytimeReach(people: N) * t / 1.96
        // Each end is where the estimate sits exactly `reach` of that end's own spread away, found by halving.
        let widest = own.squareRoot() + (0..<2).map { abs(each[$0]) / 2 / n[$0].squareRoot() }.reduce(0, +)
        func end(_ side: Double) -> Double {
            var near = e.diff, far = e.diff + side * reach * widest
            for _ in 0..<60 {
                let mid = (near + far) / 2
                if abs(mid - e.diff) < reach * se(at: mid) { near = mid } else { far = mid }
            }
            return (near + far) / 2
        }
        var lo = end(-1)
        let hi = end(1)
        let atZero = se(at: 0)
        if lo > 0, e.diff <= reach * atZero { lo = 0 }
        let z = atZero > 0 ? e.diff / atZero : 0
        return Estimate(ignitris: e.ignitris, control: e.control, diff: e.diff, se: (e.diff - lo) / reach, lo: lo, hi: hi,
                        z: z, p: 2 * (1 - Stats.normCdf(abs(z))))
    }
}

// MARK: A gym's own data, as the screens read it

public extension GymSetup {
    /// The program a gym's answers describe, whether or not it was switched on at setup. A program added to the app
    /// after the gym's setup is described from its usual answers.
    func program(_ id: String) -> Program? {
        guard let p = programs.first(where: { $0.id == id }) ?? GymSetup.defaultPrograms.first(where: { $0.id == id }) else { return nil }
        return program(p)
    }
}

public extension Snapshot {
    /// A gym's snapshot with what its member lists and come-back lists have added since setup: the people on each
    /// list, what each was given, who came back, and the totals the proof is worked from. The snapshot stored at
    /// setup never changes; this is always built afresh from it and from the stored reads.
    ///
    /// - Parameters:
    ///   - turnedOn: programs switched on after setup.
    ///   - pool: who can go on the next list, for the program's size and its starting chances.
    ///   - job: which job's lists these are. Call once for each job the gym runs.
    func withWinbacks(_ book: WinbackBook, pool: WinbackPool?, turnedOn: Set<String> = [], now: Date, job: ListJob = .winback,
                      calendar: Calendar = WallClock.localCalendar) -> Snapshot {
        var out = self
        out.meta.asOf = DateText.isoTime(now, calendar: calendar)
        for id in GymSetup.programIDs where turnedOn.contains(id) && !out.programs.contains(where: { $0.id == id }) {
            if let p = setup?.program(id) { out.programs.append(p) }
        }
        guard let i = out.programs.firstIndex(where: { $0.id == job.programID }) else { return out }
        var prog = out.programs[i]
        let costs = prog.rungs.map(\.cost)

        if let pool {
            let learnt = Winback.learning(book, costs: costs, dues: meta.dues, job: job)
            prog.volume = Double(pool.candidates.count)
            prog.population = pool.candidates.map { c in
                Winback.reading(job, costs: costs, dues: meta.dues, learned: learnt.learned, since: c.left, daysSince: c.daysGone,
                                joined: c.member.joined, lastVisit: c.member.lastVisit).chances.map { ($0 * 1000).rounded() }
            }
        }

        let handed = book.rounds.filter { book.sent[$0.round] != nil }
        if let first = handed.first.flatMap({ book.sent[$0.round] }) {
            prog.status = "running"
            prog.start = first.sentAt
        }
        prog.daily = handed.map { Winback.totals($0, book: book) }
        // The proof is read list by list, made safe for the small groups one gym has. "Proven since" is the start of
        // the unbroken run of proven results that reaches the newest one.
        let proofs = Winback.proofs(book, value: prog.value)
        prog.proofs = proofs
        prog.lists = Winback.summary(book, pool: pool)
        prog.clearSince = nil
        if proofs.last?.proven == true {
            var first = proofs.count - 1
            while first > 0, proofs[first - 1].proven { first -= 1 }
            prog.clearSince = proofs[first].at
        }
        let settled = book.rounds.filter { book.stage($0) == .settled }
        if !settled.isEmpty {
            var clubs = Set<String>()
            for r in settled { for e in r.entries { clubs.insert(e.club) } }
            prog.byClub = clubs.map { club -> ClubTotals in
                var n = [0.0, 0.0], s = n, c = n, c2 = n
                for r in settled {
                    let t = Winback.totals(r, book: book, club: club)
                    for g in 0..<2 { n[g] += t.n[g]; s[g] += t.s[g]; c[g] += t.c[g]; c2[g] += t.c2[g] }
                }
                return ClubTotals(club: club.isEmpty ? "No location" : club, n: n, s: s, c: c, c2: c2)
            }
            .sorted { $0.club < $1.club }
            var ig = Array(repeating: [0.0, 0.0], count: costs.count), ct = ig
            for r in settled where r.offers.count == costs.count {
                let back = book.back(r)
                for e in r.entries {
                    let k = book.given(e, in: r)
                    guard costs.indices.contains(k) else { continue }
                    if e.control { ct[k][0] += 1; if back.contains(e.id) { ct[k][1] += 1 } }
                    else { ig[k][0] += 1; if back.contains(e.id) { ig[k][1] += 1 } }
                }
            }
            prog.rungStats = RungStats(ignitris: ig, control: ct)
        }
        out.programs[i] = prog

        for r in book.rounds {
            let sent = book.sent[r.round]
            let count = book.counts[r.round]
            let back = book.back(r)
            let settled = count?.final == true
            let deadline = sent.flatMap { DayNumber.of($0.sentDay) }.map { DayNumber.text($0 + r.rules.window) } ?? r.madeDay
            for e in r.entries {
                let given = book.given(e, in: r)
                let offer = r.offers[safe: given]?.label ?? "No offer"
                let needsYes = r.needsYes(e)
                var approval: Approval?
                if needsYes {
                    if let s = sent { approval = Approval(status: s.decided[e.id] == true ? "approved" : "declined", by: nil, t: s.sentAt) }
                    else { approval = Approval(status: "pending", by: nil, t: nil) }
                }
                let drifting = r.kind == .drifting
                let list = drifting ? "drifting list \(r.round)" : "come-back list \(r.round)"
                var timeline = [TimelineEntry(t: e.left, source: "Member list", text: (drifting ? "Last came in" : "Left") + (e.club.isEmpty ? "." : " \(e.club)."))]
                timeline.append(TimelineEntry(t: r.madeAt, source: "Ignitris", text: e.control
                    ? "Put on \(list), in the group kept on your usual offer so the gain can be measured."
                    : e.trying ? "Put on \(list). Trying \(r.offers[safe: e.given]?.label.lowerFirst ?? "an offer") to learn how well it works here."
                               : "Put on \(list). Chose \(r.offers[safe: e.given]?.label.lowerFirst ?? "no offer")."))
                if let s = sent {
                    let late = needsYes && s.decided[e.id] == nil
                    timeline.append(TimelineEntry(t: s.sentAt, source: "Front desk", text: "List handed over with \(offer.lowerFirst)."
                        + (late ? " Nobody had said yes to the bigger offer, so the best one under the limit went out." : "")))
                }
                var outcome = "open", outcomeT: String?
                if back.contains(e.id), !drifting || settled {
                    outcome = "joined"; outcomeT = count?.countedAt
                    timeline.append(TimelineEntry(t: count?.countedAt ?? r.madeAt, source: "Member list",
                                                  text: drifting ? "Still a member when the list’s result was counted." : "A member again."))
                } else if settled {
                    outcome = "lost"; outcomeT = count?.countedAt
                    timeline.append(TimelineEntry(t: count?.countedAt ?? r.madeAt, source: "Member list",
                                                  text: drifting ? "Had left when the list’s result was counted." : "Not back when the list’s result was counted."))
                }
                let lift = (e.chances.max() ?? 0) - (e.chances.first ?? 0)
                out.people.append(Person(id: e.id, name: e.name, contact: [e.email, e.phone].filter { !$0.isEmpty }.joined(separator: " · "),
                                         club: e.club.isEmpty ? "No location" : e.club, program: job.programID,
                                         group: e.control ? "control" : "ignitris", entered: r.madeAt, decided: r.madeAt,
                                         channel: e.email.isEmpty ? "call" : "email", p0: e.chances.first ?? 0, chances: e.chances,
                                         best: e.best, given: given, approval: approval, outcome: outcome, deadline: deadline,
                                         source: "Member list", signals: e.signals,
                                         sens: Sensitivity(level: lift >= 6 ? "high" : lift >= 3 ? "medium" : "low", why: []),
                                         outcomeT: outcomeT, timeline: timeline, last: outcomeT ?? sent?.sentAt ?? r.madeAt))
                out.actions.append(Action(id: "a-\(e.id)", t: sent?.sentAt ?? r.madeAt, person: e.id, program: job.programID, given: given,
                                          dest: e.email.isEmpty ? "call" : "email",
                                          status: sent != nil ? "delivered" : needsYes ? "approval" : "scheduled"))
            }
        }
        return out
    }
}
