import Foundation

// At-risk active members; same round pipeline and holdout hash as win-back (see Winback.swift). A member list
// dated 60+ days after hand-off settles the round. Discounts to members who would have stayed are pure cost, so
// the optimizer often picks a no-discount front-desk touch.
//
// StateRules' open-to-all statutes cover prospects, not current members, so nobody is excluded here on that basis.
// NY's disclosure rule exempts prices below the member's current rate.

/// List purpose. Each job has independent rounds, IDs and proof.
public enum ListJob: String, Codable, Sendable, CaseIterable {
    case winback, drifting

    public init?(program: String) { self.init(rawValue: program) }

    public var programID: String { rawValue }
    /// Persistence source keys.
    public var listSource: String { "\(rawValue).list" }
    public var sentSource: String { "\(rawValue).sent" }
    public var countSource: String { "\(rawValue).count" }
    /// Row-ID prefix: "w2-17", "d2-17".
    var idPrefix: String { self == .winback ? "w" : "d" }
    public var rules: WinbackRules { self == .winback ? .standard : .drifting }
}

public extension WinbackRules {
    /// 30 days idle (14 for members under 90 days); settles after 60 days.
    static let drifting = WinbackRules(minDays: 30, maxDays: 365, window: 60, newMinDays: 14)
}

// MARK: Who is drifting

public enum Drifting {
    public static let programID = ListJob.drifting.programID
    /// Minimum days between listings of the same member.
    public static let gap = 90
    /// Tenure below this counts as a new member.
    public static let newDays = 90

    /// Eligible drifting members plus exclusion counts by reason.
    public static func pool(_ read: MemberRead, today: String, book: WinbackBook = WinbackBook(), rules: WinbackRules = .drifting) -> WinbackPool {
        var pool = WinbackPool()
        pool.job = .drifting
        guard let now = DayNumber.of(today) else { return pool }
        var listedOn: [String: Int] = [:]
        for r in book.rounds {
            guard let d = DayNumber.of(r.madeDay) else { continue }
            for e in r.entries { for k in e.keys { listedOn[k] = max(listedOn[k] ?? d, d) } }
        }
        // Exports may have one row per membership; dedupe by identity, keeping the latest visit.
        var seen = Set<String>()
        // Prospects, drop-ins and lapsed clients have no membership to retain.
        let members = read.members.filter { $0.status == .active || $0.status == .frozen }.sorted { ($0.lastVisit ?? "") > ($1.lastVisit ?? "") }
        for m in members {
            let ids = Identity.keys(m)
            if ids.contains(where: seen.contains) { continue }
            seen.formUnion(ids)
            pool.former += 1
            if m.status == .frozen { pool.onHold += 1; continue }
            guard let seen = m.lastVisit, let last = DayNumber.of(seen), last <= now else { pool.noDate += 1; continue }
            let idle = now - last
            let tenure = m.joined.flatMap(DayNumber.of).map { now - $0 }
            let isNew = tenure.map { $0 >= 0 && $0 < newDays } ?? false
            if idle < (isNew ? rules.newMinDays ?? rules.minDays : rules.minDays) { pool.tooSoon += 1; continue }
            if idle > rules.maxDays { pool.tooLong += 1; continue }
            let keys = Identity.keys(m)
            if keys.contains(where: { k in listedOn[k].map { now - $0 < gap } ?? false }) { pool.listed += 1; continue }
            guard !keys.isEmpty, !(m.email.trimmed.isEmpty && Identity.phone(m.phone).count < 7) else { pool.noContact += 1; continue }
            pool.candidates.append(.init(member: m, keys: keys, left: seen, daysGone: idle))
        }
        return pool
    }
}

// MARK: How likely a drifting member is to stay

/// P(still a member at settlement) per rung.
///
/// Cold-start prior is 0.75: idle members typically keep paying a couple of months before cancelling. New members
/// and long-idle members skew toward churn; long-tenured ones toward retention. Offer lift scales with sqrt(cost/dues).
/// Settled results rescale each rung's churn via `learned`, shrunk toward 1 until there is enough data.
public struct DriftModel: Sendable {
    public static let baseChance = 0.75
    /// Shrinkage pseudo-count of churned members per rung.
    static let trust = 4.0
    /// Log-odds lift for an offer equal to one month's dues.
    static let liftPerMonth = 0.3

    public let costs: [Double]
    public let dues: Double
    /// Per-rung observed/expected churn multiplier.
    public let learned: [Double]

    public init(costs: [Double], dues: Double, learned: [Double]? = nil) {
        self.costs = costs
        self.dues = dues
        self.learned = learned.flatMap { $0.count == costs.count ? $0 : nil } ?? Array(repeating: 1, count: costs.count)
    }

    /// `idle`: days since last visit. `tenure`: days since joining, if known.
    public func read(idle: Int, tenure: Int?, learning: Bool = true) -> WinbackModel.Reading {
        var z = log(Self.baseChance / (1 - Self.baseChance))
        var p = Self.baseChance
        var signals: [Signal] = []
        func move(_ dz: Double, _ text: String) {
            z += dz
            let q = WinbackModel.sigmoid(z)
            signals.append(Signal(text: text, points: (q - p) * 100))
            p = q
        }
        if let t = tenure {
            if t < Drifting.newDays { move(-0.45, "Joined only \(WinbackModel.ago(max(t, 0)))") }
            else if t >= 730 { move(0.45, "A member for \(WinbackModel.span(t))") }
        }
        if idle >= 90 { move(-0.5, "Hasn’t come in for \(WinbackModel.span(idle))") }
        else if idle < 45 { move(0.2, "Last came in \(WinbackModel.ago(idle))") }
        let chances = costs.indices.map { k -> Double in
            let lift = dues > 0 ? Self.liftPerMonth * (costs[k] / dues).squareRoot() : Self.liftPerMonth * Double(k).squareRoot()
            let leave = 1 - WinbackModel.sigmoid(z + lift)
            return min(0.99, max(0.05, 1 - leave * (learning ? learned[k] : 1)))
        }
        return WinbackModel.Reading(chances: chances, signals: signals)
    }
}

// MARK: One reading for either job

extension Winback {
    /// Dispatches to the job's model. `daysSince` is days since leaving (win-back) or since last visit (drifting).
    static func reading(_ job: ListJob, costs: [Double], dues: Double, learned: [Double]?, since: String, daysSince: Int,
                        joined: String?, lastVisit: String?, learning: Bool = true) -> WinbackModel.Reading {
        switch job {
        case .winback:
            let f = facts(left: since, joined: joined, lastVisit: lastVisit)
            return WinbackModel(costs: costs, dues: dues, learned: learned).read(daysGone: daysSince, tenure: f.tenure, idle: f.idle, learning: learning)
        case .drifting:
            let tenure = joined.flatMap { DayNumber.between($0, since) }.map { $0 + daysSince }
            return DriftModel(costs: costs, dues: dues, learned: learned).read(idle: daysSince, tenure: tenure, learning: learning)
        }
    }
}
