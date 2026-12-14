import Foundation

// Policy simulator. Each person in the recent population has a modeled success probability per offer;
// we pick argmax of expected value net of cost. A monthly budget adds a Lagrange multiplier on spend (λ),
// solved by bisection. Must stay in lockstep with simulate() in demo/dashboard.js.

public struct PolicySettings: Codable, Sendable, Hashable {
    /// Dollar value of one success.
    public var value: Double
    /// Highest allowed index into `Program.rungs`.
    public var maxRung: Int
    /// Offers costing more than this require approval.
    public var approval: Double
    /// Monthly budget in dollars; 0 is unlimited.
    public var budget: Double
    /// Holdout percent kept on the current rule.
    public var control: Double

    public init(value: Double, maxRung: Int, approval: Double, budget: Double, control: Double) {
        self.value = value; self.maxRung = maxRung; self.approval = approval; self.budget = budget; self.control = control
    }

    /// Holdout bounds. Below 5% the lift is unmeasurable.
    public static let controlRange: ClosedRange<Double> = 5...50
}

public struct Simulation: Sendable {
    public let successRate: Double
    public let spendPerPerson: Double
    public let netPerPerson: Double
    public let netSquaredPerPerson: Double
    public let approvalShare: Double
    /// Fraction assigned to each rung.
    public let mix: [Double]
    public let lambda: Double
    public let budgetBinding: Bool
    public let controlShare: Double
    /// Treated (non-holdout) people per volume period.
    public let decided: Double
    /// Expected per-person gain over the current rule.
    public let gain: Double
    /// Sample size for 80% power against the anytime-valid bound; `.infinity` when gain <= 0.
    public let need: Double
    public let isPerSend: Bool
    public let baseSuccessRate: Double
    public let baseGiven: Double

    public var givenPerSuccess: Double { successRate > 0 ? spendPerPerson / successRate : 0 }
    public var totalGain: Double { gain * decided }
    public var totalSpend: Double { spendPerPerson * decided }
    public var approvalsPerDay: Double? { isPerSend ? nil : approvalShare * decided / 30 }
    public var approvalsPerSend: Double? { isPerSend ? approvalShare * decided : nil }
}

public enum Policy {
    /// Sample-workspace budgets.
    public static func defaultBudget(for programID: String) -> Double {
        ["intro": 40000, "saves": 12000, "winback": 65000][programID] ?? 0
    }

    /// `budgets` comes from `GymSetup`; nil falls back to sample budgets.
    public static func defaults(for prog: Program, stage: Stage, approvalOver: Double, budgets: [String: Double]? = nil) -> PolicySettings {
        PolicySettings(value: prog.value,
                       maxRung: prog.rungs.count - 1,
                       approval: approvalOver,
                       budget: budgets.map { $0[prog.id] ?? 0 } ?? defaultBudget(for: prog.id),
                       control: stage == .always ? 10 : (prog.controlShare * 100).rounded())
    }

    public static func simulate(_ prog: Program, _ s: PolicySettings) -> Simulation {
        let costs = prog.rungs.map(\.cost)
        let V = s.value
        let top = max(0, min(s.maxRung, costs.count - 1))
        let cur = prog.current
        let pop = prog.population
        let n = Double(max(pop.count, 1))
        let share = min(0.5, max(0.05, s.control / 100))
        let decided = prog.volume * (1 - share)

        struct Choice { var succ = 0.0, spend = 0.0, x = 0.0, x2 = 0.0, appr = 0.0, mix: [Double], lam: Double }
        func choose(_ lam: Double) -> Choice {
            var r = Choice(mix: Array(repeating: 0, count: costs.count), lam: lam)
            for row in pop {
                var best = 0, bv = -Double.infinity
                for k in 0...top where k < row.count {
                    let p = row[k] / 1000
                    let v = p * (V - costs[k]) - lam * p * costs[k]
                    if v > bv + 1e-9 { bv = v; best = k }
                }
                let p = row[best] / 1000, c = costs[best]
                r.succ += p; r.spend += p * c; r.x += p * (V - c); r.x2 += p * (V - c) * (V - c)
                r.mix[best] += 1
                if c > s.approval { r.appr += 1 }
            }
            r.succ /= n; r.spend /= n; r.x /= n; r.x2 /= n; r.appr /= n
            r.mix = r.mix.map { $0 / n }
            return r
        }

        var r = choose(0)
        var binding = false
        if s.budget > 0, r.spend * decided > s.budget {
            binding = true
            var lo = 0.0, hi = 1.0
            while choose(hi).spend * decided > s.budget, hi < 1e5 { hi *= 2 }
            for _ in 0..<36 {
                let mid = (lo + hi) / 2
                if choose(mid).spend * decided > s.budget { lo = mid } else { hi = mid }
            }
            r = choose(hi)
        }

        var bs = 0.0, bx = 0.0, bx2 = 0.0
        for row in pop where cur < row.count {
            let p = row[cur] / 1000, c = costs[cur]
            bs += p; bx += p * (V - c); bx2 += p * (V - c) * (V - c)
        }
        bs /= n; bx /= n; bx2 /= n
        let varT = r.x2 - r.x * r.x, varC = bx2 - bx * bx
        let gain = r.x - bx
        // 80% power: gain must exceed the anytime bound by 0.84 SE, and the bound depends on n, so iterate
        // to a fixed point starting from z = 2.8.
        var need = Double.infinity
        if gain > 0 {
            let per = (varT / (1 - share) + varC / share) / (gain * gain)
            need = 2.8 * 2.8 * per
            for _ in 0..<40 {
                let z = Stats.anytimeReach(people: need) + 0.84
                need = z * z * per
            }
        }

        return Simulation(successRate: r.succ, spendPerPerson: r.spend, netPerPerson: r.x, netSquaredPerPerson: r.x2,
                          approvalShare: r.appr, mix: r.mix, lambda: r.lam, budgetBinding: binding,
                          controlShare: share, decided: decided, gain: gain, need: need,
                          isPerSend: prog.isPerSend, baseSuccessRate: bs, baseGiven: costs[min(cur, costs.count - 1)])
    }
}

public extension Simulation {
    /// Expected days to significance, given volume per 30 days.
    func days(volume: Double) -> Double? { isPerSend || !need.isFinite ? nil : need / (volume / 30) }
    /// Expected sends to significance, for per-send programs.
    func sends(volume: Double) -> Double? { isPerSend && need.isFinite ? need / volume : nil }
}
