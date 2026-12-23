import Foundation

// The whole of Ignitris in three questions: who is leaving, who to write to today, and who came back.
//
// It works from a gym's member lists alone. The newest list says who has stopped coming in and who quit. Each day
// twenty of them come up, best chances first, and each gets one message in the gym's own name. A few, picked at
// random, are left alone. When a newer list comes in, both groups are looked up in it: how many more came back among
// the people written to is what writing did.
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

    public init(id: String, day: String, how: DailyHow, kind: DailyKind, keys: [String], name: String, club: String, since: String,
                subject: String? = nil, body: String? = nil) {
        self.id = id; self.day = day; self.how = how; self.kind = kind; self.keys = keys; self.name = name; self.club = club
        self.since = since; self.subject = subject; self.body = body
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
    /// The mailing address at the foot of every email, which the law on business email asks for.
    public var address = ""
    public var route = DailyRoute.mail
    /// Leave one in five alone, picked at random.
    public var compare = true
    /// Offer new members a free half hour with a coach.
    public var coach = true
    /// Offer people who quit their first month back at half price.
    public var half = true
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

    public init(at: String, by: String, settings: DailySettings? = nil, touches: [DailyTouch]? = nil, undone: [String]? = nil,
                returns: [DailyReturn]? = nil, stops: [DailyStop]? = nil, looked: String? = nil) {
        self.at = at; self.by = by; self.settings = settings; self.touches = touches; self.undone = undone
        self.returns = returns; self.stops = stops; self.looked = looked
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
    var address: String { email.lowercased() }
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

    public var day = ""
    /// Members still with the gym.
    public var members = 0
    /// Members who have stopped coming in, whether or not they can be reached, most first by location.
    public var places: [Place] = []
    public var quietCount: Int { places.reduce(0) { $0 + $1.count } }
    /// Those who can be written to or called, best chances first.
    public var quiet: [DailyPerson] = []
    /// People who quit in the last year.
    public var quitCount = 0
    /// Those who can be asked back, best chances first.
    public var quit: [DailyPerson] = []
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
        var seen = Set<String>(), counts: [String: Int] = [:], clubs = Set<String>()
        let staying = read.members.filter { $0.status == .active || $0.status == .frozen }.sorted { ($0.lastVisit ?? "") > ($1.lastVisit ?? "") }
        for m in staying {
            let keys = Identity.keys(m)
            if keys.contains(where: seen.contains) { continue }
            seen.formUnion(keys)
            members += 1
            if !m.club.isEmpty { clubs.insert(m.club) }
            if m.status == .frozen { continue }
            guard let last = m.lastVisit, let d = DayNumber.of(last), d <= now else { noVisit += 1; continue }
            let idle = now - d
            let tenure = m.joined.flatMap(DayNumber.of).map { now - $0 }.flatMap { $0 >= 0 ? $0 : nil }
            let isNew = tenure.map { $0 < Drifting.newDays } ?? false
            guard idle >= (isNew ? rules.newMinDays ?? rules.minDays : rules.minDays) else { continue }
            guard idle <= rules.maxDays else { overAYear += 1; continue }
            counts[m.club, default: 0] += 1
            if let p = Self.person(m, keys: keys, quit: false, since: last, days: idle, tenure: tenure, standIns: standIns) { quiet.append(p) }
        }
        places = counts.map { Place(name: $0.key, count: $0.value) }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }

        // Who quit in the last year and isn't a member on another membership.
        var gone = Set<String>()
        for m in read.members where m.status == .ended {
            let keys = Identity.keys(m)
            guard !keys.contains(where: { seen.contains($0) || gone.contains($0) }) else { continue }
            guard let left = m.ended, let d = DayNumber.of(left), d <= now, now - d <= WinbackRules.standard.maxDays else { continue }
            gone.formUnion(keys)
            quitCount += 1
            if !m.club.isEmpty { clubs.insert(m.club) }
            if let states {
                guard let s = DailySettings.state(of: m.club, in: states) else { waiting += 1; continue }
                if StateRules.noWinbackOffers.contains(s) { byLaw[s, default: 0] += 1; continue }
            }
            guard now - d >= WinbackRules.standard.minDays else { continue }
            let tenure = m.joined.flatMap(DayNumber.of).map { d - $0 }.flatMap { $0 >= 0 ? $0 : nil }
            if let p = Self.person(m, keys: keys, quit: true, since: left, days: now - d, tenure: tenure, standIns: standIns) { quit.append(p) }
        }
        quiet.sort(by: Self.better)
        quit.sort(by: Self.better)
        self.clubs = clubs.sorted()
        if let states { unplaced = self.clubs.filter { DailySettings.state(of: $0, in: states) == nil } }
    }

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
    private var byKey: [String: [Int]] = [:]
    /// The same by email address alone, for the emails that went to it and the people at it left alone.
    private var byAddress: [String: [Int]] = [:]
    private var stopped = Set<String>()
    private var stoppedAddresses = Set<String>()

    public init() {}
    public init(_ batches: [DailyBatch]) { for b in batches { apply(b) } }

    public mutating func apply(_ b: DailyBatch) {
        if let s = b.settings { settings = s }
        if let u = b.undone, !u.isEmpty {
            let gone = Set(u)
            touches.removeAll { gone.contains($0.id) }
            for id in u { returns[id] = nil }
            byKey = [:]
            byAddress = [:]
            for (i, t) in touches.enumerated() { index(t, i) }
        }
        for t in b.touches ?? [] { index(t, touches.count); touches.append(t) }
        for r in b.returns ?? [] where returns[r.touch] == nil { returns[r.touch] = r }
        for s in b.stops ?? [] { stops.append(s); stopped.formUnion(s.keys); stoppedAddresses.formUnion(s.keys.compactMap(Identity.address)) }
        if let l = b.looked { looked = max(looked ?? l, l) }
    }

    private mutating func index(_ t: DailyTouch, _ i: Int) {
        for k in t.keys { byKey[k, default: []].append(i) }
        guard t.how == .sent || t.how == .alone else { return }
        for a in Set(t.keys.compactMap(Identity.address)) { byAddress[a, default: []].append(i) }
    }

    /// Everything done about one person, oldest first.
    public func touches(of keys: [String]) -> [DailyTouch] {
        Set(keys.flatMap { byKey[$0] ?? [] }).sorted().map { touches[$0] }
    }

    public func touch(of p: DailyPerson, on day: String) -> DailyTouch? { touches(of: p.keys).last { $0.day == day } }

    public func hasStopped(_ keys: [String]) -> Bool { keys.contains(where: stopped.contains) }
    /// They, or someone who reads the same inbox, asked for no more.
    public func hasStopped(_ p: DailyPerson) -> Bool { hasStopped(p.keys) || (p.byEmail && stoppedAddresses.contains(p.address)) }
    public func hasStopped(address: String) -> Bool { stoppedAddresses.contains(address.trimmed.lowercased()) }

    /// Whether someone can come up on `day`: not asked to stop, not dealt with lately, and asked back only once for
    /// each time they quit. A day later than `day` counts as well: a Mac's clock can go back.
    func canComeUp(_ p: DailyPerson, on day: String) -> Bool {
        guard !hasStopped(p) else { return false }
        let now = DayNumber.of(day) ?? 0
        func lately(_ t: DailyTouch) -> Bool { t.day != day && DayNumber.of(t.day).map { abs(now - $0) < Self.gap } ?? false }
        if touches(of: p.keys).contains(where: { lately($0) || (p.quit && $0.kind == .quit && $0.day != day && $0.day >= p.since) }) { return false }
        // Nor does the same inbox hear twice, whatever name is beside it.
        return !(p.byEmail && (byAddress[p.address] ?? []).contains { lately(touches[$0]) })
    }

    /// The last look before an email leaves: whatever happened since it was put in line, it may still go.
    public func mayEmail(_ p: DailyPerson, on day: String) -> Bool {
        p.byEmail && canComeUp(p, on: day) && touch(of: p, on: day) == nil && !(byAddress[p.address] ?? []).contains { touches[$0].day == day }
    }

    public func canComeUpForChecks(_ p: DailyPerson, on day: String) -> Bool { canComeUp(p, on: day) }

    // MARK: Today's list

    /// - Parameters:
    ///   - seed: the gym's own, so the draw is the same however often it is made and nobody can steer it.
    ///   - keeping: people already shown today, who stay when a setting changes under the list.
    public func plan(_ pool: DailyPool, today: String, seed: String, limit: Int = 20, keeping: Set<String> = []) -> DailyPlan {
        let quiet = pool.quiet.filter { canComeUp($0, on: today) }, quit = pool.quit.filter { canComeUp($0, on: today) }
        let dealt = touches.filter { $0.day == today && $0.how != .alone }.count
        func leftAlone(_ p: DailyPerson) -> Bool {
            if let t = touch(of: p, on: today) { return t.how == .alone }
            return settings.compare && Shuffle.unit("\(seed)|alone|\(p.id)|\(p.since)") < DailySettings.aloneShare
        }
        var kept = keeping.isEmpty ? 0 : (quiet + quit).filter { keeping.contains($0.id) && touch(of: $0, on: today) == nil && !leftAlone($0) }.count
        var plan = DailyPlan(), room = max(0, limit - dealt - kept), q = 0, f = 0, slot = 0
        // One message to an inbox, however many people on the list share it.
        var inboxes = Set(byAddress.filter { $0.value.contains { touches[$0].day == today } }.keys)
        while q < quiet.count || f < quit.count {
            // One in six is someone who quit, for as long as there are both.
            let takeQuit = q >= quiet.count || (f < quit.count && slot % 6 == 4)
            let p = takeQuit ? quit[f] : quiet[q]
            if takeQuit { f += 1 } else { q += 1 }
            let dealtWith = touch(of: p, on: today) != nil
            if p.byEmail, !inboxes.insert(p.address).inserted, !dealtWith { continue }
            if leftAlone(p) {
                if room > 0 || kept > 0 { plan.alone.append(DailyPlan.Alone(person: p, slot: slot)) }
                continue
            }
            slot += 1
            // Someone already dealt with today stays on the list however the rest of it moved.
            if dealtWith { plan.people.append(p) }
            else if keeping.contains(p.id) { plan.people.append(p); kept -= 1 }
            else if room > 0 { plan.people.append(p); room -= 1 }
            else { plan.later += 1; plan.laterAt[p.club, default: 0] += 1 }
        }
        return plan
    }

    /// What to store when people on today's list are dealt with: they, and anyone left alone who came up before them
    /// at the same location, so the two groups are drawn from the same people on the same days.
    public func dealing(with people: [(person: DailyPerson, how: DailyHow, kind: DailyKind, subject: String?, body: String?)],
                        in plan: DailyPlan, today: String) -> [DailyTouch] {
        var out: [DailyTouch] = [], taken = Set<String>()
        func id(_ p: DailyPerson) -> String { String(Shuffle.hash("\(p.id)|\(p.since)|\(today)|\(touches.count + out.count)"), radix: 36) }
        for d in people {
            if let at = plan.people.firstIndex(where: { $0.id == d.person.id }) {
                for a in plan.alone where a.slot <= at && a.person.club == d.person.club && a.person.quit == d.person.quit
                    && !taken.contains(a.person.id) && touch(of: a.person, on: today) == nil {
                    taken.insert(a.person.id)
                    out.append(DailyTouch(id: id(a.person), day: today, how: .alone, kind: a.person.quit ? .quit : .checkIn, keys: a.person.keys,
                                          name: a.person.name, club: a.person.club, since: a.person.since))
                }
            }
            out.append(DailyTouch(id: id(d.person), day: today, how: d.how, kind: d.kind, keys: d.person.keys, name: d.person.name,
                                  club: d.person.club, since: d.person.since, subject: d.subject, body: d.body))
        }
        return out
    }

    // MARK: Who came back

    /// Who a newer member list shows to be back, among everyone written to, called, skipped or left alone.
    /// A member who had stopped is back when they have come in since; someone who quit, when they are a member again.
    public func lookFor(in read: MemberRead) -> [DailyReturn] {
        let day = read.day
        guard let listDay = DayNumber.of(day) else { return [] }
        var found: [String: ImportedMember] = [:]
        for m in read.members where (m.status == .active || m.status == .frozen) && m.leaving != true {
            for k in Identity.keys(m) where found[k].map({ ($0.lastVisit ?? "") < (m.lastVisit ?? "") }) ?? true { found[k] = m }
        }
        return touches.compactMap { t in
            guard returns[t.id] == nil, t.day < day, let from = DayNumber.of(t.day), let m = t.keys.lazy.compactMap({ found[$0] }).first else { return nil }
            var when: Int?
            if let v = m.lastVisit.flatMap(DayNumber.of), v >= from { when = v }
            if t.kind == .quit, when == nil {
                when = m.joined.flatMap(DayNumber.of).flatMap { $0 >= from ? $0 : nil } ?? listDay
            }
            guard let w = when, w <= listDay, w - from <= Self.window else { return nil }
            return DailyReturn(touch: t.id, day: DayNumber.text(w), list: day)
        }
    }

    /// What writing did, as far as the member lists show.
    public func results() -> DailyResults {
        var r = DailyResults()
        r.listDay = looked
        r.wroteEver = touches.filter { $0.how == .sent || $0.how == .called }.count
        guard let looked, let end = DayNumber.of(looked) else { return r }
        for t in touches {
            let back = returns[t.id]
            if let back, t.how == .sent || t.how == .called {
                r.back += 1
                r.latest.append(.init(id: t.id, name: t.name, club: t.club, day: back.day, joinedAgain: t.kind == .quit))
            }
            guard let d = DayNumber.of(t.day), end - d >= Self.grace else { continue }
            switch t.how {
            case .alone: r.alone += 1; if back != nil { r.aloneBack += 1 }
            case .skipped: r.skipped += 1; r.wrote += 1; if back != nil { r.wroteBack += 1 }
            case .sent, .called: r.wrote += 1; if back != nil { r.wroteBack += 1 }
            }
        }
        r.latest.sort { $0.day != $1.day ? $0.day > $1.day : $0.name < $1.name }
        return r
    }
}

/// Today's twenty, best chances first.
public struct DailyPlan: Sendable {
    public struct Alone: Sendable { public let person: DailyPerson; let slot: Int }
    public var people: [DailyPerson] = []
    /// People left alone who came up among them.
    public var alone: [Alone] = []
    /// How many are still to come after today, and at each location.
    public var later = 0
    public var laterAt: [String: Int] = [:]
    public init() {}
}

public struct DailyResults: Sendable {
    public struct Person: Sendable, Identifiable {
        public let id: String, name: String, club: String, day: String
        public let joinedAgain: Bool
    }

    public var listDay: String?
    /// Everyone written to or called so far.
    public var wroteEver = 0
    /// Everyone of them seen back.
    public var back = 0
    public var latest: [Person] = []

    // The two groups, from a week after each message. People skipped count with those written to: a gym skips the
    // ones it knows won't come, and leaving them out would flatter the message.
    public var wrote = 0
    public var wroteBack = 0
    public var skipped = 0
    public var alone = 0
    public var aloneBack = 0

    public init() {}

    public var rate: Double { wrote > 0 ? Double(wroteBack) / Double(wrote) : 0 }
    public var aloneRate: Double { alone > 0 ? Double(aloneBack) / Double(alone) : 0 }

    public enum Answer: Sendable, Equatable {
        /// Nobody was left alone, so there is nothing to compare with.
        case noComparison
        /// Too few people yet.
        case tooFew
        /// No more came back among those written to.
        case noMore
        /// So many came because of the message, by our best guess; `sure` once chance is an unlikely explanation.
        case about(Int, sure: Bool)
    }

    public var answer: Answer {
        guard alone > 0 else { return .noComparison }
        guard alone >= 20, wrote >= 50 else { return .tooFew }
        let gap = rate - aloneRate, extra = Int((gap * Double(wrote)).rounded())
        guard extra > 0 else { return .noMore }
        let p = Double(wroteBack + aloneBack) / Double(wrote + alone)
        let spread = (p * (1 - p) * (1 / Double(wrote) + 1 / Double(alone))).squareRoot()
        return .about(min(extra, wroteBack), sure: spread > 0 && gap / spread >= 1.645)
    }
}
