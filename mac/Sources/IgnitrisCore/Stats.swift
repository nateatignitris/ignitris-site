import Foundation

// The proof. Net value per person, X = success × (value − offer cost), compared between the people
// Ignitris decided for and the control group kept on today's rule. Only days whose deadline has
// passed are counted, so nothing still in play moves the result.
// Matches estimate(), runningSeries() and rateGap() in demo/dashboard.js; IgnitrisChecks holds them together.

public enum Stats {
    /// Abramowitz–Stegun 7.1.26, as in the web demo.
    public static func erf(_ x: Double) -> Double {
        let s: Double = x < 0 ? -1 : (x > 0 ? 1 : 0)
        let ax = abs(x)
        let t = 1 / (1 + 0.3275911 * ax)
        let poly = ((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592
        return s * (1 - poly * t * exp(-ax * ax))
    }

    public static func normCdf(_ z: Double) -> Double { 0.5 * (1 + erf(z / 2.0.squareRoot())) }

    /// The number of people at which `anytimeReach` is narrowest: about where a gym's come-back result is first
    /// likely to be called. Fixed in advance, never chosen from a gym's own results.
    public static let anytimeTarget = 2_000.0

    /// How many standard errors a likely range has to reach either side of the estimate so that it stays right
    /// however often it is looked at.
    ///
    /// A range of 1.96 standard errors is right for a result looked at once. A gym's result is worked out again
    /// with every member list, and looked at a dozen times that narrow a range calls a gain that isn't there about
    /// one time in ten. This is the always-valid range of Waudby-Smith, Arbour, Sinha, Kennedy and Ramdas (2021,
    /// "Time-uniform central limit theory and asymptotic confidence sequences", normal mixture, 5% in all): if
    /// Ignitris added nothing, the chance that the range ever sits wholly above zero, at any of any number of looks,
    /// is about 1 in 40 at most. The price is width: about 3.0 standard errors at `narrowestAt` people, 3.3 at a
    /// quarter as many, 3.2 at five times as many, 4.7 at a hundred.
    public static func anytimeReach(people: Double, narrowestAt: Double = anytimeTarget) -> Double {
        let alpha = 0.05
        let tuned = -2 * log(alpha) + log(1 - 2 * log(alpha))
        let r = tuned * max(people, 1) / narrowestAt
        return (2 * (1 + 1 / r) * log((1 + r).squareRoot() / alpha)).squareRoot()
    }
}

public struct GroupStats: Sendable, Hashable {
    public let n: Double
    public let successes: Double
    public let spent: Double
    public let mean: Double
    public let variance: Double
    /// Success rate.
    public let rate: Double
    /// Average offer cost per success.
    public let givenPerSuccess: Double

    init(n: Double, S: Double, C: Double, C2: Double, V: Double) {
        self.n = n
        successes = S
        spent = C
        mean = (S * V - C) / n
        let ex2 = (V * V * S - 2 * V * C + C2) / n
        variance = max(0, ex2 - mean * mean)
        rate = S / n
        givenPerSuccess = S > 0 ? C / S : 0
    }
}

public struct Estimate: Sendable, Hashable {
    public let ignitris: GroupStats
    public let control: GroupStats
    /// Gain per person: Ignitris group mean minus control group mean.
    public let diff: Double
    public let se: Double
    public let lo: Double
    public let hi: Double
    public let z: Double
    public let p: Double

    public var nt: Double { ignitris.n }
    public var nc: Double { control.n }
    /// The 95% range sits wholly above zero.
    public var isClear: Bool { lo > 0 }
    /// Total extra value so far: gain per person times the people Ignitris decided for.
    public var total: Double { diff * nt }
}

/// The comparison as it stood on one day, and whether there were enough results by then for its range to mean
/// anything. A few dozen people can't prove a gain, however the numbers fall.
public struct ProofPoint: Sendable, Hashable {
    /// When it was worked out, as "YYYY-MM-DDTHH:MM:SS".
    public let at: String
    public let estimate: Estimate
    public let enough: Bool
    /// Proven: enough results, and the whole range above zero.
    public var proven: Bool { enough && estimate.isClear }

    public init(at: String, estimate: Estimate, enough: Bool) { self.at = at; self.estimate = estimate; self.enough = enough }
}

/// How far a program's result has come.
public enum Standing: Sendable, Hashable {
    /// Nothing has gone out that could be measured.
    case none
    /// Lists are out; none has a counted result yet.
    case waiting
    /// A result is counted, from too few people for its range to mean anything.
    case early
    /// Enough people, and the likely range still includes zero.
    case open
    /// Enough people, and the whole likely range is above zero.
    case proven

    /// There is a gain to show, with a range that can be trusted.
    public var hasResult: Bool { self == .open || self == .proven }
}

/// Where the lists of a program proven list by list stand.
public struct ListsSummary: Sendable, Hashable {
    /// A list that is with the front desk, its result not settled yet.
    public struct Out: Sendable, Hashable {
        public let round: Int
        public let people: Int
        /// The day it was handed over, and the first day its result can settle: "YYYY-MM-DD".
        public let sent: String
        public let settles: String
        /// People on it who are members again in a newer member list, if one has been read since.
        public let backSoFar: Int?

        public init(round: Int, people: Int, sent: String, settles: String, backSoFar: Int?) {
            self.round = round; self.people = people; self.sent = sent; self.settles = settles; self.backSoFar = backSoFar
        }
    }

    /// A list made and not yet handed over.
    public struct ToCheck: Sendable, Hashable {
        public let round: Int
        public let people: Int
        /// People kept on today's offer, and offers that wait for a yes.
        public let kept: Int
        public let needYes: Int

        public init(round: Int, people: Int, kept: Int, needYes: Int) {
            self.round = round; self.people = people; self.kept = kept; self.needYes = needYes
        }
    }

    /// Lists made, handed over and settled.
    public var made = 0, out = 0, settled = 0
    public var toCheck: ToCheck?
    /// People Ignitris chose an offer for, on lists that are handed over: with the front desk and not back yet,
    /// members again, and not back when their list's result was counted.
    public var asked = 0, back = 0, notBack = 0
    /// People kept on today's offer on any list, and how many of them are members again.
    public var kept = 0, keptBack = 0
    /// Everyone on a list.
    public var people = 0
    /// The newest day a list was handed over, and the day the newest result was counted: "YYYY-MM-DD".
    public var lastSent: String?
    public var lastCounted: String?
    /// The oldest list still out.
    public var waiting: Out?
    /// People who can go on the next list.
    public var canAsk = 0

    public init() {}
}

public struct RatePoint: Sendable, Hashable {
    public let diff: Double
    public let se: Double
    public var withinNoise: Bool { abs(diff) < 1.96 * se }
}

public extension Program {
    /// The estimate from matured days, or as it stood at `cutoff` (a local, unshifted date).
    func estimate(cutoff: Date? = nil, clock: WallClock = WallClock()) -> Estimate? {
        guard let daily, !daily.isEmpty else { return nil }
        let mature = self.mature ?? 0
        let rows = daily.filter { r in
            guard let cutoff else { return r.mature }
            guard let d = clock.parse(r.d) else { return false }
            return clock.addDays(d, 1 + mature) <= cutoff
        }
        func sum(_ g: Int, _ k: KeyPath<DayTotals, [Double]>) -> Double { rows.reduce(0) { $0 + $1[keyPath: k][g] } }
        return Estimate.compare(n: [sum(0, \.n), sum(1, \.n)], s: [sum(0, \.s), sum(1, \.s)],
                                c: [sum(0, \.c), sum(1, \.c)], c2: [sum(0, \.c2), sum(1, \.c2)], value: value)
    }

    /// The same comparison within one club. For a program proven list by list it is made the same careful way as
    /// the whole result (see `Estimate.cautious`), since a location has fewer people and is looked at as often.
    func estimate(club: ClubTotals) -> Estimate? {
        proofs != nil ? Estimate.cautious(n: club.n, s: club.s, c: club.c, c2: club.c2, value: value)
                      : Estimate.compare(n: club.n, s: club.s, c: club.c, c2: club.c2, value: value)
    }

    /// The estimate as it stood each morning, once at least 100 control-group people had finished.
    /// Dates are local and unshifted; the last point is the snapshot's own time.
    func runningSeries(asOf: String, clock: WallClock = WallClock()) -> [(date: Date, estimate: Estimate)] {
        guard let startS = start, let start = clock.parse(startS), let end = clock.parse(asOf) else { return [] }
        var out: [(Date, Estimate)] = []
        var d = clock.addDays(start, (mature ?? 0) + 1)
        while d <= end {
            if let e = estimate(cutoff: d, clock: clock), e.nc >= 100 { out.append((d, e)) }
            d = clock.addDays(d, 1)
        }
        if let last = estimate(clock: clock), out.last.map({ $0.1.nt != last.nt }) ?? true {
            out.append((end, last))
        }
        return out.map { (date: $0.0, estimate: $0.1) }
    }
}

public extension Estimate {
    /// Compares the Ignitris group (index 0) with the control group (index 1) from their totals:
    /// people, successes, offer cost of successes and its square. The range reaches `Stats.anytimeReach` standard
    /// errors either side, not 1.96: a program's result is worked out again every morning, and the range has to stay
    /// right however often it is looked at. The web demo's `estimate` is the same.
    static func compare(n: [Double], s: [Double], c: [Double], c2: [Double], value V: Double) -> Estimate? {
        guard n.count == 2, s.count == 2, c.count == 2, c2.count == 2, n[0] > 0, n[1] > 0 else { return nil }
        let t = GroupStats(n: n[0], S: s[0], C: c[0], C2: c2[0], V: V)
        let k = GroupStats(n: n[1], S: s[1], C: c[1], C2: c2[1], V: V)
        let diff = t.mean - k.mean
        let se = (t.variance / t.n + k.variance / k.n).squareRoot()
        let z = diff / se
        let reach = Stats.anytimeReach(people: n[0] + n[1])
        return Estimate(ignitris: t, control: k, diff: diff, se: se, lo: diff - reach * se, hi: diff + reach * se,
                        z: z, p: 2 * (1 - Stats.normCdf(abs(z))))
    }

    /// The difference in success rate and its standard error.
    var rateGap: RatePoint {
        let a = ignitris, b = control
        let d = a.rate - b.rate
        let se = (a.rate * (1 - a.rate) / a.n + b.rate * (1 - b.rate) / b.n).squareRoot()
        return RatePoint(diff: d, se: se)
    }

    /// Ignitris's fee so far: a share of the low end of the range, and nothing unless the range clears zero.
    func fee(share: Double) -> Double { lo > 0 ? share * lo * nt : 0 }
}
