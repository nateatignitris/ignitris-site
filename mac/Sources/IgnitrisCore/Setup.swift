import Foundation

// The answers a gym gives when it sets up Ignitris, and how they become a workspace.
// While setup is open the answers are kept as a draft on disk. Once the gym starts, they are stored in
// the workspace's snapshot, fixed and fingerprinted like everything else Ignitris keeps.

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

/// The system that holds a gym's member records. Ignitris works from the member file each one exports, so any
/// system will do; these are the ones whose files it knows, in the order a gym is offered them.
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

    /// Who mostly runs it, in a few words.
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

    /// Which file to export from it, as one step: the report, and the setting that keeps former members in, as each
    /// system's own help describes them. `named` is what the gym calls a system Ignitris doesn't know.
    public func exportStep(named: String = "your system") -> String {
        switch self {
        case .mindbody: "In Mindbody, export the Members report with every status. It arrives as an Excel file in Requested Reports."
        case .abc: "In ABC, make a custom Members report with Member Name, Ordinal Identifier, Email, Cell Phone, Club Name, Member Status, Status Date, Member Since Date and Last Visit Date, and no Membership State filter. Export it as a CSV or Excel file."
        case .clubReady: "In ClubReady, export the Member List twice, once for Active Members and once for Inactive Members, and the Lost Sheep report for last check-ins. Choose all three files together."
        case .marianaTek: "In Mariana Tek, export Customers - Details and Membership Details, each with dates from your opening day. Choose both files together."
        case .walla: "In Walla, export the Active Plans report with every status checked, Canceled and Completed too, as a CSV file."
        case .arketa: "In Arketa, export Client’s Last Visit and All Subscriptions, with Client ID and Email checked. Choose both files together."
        case .glofox: "In Glofox, export the Lost members report for a custom period from your opening day, and the Members report. Choose both files together."
        case .zenPlanner: "In Zen Planner, open the Memberships report with the default filters removed, press Show All, then export it as CSV."
        case .rockGymPro: "In Rock Gym Pro, run a Customer Query for Customer Type MEMBER with no status limit, then save a Contact List Report as CSV. With more than one location, do this at each, put the location’s name in each file’s name (like Contacts Denver.csv), and choose the files together."
        case .redpoint: "In Redpoint HQ, export the membership tenure report (Insights, Reports, Standard Reports, Contracts) as a CSV or Excel file."
        case .other: "In \(named), export your member list with former members too, as a CSV or Excel file."
        case .clubAutomation: "In \(name), export your member list with former members too, as a CSV or Excel file."
        }
    }

    /// How many files its step asks for: more than one where members and memberships come out apart.
    public var files: Int {
        switch self {
        case .clubReady: 3
        case .marianaTek, .arketa, .glofox: 2
        default: 1
        }
    }

    /// The system a workspace was set up with, from the name it keeps. Nil for one Ignitris doesn't know.
    public static func named(_ name: String?) -> MemberSystem? {
        allCases.first { $0 != .other && $0.name == name }
    }
}

/// One offer a gym can make, priced from its own dues and joining fee.
public struct Offer: Sendable, Hashable, Identifiable {
    public let id: String
    public let label: String
    public let cost: Double

    init(_ id: String, _ label: String, _ cost: Double) { self.id = id; self.label = label; self.cost = cost }
}

/// How a gym wants one program run.
public struct ProgramSetup: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var on: Bool
    /// The offer most people get today, by offer id. "none" is no offer.
    public var today: String
    /// Offers the owner doesn't want Ignitris to use.
    public var off: [String]
    /// The most to give away in offers each month. nil means no limit.
    public var budget: Double?

    public init(id: String, on: Bool, today: String, off: [String] = [], budget: Double? = nil) {
        self.id = id; self.on = on; self.today = today; self.off = off; self.budget = budget
    }
}

/// The plain words for one gym program.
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
    /// Days after the offer before the result counts.
    public let mature: Int
}

/// A location found by searching for it: its address as one line, and its spot on the map. One found by the
/// location finder also keeps the id it was found under, its town, state and country apart, where it was found and
/// the other names it goes by, so a later search and a member file's location column can be matched to it.
public struct SetupPlace: Codable, Sendable, Equatable {
    public var address: String
    public var latitude: Double?
    public var longitude: Double?
    /// The finder's id for it (see `FoundSite.id`). Kept as it is through later searches.
    public var siteID: String?
    public var street: String?
    public var city: String?
    /// The state or province as written: "AZ".
    public var state: String?
    public var postalCode: String?
    public var country: String?
    /// Where it was found: "website", "appleMaps".
    public var sources: [String]?
    /// Each source's own id for it, so a later search knows it however its address is written.
    public var sourceIDs: [String: String]?
    /// Other names it goes by in a member file's location column: "Gilbert", "Life Time Gilbert".
    public var aliases: [String]?
    /// Its page on the gym's website.
    public var page: String?
    /// "upcoming" when it was added before opening; nil when open.
    public var status: String?

    public init(address: String, latitude: Double? = nil, longitude: Double? = nil) {
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct GymSetup: Codable, Sendable, Equatable {
    public var step: SetupStep = .gym
    /// The furthest step reached, so the step list can jump back and forth.
    public var reached: SetupStep = .gym

    // Your gym
    public var business = ""
    public var ownerName = ""
    /// "owner" or "manager".
    public var role = "owner"
    public var locations: [String] = []
    /// The locations that were picked from the place search, by the name each has in `locations`: its address, and
    /// where it stands on the map once that is known. One typed by hand has none.
    public var places: [String: SetupPlace]?
    public var members: Int?
    public var dues: Double?
    public var joiningFee: Double?
    /// How many months a member usually stays.
    public var stayMonths = 12

    // Your members
    public var system: MemberSystem?
    public var otherSystem = ""
    public var siteID = ""
    /// The Site ID as Mindbody knows it: spaces typed by mistake don't count.
    public var siteNumber: String { siteID.filter { !$0.isWhitespace } }
    /// The name of the member file brought in, if any. The file itself is kept beside the draft.
    public var importFile: String?
    /// For a member list read from several files: what reading those files found (see `MemberTable.carried`).
    public var importCarried: MemberTable.Carried?
    /// Ignitris field (raw value) → column number in the file.
    public var mapping: [String: Int] = [:]

    // Offers and limits
    public var programs: [ProgramSetup] = GymSetup.defaultPrograms
    public var approvalOver: Double? = 100
    public var approver = ""
    /// Percent of people kept on today's offers so the gain can be proven.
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

    /// The shares a gym can keep on today's offers. One in two proves a gain with about a third fewer people than
    /// one in five; the share is set once, before the first list, so every list is split the same way.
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

    /// Every offer the program can make, priced from this gym's dues and joining fee.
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

    /// What most people get today. Falls back to no offer if the old choice no longer exists.
    public func todayOffer(_ p: ProgramSetup) -> Offer {
        let all = offers(p.id)
        return all.first { $0.id == p.today } ?? all[0]
    }

    /// The offers Ignitris may choose from: no offer and today's offer always, plus those the owner allows.
    public func allowedOffers(_ p: ProgramSetup) -> [Offer] {
        let today = todayOffer(p).id
        return offers(p.id).filter { $0.id == "none" || $0.id == today || !p.off.contains($0.id) }
    }

    public var newMemberValue: Double { (joiningFee ?? 0) + (dues ?? 0) * Double(stayMonths) }

    /// What one success is worth to the gym.
    /// A member kept, by a save or on a drifting list, is worth half a usual stay of dues.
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

    /// Which file to export, as one step, for the system chosen.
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

    // MARK: Checking the answers

    /// Above these, an answer is almost surely a typo (an extra digit, a key held down), and offers priced from it
    /// would be wrong. The biggest single clubs have about 10,000 members; the dearest memberships about $1,000 a month.
    public static let mostMembersPerLocation = 25_000
    public static let highestDues = 5_000.0
    public static let highestJoiningFee = 10_000.0

    /// What still needs an answer before this step is done, in plain words. Empty when it's ready.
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

    /// The first step that still needs something, if any.
    public var firstUnfinished: SetupStep? {
        SetupStep.allCases.first { $0 != .review && !problems($0).isEmpty }
    }

    // MARK: Becoming a workspace

    /// One sentence for the audit trail.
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

    /// One program as these answers describe it: its offers priced from the gym's dues and fee, what most people
    /// get today, and what a success is worth. It starts with no people and no results.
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

    /// The workspace's starting snapshot: the gym, its programs and limits, and these answers. People, offers
    /// and results arrive later from the gym's data.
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
    /// Whether a location already has this name, whatever its capitals.
    public func hasLocation(_ name: String) -> Bool {
        locations.contains { $0.caseInsensitiveCompare(name.trimmed) == .orderedSame }
    }

    /// Adds a location by the name typed. False when the name is empty or already in the list.
    @discardableResult
    public mutating func addLocation(_ name: String) -> Bool {
        let n = name.trimmed
        guard !n.isEmpty, !hasLocation(n) else { return false }
        locations.append(n)
        return true
    }

    /// Adds a place picked from the search and returns the name it was given, or nil when it is already in the list.
    ///
    /// A place goes by its own name. A group's gyms often share one ("Larkhill Fitness" five times), so from the
    /// second on each is told apart by its street: "Larkhill Fitness – River Rd". The first is renamed the same way
    /// at that moment, so the list reads as one set.
    @discardableResult
    public mutating func addPlace(title: String, address: String) -> String? {
        let t = title.trimmed, a = address.trimmed
        guard !t.isEmpty else { return nil }
        // The same place a second time.
        if placeName(title: t, address: a) != nil { return nil }
        var name = t
        // Shared once another location has the name, or once earlier ones were renamed for sharing it.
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

    /// Whether a place fits what is typed, judged here without asking anyone. Every word typed has to start a word
    /// of the place's name or of its address, and at least one of them a word of its name: "riv", "riverside mill"
    /// and "river 2218" fit Riverside Strength on Mill Pond Rd; "mill" alone does not, since that is about a street
    /// and not about this gym.
    public static func placeFits(title: String, address: String, typed: String) -> Bool {
        let wanted = words(typed), name = words(title), where_ = words(address)
        func starts(_ list: [String], _ w: String) -> Bool { list.contains { $0.hasPrefix(w) } }
        if wanted.contains(where: { starts(name, $0) }) && wanted.allSatisfy({ starts(name, $0) || starts(where_, $0) }) { return true }
        // Words run together or split apart: "lifetime fit" fits Life Time, "cross fit" CrossFit. Some words typed,
        // run together, start the name's words run together from one of them; each word left over is in the name or
        // the address, or only says what kind of place it is ("fit", "gym").
        let n = wanted.count
        guard n > 0 else { return false }
        let tails = name.indices.map { name[$0...].joined() }
        for i in 0..<n {
            for j in (i + 1)...n {
                let run = wanted[i..<j].joined()
                guard run.count >= 3, tails.contains(where: { $0.hasPrefix(run) }) else { continue }
                let rest = wanted[..<i] + wanted[j...]
                if rest.allSatisfy({ starts(name, $0) || starts(where_, $0) || isKindWord($0) }) { return true }
            }
        }
        return false
    }

    /// A word typed after a gym's name that only says what kind of place it is, or the start of one: "fit" of
    /// fitness, "gym", "club". Three letters at least, so a name's own short words never count.
    public static func isKindWord(_ w: String) -> Bool {
        w.count >= 3 && kindWords.contains { $0.hasPrefix(w) }
    }
    static let kindWords = ["fitness", "gym", "gyms", "club", "clubs", "health", "athletic", "athletics", "center", "centre",
                            "studio", "studios", "sports", "wellness", "the"]

    /// Or a place listed under another name whose website is the name typed, with the rest of what was typed in its
    /// address: "Club Fitness Fenton MO" fits Club Elite, 739 Gravois Bluffs Blvd, Fenton, MO, of clubfitness.us.
    public static func siteFits(site: String?, address: String, typed: String) -> Bool {
        guard let site, !site.isEmpty else { return false }
        let name = FoundSites.siteName(FoundSites.domain(site)).filter { $0.isLetter || $0.isNumber }
        let wanted = words(typed)
        guard name.count >= 6 else { return false }
        var joined = "", k = 0
        while k < wanted.count, joined.count < name.count { joined += wanted[k]; k += 1 }
        guard joined == name else { return false }
        let place = words(address)
        return wanted[k...].allSatisfy { w in place.contains { $0.hasPrefix(w) } || isKindWord(w) }
    }

    /// The words typed that spell a place's website, as typed: "Club Fitness" of "Club Fitness Fenton MO" for
    /// clubfitness.us. Nil when the typing doesn't start with it.
    public static func typedSiteName(site: String?, typed: String) -> String? {
        guard let site, !site.isEmpty else { return nil }
        let name = FoundSites.siteName(FoundSites.domain(site)).filter { $0.isLetter || $0.isNumber }
        guard name.count >= 6 else { return nil }
        let tokens = typed.split(whereSeparator: \.isWhitespace).map(String.init)
        var joined = "", k = 0
        while k < tokens.count, joined.count < name.count { joined += words(tokens[k]).joined(); k += 1 }
        return joined == name ? tokens[..<k].joined(separator: " ") : nil
    }

    /// A name a map writes in capitals, as the owner typed it in capitals and small letters: "CLUB FITNESS" is Club
    /// Fitness after "Club Fitness Affton". Otherwise the name as it is: "CORE 704" stays CORE 704 after "core 704".
    public static func asTyped(_ name: String, typed: String) -> String {
        let want = words(name)
        let tokens = typed.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !want.isEmpty, !name.contains(where: \.isLowercase), tokens.count >= want.count,
              tokens.prefix(want.count).map({ words($0).joined() }) == want else { return name }
        let mine = tokens.prefix(want.count).joined(separator: " ")
        return mine.contains(where: \.isUppercase) && mine.contains(where: \.isLowercase) ? mine : name
    }

    /// Plain lower-case words, without accents. An apostrophe joins: "Gold’s Gym" is golds, gym.
    static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Between a shared name and the street that tells one gym from the next, the way groups write their own
    /// locations ("Larkhill Fitness – River Rd"). Not a comma: names are listed with commas between them.
    static let branch = " – "

    /// The name a picked place has in the list: its own, or its own with its street.
    public func placeName(title: String, address: String) -> String? {
        let t = title.trimmed, a = address.trimmed
        return places?.first { $0.value.address == a && ($0.key == t || $0.key.hasPrefix(t + Self.branch)) }?.key
    }

    public mutating func removeLocation(_ name: String) {
        locations.removeAll { $0 == name }
        places?[name] = nil
        if places?.isEmpty == true { places = nil }
    }

    /// The first part of an address: "12 River Rd" of "12 River Rd, Portland, OR".
    static func firstPart(_ address: String) -> String {
        address.split(separator: ",").first.map { String($0).trimmed } ?? ""
    }

    /// The street without its number: "River Rd" of "12 River Rd, Portland, OR", "High St" of "5-7 High St".
    static func street(_ address: String) -> String {
        let words = firstPart(address).split(separator: " ")
        guard words.count > 1, let lead = words.first, lead.first?.isNumber == true else { return firstPart(address) }
        return words.dropFirst().joined(separator: " ")
    }
}

extension String {
    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
