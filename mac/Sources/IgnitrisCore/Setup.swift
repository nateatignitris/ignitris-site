import Foundation

// Onboarding answers and their conversion into a workspace snapshot. Persisted as an on-disk draft while
// setup is open; on completion they are frozen into `Snapshot.setup` and fingerprinted with the rest.

public enum SetupStep: Int, CaseIterable, Codable, Sendable, Identifiable {
    case gym, members, offers, review

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .gym: "Your gym"
        case .members: "Your members"
        case .offers: "Offers and limits"
        case .review: "Check and start"
        }
    }
}

/// Vendors with known export formats; any other system works via `.other`. Case order is picker order.
public enum MemberSystem: String, CaseIterable, Codable, Sendable, Identifiable {
    case mindbody, abc, clubReady, clubAutomation, marianaTek, walla, arketa, glofox, zenPlanner, rockGymPro, redpoint, other

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .mindbody: "Mindbody"
        case .abc: "ABC Fitness"
        case .clubReady: "ClubReady"
        case .clubAutomation: "Club Automation"
        case .marianaTek: "Mariana Tek"
        case .walla: "Walla"
        case .arketa: "Arketa"
        case .glofox: "Glofox"
        case .zenPlanner: "Zen Planner"
        case .rockGymPro: "Rock Gym Pro"
        case .redpoint: "Redpoint HQ"
        case .other: "Something else"
        }
    }

    /// Picker subtitle: typical customer base.
    public var who: String {
        switch self {
        case .mindbody: "Studios and gyms"
        case .abc: "Ignite or Evolve"
        case .clubReady: "Clubs and franchises"
        case .clubAutomation: "Full-size clubs"
        case .marianaTek, .walla: "Boutique studios"
        case .arketa: "Studios"
        case .glofox: "Studios and boutiques"
        case .zenPlanner: "CrossFit gyms"
        case .rockGymPro, .redpoint: "Climbing gyms"
        case .other: "Tell us its name"
        }
    }

    /// Export instructions per vendor docs, including the filter that keeps former members. `named` labels `.other`.
    public func exportStep(named: String = "your system") -> String {
        switch self {
        case .mindbody: "In Mindbody, export the Members report with every status. It arrives as an Excel file in Requested Reports."
        case .abc: "In ABC, make a custom Members report with Member Name, Ordinal Identifier, Email, Cell Phone, Club Name, Member Status, Status Date, Member Since Date and Last Visit Date, and no Membership State filter. Export it as a CSV or Excel file."
        case .clubReady: "In ClubReady, export the Member List twice, once for Active Members and once for Inactive Members, and the Lost Sheep report for last check-ins. Choose all three files together."
        case .marianaTek: "In Mariana Tek, export Customers - Details and Membership Details, each with dates from your opening day. Choose both files together."
        case .walla: "In Walla, export the Active Plans report with every status ticked, Canceled and Completed too, as a CSV file."
        case .arketa: "In Arketa, export Client’s Last Visit and All Subscriptions, with Client ID and Email ticked. Choose both files together."
        case .glofox: "In Glofox, export the Lost members report for a custom period from your opening day, and the Members report. Choose both files together."
        case .zenPlanner: "In Zen Planner, open the Memberships report with the default filters removed, press Show All, then export it as CSV."
        case .rockGymPro: "In Rock Gym Pro, run a Customer Query for Customer Type MEMBER with no status limit, then save a Contact List Report as CSV. With more than one location, do this at each, put the location’s name in each file’s name (like Contacts Denver.csv), and choose the files together."
        case .redpoint: "In Redpoint HQ, export the membership tenure report (Insights, Reports, Standard Reports, Contracts) as a CSV or Excel file."
        case .other: "In \(named), export your member list with former members too, as a CSV or Excel file."
        case .clubAutomation: "In \(name), export your member list with former members too, as a CSV or Excel file."
        }
    }

    /// Expected file count; >1 where the vendor exports members and memberships separately.
    public var files: Int {
        switch self {
        case .clubReady: 3
        case .marianaTek, .arketa, .glofox: 2
        default: 1
        }
    }

    /// Reverse lookup from `Meta.system`; nil for unknown names.
    public static func named(_ name: String?) -> MemberSystem? {
        allCases.first { $0 != .other && $0.name == name }
    }
}

/// Offer priced from the gym's dues and joining fee.
public struct Offer: Sendable, Hashable, Identifiable {
    public let id: String
    public let label: String
    public let cost: Double

    init(_ id: String, _ label: String, _ cost: Double) { self.id = id; self.label = label; self.cost = cost }
}

public struct ProgramSetup: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var on: Bool
    /// Incumbent offer ID; "none" for no offer.
    public var today: String
    /// Offer IDs excluded by the owner.
    public var off: [String]
    /// Monthly spend cap; nil is unlimited.
    public var budget: Double?

    public init(id: String, on: Bool, today: String, off: [String] = [], budget: Double? = nil) {
        self.id = id; self.on = on; self.today = today; self.off = off; self.budget = budget
    }
}

/// Static display copy for a program.
public struct ProgramInfo: Sendable {
    public let name: String
    public let who: String
    public let decides: String
    public let success: String
    public let successNoun: String
    public let successPlural: String
    public let successVerb: String
    public let person: String
    public let people: String
    public let valueLabel: String
    public let volumeLabel: String
    /// Days after the offer before an outcome is final.
    public let mature: Int
}

/// Place-search result. Coordinates are filled lazily.
public struct SetupPlace: Codable, Sendable, Equatable {
    public var address: String
    public var latitude: Double?
    public var longitude: Double?

    public init(address: String, latitude: Double? = nil, longitude: Double? = nil) {
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct GymSetup: Codable, Sendable, Equatable {
    public var step: SetupStep = .gym
    /// High-water mark for step navigation.
    public var reached: SetupStep = .gym

    // Step: gym
    public var business = ""
    public var ownerName = ""
    /// "owner" or "manager".
    public var role = "owner"
    public var locations: [String] = []
    /// Keyed by `locations` entry. Only place-search picks have one; hand-typed locations don't.
    public var places: [String: SetupPlace]?
    public var members: Int?
    public var dues: Double?
    public var joiningFee: Double?
    /// Typical membership length in months.
    public var stayMonths = 12

    // Step: members
    public var system: MemberSystem?
    public var otherSystem = ""
    public var siteID = ""
    /// `siteID` with whitespace removed.
    public var siteNumber: String { siteID.filter { !$0.isWhitespace } }
    /// Imported file name; the file is stored next to the draft.
    public var importFile: String?
    /// Multi-file imports only; see `MemberTable.carried`.
    public var importCarried: MemberTable.Carried?
    /// `MemberField.rawValue` -> column index.
    public var mapping: [String: Int] = [:]

    // Step: offers
    public var programs: [ProgramSetup] = GymSetup.defaultPrograms
    public var approvalOver: Double? = 100
    public var approver = ""
    /// Holdout percent.
    public var control = 20
    public var textsConsent = false
    public var easyCancel = false

    public init() {}

    public static func blank(owner: String) -> GymSetup {
        var s = GymSetup()
        s.ownerName = owner
        s.approver = owner
        return s
    }

    public static let programIDs = ["intro", "saves", "winback", "drifting"]

    public static let defaultPrograms = [
        ProgramSetup(id: "intro", on: true, today: "fee"),
        ProgramSetup(id: "saves", on: true, today: "none"),
        ProgramSetup(id: "winback", on: false, today: "none"),
        ProgramSetup(id: "drifting", on: false, today: "none"),
    ]

    /// Holdout options. Fixed before the first round so pooled rounds share one split.
    public static let controlChoices = [10, 15, 20, 25, 30, 50]

    // MARK: Programs and offers

    public static func info(_ id: String) -> ProgramInfo {
        switch id {
        case "saves":
            ProgramInfo(name: "Cancel saves", who: "Members who ask to cancel",
                        decides: "When they ask, at the desk or on the phone. Requests made online go on the next morning’s call list.",
                        success: "Still a member 14 days later", successNoun: "saved member", successPlural: "saved members",
                        successVerb: "stayed", person: "request", people: "requests", valueLabel: "Value of a saved member",
                        volumeLabel: "next 30 days", mature: 14)
        case "drifting":
            ProgramInfo(name: "Drifting members", who: "Members who have stopped coming in",
                        decides: "Before each list for the front desk",
                        success: "Still a member 60 days later", successNoun: "kept member", successPlural: "kept members",
                        successVerb: "stayed", person: "member", people: "members", valueLabel: "Value of a kept member",
                        volumeLabel: "next list", mature: 60)
        case "winback":
            ProgramInfo(name: "Win-backs", who: "People who left in the last 12 months", decides: "Before each come-back email",
                        success: "Rejoined within 30 days", successNoun: "returning member", successPlural: "returning members",
                        successVerb: "rejoined", person: "former member", people: "former members",
                        valueLabel: "Value of a returning member", volumeLabel: "next come-back email", mature: 30)
        default:
            ProgramInfo(name: "Intro offers", who: "People on a free pass or trial",
                        decides: "Two days into the pass, or at the desk right after a tour",
                        success: "Joined within 14 days", successNoun: "new member", successPlural: "new members",
                        successVerb: "joined", person: "lead", people: "leads", valueLabel: "Value of a new member",
                        volumeLabel: "next 30 days", mature: 14)
        }
    }

    public func offers(_ id: String) -> [Offer] {
        let d = dues ?? 0, f = joiningFee ?? 0
        let none = Offer("none", "No offer", 0)
        switch id {
        case "saves":
            return [none, Offer("half1", "One month at half price", d / 2), Offer("half2", "Two months at half price", d),
                    Offer("half3", "Three months at half price", 1.5 * d)]
        case "drifting":
            return [none, Offer("half1", "One month at half price", d / 2), Offer("m1", "One month free", d)]
        case "winback":
            return [none] + (f > 0 ? [Offer("fee", "Joining fee waived", f), Offer("fee1", "Fee waived + first month free", f + d)]
                                   : [Offer("m1", "First month free", d), Offer("m2", "Two months free", 2 * d)])
        default:
            return [none] + (f > 0 ? [Offer("fee", "Joining fee waived", f), Offer("fee1", "Fee waived + first month free", f + d),
                                      Offer("fee2", "Fee waived + two months free", f + 2 * d)]
                                   : [Offer("m1", "First month free", d), Offer("m2", "Two months free", 2 * d)])
        }
    }

    /// Falls back to "none" if the stored ID no longer exists.
    public func todayOffer(_ p: ProgramSetup) -> Offer {
        let all = offers(p.id)
        return all.first { $0.id == p.today } ?? all[0]
    }

    /// "none" and the incumbent are always allowed, regardless of `off`.
    public func allowedOffers(_ p: ProgramSetup) -> [Offer] {
        let today = todayOffer(p).id
        return offers(p.id).filter { $0.id == "none" || $0.id == today || !p.off.contains($0.id) }
    }

    public var newMemberValue: Double { (joiningFee ?? 0) + (dues ?? 0) * Double(stayMonths) }

    /// Retention successes (saves, drifting) are valued at half a typical stay; acquisitions at the full value.
    public func value(_ id: String) -> Double { id == "saves" || id == "drifting" ? (dues ?? 0) * Double(stayMonths) / 2 : newMemberValue }

    public func valueNote(_ id: String) -> String {
        if id == "saves" || id == "drifting" {
            let half = Double(stayMonths) / 2
            let months = Format.num(half, half == half.rounded() ? 0 : 1)
            return "About \(months) more months of dues: half a usual stay."
        }
        let fee = (joiningFee ?? 0) > 0 ? "The joining fee plus " : ""
        return "\(fee)\(stayMonths) months of dues, how long a member usually stays.".upperFirst
    }

    public var systemName: String {
        guard let system else { return "your system" }
        if system == .other { return otherSystem.trimmed.isEmpty ? "your system" : otherSystem.trimmed }
        return system.name
    }

    public var exportStep: String {
        (system ?? .other).exportStep(named: systemName)
    }

    public var canNameMembers: Bool {
        [MemberField.fullName, .firstName, .lastName].contains { mapping[$0.rawValue] != nil }
    }

    public var fieldMapping: [MemberField: Int] {
        var out: [MemberField: Int] = [:]
        for (k, v) in mapping { if let f = MemberField(rawValue: k) { out[f] = v } }
        return out
    }

    public mutating func setMapping(_ m: [MemberField: Int]) {
        mapping = Dictionary(uniqueKeysWithValues: m.map { ($0.key.rawValue, $0.value) })
    }

    // MARK: Validation

    /// Typo guards (extra digit, held key). Largest real clubs are ~10k members; top-end dues ~$1k/month.
    public static let mostMembersPerLocation = 25_000
    public static let highestDues = 5_000.0
    public static let highestJoiningFee = 10_000.0

    /// User-facing validation messages; empty when the step is complete.
    public func problems(_ step: SetupStep) -> [String] {
        var out: [String] = []
        switch step {
        case .gym:
            if business.trimmed.isEmpty { out.append("Add your gym’s name.") }
            if ownerName.trimmed.isEmpty { out.append("Add your name.") }
            if locations.isEmpty { out.append("Add at least one location.") }
            if (members ?? 0) < 1 { out.append("Add about how many members you have.") }
            else if let m = members, m > Self.mostMembersPerLocation * max(1, locations.count) {
                out.append("\(Format.int(Double(m))) members is a lot for \(Format.plural(max(1, locations.count), "location", "locations")). Check the number for an extra digit.")
            }
            if (dues ?? 0) <= 0 { out.append("Add your monthly dues.") }
            else if let d = dues, d > Self.highestDues { out.append("\(Format.usd(d)) a month is more than gyms charge. Check your monthly dues for an extra digit.") }
            if (joiningFee ?? -1) < 0 { out.append("Add your joining fee. Enter 0 if you don’t charge one.") }
            else if let f = joiningFee, f > Self.highestJoiningFee { out.append("A \(Format.usd(f)) joining fee is more than gyms charge. Check it for an extra digit.") }
        case .members:
            if system == nil { out.append("Choose the system that holds your member records.") }
            if system == .other, otherSystem.trimmed.isEmpty { out.append("Write the name of the system you use.") }
            if system == .mindbody, !siteNumber.isEmpty, !siteNumber.allSatisfy(\.isNumber) {
                out.append("A Mindbody Site ID is a number, like 123456. Leave it empty if you don’t have it to hand.")
            }
            if importFile != nil, !canNameMembers { out.append("Match a column to your members’ names, or remove the file.") }
        case .offers:
            let on = programs.filter(\.on)
            if on.isEmpty { out.append("Turn on at least one program.") }
            for p in on where allowedOffers(p).count < 2 {
                out.append("Allow at least one offer for \(Self.info(p.id).name.lowercased()).")
            }
            if (approvalOver ?? -1) < 0 { out.append("Add the amount above which an offer needs a yes.") }
            if approver.trimmed.isEmpty { out.append("Add who says yes to bigger offers.") }
            if !textsConsent || !easyCancel { out.append("Tick both rules to go on.") }
        case .review:
            for s in SetupStep.allCases where s != .review { out += problems(s) }
        }
        return out
    }

    public var firstUnfinished: SetupStep? {
        SetupStep.allCases.first { $0 != .review && !problems($0).isEmpty }
    }

    // MARK: Snapshot

    /// Audit-log line for `setupCompleted`.
    public var summary: String {
        let on = programs.filter(\.on).map { Self.info($0.id).name.lowercased() }
        return "Set up Ignitris for \(business.trimmed): \(Format.plural(locations.count, "location", "locations")), about "
            + "\(Format.int(Double(members ?? 0))) members. Programs on: \(Self.list(on)). Offers over "
            + "\(Format.usd(approvalOver ?? 0)) need \(approver.trimmed)’s yes. \(control)% of people stay on your usual offers "
            + "so the gain can be proven."
    }

    static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: return "none"
        case 1: return items[0]
        default: return items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
        }
    }

    /// Draft program with priced rungs and no population or results.
    public func program(_ p: ProgramSetup) -> Program {
        let info = Self.info(p.id)
        let allowed = allowedOffers(p)
        return Program(id: p.id, name: info.name, status: "draft", value: value(p.id),
                       current: allowed.firstIndex { $0.id == todayOffer(p).id } ?? 0, B: [],
                       rungs: allowed.map { Rung(label: $0.label, cost: $0.cost, note: $0.id == todayOffer(p).id ? "What most people get today" : "") },
                       start: nil, mature: info.mature, controlShare: Double(control) / 100, who: info.who,
                       success: info.success, successNoun: info.successNoun, successPlural: info.successPlural,
                       successVerb: info.successVerb, person: info.person, people: info.people,
                       valueLabel: info.valueLabel, valueNote: valueNote(p.id), decides: info.decides,
                       volume: 0, volumeLabel: info.volumeLabel, population: [])
    }

    /// Initial snapshot; people, actions and results arrive from later imports.
    public func snapshot(now: Date, calendar: Calendar = WallClock.localCalendar) -> Snapshot {
        var budgets: [String: Double] = [:]
        for p in programs { if let b = p.budget, b > 0 { budgets[p.id] = b } }
        let progs: [Program] = programs.filter(\.on).map(program)
        var answers = self
        answers.step = .review
        let meta = Meta(workspace: business.trimmed, clubs: locations, asOf: DateText.isoTime(now, calendar: calendar),
                        dues: dues ?? 0, joiningFee: joiningFee ?? 0, members: members ?? 0, director: ownerName.trimmed,
                        analyst: "", approvalOver: approvalOver ?? 0, feeShare: 0.2, approver: approver.trimmed,
                        system: systemName, siteID: siteNumber.isEmpty ? nil : siteNumber, budgets: budgets)
        return Snapshot(meta: meta, programs: progs, people: [], actions: [], sources: [], setup: answers)
    }
}

// MARK: Locations

extension GymSetup {
    /// Case-insensitive, trimmed.
    public func hasLocation(_ name: String) -> Bool {
        locations.contains { $0.caseInsensitiveCompare(name.trimmed) == .orderedSame }
    }

    /// False when empty or duplicate.
    @discardableResult
    public mutating func addLocation(_ name: String) -> Bool {
        let n = name.trimmed
        guard !n.isEmpty, !hasLocation(n) else { return false }
        locations.append(n)
        return true
    }

    /// Returns the assigned name, or nil if already present.
    ///
    /// Chains often share a name across sites, so duplicates get a street suffix ("Larkhill Fitness – River Rd"),
    /// and the first one is retroactively suffixed too so the set stays consistent.
    @discardableResult
    public mutating func addPlace(title: String, address: String) -> String? {
        let t = title.trimmed, a = address.trimmed
        guard !t.isEmpty else { return nil }
        // Exact duplicate.
        if placeName(title: t, address: a) != nil { return nil }
        var name = t
        // Name collides with an existing location or an already-suffixed sibling.
        if hasLocation(t) || places?.keys.contains(where: { $0.hasPrefix(t + Self.branch) }) == true {
            let street = Self.street(a), first = Self.firstPart(a)
            guard let free = [street, first].filter({ !$0.isEmpty }).map({ t + Self.branch + $0 }).first(where: { !hasLocation($0) }) else { return nil }
            name = free
            if let i = locations.firstIndex(where: { $0.caseInsensitiveCompare(t) == .orderedSame }), let p = places?[locations[i]] {
                let s = Self.street(p.address)
                let renamed = t + Self.branch + s
                if !s.isEmpty, !hasLocation(renamed), renamed != name {
                    places?[locations[i]] = nil
                    locations[i] = renamed
                    places?[renamed] = p
                }
            }
        }
        locations.append(name)
        places = (places ?? [:]).merging([name: SetupPlace(address: a)]) { _, new in new }
        return name
    }

    /// Local filter for search results. Every query token must prefix a word in the name or address, and at least
    /// one must hit the name: "riv", "riverside mill", "river 2218" match Riverside Strength on Mill Pond Rd;
    /// "mill" alone doesn't.
    public static func placeFits(title: String, address: String, typed: String) -> Bool {
        let wanted = words(typed), name = words(title), where_ = words(address)
        func starts(_ list: [String], _ w: String) -> Bool { list.contains { $0.hasPrefix(w) } }
        return wanted.contains { starts(name, $0) } && wanted.allSatisfy { starts(name, $0) || starts(where_, $0) }
    }

    /// Case- and diacritic-folded tokens; apostrophes are removed, not split ("Gold’s" -> "golds").
    static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// En dash, not a comma, because location names are joined with commas elsewhere.
    static let branch = " – "

    /// Existing list name for a picked place, with or without street suffix.
    public func placeName(title: String, address: String) -> String? {
        let t = title.trimmed, a = address.trimmed
        return places?.first { $0.value.address == a && ($0.key == t || $0.key.hasPrefix(t + Self.branch)) }?.key
    }

    public mutating func removeLocation(_ name: String) {
        locations.removeAll { $0 == name }
        places?[name] = nil
        if places?.isEmpty == true { places = nil }
    }

    /// "12 River Rd, Portland, OR" -> "12 River Rd".
    static func firstPart(_ address: String) -> String {
        address.split(separator: ",").first.map { String($0).trimmed } ?? ""
    }

    /// Drops a leading house number: "12 River Rd" -> "River Rd", "5-7 High St" -> "High St".
    static func street(_ address: String) -> String {
        let words = firstPart(address).split(separator: " ")
        guard words.count > 1, let lead = words.first, lead.first?.isNumber == true else { return firstPart(address) }
        return words.dropFirst().joined(separator: " ")
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
