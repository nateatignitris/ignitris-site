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

    /// The same comparison within one club.
    func estimate(club: ClubTotals) -> Estimate? {
        Estimate.compare(n: club.n, s: club.s, c: club.c, c2: club.c2, value: value)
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
    /// people, successes, offer cost of successes and its square.
    static func compare(n: [Double], s: [Double], c: [Double], c2: [Double], value V: Double) -> Estimate? {
        guard n.count == 2, s.count == 2, c.count == 2, c2.count == 2, n[0] > 0, n[1] > 0 else { return nil }
        let t = GroupStats(n: n[0], S: s[0], C: c[0], C2: c2[0], V: V)
        let k = GroupStats(n: n[1], S: s[1], C: c[1], C2: c2[1], V: V)
        let diff = t.mean - k.mean
        let se = (t.variance / t.n + k.variance / k.n).squareRoot()
        let z = diff / se
        return Estimate(ignitris: t, control: k, diff: diff, se: se, lo: diff - 1.96 * se, hi: diff + 1.96 * se,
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
