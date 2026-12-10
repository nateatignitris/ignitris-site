import Foundation

// The workspace snapshot: everything Ignitris knows about one business at one moment.
// The JSON shape is shared with the web demo (demo/sample_data.json, made by scripts/demo_data.py).

public struct Snapshot: Codable, Sendable {
    public var meta: Meta
    public var programs: [Program]
    public var people: [Person]
    public var actions: [Action]
    public var sources: [Source]
    /// For a real gym: the answers given at setup, exactly as given. The sample has none.
    public var setup: GymSetup?

    public static func decode(_ data: Data) throws -> Snapshot {
        try JSONDecoder().decode(Snapshot.self, from: data)
    }
}

public struct Meta: Codable, Sendable {
    public var workspace: String
    public var clubs: [String]
    public var asOf: String
    public var dues: Double
    public var joiningFee: Double
    public var members: Int
    public var director: String
    public var analyst: String
    /// Offers that cost more than this need a manager's yes.
    public var approvalOver: Double
    /// Ignitris's fee: this share of the low end of the proven gain.
    public var feeShare: Double
    /// Who says yes to offers over the approval limit. Set by a gym's own setup.
    public var approver: String?
    /// The system that holds the member records, and its Mindbody Site ID if there is one.
    public var system: String?
    public var siteID: String?
    /// Monthly offer limit per program, in dollars. Set by a gym's own setup; a missing program has no limit.
    public var budgets: [String: Double]?

    enum CodingKeys: String, CodingKey {
        case workspace, clubs, dues, members, director, analyst, approver, system, budgets
        case asOf = "as_of", joiningFee = "joining_fee", approvalOver = "approval_over", feeShare = "fee_share", siteID = "site_id"
    }
}

public struct Rung: Codable, Sendable, Hashable {
    public var label: String
    public var cost: Double
    public var note: String
}

/// One day of results, split by group: index 0 is the Ignitris group, 1 the control group.
public struct DayTotals: Codable, Sendable {
    public var d: String
    public var n: [Double]
    public var s: [Double]
    public var c: [Double]
    public var c2: [Double]
    public var mature: Bool
}

public struct ClubTotals: Codable, Sendable {
    public var club: String
    public var n: [Double]
    public var s: [Double]
    public var c: [Double]
    public var c2: [Double]
}

public struct GroupCounts: Codable, Sendable {
    public var ignitris: [Double]
    public var control: [Double]
}

public struct RungStats: Codable, Sendable {
    /// Per offer: [people, successes].
    public var ignitris: [[Double]]
    public var control: [[Double]]
}

/// One row of the fairness check: an age band, its people, the average offer and the success rate.
public struct FairnessRow: Codable, Sendable {
    public var band: String
    public var n: Int
    public var avgOffer: Double
    public var rate: Double

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        band = try c.decode(String.self)
        n = Int(try c.decode(Double.self))
        avgOffer = try c.decode(Double.self)
        rate = try c.decode(Double.self)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(band); try c.encode(n); try c.encode(avgOffer); try c.encode(rate)
    }
}

/// A calibration bucket: the chance the model gave (%), what actually happened (%), and how many people.
public struct CalibrationPoint: Codable, Sendable {
    public var predicted: Double
    public var actual: Double
    public var n: Int

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        predicted = try c.decode(Double.self)
        actual = try c.decode(Double.self)
        n = Int(try c.decode(Double.self))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(predicted); try c.encode(actual); try c.encode(n)
    }
}

public struct ChangeEntry: Codable, Sendable, Hashable {
    public var t: String
    public var who: String
    public var what: String
}

public struct Program: Codable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// As recorded in the snapshot: draft, running or proven.
    public var status: String
    public var value: Double
    /// The offer every person gets under today's rule.
    public var current: Int
    public var B: [Double]
    public var rungs: [Rung]
    public var start: String?
    public var mature: Int?
    public var controlShare: Double
    public var who: String
    public var success: String
    public var successNoun: String
    public var successPlural: String
    public var successVerb: String
    public var person: String
    public var people: String
    public var valueLabel: String
    public var valueNote: String
    public var decides: String
    public var volume: Double
    public var volumeLabel: String
    public var daily: [DayTotals]?
    public var mix: GroupCounts?
    public var bestMix: GroupCounts?
    public var rungStats: RungStats?
    public var fairness: [FairnessRow]?
    public var calibration: [CalibrationPoint]?
    public var byClub: [ClubTotals]?
    /// Recent people with the model's chance under every offer, in per mille.
    public var population: [[Double]]
    public var changes: [ChangeEntry]?
    public var clearSince: String?
    /// For a program proven list by list from a gym's own member lists, not day by day: the comparison as it stood
    /// each time a list's result settled, already made safe for small groups. Never stored: it is worked out afresh
    /// from the lists. Nil for a program measured daily.
    public var proofs: [ProofPoint]? = nil
    /// Where such a program's lists stand.
    public var lists: ListsSummary? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, status, value, current, B, rungs, start, mature, who, success, person, people, decides, volume
        case daily, mix, fairness, calibration, population, changes
        case controlShare = "control_share", successNoun = "success_noun", successPlural = "success_plural"
        case successVerb = "success_verb", valueLabel = "value_label", valueNote = "value_note"
        case volumeLabel = "volume_label", bestMix = "best_mix", rungStats = "rung_stats", byClub = "by_club"
        case clearSince = "clear_since"
    }

    /// Win-backs are decided once per email send rather than continuously.
    public var isPerSend: Bool { id == "winback" }
}

public struct Approval: Codable, Sendable, Hashable {
    public var status: String
    public var by: String?
    public var t: String?
}

public struct Sensitivity: Codable, Sendable, Hashable {
    public var level: String
    public var why: [String]
}

/// A reason the model gave a person their chance, and how many points it moved it.
public struct Signal: Codable, Sendable, Hashable {
    public var text: String
    public var points: Double

    public init(text: String, points: Double) { self.text = text; self.points = points }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        text = try c.decode(String.self)
        points = try c.decode(Double.self)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(text); try c.encode(points)
    }
}

public struct TimelineEntry: Codable, Sendable, Hashable {
    public var t: String
    public var source: String
    public var text: String

    public init(t: String, source: String, text: String) { self.t = t; self.source = source; self.text = text }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        t = try c.decode(String.self)
        source = try c.decode(String.self)
        text = try c.decode(String.self)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(t); try c.encode(source); try c.encode(text)
    }
}

public struct Person: Codable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var contact: String
    public var club: String
    public var program: String
    /// "ignitris" or "control".
    public var group: String
    public var entered: String
    public var decided: String?
    public var channel: String
    /// The chance with no offer, in %.
    public var p0: Double
    /// The chance under each offer, in %.
    public var chances: [Double]
    public var best: Int
    public var given: Int
    public var approval: Approval?
    /// waiting, open, joined, lost, kept or left.
    public var outcome: String
    public var deadline: String
    public var source: String
    public var signals: [Signal]
    public var sens: Sensitivity
    public var outcomeT: String?
    public var timeline: [TimelineEntry]
    public var last: String

    enum CodingKeys: String, CodingKey {
        case id, name, contact, club, program, group, entered, decided, channel, p0, chances, best, given
        case approval, outcome, deadline, source, signals, sens, timeline, last
        case outcomeT = "outcome_t"
    }

    public var isIgnitris: Bool { group == "ignitris" }
}

public struct Action: Codable, Sendable, Identifiable {
    public var id: String
    public var t: String
    public var person: String
    public var program: String
    public var given: Int
    /// text, email, desk, phone or call.
    public var dest: String
    /// approval, scheduled, delivered or call.
    public var status: String
}

public struct Check: Codable, Sendable, Hashable {
    public var label: String
    public var value: String

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        label = try c.decode(String.self)
        value = try c.decode(String.self)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(label); try c.encode(value)
    }
}

public struct FieldMapping: Codable, Sendable, Hashable {
    public var theirs: String
    public var ours: String
    public var example: String

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        theirs = try c.decode(String.self)
        ours = try c.decode(String.self)
        example = try c.decode(String.self)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(theirs); try c.encode(ours); try c.encode(example)
    }
}

public struct Source: Codable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var role: String
    public var access: String
    public var write: String?
    public var sync: String
    public var last: String
    public var records: Int
    public var unit: String
    public var daily: [Double]
    public var reads: [String]
    public var never: [String]
    public var checks: [Check]
    public var mapping: [FieldMapping]
}
