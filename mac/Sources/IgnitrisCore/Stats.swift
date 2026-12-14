import Foundation

// Treatment-vs-holdout estimator on per-person net value X = success * (value - offer cost). Only matured days
// count, so open outcomes never move the result. Must match estimate(), runningSeries() and rateGap() in
// demo/dashboard.js; IgnitrisChecks enforces parity.

public enum Stats {
    /// Abramowitz-Stegun 7.1.26 (|err| < 1.5e-7), same as the web demo.
    public static func erf(_ x: Double) -> Double {
        let s: Double = x < 0 ? -1 : (x > 0 ? 1 : 0)
        let ax = abs(x)
        let t = 1 / (1 + 0.3275911 * ax)
        let poly = ((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592
        return s * (1 - poly * t * exp(-ax * ax))
    }

    public static func normCdf(_ z: Double) -> Double { 0.5 * (1 + erf(z / 2.0.squareRoot())) }

    /// Sample size at which `anytimeReach` is tightest, roughly where a win-back result first becomes callable.
    /// Must be fixed a priori; tuning it on observed data voids the guarantee.
    public static let anytimeTarget = 2_000.0

    /// Half-width in SEs of an anytime-valid confidence sequence.
    ///
    /// Results are recomputed on every import, so a fixed 1.96 SE interval peeked at a dozen times yields a false
    /// positive roughly one time in ten. This is the normal-mixture asymptotic confidence sequence of Waudby-Smith
    /// et al. (2021, "Time-uniform central limit theory and asymptotic confidence sequences"), alpha = 0.05
    /// two-sided, so P(lower bound ever > 0 | no effect) <= ~2.5%. Width: ~3.0 SE at `narrowestAt`, 3.3 at 1/4 of
    /// it, 3.2 at 5x, 4.7 at 100 people.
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
    public let rate: Double
    /// Mean offer cost per success.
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
    /// Treatment mean minus control mean, per person.
    public let diff: Double
    public let se: Double
    public let lo: Double
    public let hi: Double
    public let z: Double
    public let p: Double

    public var nt: Double { ignitris.n }
    public var nc: Double { control.n }
    /// Lower bound of the anytime interval is above zero.
    public var isClear: Bool { lo > 0 }
    /// Cumulative gain across the treatment group.
    public var total: Double { diff * nt }
}

/// Estimate at one point in time. `enough` gates small samples, where the asymptotic interval isn't trustworthy.
public struct ProofPoint: Sendable, Hashable {
    /// "YYYY-MM-DDTHH:MM:SS".
    public let at: String
    public let estimate: Estimate
    public let enough: Bool
    public var proven: Bool { enough && estimate.isClear }

    public init(at: String, estimate: Estimate, enough: Bool) { self.at = at; self.estimate = estimate; self.enough = enough }
}

public enum Standing: Sendable, Hashable {
    /// Nothing measurable sent yet.
    case none
    /// Lists sent, none settled.
    case waiting
    /// Settled results, sample too small.
    case early
    /// Adequate sample, interval includes zero.
    case open
    /// Adequate sample, interval above zero.
    case proven

    public var hasResult: Bool { self == .open || self == .proven }
}

/// Round-level status for a list-based program.
public struct ListsSummary: Sendable, Hashable {
    /// A sent, unsettled round.
    public struct Out: Sendable, Hashable {
        public let round: Int
        public let people: Int
        /// "YYYY-MM-DD".
        public let sent: String
        public let settles: String
        /// Returned so far per the latest import; nil if none since hand-off.
        public let backSoFar: Int?

        public init(round: Int, people: Int, sent: String, settles: String, backSoFar: Int?) {
            self.round = round; self.people = people; self.sent = sent; self.settles = settles; self.backSoFar = backSoFar
        }
    }

    /// A built round not yet sent.
    public struct ToCheck: Sendable, Hashable {
        public let round: Int
        public let people: Int
        /// `kept`: holdout size. `needYes`: offers pending approval.
        public let kept: Int
        public let needYes: Int

        public init(round: Int, people: Int, kept: Int, needYes: Int) {
            self.round = round; self.people = people; self.kept = kept; self.needYes = needYes
        }
    }

    public var made = 0, out = 0, settled = 0
    public var toCheck: ToCheck?
    /// Treatment people on sent rounds: pending, returned, and not returned at settlement.
    public var asked = 0, back = 0, notBack = 0
    /// Holdout across all rounds, and how many returned.
    public var kept = 0, keptBack = 0
    public var people = 0
    /// "YYYY-MM-DD".
    public var lastSent: String?
    public var lastCounted: String?
    /// Oldest unsettled round.
    public var waiting: Out?
    /// Eligible for the next round.
    public var canAsk = 0

    public init() {}
}

public struct RatePoint: Sendable, Hashable {
    public let diff: Double
    public let se: Double
    public var withinNoise: Bool { abs(diff) < 1.96 * se }
}

public extension Program {
    /// Estimate over matured days, or as of `cutoff` (local, unshifted).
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

    /// Per-club estimate. List-based programs use `Estimate.cautious`: smaller n, same peeking frequency.
    func estimate(club: ClubTotals) -> Estimate? {
        proofs != nil ? Estimate.cautious(n: club.n, s: club.s, c: club.c, c2: club.c2, value: value)
                      : Estimate.compare(n: club.n, s: club.s, c: club.c, c2: club.c2, value: value)
    }

    /// Daily series once control n >= 100. Dates local and unshifted; final point is `asOf`.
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
    /// Treatment (index 0) vs control (index 1) from sufficient statistics: n, successes, cost sum, cost^2 sum.
    /// Interval uses `Stats.anytimeReach`, not 1.96, because results are recomputed daily. Mirrors demo `estimate`.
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

    /// Success-rate difference with unpooled SE.
    var rateGap: RatePoint {
        let a = ignitris, b = control
        let d = a.rate - b.rate
        let se = (a.rate * (1 - a.rate) / a.n + b.rate * (1 - b.rate) / b.n).squareRoot()
        return RatePoint(diff: d, se: se)
    }

    /// Fee on the lower bound; zero unless the interval clears zero.
    func fee(share: Double) -> Double { lo > 0 ? share * lo * nt : 0 }
}
