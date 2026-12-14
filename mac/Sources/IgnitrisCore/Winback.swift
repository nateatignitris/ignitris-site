import Foundation

// Offline win-back experiments driven entirely by member-list files; no integration or server.
//
// 1. Build. Each eligible former member enters a round once per exit. Holdout assignment uses a deterministic
//    hash, so it can't be steered. Treatment gets the value-maximizing offer within limits. The round is persisted,
//    hashed and logged to the ledger before any contact, so assignment can't be redrawn after outcomes are known.
// 2. Hand-off. Exported for the front desk or the gym's ESP. Final per-person offers (post-approval) are persisted
//    the same way; the settlement window starts.
// 3. Count. Each newer member list is matched against sent rounds. The first list dated >= window days after
//    hand-off settles the round. Both arms are measured by the same list on the same day.
//
// Estimand matches the sample workspace: per-person net value, treatment vs holdout (Stats.swift), settled rounds only.

// MARK: Utilities

/// Deterministic hash; output must never change across platforms or versions or past assignments shift.
public enum Shuffle {
    /// FNV-1a over UTF-8, finalized with the splitmix64 mixer for avalanche.
    public static func hash(_ text: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in text.utf8 { h ^= UInt64(b); h = h &* 0x0000_0100_0000_01b3 }
        h ^= h >> 30; h = h &* 0xbf58_476d_1ce4_e5b9
        h ^= h >> 27; h = h &* 0x94d0_49bb_1331_11eb
        h ^= h >> 31
        return h
    }

    /// Uniform in [0, 1) from the top 53 bits.
    public static func unit(_ text: String) -> Double { Double(hash(text) >> 11) / 9_007_199_254_740_992 }
}

/// Timezone-free day arithmetic (Hinnant's days_from_civil / civil_from_days).
public enum DayNumber {
    /// Days since 1970-01-01. Reads the first 10 chars, so ISO timestamps work.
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

    public static func between(_ a: String, _ b: String) -> Int? {
        guard let x = of(a), let y = of(b) else { return nil }
        return y - x
    }
}

/// Cross-export identity. Row numbers aren't stable, so match on member number, email+name or phone+name.
public enum Identity {
    static func fold(_ s: String) -> String {
        String(String.UnicodeScalarView(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }

    /// Last 10 digits, so "+1 (415) 555-0134" == "415.555.0134".
    static func phone(_ s: String) -> String {
        let digits = s.unicodeScalars.filter { ("0"..."9").contains($0) }
        return String(String.UnicodeScalarView(digits.suffix(10)))
    }

    /// Sorted name tokens, so "Ruiz, Ana" == "Ana Ruiz".
    static func anyOrder(_ s: String) -> String {
        s.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { fold(String($0)) }.filter { !$0.isEmpty }.sorted().joined()
    }

    /// Identity keys, strongest first. Order-insensitive name variants go last so rounds stored before they existed
    /// still match. Member numbers are paired with the name because households can share one account number.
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
}

// MARK: Persisted records

public struct WinbackRules: Codable, Sendable, Hashable {
    /// Minimum days since exit. Shorter invites gaming: cancel to get a return offer.
    public var minDays = 30
    public var maxDays = 365
    /// Settlement window in days after hand-off.
    public var window = 30
    /// Drifting only: idle threshold for members in their first 90 days. Nil for win-back.
    public var newMinDays: Int?

    public init() {}
    public init(minDays: Int, maxDays: Int, window: Int, newMinDays: Int? = nil) {
        self.minDays = minDays; self.maxDays = maxDays; self.window = window; self.newMinDays = newMinDays
    }
    public static let standard = WinbackRules()
}

/// Immutable per-person row as of round creation.
public struct WinbackEntry: Codable, Sendable, Hashable, Identifiable {
    /// "w2-17" = round 2, row 17. Ledger events reference this ID.
    public var id: String
    public var keys: [String]
    public var name: String
    public var email: String
    public var phone: String
    public var club: String
    public var plan: String
    /// Exit day; for drifting, last-visit day.
    public var left: String
    public var joined: String?
    public var lastVisit: String?
    /// Holdout arm.
    public var control: Bool
    /// Modeled success % per rung at creation time.
    public var chances: [Double]
    /// Argmax of expected net value.
    public var best: Int
    public var given: Int
    /// Exploration assignment rather than the expected best.
    public var trying: Bool
    public var signals: [Signal]
}

/// A round as built. Persisted once, never mutated.
public struct WinbackRound: Codable, Sendable, Identifiable {
    public var format = "ignitris-winback-list-v1"
    public var round: Int
    public var madeAt: String
    public var membersFile: String
    public var membersSHA256: String
    /// Offer ladder and limits frozen at creation.
    public var offers: [Rung]
    public var today: Int
    public var value: Double
    public var approvalOver: Double
    public var controlShare: Double
    public var rules: WinbackRules
    /// Per-rung learned multiplier at creation; all 1 before any settled results.
    public var learned: [Double]
    /// Budget multiplier λ; 0 when the budget didn't bind.
    public var lambda: Double
    public var entries: [WinbackEntry]
    /// Nil in rounds written before drifting existed; treat as `.winback`.
    public var job: ListJob? = nil

    public var id: Int { round }
    public var kind: ListJob { job ?? .winback }
    public var madeDay: String { String(madeAt.prefix(10)) }
    public var controls: Int { entries.reduce(0) { $0 + ($1.control ? 1 : 0) } }

    /// Holdout never needs approval: it receives the incumbent offer.
    public func needsYes(_ e: WinbackEntry) -> Bool { !e.control && (offers[safe: e.given]?.cost ?? 0) > approvalOver }

    /// Best rung within the approval limit; used on decline or no decision.
    public func fallback(_ e: WinbackEntry) -> Int {
        var best = 0, bv = -Double.infinity
        for (k, r) in offers.enumerated() where r.cost <= approvalOver && k < e.chances.count {
            let v = e.chances[k] / 100 * (value - r.cost)
            if v > bv + 1e-9 { bv = v; best = k }
        }
        return best
    }
}

/// Final per-person offers at hand-off. Persisted once.
public struct WinbackSent: Codable, Sendable {
    public var format = "ignitris-winback-sent-v1"
    public var round: Int
    public var sentAt: String
    public var file: String
    /// Entry ID -> rung sent.
    public var given: [String: Int]
    /// Approval decisions at hand-off. Approval-required entries absent here timed out and got `fallback`.
    public var decided: [String: Bool]

    public var sentDay: String { String(sentAt.prefix(10)) }

    public init(round: Int, sentAt: String, file: String, given: [String: Int], decided: [String: Bool]) {
        self.round = round; self.sentAt = sentAt; self.file = file; self.given = given; self.decided = decided
    }
}

/// Outcome check of a round against a newer member list. Persisted once.
public struct WinbackCount: Codable, Sendable {
    public var format = "ignitris-winback-count-v1"
    public var round: Int
    public var countedAt: String
    public var membersFile: String
    public var membersSHA256: String
    /// Cumulative returned entry IDs, including earlier counts.
    public var back: [String]
    /// Member list is >= window days after hand-off; settles the round.
    public var final: Bool

    public var countedDay: String { String(countedAt.prefix(10)) }

    public init(round: Int, countedAt: String, membersFile: String, membersSHA256: String, back: [String], final: Bool) {
        self.round = round; self.countedAt = countedAt; self.membersFile = membersFile; self.membersSHA256 = membersSHA256
        self.back = back; self.final = final
    }
}

/// All persisted state for one job's rounds.
public struct WinbackBook: Sendable {
    public var rounds: [WinbackRound] = []
    public var sent: [Int: WinbackSent] = [:]
    /// Latest count per round; counts are cumulative so only the newest matters.
    public var counts: [Int: WinbackCount] = [:]
    /// High-water round number, including dropped rounds absent from `rounds`. Never reused, so ledger entry IDs
    /// stay unambiguous.
    public var numbered = 0

    public init() {}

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

    /// The unsent round. Invariant: at most one.
    public var waiting: WinbackRound? { rounds.last { sent[$0.round] == nil } }

    public func back(_ r: WinbackRound) -> Set<String> { Set(counts[r.round]?.back ?? []) }

    /// Sent rung if handed off, else the planned rung.
    public func given(_ e: WinbackEntry, in r: WinbackRound) -> Int { sent[r.round]?.given[e.id] ?? e.given }

    /// Hand-off day + window; nil if unsent.
    public func settlesOn(_ r: WinbackRound) -> String? {
        guard let s = sent[r.round], let d = DayNumber.of(s.sentDay) else { return nil }
        return DayNumber.text(d + r.rules.window)
    }
}

// MARK: Eligibility

/// Eligible candidates plus exclusion counts by reason.
public struct WinbackPool: Sendable {
    public struct Candidate: Sendable {
        public let member: ImportedMember
        public let keys: [String]
        public let left: String
        public let daysGone: Int
    }

    public var candidates: [Candidate] = []
    /// Distinct people evaluated (ended for win-back, members for drifting).
    public var former = 0
    public var noDate = 0
    public var tooSoon = 0
    /// Visit-derived exit date too recent to trust (see `endedFromVisit`).
    public var visitTooSoon = 0
    public var tooLong = 0
    public var noContact = 0
    /// Already listed for this exit.
    public var listed = 0
    /// Ended one membership but holds another.
    public var stillMember = 0
    /// Excluded by `StateRules`, keyed by state.
    public var byLaw: [String: Int] = [:]
    /// For drifting, `tooSoon` means recently active and `noDate` means no last visit.
    public var job: ListJob = .winback
    /// Drifting: members on hold.
    public var onHold = 0

    public init() {}

    /// Non-zero exclusion reasons as UI strings. Drifting omits `tooSoon`, which isn't an exclusion there.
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

// MARK: Win-back model

/// P(rejoin within window) per rung.
///
/// Cold-start prior ~3.5% with no offer (typical win-back email response), adjusted in log-odds for recency, tenure
/// and pre-exit engagement; offer lift scales with sqrt(cost/dues). Settled results rescale each rung via `learned`,
/// shrunk toward 1 until there is enough data.
public struct WinbackModel: Sendable {
    public static let baseChance = 0.035
    /// Shrinkage pseudo-count of returns per rung.
    static let trust = 4.0
    /// Log-odds lift for an offer equal to one month's dues.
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
        /// Per rung, in [0, 1].
        public let chances: [Double]
        /// Contributions to the no-offer baseline, in percentage points.
        public let signals: [Signal]
    }

    static func sigmoid(_ z: Double) -> Double { 1 / (1 + exp(-z)) }

    /// `tenure`: membership length at exit. `idle`: days from last visit to exit. Both nil when unknown.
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

    /// Argmax of p*(value - cost) - λ*p*cost. Ties resolve to the lower (cheaper) rung.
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

// MARK: Build and count

public enum Winback {
    public static let programID = "winback"
    /// Persistence source keys.
    public static let listSource = "winback.list", sentSource = "winback.sent", countSource = "winback.count"
    /// Treatment fraction given a hash-random rung for exploration.
    public static let tryingShare = 0.3
    /// Settled results per rung before exploration drops to `tryingShareLater`.
    public static let enoughTries = 200
    public static let tryingShareLater = 0.1

    static func isMember(_ s: MemberStatus) -> Bool { s == .active || s == .frozen }

    /// Hash input: seed, draw purpose, identity, exit day. Changing this format reshuffles every assignment.
    static func mark(seed: String, _ c: WinbackPool.Candidate, _ what: String) -> String {
        "\(seed)|\(what)|\(c.keys.first ?? c.member.name)|\(c.left)"
    }

    /// Holdout size `make` will produce; must use the same draw.
    public static func heldBack(_ pool: WinbackPool, share: Double, seed: String) -> Int {
        pool.candidates.filter { Shuffle.unit(mark(seed: seed, $0, "group")) < share }.count
    }

    /// - Parameter offLimits: lower-cased location -> state code (see `GymSetup.noWinbackOffers`). Fully excluded.
    public static func pool(_ read: MemberRead, today: String, book: WinbackBook = WinbackBook(), rules: WinbackRules = .standard,
                            offLimits: [String: String] = [:]) -> WinbackPool {
        var pool = WinbackPool()
        guard let now = DayNumber.of(today) else { return pool }
        // Per identity key: latest listing day and latest round they were counted back from.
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
        // Exit date is the last visit, so visit-to-exit idle time is meaningless.
        let visitIsLeaving = read.columns[MemberRead.endedFromVisit] != nil
        // Per-membership rows: anyone with a non-ended row hasn't left; multiple exits count once, latest first.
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
                // A round on/after this exit covers it. An earlier round covers a prior exit only if they rejoined in
                // between (counted back or a later join date); otherwise the exit date just drifted in the export.
                let againSince = keys.contains { (backFrom[$0] ?? Int.min) >= d } || (m.joined.flatMap(DayNumber.of).map { $0 > d } ?? false)
                if d >= left || !againSince { pool.listed += 1; continue }
            }
            let gone = now - left
            if gone < rules.minDays { pool.tooSoon += 1; continue }
            // Last visit can precede the actual cancel by weeks; double the minimum to avoid contacting recent cancels.
            if visitIsLeaving, m.ended == m.lastVisit, gone < rules.minDays * 2 { pool.visitTooSoon += 1; continue }
            if gone > rules.maxDays { pool.tooLong += 1; continue }
            // Need a contact channel and an identity key for matching.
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

    /// Per-rung observed/expected multipliers and sample counts from settled rounds, both arms included.
    /// Drifting learns churn (observed/expected leavers) rather than returns.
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

    /// Builds the next round from the latest member list.
    ///
    /// - Parameters:
    ///   - seed: per-workspace constant, so assignment is reproducible by anyone with the inputs.
    ///   - budgetLeft: remaining monthly budget; nil is unlimited.
    ///   - job: drifting pools current members and ignores `offLimits` (those statutes cover prospects only).
    public static func make(from read: MemberRead, sha256: String, program: Program, approvalOver: Double, dues: Double,
                            budgetLeft: Double? = nil, seed: String, now: Date, book: WinbackBook = WinbackBook(),
                            rules: WinbackRules? = nil, offLimits: [String: String] = [:], job: ListJob = .winback,
                            calendar: Calendar = WallClock.localCalendar) -> WinbackRound {
        let rules = rules ?? job.rules
        let today = DateText.iso(now, calendar: calendar)
        let number = max(book.rounds.map(\.round).max() ?? 0, book.numbered) + 1
        // Guarantee rung 0 exists and clamp `current` into range.
        var program = program
        if program.rungs.isEmpty { program.rungs = [Rung(label: "No offer", cost: 0, note: "")] }
        program.current = min(max(program.current, 0), program.rungs.count - 1)
        let costs = program.rungs.map(\.cost)
        let learnt = learning(book, costs: costs, dues: dues, job: job)
        let pool = job == .winback ? Self.pool(read, today: today, book: book, rules: rules, offLimits: offLimits)
                                   : Drifting.pool(read, today: today, book: book, rules: rules)

        // Independent Bernoulli holdout per person at `controlShare`. A fixed count per round would skew the share on
        // small rounds, and pooled rounds are only comparable if every round uses the same assignment probability.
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
        // Spend is expected cost: an offer is only redeemed on success.
        var lambda = 0.0
        let spend = choose(0, tryOffers: true)
        if let limit = budgetLeft, spend > limit {
            // Over budget: disable exploration and bisect λ until expected spend fits.
            var lo = 0.0, hi = 1.0
            while choose(hi, tryOffers: false) > limit, hi < 1e6 { hi *= 2 }
            for _ in 0..<40 {
                let mid = (lo + hi) / 2
                if choose(mid, tryOffers: false) > limit { lo = mid } else { hi = mid }
            }
            lambda = hi
            _ = choose(hi, tryOffers: false)
        }

        // Name order makes IDs and the persisted bytes independent of hash order.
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

    /// Nil when the list's effective day isn't after hand-off, or the round is already settled.
    public static func count(_ r: WinbackRound, book: WinbackBook, in read: MemberRead, sha256: String) -> WinbackCount? {
        // Use `read.day` (min of saved/read), so a stale export imported late can't count post-hand-off outcomes.
        guard let sent = book.sent[r.round], book.stage(r) == .sent,
              let from = DayNumber.of(sent.sentDay), let at = DayNumber.of(read.day), at > from else { return nil }
        // Identity keys of current members.
        var members = Set<String>()
        for m in read.members where isMember(m.status) { members.formUnion(Identity.keys(m)) }
        // Win-back returns are sticky across counts. Drifting retention is re-evaluated from scratch on each list:
        // present, not ended, and not flagged `leaving`.
        var back = r.kind == .winback ? book.back(r) : []
        if r.kind == .drifting {
            members = []
            for m in read.members where m.status != .ended && m.leaving != true { members.formUnion(Identity.keys(m)) }
        }
        for e in r.entries where e.keys.contains(where: members.contains) { back.insert(e.id) }
        // Entry order, so the persisted record is deterministic.
        let ordered = r.entries.map(\.id).filter(back.contains)
        return WinbackCount(round: r.round, countedAt: read.readAt, membersFile: read.file, membersSHA256: sha256,
                            back: ordered, final: at - from >= r.rules.window)
    }

    /// Sufficient statistics for one round as [treatment, control]: n, successes, redeemed cost, cost^2.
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

    public static func estimate(_ book: WinbackBook, value: Double) -> Estimate? { proof(book, value: value)?.estimate }

    /// Pooled estimate over all settled rounds via `Estimate.cautious`.
    public static func proof(_ book: WinbackBook, value: Double) -> WinbackProof? {
        var n = [0.0, 0.0], s = n, c = n, c2 = n
        for r in book.rounds where book.stage(r) == .settled {
            let t = totals(r, book: book)
            for g in 0..<2 { n[g] += t.n[g]; s[g] += t.s[g]; c[g] += t.c[g]; c2[g] += t.c2[g] }
        }
        guard let e = Estimate.cautious(n: n, s: s, c: c, c2: c2, value: value) else { return nil }
        return WinbackProof(estimate: e, enough: enough(n: n, s: s))
    }

    /// Expected rare-outcome count in the smaller arm >= `WinbackProof.fewest`. Guards against zero-event arms
    /// producing falsely tight intervals.
    public static func enough(n: [Double], s: [Double]) -> Bool {
        let all = n[0] + n[1]
        guard all > 0 else { return false }
        // Rarer outcome: returns for win-back, churn for drifting.
        let S = s[0] + s[1]
        return min(n[0], n[1]) * min(S, all - S) / all >= WinbackProof.fewest
    }

    /// Total n at which `enough` would hold, at the current split and pooled rate. Rounded up to 10 or 100.
    public static func peopleNeeded(_ e: Estimate) -> Int? {
        let all = e.nt + e.nc, successes = e.ignitris.successes + e.control.successes
        let back = min(successes, all - successes)
        guard all > 0, back > 0 else { return nil }
        let likely = min(e.nt, e.nc) * back / all
        guard likely > 0 else { return nil }
        let raw = all * WinbackProof.fewest / likely
        let step: Double = raw < 1_000 ? 10 : 100
        return Int((raw / step).rounded(.up) * step)
    }

    /// Cumulative proof per settlement, oldest first. Rounds settled by the same member list collapse to one point.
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

    public static func summary(_ book: WinbackBook, pool: WinbackPool?) -> ListsSummary {
        var out = ListsSummary()
        out.made = book.rounds.count
        out.canAsk = pool?.candidates.count ?? 0
        for r in book.rounds {
            let stage = book.stage(r)
            let back = book.back(r)
            out.people += r.entries.count
            // Drifting: `back` (stayed) is only final at settlement, but leavers are known from the first count.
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

    /// Sum of p(success) * cost.
    public static func expectedSpend(_ r: WinbackRound, book: WinbackBook) -> Double {
        r.entries.reduce(0) { sum, e in
            let k = book.given(e, in: r)
            return sum + (e.chances[safe: k] ?? 0) / 100 * (r.offers[safe: k]?.cost ?? 0)
        }
    }

    /// Expected spend of rounds sent in `today`'s calendar month.
    public static func spentThisMonth(_ book: WinbackBook, today: String) -> Double {
        book.rounds.reduce(0) { sum, r in
            guard let s = book.sent[r.round], s.sentDay.prefix(7) == today.prefix(7) else { return sum }
            return sum + expectedSpend(r, book: book)
        }
    }

    // MARK: Hand-off export

    /// CSV for the front desk or ESP, one row per person; no-offer rows sort last. Arm membership is deliberately
    /// absent so staff treat every row by its offer alone (blinding).
    ///
    /// - Parameter notices: lower-cased location -> required disclosure. Adds a column only if any row needs one.
    public static func handover(_ r: WinbackRound, given: [String: Int], notices: [String: String] = [:]) -> String {
        func cell(_ raw: String) -> String {
            // CSV injection guard: prefix formula-leading characters with an apostrophe.
            var s = raw
            if let f = s.first, "=+-@\t\r".contains(f) { s = "'" + s }
            return s.contains(where: { ",\"\n\r".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        // Holdout gets the incumbent offer, which isn't personalized, so no disclosure applies.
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
        // Multi-location: group by club so each desk's rows are contiguous.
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

// MARK: Small-sample proof

/// Pooled result for a list-based program, gated by `enough`.
public struct WinbackProof: Sendable {
    /// Minimum expected rare-outcome count in the smaller arm.
    public static let fewest = 5.0

    public let estimate: Estimate
    public let enough: Bool

    public var proven: Bool { enough && estimate.lo > 0 }
    /// Lower bound * treatment n; zero unless proven.
    public var gain: Double { proven ? estimate.lo * estimate.nt : 0 }
    public func fee(share: Double) -> Double { share * gain }
}

public extension Estimate {
    /// Small-sample-safe variant of `compare` for single-gym data.
    ///
    /// Per-arm variance is unreliable at small n (an 11-person holdout with zero returns has zero variance), so each
    /// arm's variance is floored by the pooled variance, fully below `WinbackProof.fewest` expected events and
    /// tapering above. A small-df t correction widens the multiplier, and `Stats.anytimeReach` replaces 1.96 so
    /// repeated looks keep false positives near 2.5%.
    ///
    /// Each bound is a score-style inversion: the SE at a candidate bound is computed under the null that the effect
    /// equals that bound, with arms shifted around the pooled mean. Using per-arm empirical SEs instead flagged a
    /// break-even offer as a win for up to 1 in 8 gyms, because the low-return holdout looked too stable.
    static func cautious(n: [Double], s: [Double], c: [Double], c2: [Double], value V: Double) -> Estimate? {
        guard let e = compare(n: n, s: s, c: c, c2: c2, value: V) else { return nil }
        let N = n[0] + n[1], S = s[0] + s[1], C = c[0] + c[1], C2 = c2[0] + c2[1]
        let mean = (S * V - C) / N
        let shared = max(0, (V * V * S - 2 * V * C + C2) / N - mean * mean)
        // Rarer outcome rate (returns or churn) drives the variance floor.
        let rate = min(S, N - S) / N
        func spread(_ g: GroupStats) -> Double {
            let likely = g.n * rate
            return max(g.variance, shared * (likely > 0 ? min(1, WinbackProof.fewest / likely) : 1))
        }
        let own = spread(e.ignitris) / n[0] + spread(e.control) / n[1]
        // Per-arm payoff per success; arms with zero successes use full value, the maximum-variance case.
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
        // Solve |bound - diff| = reach * se(bound) by bisection on each side.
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

// MARK: Snapshot assembly

public extension GymSetup {
    /// Program from setup answers regardless of `on`; programs added after setup use `defaultPrograms`.
    func program(_ id: String) -> Program? {
        guard let p = programs.first(where: { $0.id == id }) ?? GymSetup.defaultPrograms.first(where: { $0.id == id }) else { return nil }
        return program(p)
    }
}

public extension Snapshot {
    /// Derives people, actions and proof totals from stored rounds on top of the immutable setup snapshot.
    /// Rebuilt from scratch on every load.
    ///
    /// - Parameters:
    ///   - turnedOn: programs enabled after setup.
    ///   - pool: sizes `volume` and seeds `population`.
    ///   - job: call once per active job.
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
        // `clearSince` is the start of the trailing run of proven points.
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
