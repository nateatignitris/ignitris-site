import Foundation

// The whole of Ignitris in three pages: inactive members, today's outreach, and results.
//
// It works from a gym's member lists alone. The newest list says who has an active membership and no recent visit,
// and who canceled. Each day up to twenty of them come up, and each gets one message in the gym's own name, once the
// owner sends it. A few, picked at random, are left out. When a newer list comes in, both groups are looked up in it:
// how many more came back among the people picked for outreach is an estimate of what outreach did, never a proof.
//
// Everything a person does is kept as small batches that are only ever added to (see DailyBatch), so today's list
// and the results can always be worked out again from the member lists and the batches.

// MARK: What is kept

/// What a message is about.
public enum DailyKind: String, Codable, Sendable, CaseIterable {
    /// A member who has stopped coming in.
    case checkIn
    /// The same, for one who joined in the last three months.
    case new
    /// The same, in the last weeks of December, before the gym fills up.
    case january
    /// Someone who quit.
    case quit
}

public enum DailyHow: String, Codable, Sendable { case sent, called, skipped, alone }

/// One person dealt with on one day: written to, called, skipped, or left alone to compare with.
public struct DailyTouch: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    /// "YYYY-MM-DD".
    public var day: String
    public var how: DailyHow
    public var kind: DailyKind
    /// Every way to recognise them in a later list (see Identity).
    public var keys: [String]
    public var name: String
    public var club: String
    /// The day they last came in, or the day they quit, as the list had it.
    public var since: String
    /// What was sent. Empty for a call, a skip or someone left alone.
    public var subject: String?
    public var body: String?
    /// They were put on the day's list by hand, not drawn, so they say nothing in the comparison.
    public var picked: Bool?

    public init(id: String, day: String, how: DailyHow, kind: DailyKind, keys: [String], name: String, club: String, since: String,
                subject: String? = nil, body: String? = nil, picked: Bool? = nil) {
        self.id = id; self.day = day; self.how = how; self.kind = kind; self.keys = keys; self.name = name; self.club = club
        self.since = since; self.subject = subject; self.body = body; self.picked = picked
    }
}

/// Someone seen back in a newer member list.
public struct DailyReturn: Codable, Sendable, Hashable {
    public var touch: String
    /// The day they came in, or the day of the list that shows them as a member again.
    public var day: String
    public var list: String
    public init(touch: String, day: String, list: String) { self.touch = touch; self.day = day; self.list = list }
}

/// Someone who asked for no more messages.
public struct DailyStop: Codable, Sendable, Hashable {
    public var day: String
    public var name: String
    public var keys: [String]
    public init(day: String, name: String, keys: [String]) { self.day = day; self.name = name; self.keys = keys }
}

/// Something the gym wrote down about someone, for whoever looks next. Never part of a message.
public struct DailyNote: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var day: String
    public var by: String
    public var text: String
    public var keys: [String]
    public var name: String
    public var club: String
    public init(id: String, day: String, by: String, text: String, keys: [String], name: String, club: String) {
        self.id = id; self.day = day; self.by = by; self.text = text; self.keys = keys; self.name = name; self.club = club
    }
}

/// Someone to leave until a day, and why: on vacation, hurt, already talked to. Until that day they don't come up for
/// outreach. From that day on they are due: they still don't come up, and no email goes to them, until someone has
/// looked at the note and closed it or moved it. Everywhere they are counted they are counted as due.
public struct DailyFollowUp: Codable, Sendable, Hashable, Identifiable {
    public enum How: String, Codable, Sendable { case done, moved, canceled }
    public struct Closed: Codable, Sendable, Hashable {
        public var id: String
        public var day: String
        public var how: How
        public init(id: String, day: String, how: How) { self.id = id; self.day = day; self.how = how }
    }
    public var id: String
    /// The day it was set, and the day it is for.
    public var made: String
    public var due: String
    /// What to do, in the gym's words. May be empty.
    public var what: String
    public var by: String
    public var keys: [String]
    public var name: String
    public var club: String
    /// Filled in from the batch that closed it.
    public var closed: Closed?
    public init(id: String, made: String, due: String, what: String, by: String, keys: [String], name: String, club: String) {
        self.id = id; self.made = made; self.due = due; self.what = what; self.by = by; self.keys = keys; self.name = name; self.club = club
    }
}

/// How messages leave this Mac.
public enum DailyRoute: String, Codable, Sendable {
    /// Ignitris hands each one to Mail, which sends it from the gym's own address.
    case mail
    /// Each one opens in the person's own email program, and they press Send there.
    case own
}

public struct DailySettings: Codable, Sendable, Equatable {
    public var gym = ""
    /// What a member pays a month: the price when everyone pays the same, otherwise about the average.
    public var dues = 0.0
    public var samePrice = false
    /// Nil or 0 when the gym charges none.
    public var joiningFee: Double?
    /// Location → its state's two letters, or "--" outside the United States.
    public var states: [String: String] = [:]
    /// Who messages are signed by, and at each location if that differs.
    public var signer = ""
    public var signers: [String: String] = [:]
    public var from = ""
    /// The mailing address at the foot of every email.
    public var address = ""
    public var route = DailyRoute.mail
    /// Leave one in five alone, picked at random.
    public var compare = true
    /// Offer new members a free half hour with a coach. Off until the gym says it makes the offer: an email never
    /// promises something nobody at the gym has agreed to.
    public var coach = false
    /// Offer people who quit their first month back at half price. Off until the gym says so.
    public var half = false
    /// With that offer, leave out the enrollment fee. Nil until the gym says so, as in everything kept before this was asked.
    public var noFee: Bool?
    /// Someone has said yes to the offers ticked above, on a page that asked. Nil in everything kept before it was
    /// asked, when both offers were on by themselves: the ticks are kept, and no message uses them until someone does.
    public var offersAgreed: Bool?
    /// The check before the first email has been gone through.
    public var checked = false

    public init() {}

    /// The share left alone.
    public static let aloneShare = 0.2

    /// The state whose rules a location keeps to. Nil while nobody has said, which holds offers back there.
    public func state(of club: String) -> String? { Self.state(of: club, in: states) }
    static func state(of club: String, in states: [String: String]) -> String? {
        if let s = states[club], !s.isEmpty { return s }
        // Someone with no location in the list goes with the rest when the whole gym is in one state.
        guard club.isEmpty else { return nil }
        let all = Set(states.values)
        return all.count == 1 ? all.first : nil
    }

    /// Whether the offer to former members leaves out an enrollment fee the gym charges.
    public var waivesFee: Bool { offersHalf && noFee == true && (joiningFee ?? 0) > 0 }
    /// What messages really offer: only what is ticked and agreed to.
    public var offersHalf: Bool { half && offersAgreed == true }
    public var offersCoach: Bool { coach && offersAgreed == true }
    /// Offers are ticked from before anyone was asked.
    public var offersUnconfirmed: Bool { (half || coach) && offersAgreed != true }

    /// Whether emails would offer the same as with `other`.
    public func offersSame(as other: DailySettings) -> Bool {
        offersHalf == other.offersHalf && offersCoach == other.offersCoach && waivesFee == other.waivesFee
    }

    /// What still has to be filled in before the first email, in plain words.
    public var missing: [String] {
        var out: [String] = []
        if signer.trimmed.isEmpty { out.append("Add the name your emails are signed with.") }
        if !DailyPool.isEmail(from) { out.append("Add the email address they come from.") }
        if address.trimmed.count < 8 { out.append("Add your gym’s mailing address.") }
        return out
    }
}

/// One thing done, with everything it changed. Stored whole and never edited; taking something back is a batch too.
public struct DailyBatch: Codable, Sendable {
    public var format = "ignitris-daily-v1"
    public var at: String
    public var by: String
    public var settings: DailySettings?
    public var touches: [DailyTouch]?
    public var undone: [String]?
    public var returns: [DailyReturn]?
    public var stops: [DailyStop]?
    /// The day of a member list that was looked through for people who came back.
    public var looked: String?
    // Added later, so all of it may be missing. An earlier version reads past what it doesn't know.
    /// Playbooks as they now stand, rules and approval together.
    public var playbooks: [Playbook]?
    public var notes: [DailyNote]?
    /// Notes taken back, by id.
    public var unnoted: [String]?
    public var followUps: [DailyFollowUp]?
    public var closed: [DailyFollowUp.Closed]?
    /// Follow-ups closed by mistake, by id.
    public var reopened: [String]?
    /// People taken off the do-not-contact list again.
    public var unstopped: [DailyStop]?
    /// The day's list as drawn.
    public var cohort: DailyCohort?
    /// The locations in the list that was looked through. Nil for all of them, as in everything kept before.
    public var lookedAt: [String]?
    /// What the list brought in showed, by location, and what had changed since the one before.
    public var listed: ListRecord?

    public init(at: String, by: String, settings: DailySettings? = nil, touches: [DailyTouch]? = nil, undone: [String]? = nil,
                returns: [DailyReturn]? = nil, stops: [DailyStop]? = nil, looked: String? = nil, playbooks: [Playbook]? = nil,
                notes: [DailyNote]? = nil, unnoted: [String]? = nil, followUps: [DailyFollowUp]? = nil, closed: [DailyFollowUp.Closed]? = nil,
                reopened: [String]? = nil, unstopped: [DailyStop]? = nil, cohort: DailyCohort? = nil, lookedAt: [String]? = nil,
                listed: ListRecord? = nil) {
        self.at = at; self.by = by; self.settings = settings; self.touches = touches; self.undone = undone
        self.returns = returns; self.stops = stops; self.looked = looked; self.playbooks = playbooks
        self.notes = notes; self.unnoted = unnoted; self.followUps = followUps; self.closed = closed
        self.reopened = reopened; self.unstopped = unstopped; self.cohort = cohort; self.lookedAt = lookedAt; self.listed = listed
    }

    /// What it is stored under.
    public static let source = "daily"
}

// MARK: Who the list shows

/// One person who can be written to or called.
public struct DailyPerson: Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let email: String
    public let phone: String
    public let club: String
    public let keys: [String]
    public let quit: Bool
    /// The day they last came in, or quit.
    public let since: String
    /// Days from then to the day of the list.
    public let days: Int
    /// Days they have been, or were, a member.
    public let tenure: Int?
    /// Higher is a better chance.
    public let score: Double

    public var byEmail: Bool { !email.isEmpty }
    /// The address the way Identity writes one.
    public var address: String { email.lowercased() }
    public var first: String { DailyWords.first(name) }
    public var isNew: Bool { !quit && (tenure ?? 9999) < Drifting.newDays }
}

/// What one member list shows: how many have stopped coming in and who quit. Worked out once for each list.
///
/// Everyone is counted as they stood on the day of the list, not today: someone whose last visit was 26 days before
/// the list may well have been in since.
public struct DailyPool: Sendable {
    public struct Place: Sendable, Hashable, Identifiable {
        public let name: String
        public let count: Int
        public var id: String { name }
    }

    /// Why someone counted here can't come up for outreach.
    public enum Held: String, Sendable, CaseIterable {
        /// No email and no phone that could be theirs.
        case noContact
        /// Canceled less than a month ago.
        case justLeft
        /// At a location nobody has said the state of.
        case noState
        /// In a state whose rules on gym discounts Ignitris stays clear of.
        case stateRules
        var stand: MemberStand { switch self { case .noContact: .noContact; case .justLeft: .justLeft; case .noState: .noState; case .stateRules: .stateRules } }
    }

    public var day = ""
    /// Members still with the gym, frozen ones among them.
    public var members = 0
    /// Those of them whose membership is on hold. They are never counted as inactive.
    public var frozen = 0
    /// Members who have stopped coming in, whether or not they can be reached, most first by location.
    public var places: [Place] = []
    public var quietCount: Int { places.reduce(0) { $0 + $1.count } }
    /// Those who can be written to or called, best chances first.
    public var quiet: [DailyPerson] = []
    /// People who quit in the last year.
    public var quitCount = 0
    /// Those who can be asked back, best chances first.
    public var quit: [DailyPerson] = []
    /// The same by location, and those counted who can't come up, by location and by why.
    public var quitAt: [String: Int] = [:]
    var quietHeld: [String: [Held: Int]] = [:]
    var quitHeld: [String: [Held: Int]] = [:]
    /// The state each location's former members are held back for.
    var lawAt: [String: String] = [:]
    /// Members not in for over a year. Writing to them mostly reminds them to cancel, so they are left out.
    public var overAYear = 0
    /// Members with no last visit in the list.
    public var noVisit = 0
    /// People who quit at locations in states where a gym's discounts must be open to everyone, by state.
    public var byLaw: [String: Int] = [:]
    /// Every location in the list.
    public var clubs: [String] = []
    /// Locations nobody has said the state of, and how many who quit wait for it: some states don't allow the offer.
    public var unplaced: [String] = []
    public var waiting = 0
    /// Every row of the list, in its order, with what it says about someone (see Roster.swift).
    public private(set) var everyone: [RosterMember] = []
    /// Which of them are counted as inactive or former.
    public private(set) var counted: [Int] = []
    private var people: [Int: DailyPerson] = [:]
    private var rowOf: [String: Int] = [:]

    /// The person outreach knows a row as. Nil when they can't be reached, or aren't someone it is for.
    func person(_ i: Int) -> DailyPerson? { people[i] }
    /// Someone who can come up, as this list has them.
    public func person(id: String) -> DailyPerson? { rowByID[id].flatMap { people[$0] } }
    private var rowByID: [String: Int] = [:]
    /// The same rows by name and by what can be searched for.
    private(set) var index = MemberIndex([])
    /// Rows that could be either of two people: the same name and phone as both, and nothing else to go by.
    public private(set) var unclear = Set<Int>()
    /// The row that is this person, by the surest way they are recognised. Never one that is plainly someone else.
    public func row(of keys: [String], but mixed: Set<String> = []) -> Int? {
        for k in keys where !mixed.contains(k) { if let i = rowOf[k], !Identity.apart(keys, everyone[i].keys) { return i } }
        return nil
    }

    /// An address more people than this share is a stand-in the front desk types ("none@yourgym.com"), not theirs.
    static let household = 6

    public init() {}

    /// - Parameter states: location → state. Nil before the gym has been asked, when nothing is held back for it.
    public init(_ read: MemberRead, states: [String: String]? = nil) {
        self.init()
        day = read.day
        guard let now = DayNumber.of(day) else { return }
        var sharers: [String: Set<String>] = [:]
        for m in read.members where !m.email.isEmpty { sharers[m.email.trimmed.lowercased(), default: []].insert(Identity.anyOrder(m.name)) }
        let standIns = Set(sharers.filter { $0.value.count > Self.household }.keys)
        let rules = WinbackRules.drifting
        let rows = read.members
        var owner: [String: Int] = [:], keysOf: [Int: [String]] = [:], counts: [String: Int] = [:], clubs = Set<String>()
        var says = [(group: MemberGroup, held: Held?)](repeating: (.unknown, nil), count: rows.count)
        /// Whether this row is someone already counted. Two people with a number and an address of their own each are
        /// not one, though they share a name and a phone.
        func again(_ keys: [String]) -> Bool { keys.contains { k in owner[k].map { !Identity.apart(keys, keysOf[$0]!) } ?? false } }
        // A way of recognising someone that two different people share tells nobody apart.
        let split = Identity.shared(rows.map(Identity.keys), oneList: true)
        if !split.isEmpty {
            var alike: [String: [Int]] = [:], twoNumbers = Set<Int>()
            for i in rows.indices {
                let k = Identity.keys(rows[i])
                if !k.isEmpty, k.allSatisfy(split.contains) { unclear.insert(i) }
                for k in k where split.contains(k) { alike[k, default: []].append(i) }
            }
            // One name and phone under two numbers, without an address from each to say they are two people: it can be
            // someone's old membership and their new one, so none of them is written to.
            for (_, all) in alike {
                for i in all where !unclear.contains(i) {
                    let k = Identity.keys(rows[i])
                    if all.contains(where: { $0 != i && !unclear.contains($0) && Identity.differ(k, Identity.keys(rows[$0])) && !Identity.apart(k, Identity.keys(rows[$0])) }) { twoNumbers.insert(i) }
                }
            }
            unclear.formUnion(twoNumbers)
            for i in unclear { says[i].group = .again }
        }
        func own(_ i: Int, _ keys: [String]) { keysOf[i] = keys; for k in keys where owner[k] == nil { owner[k] = i } }
        let staying = rows.indices.filter { rows[$0].status == .active || rows[$0].status == .frozen }.sorted { (rows[$0].lastVisit ?? "") > (rows[$1].lastVisit ?? "") }
        for i in staying where !unclear.contains(i) {
            let m = rows[i], keys = Identity.keys(m)
            if again(keys) { says[i].group = .again; continue }
            own(i, keys)
            members += 1
            if !m.club.isEmpty { clubs.insert(m.club) }
            if m.status == .frozen { frozen += 1; says[i].group = .frozen; continue }
            guard let last = m.lastVisit, let d = DayNumber.of(last), d <= now else { noVisit += 1; says[i].group = .noVisit; continue }
            let idle = now - d
            let tenure = m.joined.flatMap(DayNumber.of).map { now - $0 }.flatMap { $0 >= 0 ? $0 : nil }
            let isNew = tenure.map { $0 < Drifting.newDays } ?? false
            guard idle >= (isNew ? rules.newMinDays ?? rules.minDays : rules.minDays) else { says[i].group = .visiting; continue }
            guard idle <= rules.maxDays else { overAYear += 1; says[i].group = .overAYear; continue }
            says[i].group = isNew ? .new : .inactive
            counts[m.club, default: 0] += 1
            counted.append(i)
            if let p = Self.person(m, keys: keys, quit: false, since: last, days: idle, tenure: tenure, standIns: standIns) { quiet.append(p); people[i] = p }
            else { quietHeld[m.club, default: [:]][.noContact, default: 0] += 1; says[i].held = .noContact }
        }
        places = counts.map { Place(name: $0.key, count: $0.value) }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }

        // Who quit in the last year and isn't a member on another membership.
        for i in rows.indices where rows[i].status == .ended && !unclear.contains(i) {
            let m = rows[i], keys = Identity.keys(m)
            if again(keys) { says[i].group = .again; continue }
            guard let left = m.ended, let d = DayNumber.of(left), d <= now else { says[i].group = .formerNoDate; continue }
            guard now - d <= WinbackRules.standard.maxDays else { says[i].group = .formerOld; continue }
            own(i, keys)
            says[i].group = .former
            counted.append(i)
            quitCount += 1
            quitAt[m.club, default: 0] += 1
            func hold(_ why: Held) { quitHeld[m.club, default: [:]][why, default: 0] += 1; says[i].held = why }
            if !m.club.isEmpty { clubs.insert(m.club) }
            if let states {
                guard let s = DailySettings.state(of: m.club, in: states) else { waiting += 1; hold(.noState); continue }
                if StateRules.noWinbackOffers.contains(s) { byLaw[s, default: 0] += 1; lawAt[m.club] = s; hold(.stateRules); continue }
            }
            guard now - d >= WinbackRules.standard.minDays else { hold(.justLeft); continue }
            let tenure = m.joined.flatMap(DayNumber.of).map { d - $0 }.flatMap { $0 >= 0 ? $0 : nil }
            if let p = Self.person(m, keys: keys, quit: true, since: left, days: now - d, tenure: tenure, standIns: standIns) { quit.append(p); people[i] = p }
            else { hold(.noContact) }
        }
        // Everyone else, so nobody in the file is missing from the member list.
        everyone.reserveCapacity(rows.count)
        for i in rows.indices {
            let m = rows[i], keys = keysOf[i] ?? Identity.keys(m)
            if says[i].group == .unknown, again(keys) { says[i].group = .again }
            // A second row for someone counted is found as them; anyone else owns the ways only they are known by.
            let first = says[i].group == .again ? keys.lazy.compactMap { owner[$0] }.first { !Identity.apart(keys, keysOf[$0]!) } : nil
            for k in keys where rowOf[k] == nil && !split.contains(k) { rowOf[k] = owner[k] ?? first ?? i }
            if keysOf[i] != nil, let k = keys.first { rowByID[k] = i }
            let id = says[i].group == .again || keysOf[i] == nil || keys.isEmpty ? "row|\(i)|\(keys.first ?? m.name)" : keys[0]
            everyone.append(RosterMember(id: id, name: DailyWords.tidy(m.name), email: m.email.trimmed, phone: m.phone.trimmed, club: m.club, plan: m.plan.trimmed,
                                         number: m.number?.trimmed ?? "", group: says[i].group, joined: m.joined, lastVisit: m.lastVisit, ended: m.ended, keys: keys,
                                         standIn: standIns.contains(m.email.trimmed.lowercased()), held: says[i].held))
        }
        index = MemberIndex(everyone)
        quiet.sort(by: Self.better)
        quit.sort(by: Self.better)
        self.clubs = clubs.sorted()
        if let states { unplaced = self.clubs.filter { DailySettings.state(of: $0, in: states) == nil } }
    }

    /// One location: its own people and counts. `members`, and what isn't counted, stay the whole gym's.
    public func at(_ club: String) -> DailyPool {
        var p = self
        p.quiet.removeAll { $0.club != club }
        p.quit.removeAll { $0.club != club }
        p.places = places.filter { $0.name == club }
        p.quitAt = quitAt.filter { $0.key == club }
        p.quitCount = quitAt[club] ?? 0
        p.quietHeld = quietHeld.filter { $0.key == club }
        p.quitHeld = quitHeld.filter { $0.key == club }
        p.lawAt = lawAt.filter { $0.key == club }
        p.byLaw = lawAt[club].map { [$0: held(.stateRules, at: club)] } ?? [:]
        p.unplaced = unplaced.filter { $0 == club }
        p.waiting = held(.noState, at: club)
        p.counted = counted.filter { everyone[$0].club == club }
        return p
    }

    private func held(_ why: Held, at club: String) -> Int { (quietHeld[club]?[why] ?? 0) + (quitHeld[club]?[why] ?? 0) }
    /// How many of those counted can't come up for this reason.
    public func held(_ why: Held) -> Int { Set(quietHeld.keys).union(quitHeld.keys).reduce(0) { $0 + held(why, at: $1) } }

    private static func better(_ a: DailyPerson, _ b: DailyPerson) -> Bool {
        a.score != b.score ? a.score > b.score : Shuffle.hash(a.id) < Shuffle.hash(b.id)
    }

    /// Nil when the list gives no email and no phone to reach them by.
    private static func person(_ m: ImportedMember, keys: [String], quit: Bool, since: String, days: Int, tenure: Int?, standIns: Set<String>) -> DailyPerson? {
        let email = m.email.trimmed
        let hasEmail = isEmail(email) && !standIns.contains(email.lowercased()), hasPhone = Identity.phone(m.phone).count >= 7
        guard let id = keys.first, hasEmail || hasPhone else { return nil }
        return DailyPerson(id: id, name: DailyWords.tidy(m.name), email: hasEmail ? email : "", phone: hasPhone ? m.phone.trimmed : "", club: m.club,
                           keys: keys, quit: quit, since: since, days: days, tenure: tenure, score: score(quit: quit, days: days, tenure: tenure))
    }

    /// The best chances are the people who stopped most lately, new members, and members of long standing.
    static func score(quit: Bool, days: Int, tenure: Int?) -> Double {
        let months = Double(days) / 30
        var s = quit ? -0.35 * months : -0.6 * months
        if let t = tenure {
            if !quit, t < Drifting.newDays { s += 0.5 }
            if t >= 730 { s += 0.6 } else if t >= 365 { s += 0.3 } else if quit, t < 90 { s -= 0.6 }
        }
        return s
    }

    public static func isEmail(_ s: String) -> Bool {
        let t = s.trimmed
        guard !t.contains(where: \.isWhitespace), let at = t.firstIndex(of: "@"), at != t.startIndex, t.filter({ $0 == "@" }).count == 1 else { return false }
        let domain = t[t.index(after: at)...]
        return domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".")
    }
}

// MARK: Everything done so far

public struct DailyBook: Sendable {
    /// Nobody hears from the gym twice in this many days.
    public static let gap = 90
    /// A visit counts as coming back when it is within this many days of the message.
    public static let window = 60
    /// Days a person is given to come in before they are counted.
    public static let grace = 7

    public private(set) var settings = DailySettings()
    public private(set) var touches: [DailyTouch] = []
    public private(set) var returns: [String: DailyReturn] = [:]
    public private(set) var stops: [DailyStop] = []
    /// The day of the newest member list looked through for people who came back.
    public private(set) var looked: String?
    public private(set) var notes: [DailyNote] = []
    public private(set) var followUps: [DailyFollowUp] = []
    /// A member list older than this can't say who is inactive any more: nobody comes up until there is a newer one.
    public static let staleAfter = 30
    private var kept: [PlaybookKind: Playbook] = [:]
    private var approved: [PlaybookKind: Playbook.Covered] = [:]
    /// The newest day's list.
    private var cohort: DailyCohort?
    /// The lists looked through, and which locations each had.
    private var looks: [(day: String, clubs: Set<String>?)] = []
    /// Every list brought in since this was kept, oldest first.
    public private(set) var lists: [ListRecord] = []
    /// Playbooks being tried out, where who was approved doesn't matter yet (see PlaybookPreview).
    private var trial = Set<PlaybookKind>()
    private var following: [String: [Int]] = [:]
    private var byKey: [String: [Int]] = [:]
    /// The same by email address alone, for the emails that went to it and the people at it left alone.
    /// Phone keys that two people who were contacted share: they tell neither apart (see Identity.shared).
    private(set) var mixed = Set<String>()
    private var byAddress: [String: [Int]] = [:]
    /// Way of recognising someone → those of `stops` it belongs to.
    private var stopped: [String: [Int]] = [:]
    private var stoppedAddresses = Set<String>()

    public init() {}
    public init(_ batches: [DailyBatch]) { for b in batches { apply(b) } }

    /// A playbook with the gym's own rules and approval, or the standard one that nobody has approved.
    public func playbook(_ k: PlaybookKind) -> Playbook { kept[k] ?? Playbook(kind: k) }
    /// Whether the approval there is covers them as they are now.
    func cover(_ p: DailyPerson) -> Playbook.Cover {
        guard let a = approved[PlaybookKind(p)] else { return .no }
        return a.of(Playbook.print(p, settings))
    }
    public func cohort(on day: String) -> DailyCohort? { cohort.flatMap { $0.day == day ? $0 : nil } }

    public mutating func apply(_ b: DailyBatch) { apply(b, everyone: nil) }

    mutating func apply(_ b: DailyBatch, everyone: PlaybookKind?) {
        if let everyone { trial.insert(everyone) }
        for p in b.playbooks ?? [] { kept[p.kind] = p; approved[p.kind] = Playbook.Covered(p.approval) }
        if let c = b.cohort { cohort = c }
        if let l = b.listed { lists.append(l) }
        if let gone = b.unnoted, !gone.isEmpty { notes.removeAll { gone.contains($0.id) } }
        notes += b.notes ?? []
        for f in b.followUps ?? [] { for k in f.keys { following[k, default: []].append(followUps.count) }; followUps.append(f) }
        for c in b.closed ?? [] { if let i = followUps.lastIndex(where: { $0.id == c.id }) { followUps[i].closed = c } }
        for id in b.reopened ?? [] { if let i = followUps.lastIndex(where: { $0.id == id }) { followUps[i].closed = nil } }
        if let back = b.unstopped, !back.isEmpty {
            stops.removeAll { s in back.contains { !Set($0.keys).isDisjoint(with: s.keys) && !Identity.apart($0.keys, s.keys) } }
            stopped = [:]
            for (i, s) in stops.enumerated() { for k in s.keys { stopped[k, default: []].append(i) } }
            stoppedAddresses = Set(stops.flatMap { $0.keys.compactMap(Identity.address) })
        }
        if let s = b.settings { settings = s }
        if let u = b.undone, !u.isEmpty {
            let gone = Set(u)
            touches.removeAll { gone.contains($0.id) }
            for id in u { returns[id] = nil }
            byKey = [:]
            byAddress = [:]
            mixed = []
            for (i, t) in touches.enumerated() { index(t, i) }
        }
        for t in b.touches ?? [] { index(t, touches.count); touches.append(t) }
        for r in b.returns ?? [] where returns[r.touch] == nil { returns[r.touch] = r }
        for s in b.stops ?? [] { for k in s.keys { stopped[k, default: []].append(stops.count) }; stops.append(s); stoppedAddresses.formUnion(s.keys.compactMap(Identity.address)) }
        if let l = b.looked { looked = max(looked ?? l, l); looks.append((l, b.lookedAt.map(Set.init))) }
    }

    private mutating func index(_ t: DailyTouch, _ i: Int) {
        for k in t.keys where k.hasPrefix("p:") && !mixed.contains(k) { if (byKey[k] ?? []).contains(where: { Identity.apart(touches[$0].keys, t.keys) }) { mixed.insert(k) } }
        for k in t.keys { byKey[k, default: []].append(i) }
        guard t.how == .sent || t.how == .alone else { return }
        for a in Set(t.keys.compactMap(Identity.address)) { byAddress[a, default: []].append(i) }
    }

    /// Everything done about one person, oldest first.
    public func touches(of keys: [String]) -> [DailyTouch] {
        Set(keys.flatMap { byKey[$0] ?? [] }).sorted().map { touches[$0] }.filter { !Identity.apart(keys, $0.keys) }
    }

    /// The follow-up that is open for them, if there is one.
    public func followUp(of keys: [String]) -> DailyFollowUp? {
        guard !following.isEmpty else { return nil }
        return Set(keys.flatMap { following[$0] ?? [] }).sorted().reversed().map { followUps[$0] }.first { $0.closed == nil && !Identity.apart(keys, $0.keys) }
    }

    public func touch(of p: DailyPerson, on day: String) -> DailyTouch? { touches(of: p.keys).last { $0.day == day } }

    public func hasStopped(_ keys: [String]) -> Bool { !stopped.isEmpty && keys.contains { stopped[$0]?.contains { !Identity.apart(keys, stops[$0].keys) } ?? false } }
    /// They, or someone who reads the same inbox, asked for no more.
    public func hasStopped(_ p: DailyPerson) -> Bool { hasStopped(p.keys) || (p.byEmail && stoppedAddresses.contains(p.address)) }
    public func hasStopped(address: String) -> Bool { stoppedAddresses.contains(address.trimmed.lowercased()) }

    /// What was done about someone that keeps them from coming up on `day`: asked to stop, dealt with lately, or asked
    /// back once already since they quit. A day later than `day` counts as well: a Mac's clock can go back.
    private func resting(_ p: DailyPerson, on day: String) -> MemberStand? {
        guard !hasStopped(p) else { return .doNotContact }
        let now = DayNumber.of(day) ?? 0, theirs = touches(of: p.keys)
        func lately(_ t: DailyTouch) -> Bool { t.day != day && DayNumber.of(t.day).map { abs(now - $0) < Self.gap } ?? false }
        guard theirs.contains(where: { lately($0) || (p.quit && $0.kind == .quit && $0.day != day && $0.day >= p.since) })
                // Nor does the same inbox hear twice, whatever name is beside it.
                || (p.byEmail && (byAddress[p.address] ?? []).contains { lately(touches[$0]) }) else { return nil }
        switch theirs.last(where: { $0.day != day })?.how {
        case .sent, .called: return .contacted
        case .skipped: return .skipped
        case .alone: return .leftOut
        // Nothing about them, so it was someone else who reads the same inbox.
        case nil: return .sharedInbox
        }
    }

    /// Why someone can't come up on `day`, or nil when they can. The one place that decides it: today's list, sending
    /// one email or all of them, the playbooks' counts and the member list all ask here.
    /// - Parameter list: the day of the member list they are on, to tell when it is too old to go by.
    public func barred(_ p: DailyPerson, on day: String, list: String? = nil) -> MemberStand? { look(p, on: day, list: list).why }

    /// The same, and whether they would come up but for the draw that leaves some out.
    private func look(_ p: DailyPerson, on day: String, list: String?) -> (why: MemberStand?, drawn: Bool) {
        if let r = resting(p, on: day) { return (r, false) }
        // Dealt with today: they stay where they are, whatever changes after.
        if let t = touch(of: p, on: day) { return t.how == .alone ? (.leftOut, true) : (nil, false) }
        if let f = followUp(of: p.keys) { return (f.due > day ? .followUp : .followUpDue, false) }
        if let list, let a = DayNumber.of(list), let b = DayNumber.of(day), b - a > Self.staleAfter { return (.staleList, false) }
        let k = PlaybookKind(p), book = playbook(k)
        if book.paused { return (.paused, false) }
        if !book.rules.allows(p) { return (.outsideRules, false) }
        if trial.contains(k) { return (nil, false) }
        switch cover(p) {
        case .yes: return (nil, false)
        // Without a comparison they are people nobody has said yes to.
        case .aside: return settings.compare ? (.leftOut, true) : (.needsOK, false)
        case .shared: return (.sharedInbox, false)
        case .changed, .no: return (.needsOK, false)
        }
    }

    /// The last look before an email leaves, at the gym as it is that moment and not when the email was put in line:
    /// the newest list still has them, away since the same day and at the same address and location, they are still
    /// approved, and nobody has to look at anything first.
    public func mayEmail(_ p: DailyPerson, in pool: DailyPool, on day: String) -> Bool {
        guard p.byEmail, let now = pool.person(id: p.id), now.address == p.address, now.since == p.since, now.quit == p.quit, now.club == p.club, now.name == p.name else { return false }
        return barred(now, on: day, list: pool.day) == nil && touch(of: p, on: day) == nil
            && !(byAddress[p.address] ?? []).contains { touches[$0].day == day }
    }

    /// Whether anything done about them keeps them away, leaving the playbooks aside.
    public func canComeUpForChecks(_ p: DailyPerson, on day: String) -> Bool { resting(p, on: day) == nil }

    // MARK: Today's list

    /// The day's list for the whole gym. One location's part of it is `DailyPlan.at`: a location never has a list of its
    /// own, which would bring up people who aren't on this one.
    /// - Parameters:
    ///   - seed: the gym's own, so the draw is the same however often it is made and nobody can steer it.
    ///   - topUp: the owner has just approved something, so a list that has room may take more people. Otherwise a list
    ///     that has been drawn (see DailyCohort) stays as it is.
    public func plan(_ pool: DailyPool, today: String, seed: String, limit: Int = 20, topUp: Bool = false) -> DailyPlan {
        typealias Up = (p: DailyPerson, aside: Bool)
        func up(_ p: DailyPerson) -> Up? {
            let l = look(p, on: today, list: pool.day)
            if l.why == nil {
                // While a playbook is only being looked at, the draw is made here. Approving it writes the draw down.
                let out = trial.contains(PlaybookKind(p)) && settings.compare && touch(of: p, on: today) == nil
                    && Shuffle.unit("\(seed)|alone|\(p.id)|\(p.since)") < DailySettings.aloneShare
                return (p, out)
            }
            return l.drawn ? (p, true) : nil
        }
        let quiet = pool.quiet.compactMap(up), quit = pool.quit.compactMap(up)
        let drawn = cohort(on: today), seats = Dictionary((drawn?.people ?? []).map { ($0.id, $0.slot) }) { a, _ in a }
        let aloneAt = Dictionary((drawn?.alone ?? []).map { ($0.id, $0.slot) }) { a, _ in a }
        var plan = DailyPlan()
        // One message to an inbox, however many people on the list share it.
        var inboxes = Set(byAddress.filter { $0.value.contains { touches[$0].day == today } }.keys)
        if !seats.isEmpty {
            for x in (quiet + quit).filter({ !$0.aside && seats[$0.p.id] != nil }).sorted(by: { seats[$0.p.id]! < seats[$1.p.id]! }) {
                if x.p.byEmail, !inboxes.insert(x.p.address).inserted, touch(of: x.p, on: today) == nil { plan.sharedPeople.append(x.p); continue }
                plan.people.append(x.p)
                plan.slots[x.p.id] = seats[x.p.id]
            }
        }
        let dealt = touches.filter { $0.day == today && $0.how != .alone }.count
        let open = plan.people.filter { touch(of: $0, on: today) == nil }.count
        var room = drawn == nil || topUp ? max(0, limit - dealt - open) : 0
        var q = 0, f = 0, slot = (drawn?.people.map(\.slot).max()).map { $0 + 1 } ?? 0
        while q < quiet.count || f < quit.count {
            // One in six is someone who quit, for as long as there are both.
            let takeQuit = q >= quiet.count || (f < quit.count && slot % 6 == 4)
            let x = takeQuit ? quit[f] : quiet[q], p = x.p
            if takeQuit { f += 1 } else { q += 1 }
            if !x.aside, seats[p.id] != nil { continue }
            let dealtWith = touch(of: p, on: today) != nil
            if p.byEmail, !inboxes.insert(p.address).inserted, !dealtWith { plan.sharedPeople.append(p); continue }
            if x.aside {
                plan.asidePeople.append(p)
                if let s = aloneAt[p.id] { plan.alone.append(DailyPlan.Alone(person: p, slot: s)) }
                else if room > 0 { plan.alone.append(DailyPlan.Alone(person: p, slot: slot)) }
                continue
            }
            // Someone already dealt with today is on the list whoever else is.
            if dealtWith || room > 0 {
                plan.people.append(p)
                plan.slots[p.id] = slot
                if !dealtWith { room -= 1 }
            } else { plan.laterPeople.append(p) }
            slot += 1
        }
        return plan
    }

    /// The day's list as it is kept.
    public func cohort(of plan: DailyPlan, on day: String) -> DailyCohort {
        let had = Set(cohort(on: day)?.added ?? []), added = plan.people.map(\.id).filter(had.contains)
        return DailyCohort(day: day, people: plan.people.map { .init(id: $0.id, slot: plan.slots[$0.id] ?? 0) }, alone: plan.alone.map { .init(id: $0.person.id, slot: $0.slot) },
                           added: added.isEmpty ? nil : added)
    }

    /// The same list with one more person on it, put there by hand. Nil when they can't come up.
    public func adding(_ p: DailyPerson, to plan: DailyPlan, on day: String) -> DailyCohort? {
        guard plan.laterPeople.contains(where: { $0.id == p.id }) else { return nil }
        var c = cohort(of: plan, on: day)
        c.people.append(.init(id: p.id, slot: (c.people.map(\.slot).max() ?? -1) + 1))
        c.added = (c.added ?? []) + [p.id]
        return c
    }

    /// Everything it takes to put someone on today's list by hand, in one batch, so it is all stored or none of it is:
    /// closing the follow-up that is due, their approval when `approve` says the owner has just looked at their message
    /// and said yes, and their place on the list. When any of it can't be, there is no batch, nothing has changed, and
    /// `why` says what is in the way.
    public func placing(_ p: DailyPerson, in pool: DailyPool, today: String, seed: String, at: String, by: String, approve: Bool = false) -> (batch: DailyBatch?, why: MemberStand?) {
        guard let p = pool.person(id: p.id) else { return (nil, MemberStand.none) }
        var next = self, batch = DailyBatch(at: at, by: by)
        if let f = followUp(of: p.keys) {
            batch.closed = [.init(id: f.id, day: today, how: .done)]
            next.apply(DailyBatch(at: at, by: by, closed: batch.closed))
        }
        if next.barred(p, on: today, list: pool.day) == .needsOK {
            guard approve, let k = next.approvingAlso(p, list: pool.day, today: today) else { return (nil, .needsOK) }
            batch.playbooks = [k]
            next.apply(DailyBatch(at: at, by: by, playbooks: [k]))
        }
        if let why = next.barred(p, on: today, list: pool.day) { return (nil, why) }
        var plan = next.plan(pool, today: today, seed: seed)
        if !plan.people.contains(where: { $0.id == p.id }) {
            guard let c = next.adding(p, to: plan, on: today) else { return (nil, .sharedInbox) }
            batch.cohort = c
            next.apply(DailyBatch(at: at, by: by, cohort: c))
            plan = next.plan(pool, today: today, seed: seed)
            guard plan.people.contains(where: { $0.id == p.id }) else { return (nil, .sharedInbox) }
        }
        return (batch, nil)
    }

    /// Where everyone counted on the list stands today, each in one place only, so the numbers add up to all of them:
    /// why today's list is shorter than the page before it.
    /// - Parameters:
    ///   - pool: the whole gym, or one location of it (`DailyPool.at`).
    ///   - plan: today's list, or the same location's part of it (`DailyPlan.at`).
    public func standing(_ pool: DailyPool, plan: DailyPlan, today: String) -> DailyStanding {
        var c = DailyStanding(inactive: pool.quietCount, former: pool.quitCount)
        for p in plan.people {
            switch touch(of: p, on: today)?.how {
            case .sent, .called: c.contactedToday += 1
            case .skipped: c.skippedToday += 1
            case .alone, nil: if p.quit { c.openFormer += 1 } else { c.openInactive += 1 }
            }
        }
        c.later = plan.later
        c.leftOut = plan.aside
        c.sharedInbox = plan.shared
        c.noContact = pool.held(.noContact)
        c.justLeft = pool.held(.justLeft)
        c.noState = pool.held(.noState)
        c.stateRules = pool.held(.stateRules)
        let drawn = Set(plan.asidePeople.map(\.id))
        for p in pool.quiet + pool.quit where !drawn.contains(p.id) {
            switch barred(p, on: today, list: pool.day) {
            case .doNotContact: c.doNotContact += 1
            case .contacted: c.contacted += 1
            case .skipped: c.skipped += 1
            case .leftOut: c.leftOut += 1
            case .sharedInbox: c.sharedInbox += 1
            case .followUp: c.followUp += 1
            case .followUpDue: c.followUpDue += 1
            case .staleList: c.staleList += 1
            case .paused: c.paused += 1
            case .outsideRules: c.outsideRules += 1
            case .needsOK: c.needsOK += 1
            default: break
            }
        }
        return c
    }

    /// What to store when people on today's list are dealt with: they, and anyone left alone who came up before them
    /// at the same location, so the two groups are drawn from the same people on the same days.
    public func dealing(with people: [(person: DailyPerson, how: DailyHow, kind: DailyKind, subject: String?, body: String?)],
                        in plan: DailyPlan, today: String) -> [DailyTouch] {
        var out: [DailyTouch] = [], taken = Set<String>()
        let byHand = Set(cohort(on: today)?.added ?? [])
        func id(_ p: DailyPerson) -> String { String(Shuffle.hash("\(p.id)|\(p.since)|\(today)|\(touches.count + out.count)"), radix: 36) }
        for d in people {
            if let at = plan.slots[d.person.id], !byHand.contains(d.person.id) {
                for a in plan.alone where a.slot <= at && a.person.club == d.person.club && a.person.quit == d.person.quit
                    && !taken.contains(a.person.id) && touch(of: a.person, on: today) == nil {
                    taken.insert(a.person.id)
                    out.append(DailyTouch(id: id(a.person), day: today, how: .alone, kind: a.person.quit ? .quit : .checkIn, keys: a.person.keys,
                                          name: a.person.name, club: a.person.club, since: a.person.since))
                }
            }
            out.append(DailyTouch(id: id(d.person), day: today, how: d.how, kind: d.kind, keys: d.person.keys, name: d.person.name,
                                  club: d.person.club, since: d.person.since, subject: d.subject, body: d.body, picked: byHand.contains(d.person.id) ? true : nil))
        }
        return out
    }

    // MARK: Who came back

    /// Who a newer member list shows to be back, among everyone written to, called, skipped or left alone.
    /// A member who had stopped is back when they have come in since; someone who quit, when they are a member again.
    public func lookFor(in read: MemberRead) -> [DailyReturn] {
        let day = read.day
        guard let listDay = DayNumber.of(day) else { return [] }
        let rows = read.members.map { (member: $0, keys: Identity.keys($0)) }
        // A name and phone that two people share says neither of them came in.
        let mixed = mixed.union(Identity.shared(rows.map(\.keys), oneList: true))
        var found: [String: [(member: ImportedMember, keys: [String])]] = [:]
        for r in rows where (r.member.status == .active || r.member.status == .frozen) && r.member.leaving != true { for k in r.keys where !mixed.contains(k) { found[k, default: []].append(r) } }
        return touches.compactMap { t in
            guard returns[t.id] == nil, t.day < day, let from = DayNumber.of(t.day),
                  let m = t.keys.lazy.compactMap({ k in found[k]?.filter { !Identity.apart(t.keys, $0.keys) }.max { ($0.member.lastVisit ?? "") < ($1.member.lastVisit ?? "") }?.member }).first else { return nil }
            var when: Int?
            if let v = m.lastVisit.flatMap(DayNumber.of), v >= from { when = v }
            if t.kind == .quit, when == nil {
                when = m.joined.flatMap(DayNumber.of).flatMap { $0 >= from ? $0 : nil } ?? listDay
            }
            guard let w = when, w <= listDay, w - from <= Self.window else { return nil }
            return DailyReturn(touch: t.id, day: DayNumber.text(w), list: day)
        }
    }

    /// The day of the newest list that had a location in it. A list one location is missing from says nothing of the
    /// people there: they haven't stayed away, they weren't looked for.
    public func looked(at club: String) -> String? { looks.filter { $0.clubs?.contains(club) ?? true || club.isEmpty }.map(\.day).max() }

    /// Who was contacted, who came back, and how that compares with the people left out, as far as the lists show.
    /// - Parameters:
    ///   - club: one location, or nil for the whole gym.
    ///   - from: only people who came up on this day or later.
    public func results(at club: String? = nil, from: String? = nil) -> DailyResults {
        var r = DailyResults()
        r.listDay = club.map { looked(at: $0) } ?? looked
        let some = club == nil && from == nil ? touches : touches.filter { (club == nil || $0.club == club) && $0.day >= from ?? "" }
        var seen: [String: String] = [:]
        for c in Set(some.map(\.club)) { seen[c] = looked(at: c) }
        for t in some {
            switch t.how {
            case .sent: r.emailed += 1
            case .called: r.called += 1
            case .skipped: r.skippedEver += 1
            case .alone: break
            }
        }
        // People, not messages: someone emailed again after three months is still one person.
        var people = Identity.People(mixed: mixed), wrote = Set<Int>(), checked = Set<Int>(), latest: [Int: DailyResults.Person] = [:]
        let whose = some.map { people.of($0.keys) }
        for (t, n) in zip(some, whose) where t.how == .sent || t.how == .called {
            wrote.insert(n)
            // A list says nothing about someone contacted on the day it was made, or after.
            guard let looked = seen[t.club], t.day < looked else { continue }
            checked.insert(n)
            if let back = returns[t.id], (latest[n]?.day ?? "") <= back.day {
                latest[n] = .init(id: t.id, name: t.name, club: t.club, day: back.day, joinedAgain: t.kind == .quit, contacted: t.day, called: t.how == .called)
            }
        }
        r.wroteEver = wrote.count
        r.contacted = checked.count
        r.latest = Array(latest.values)
        r.back = r.latest.count
        r.rejoined = r.latest.filter(\.joinedAgain).count
        // Each person once, from the first time they came up: someone emailed again after three months is not two people
        // who were picked. `done` is only those whose days to come back have all been seen.
        var first = Set<Int>(), all = Sides(), done = Sides()
        for (t, n) in zip(some, whose) where t.picked != true {
            guard let end = seen[t.club].flatMap(DayNumber.of), let d = DayNumber.of(t.day), end - d >= Self.grace, first.insert(n).inserted else { continue }
            let back = returns[t.id] != nil
            all.add(t.how, back)
            if end - d >= Self.window { done.add(t.how, back) }
        }
        // Once enough people have had all their days, only they are compared. Until then it is a look on the way.
        let settled = done.wrote >= DailyResults.enough.picked && done.alone >= DailyResults.enough.leftOut
        let side = settled ? done : all
        r.wrote = side.wrote; r.wroteBack = side.wroteBack; r.skipped = side.skipped; r.alone = side.alone; r.aloneBack = side.aloneBack
        r.unfinished = all.wrote + all.alone - done.wrote - done.alone
        r.early = !settled && r.unfinished > 0
        r.byHand = Set(zip(some, whose).filter { $0.0.picked == true && ($0.0.how == .sent || $0.0.how == .called) }.map(\.1)).subtracting(first).count
        r.latest.sort { $0.day != $1.day ? $0.day > $1.day : $0.name < $1.name }
        return r
    }

    /// The two groups that are compared, counted.
    private struct Sides {
        var wrote = 0, wroteBack = 0, skipped = 0, alone = 0, aloneBack = 0
        mutating func add(_ how: DailyHow, _ back: Bool) {
            if how == .alone { alone += 1; if back { aloneBack += 1 }; return }
            wrote += 1
            if how == .skipped { skipped += 1 }
            if back { wroteBack += 1 }
        }
    }

    /// Contacts and returns by the week the contact was made, oldest first, without gaps.
    public func weeks(at club: String? = nil, until today: String, count: Int = 12) -> [DailyWeek] {
        guard let now = DayNumber.of(today) else { return [] }
        // Weeks start on a Monday (see DailyWords.nextMonday).
        let monday = now - ((now - 4) % 7 + 7) % 7
        var out = (0..<count).map { DailyWeek(start: DayNumber.text(monday - 7 * (count - 1 - $0))) }
        for t in touches where (t.how == .sent || t.how == .called) && (club == nil || t.club == club) {
            guard let d = DayNumber.of(t.day) else { continue }
            let i = count - 1 - Int((Double(monday - d) / 7).rounded(.up))
            guard out.indices.contains(i) else { continue }
            out[i].contacted += 1
            if returns[t.id] != nil { out[i].back += 1 }
        }
        return out
    }
}

public struct DailyWeek: Sendable, Hashable, Identifiable {
    /// The Monday it starts on.
    public let start: String
    public var contacted = 0
    /// Those of them seen back since.
    public var back = 0
    public var id: String { start }
}

/// Today's twenty, best chances first.
public struct DailyPlan: Sendable {
    public struct Alone: Sendable { public let person: DailyPerson; let slot: Int }
    public var people: [DailyPerson] = []
    /// The order they came up in, which stays theirs when someone before them leaves the list.
    var slots: [String: Int] = [:]
    /// People left alone who came up among them.
    public var alone: [Alone] = []
    /// Those still to come after today.
    public var laterPeople: [DailyPerson] = []
    /// Everyone left out at random who could have come up, today or later.
    public var asidePeople: [DailyPerson] = []
    /// People who share an email address with someone else who comes up.
    public var sharedPeople: [DailyPerson] = []
    public init() {}

    public var later: Int { laterPeople.count }
    public var aside: Int { asidePeople.count }
    public var shared: Int { sharedPeople.count }

    /// One location's part of it: the people on it who are there, and nobody else.
    public func at(_ club: String) -> DailyPlan {
        var p = self
        p.people.removeAll { $0.club != club }
        p.alone.removeAll { $0.person.club != club }
        p.laterPeople.removeAll { $0.club != club }
        p.asidePeople.removeAll { $0.club != club }
        p.sharedPeople.removeAll { $0.club != club }
        return p
    }
}

/// Everyone counted on the member list, and where each one stands today.
public struct DailyStanding: Sendable, Equatable {
    /// Active memberships with no recent visit, and people who canceled in the past year.
    public var inactive = 0, former = 0
    /// On today's list and still to do.
    public var openInactive = 0, openFormer = 0
    public var contactedToday = 0, skippedToday = 0
    /// To come up on a later day.
    public var later = 0
    /// Left out at random, to compare with.
    public var leftOut = 0
    /// Contacted before today: in the last 90 days, or once since they canceled.
    public var contacted = 0
    public var skipped = 0
    public var doNotContact = 0
    public var noContact = 0
    public var sharedInbox = 0
    public var justLeft = 0
    public var noState = 0
    public var stateRules = 0
    /// Their playbook isn't approved for them, is paused, or leaves them out.
    public var needsOK = 0
    public var paused = 0
    public var outsideRules = 0
    /// On hold until a day someone chose, and those whose day has come and nobody has looked at yet.
    public var followUp = 0
    public var followUpDue = 0
    /// The member list is too old to go by.
    public var staleList = 0

    public init(inactive: Int = 0, former: Int = 0) { self.inactive = inactive; self.former = former }

    public var total: Int { inactive + former }
    public var open: Int { openInactive + openFormer }
    /// Everything but the total, which it always adds up to.
    public var sum: Int {
        open + contactedToday + skippedToday + later + leftOut + contacted + skipped + doNotContact + noContact + sharedInbox + justLeft + noState + stateRules
            + needsOK + paused + outsideRules + followUp + followUpDue + staleList
    }
}

public struct DailyResults: Sendable {
    public struct Person: Sendable, Identifiable {
        public let id: String, name: String, club: String
        /// The day they came in, or joined again.
        public let day: String
        public let joinedAgain: Bool
        /// The day they were emailed or called.
        public let contacted: String
        public let called: Bool
    }

    /// The day of the newest list looked through.
    public var listDay: String?
    /// Emails, calls and skips so far. Someone skipped was never contacted.
    public var emailed = 0, called = 0, skippedEver = 0
    /// The people contacted so far, each once however often.
    public var wroteEver = 0
    /// Those contacted before the newest list was made: the ones it can say anything about.
    public var contacted = 0
    /// How many of those have visited, or joined again, within the window; and how many of them joined again.
    public var back = 0
    public var rejoined = 0
    public var latest: [Person] = []

    // The two groups that are compared, from a week after each came up. People skipped stay with those picked for
    // outreach: a gym skips the ones it knows won't come, and leaving them out would flatter the message.
    /// Picked for outreach: contacted or skipped.
    public var wrote = 0
    public var wroteBack = 0
    /// Those of them who were skipped.
    public var skipped = 0
    /// Left out at random.
    public var alone = 0
    public var aloneBack = 0
    /// People who came up and still have some of their days to come back in. They are in the two groups only while
    /// `early`: before enough people have had all of theirs.
    public var unfinished = 0
    public var early = false
    /// People the owner put on a day's list. They were chosen, not drawn, so they are in neither group.
    public var byHand = 0

    public init() {}

    public var rate: Double { wrote > 0 ? Double(wroteBack) / Double(wrote) : 0 }
    public var aloneRate: Double { alone > 0 ? Double(aloneBack) / Double(alone) : 0 }

    /// The fewest in each group before the two are compared.
    public static let enough = (picked: 50, leftOut: 20)

    public enum Answer: Sendable, Equatable {
        /// Nobody was left out, so there is nothing to compare with.
        case noComparison
        /// Too few people yet.
        case tooFew
        /// No more came back among those picked for outreach.
        case noMore
        /// About so many more came back than would have without it; `sure` once chance is an unlikely explanation.
        case about(Int, sure: Bool)
    }

    public var answer: Answer {
        guard alone > 0 else { return .noComparison }
        guard alone >= Self.enough.leftOut, wrote >= Self.enough.picked else { return .tooFew }
        let gap = rate - aloneRate, extra = Int((gap * Double(wrote)).rounded())
        guard extra > 0 else { return .noMore }
        let p = Double(wroteBack + aloneBack) / Double(wrote + alone)
        let spread = (p * (1 - p) * (1 / Double(wrote) + 1 / Double(alone))).squareRoot()
        return .about(min(extra, wroteBack), sure: spread > 0 && gap / spread >= 1.645)
    }
}
