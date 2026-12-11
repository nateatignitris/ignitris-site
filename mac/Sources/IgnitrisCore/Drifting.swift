import Foundation

// Drifting members, worked from the gym's member lists alone, the same way as win-backs (see Winback.swift).
//
// A paying member who has stopped coming in usually cancels within a few months. A drifting list holds every member
// who hasn't been in for 30 days, or for 14 days in their first 90 days. A share of it, drawn by the same fixed
// shuffle, stays on what the gym does today: the comparison group. For everyone else Ignitris chooses the offer with
// the most value after its cost, inside the gym's limits. The list is handed to the front desk, and a member list
// read 60 days or more after the hand-over settles it: whoever is still a member then stayed.
//
// An offer to someone who stays costs the gym whether or not it was what kept them, so a discount is chosen only for
// people likely enough to leave without it. Often the best choice is no offer at all: a word from the front desk.
//
// The state rules on discounts that must be open to everyone cover people who might join, not current members (see
// StateRules), so nobody is left off a drifting list for them. New York's rule spares a price below the member's own.

/// What a list is for: people who left, or members drifting away. Each job keeps its own lists, numbers and proof.
public enum ListJob: String, Codable, Sendable, CaseIterable {
    case winback, drifting

    public init?(program: String) { self.init(rawValue: program) }

    public var programID: String { rawValue }
    /// What each kind of stored read is filed under.
    public var listSource: String { "\(rawValue).list" }
    public var sentSource: String { "\(rawValue).sent" }
    public var countSource: String { "\(rawValue).count" }
    /// The first letter of a person's number on a list: "w2-17", "d2-17".
    var idPrefix: String { self == .winback ? "w" : "d" }
    public var rules: WinbackRules { self == .winback ? .standard : .drifting }
}

public extension WinbackRules {
    /// Members who haven't come in for 30 days, or 14 in their first 90; settled by a member list 60 days on.
    static let drifting = WinbackRules(minDays: 30, maxDays: 365, window: 60, newMinDays: 14)
}

// MARK: Who is drifting

public enum Drifting {
    public static let programID = ListJob.drifting.programID
    /// A member goes on a drifting list at most once in this many days.
    public static let gap = 90
    /// A member who joined less than this many days ago is a new member.
    public static let newDays = 90

    /// Members the newest list shows drifting away, and who it leaves out and why.
    public static func pool(_ read: MemberRead, today: String, book: WinbackBook = WinbackBook(), rules: WinbackRules = .drifting) -> WinbackPool {
        var pool = WinbackPool()
        pool.job = .drifting
        guard let now = DayNumber.of(today) else { return pool }
        var listedOn: [String: Int] = [:]
        for r in book.rounds {
            guard let d = DayNumber.of(r.madeDay) else { continue }
            for e in r.entries { for k in e.keys { listedOn[k] = max(listedOn[k] ?? d, d) } }
        }
        // A file can have a row for each membership: each person once, by their latest visit.
        var seen = Set<String>()
        // Members only: someone the file doesn't mark as one (a prospect, a drop-in, a lapsed client) has no membership to keep.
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

/// The chance a drifting member is still a member when the list settles, under each offer.
///
/// With no results of its own yet, a gym starts from about three in four: members who stop coming in tend to keep
/// paying for a couple of months, then cancel. New members, and people gone longest, are likelier to leave; members
/// of long standing likelier to stay. An offer lowers the odds of leaving, more the bigger it is. Once lists settle,
/// each offer's leaving is scaled by how it actually did here, held close to 1 until there are enough results.
public struct DriftModel: Sendable {
    public static let baseChance = 0.75
    /// A result is worth trusting once about this many people have left on an offer.
    static let trust = 4.0
    /// How much an offer lowers the odds of leaving, for an offer worth one month's dues.
    static let liftPerMonth = 0.3

    public let costs: [Double]
    public let dues: Double
    /// Each offer's leaving, against what was first expected.
    public let learned: [Double]

    public init(costs: [Double], dues: Double, learned: [Double]? = nil) {
        self.costs = costs
        self.dues = dues
        self.learned = learned.flatMap { $0.count == costs.count ? $0 : nil } ?? Array(repeating: 1, count: costs.count)
    }

    /// - Parameters:
    ///   - idle: days since they last came in.
    ///   - tenure: days they have been a member, when the join date is known.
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
    /// What the model said about one person, from the facts on the list: for a come-back list, how long ago they
    /// left, how long they had been a member and how long since they last came in before leaving; for a drifting
    /// list, how long since they last came in and how long they have been a member.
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
