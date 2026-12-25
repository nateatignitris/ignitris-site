import Foundation

// What the three pages say about their numbers: who each number counts, over how long, and how sure it is. Kept here,
// away from the screens, so every sentence can be checked with nobody, one person and many.
//
// Three groups are never mixed up: inactive members (an active membership and no recent visit), former members
// (canceled), and the people the gym has really emailed or called. Someone skipped was never contacted, and what
// outreach did is only ever an estimate.

public enum DailySays {
    private static func n(_ x: Int) -> String { Format.int(Double(x)) }
    private static func people(_ x: Int) -> String { Format.plural(x, "person", "people") }

    /// "a", "a and b", "a, b and c"
    static func and(_ parts: [String]) -> String {
        guard parts.count > 1 else { return parts.first ?? "" }
        return parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1]
    }

    /// The first few, and how many more.
    public static func listed(_ parts: [String], most: Int) -> String { parts.count <= most ? and(parts) : and(Array(parts.prefix(most)) + ["\(n(parts.count - most)) more"]) }

    // MARK: Inactive members

    public static func inactive(_ x: Int) -> String { x == 0 ? "No inactive members" : Format.plural(x, "inactive member", "inactive members") }
    public static func former(_ x: Int) -> String { x == 0 ? "No former members" : Format.plural(x, "former member", "former members") }

    /// "17 inactive members and 3 former members"
    public static func both(inactive i: Int, former f: Int) -> String {
        and([i > 0 ? inactive(i) : nil, f > 0 ? former(f) : nil].compactMap { $0 })
    }

    /// Who is counted, and over how long. The list's own day is said beside the list.
    public static let whoIsInactive = "Inactive means an active membership and no visit for \(WinbackRules.drifting.minDays) days to a year, or for \(WinbackRules.drifting.newMinDays ?? WinbackRules.drifting.minDays) days if they joined in the last \(Drifting.newDays)."

    /// Why the number stops at a year.
    public static let whyAYear = "After a year they’re counted apart and never contacted: an email that late can remind someone to cancel."

    /// What the share inactive is a share of, and who isn't in it: "21% is 224 of 1,079 members. The other 27 aren’t in
    /// that: 12 frozen and 15 with no visit date." Nil when there is nobody to say it of.
    public static func share(_ t: ListRecord.Tally) -> String? {
        guard t.known > 0 else { return nil }
        let out = [t.frozen > 0 ? "\(n(t.frozen)) frozen" : nil, t.noVisit > 0 ? "\(n(t.noVisit)) with no visit date" : nil].compactMap { $0 }, left = t.members - t.known
        return "\(percent(t.quiet, of: t.known)) is \(n(t.quiet)) of \(Format.plural(t.known, "member", "members"))."
            + (out.isEmpty ? "" : " The other \(n(left)) \(left == 1 ? "isn’t" : "aren’t") in that: \(and(out)).")
    }

    /// Everyone with a membership, in groups that add up to all of them.
    public static func groups(_ t: ListRecord.Tally) -> [(filter: MemberFilter, count: Int, name: String)] {
        [(MemberFilter(groups: [.visiting]), t.visiting, "visiting"), (.inactive, t.quiet, "inactive"), (.overAYear, t.overAYear, "away over a year"),
         (.frozen, t.frozen, "frozen"), (.noVisit, t.noVisit, "with no visit date")].filter { $0.1 > 0 }
    }

    /// Memberships times the price that was typed in. Nil without a price or anyone to count.
    public static func dues(_ count: Int, _ s: DailySettings) -> String? {
        guard count > 0, s.dues > 0 else { return nil }
        return "About \(Format.usd(Double(count) * s.dues)) a month in dues" + (count > 1 ? ", estimated at \(DailyWords.money(s.dues)) each." : ".")
    }

    public static func whoIsFormer(_ p: DailyPool) -> String {
        guard p.quitCount > 0 else { return "Nobody in this list canceled in the past year. To include them, export former members too." }
        let held = p.byLaw.values.reduce(0, +)
        return "Canceled in the past year. Counted separately." + (held > 0 ? " \(n(held)) in \(StateRules.list(p.byLaw.keys.sorted())) \(held == 1 ? "is" : "are") left out of outreach because of discount rules there." : "")
    }

    // MARK: Today's outreach

    /// Beside the button that opens today's list: who is on it.
    public static func today(_ c: DailyStanding) -> String {
        c.open > 0 ? "On today’s list: \(both(inactive: c.openInactive, former: c.openFormer))." : done(c)
    }

    /// When nobody is left to contact today.
    public static func done(_ c: DailyStanding) -> String {
        let did = and([c.contactedToday > 0 ? "\(n(c.contactedToday)) contacted" : nil, c.skippedToday > 0 ? "\(n(c.skippedToday)) skipped" : nil].compactMap { $0 })
        return did.isEmpty ? "Nobody is on today’s list." : "Today’s list is done: \(did)."
    }

    /// The link to where everyone stands, and that sheet's title.
    public static let how = "How this list is built"
    /// There is something to explain: not everyone counted is on the list.
    public static func explains(_ c: DailyStanding) -> Bool { c.total > c.open }

    /// Under that title: how many there are to pick from. The lines below it add up to them. A location has no list
    /// of its own, only its part of the gym's.
    public static func builtFrom(_ c: DailyStanding, place: String = "", limit: Int = 20) -> String {
        let from = both(inactive: c.inactive, former: c.former)
        return place.isEmpty ? "Each day Ignitris picks up to \(limit) people. Your list has \(from):"
            : "Each day’s list holds up to \(limit) people from all your locations. \(place) has \(from):"
    }

    public struct Line: Sendable, Hashable, Identifiable {
        public let count: Int
        public let text: String
        /// The people it counts, among those the page counts.
        public let stands: Set<MemberStand>
        public var id: String { text }
    }

    /// Where everyone counted stands, a line for each place that has anyone in it. The counts add up to `total`.
    public static func standing(_ c: DailyStanding, states: [String] = []) -> [Line] {
        let all: [(Int, MemberStand, String)] = [
            (c.open, .today, "on today’s list"),
            (c.contactedToday, .contactedToday, "contacted today"),
            (c.skippedToday, .skippedToday, "skipped today, not contacted"),
            (c.later, .later, "still to come, on a later day"),
            (c.leftOut, .leftOut, "left out at random, to compare results"),
            (c.contacted, .contacted, "contacted before. Members can come up again after \(DailyBook.gap) days"),
            (c.skipped, .skipped, "skipped before, not contacted"),
            (c.needsOK, .needsOK, "waiting for you to approve them"),
            (c.paused, .paused, "in a playbook you paused"),
            (c.outsideRules, .outsideRules, "outside your playbook’s rules"),
            (c.followUpDue, .followUpDue, "with a follow-up due. Look at the note first"),
            (c.followUp, .followUp, "on hold until a day you chose"),
            (c.staleList, .staleList, "on a list over \(DailyBook.staleAfter) days old. Add a newer one"),
            (c.doNotContact, .doNotContact, "on your do-not-contact list"),
            (c.noContact, .noContact, "with no email or phone number"),
            (c.sharedInbox, .sharedInbox, "sharing an email address with someone picked"),
            (c.justLeft, .justLeft, "canceled less than \(WinbackRules.standard.minDays) days ago"),
            (c.noState, .noState, "former members where no state is chosen"),
            (c.stateRules, .stateRules, "former members in \(states.isEmpty ? "states" : StateRules.list(states)) with discount rules"),
        ]
        return all.filter { $0.0 > 0 }.map { Line(count: $0.0, text: $0.2, stands: [$0.1]) }
    }

    /// A playbook's name.
    public static func playbook(_ k: PlaybookKind) -> String { switch k { case .inactive: "Inactive members"; case .new: "New members dropping off"; case .former: "Former members" } }

    /// "18%", or nothing when there is nobody to take a share of.
    public static func percent(_ n: Int, of all: Int) -> String { all > 0 ? "\(Int((Double(n) / Double(all) * 100).rounded()))%" : "" }

    // MARK: One person

    /// What the member list says about someone, in a word or two.
    public static func group(_ g: MemberGroup) -> String {
        switch g {
        case .visiting: "Visiting"
        case .inactive: "Inactive"
        case .new: "New and inactive"
        case .overAYear: "Away over a year"
        case .noVisit: "No visit date"
        case .frozen: "Frozen"
        case .former: "Former"
        case .formerOld: "Former, over a year"
        case .formerNoDate: "Former, no date"
        case .unknown: "Status unknown"
        case .again: "Second row"
        case .gone: "Not on this list"
        }
    }

    /// Where someone stands for outreach, in a few words.
    /// Why someone a playbook is about doesn't get its message, as the end of "27 ...".
    public static func kept(_ s: MemberStand) -> String {
        switch s {
        case .leftOut: "left out at random, to compare with"
        case .contacted: "contacted before"
        case .skipped: "skipped before"
        case .followUp: "on hold"
        case .followUpDue: "with a follow-up due"
        case .doNotContact: "asked not to be contacted"
        case .noContact: "with no email or phone"
        case .sharedInbox: "sharing an email with someone here"
        case .justLeft: "canceled too lately"
        case .outsideRules: "outside your rules"
        case .staleList: "on a list that is too old"
        case .noState: "at a location with no state chosen"
        case .stateRules: "kept out by state rules"
        case .paused: "paused"
        default: stand(s).lowercased()
        }
    }

    /// People waiting for the owner's yes: "80 new", "80 new and 3 changed since".
    public static func waiting(_ new: Int, _ changed: Int) -> String {
        [new > 0 ? "\(n(new)) new" : nil, changed > 0 ? "\(n(changed)) changed since you approved" : nil].compactMap { $0 }.joined(separator: " and ")
    }

    public static func stand(_ s: MemberStand) -> String {
        switch s {
        case .today: "On today’s list"
        case .contactedToday: "Contacted today"
        case .skippedToday: "Skipped today"
        case .later: "Up on a later day"
        case .needsOK: "Needs your approval"
        case .paused: "Playbook paused"
        case .outsideRules: "Outside your rules"
        case .staleList: "List is too old"
        case .followUp: "On hold"
        case .followUpDue: "Follow-up due"
        case .leftOut: "Left out at random"
        case .contacted: "Contacted before"
        case .skipped: "Skipped before"
        case .doNotContact: "Do not contact"
        case .noContact: "No email or phone"
        case .sharedInbox: "Shares an email"
        case .justLeft: "Just canceled"
        case .noState: "State not chosen"
        case .stateRules: "State rules"
        case .none: ""
        }
    }

    /// The same as a sentence: why they are, or aren't, being contacted.
    public static func because(_ s: MemberStand) -> String {
        switch s {
        case .today: "Approved, and on today’s outreach list."
        case .contactedToday: "You contacted them today."
        case .skippedToday: "You skipped them today, so they weren’t contacted."
        case .later: "Approved. They come up on a later day, up to 20 people a day."
        case .needsOK: "They match a playbook, and you haven’t approved a message to them as they are now."
        case .paused: "Their playbook is paused, so nobody in it is contacted."
        case .outsideRules: "Your playbook’s rules leave them out."
        case .staleList: "Your member list is over \(DailyBook.staleAfter) days old, so they may have visited since. Add a newer one."
        case .followUp: "You put them on hold. They aren’t contacted before the day you chose."
        case .followUpDue: "The day you chose has come. Read the note, then decide."
        case .leftOut: "One of the 1 in 5 left out at random, to compare results with. They aren’t contacted."
        case .contacted: "Already contacted. Members can come up again after \(DailyBook.gap) days, former members only once."
        case .skipped: "You skipped them before. Members can come up again after \(DailyBook.gap) days."
        case .doNotContact: "They, or someone with the same email address, asked not to be contacted."
        case .noContact: "Your list has no email or phone number for them."
        case .sharedInbox: "Someone else with the same email address was picked, so this inbox gets one message."
        case .justLeft: "They canceled less than \(WinbackRules.standard.minDays) days ago. Too soon."
        case .noState: "Choose the state for their location first. Discount rules differ by state."
        case .stateRules: "Their state has discount rules Ignitris doesn’t handle, so former members there are left out."
        case .none: ""
        }
    }

    /// Why someone on the member list isn't someone outreach is for.
    public static func because(_ g: MemberGroup) -> String {
        switch g {
        case .visiting: "They’ve visited lately, so there’s no reason to reach out."
        case .overAYear: "No visit in over a year. They’re counted apart from inactive members and never contacted, because an email that late can remind someone to cancel."
        case .noVisit: "Your list has no last visit for them, so Ignitris can’t tell whether they still come in."
        case .frozen: "Their membership is on hold."
        case .formerOld: "They canceled over a year ago."
        case .formerNoDate: "Your list doesn’t say when they canceled."
        case .unknown: "Your list doesn’t say whether they’re a member."
        case .again: "Another row for someone already on your list, or one that could be two people. Never contacted."
        case .gone: "Your newest list doesn’t have them. They may be missing from the export, or removed."
        case .inactive, .new, .former: ""
        }
    }

    /// What a newer list changed: a heading for how many, and what it means.
    public static func change(_ k: ListRecord.Kind) -> (name: String, means: String) {
        switch k {
        case .nowInactive: ("Became inactive", "Came in before, and haven’t lately")
        case .overAYear: ("Now away over a year", "Were inactive on your last list. After a year they’re counted apart and not contacted")
        case .backIn: ("Started visiting again", "Were inactive on your last list, and have been in since")
        case .canceled: ("Canceled", "Members on your last list, canceled on this one")
        case .rejoined: ("Rejoined", "Had canceled, and are members again")
        case .froze: ("Froze", "Put their membership on hold")
        case .joined: ("Joined", "New on this list")
        case .missing: ("Missing", "On your last list and not on this one. They may have been left out of the export")
        case .unclear: ("Can’t match", "Someone has their number or email under another name. Check who it is")
        }
    }

    // MARK: Results

    /// "10 emails and 2 calls"
    public static func contacts(_ r: DailyResults) -> String {
        and([r.emailed > 0 ? Format.plural(r.emailed, "email", "emails") : nil, r.called > 0 ? Format.plural(r.called, "call", "calls") : nil].compactMap { $0 })
    }

    private static func skips(_ r: DailyResults) -> String { r.skippedEver > 0 ? " You skipped \(people(r.skippedEver))." : "" }

    /// Which of its four faces the page shows.
    public enum Stage: Sendable, Equatable { case nobodyYet, onlySkipped, waiting, results }
    public static func stage(_ r: DailyResults) -> Stage {
        if r.wroteEver == 0 { return r.skippedEver > 0 ? .onlySkipped : .nobodyYet }
        return r.listDay == nil || r.contacted == 0 ? .waiting : .results
    }

    public static func resultsTitle(_ r: DailyResults) -> String {
        switch stage(r) {
        case .nobodyYet, .onlySkipped: "No results yet"
        case .waiting: "Waiting for a newer member list"
        case .results: r.back == 0 ? "No visits yet" : "\(n(r.back)) of \(n(r.contacted)) came back"
        }
    }

    /// Under the title: what the number counts, or what has to happen first.
    public static func resultsMeaning(_ r: DailyResults, today: String) -> String {
        switch stage(r) {
        case .nobodyYet: return "Nobody has been contacted yet. Email or call people, then add a newer member list to see who visited."
        case .onlySkipped: return "You skipped \(people(r.skippedEver)) and contacted nobody. Email or call people, then add a newer member list to see who visited."
        case .waiting:
            return "You contacted \(people(r.wroteEver)) (\(contacts(r))).\(skips(r)) Add your next list on \(DailyWords.long(DailyWords.nextMonday(today))) to see who visited."
        case .results:
            let list = "your \(DailyWords.long(r.listDay ?? "")) list"
            guard r.back > 0 else {
                return r.contacted == 1 ? "The person you contacted hadn’t visited or rejoined by \(list)." : "None of the \(n(r.contacted)) people you contacted had visited or rejoined by \(list)."
            }
            return "People you emailed or called who visited or rejoined within \(DailyBook.window) days, as of \(list)."
                + (r.rejoined > 0 ? " \(n(r.rejoined)) rejoined." : "") + " Some would have come back anyway."
        }
    }

    /// The two groups that are compared.
    public static func picked(_ r: DailyResults) -> String {
        "Picked for outreach: \(n(r.wrote))" + (r.skipped > 0 ? " (\(n(r.wrote - r.skipped)) contacted, \(n(r.skipped)) skipped)" : "")
    }
    public static func leftOut(_ r: DailyResults) -> String { "Left out at random: \(n(r.alone))" }
    /// "125 came back (31%)"
    public static func share(_ back: Int, of all: Int) -> String {
        "\(n(back)) came back" + (all > 0 ? " (\(Int((Double(back) / Double(all) * 100).rounded()))%)" : "")
    }

    /// What the comparison says, and how sure it is.
    public static func answer(_ r: DailyResults) -> String {
        let e = DailyResults.enough
        if r.wrote == 0 { return "Too soon to compare. People need a week after they’re contacted." }
        switch r.answer {
        case .noComparison: return "Nobody was left out, so there’s nothing to compare with."
        case .tooFew: return "Too few people to compare yet. It takes \(e.picked) picked and \(e.leftOut) left out."
        case .noMore: return "People left out came back at least as often, so there’s no sign yet that outreach helped."
        // Nothing is estimated while people still have days left to come back in: the gap can close.
        case .about where r.early: return "So far, a larger share of the people picked came back. It’s too early to say outreach is why."
        case .about(_, sure: false): return "More of the people picked came back, but it could be chance."
        case .about(let x, sure: true): return "Estimate: about \(n(x)) more came back than without outreach. Unlikely to be chance, but not proof."
        }
    }

    /// How the comparison is made.
    public static func method(_ r: DailyResults) -> String {
        let days = DailyBook.window
        let who = r.early ? "Counts people from at least \(DailyBook.grace) days before the list. \(r.unfinished == r.wrote + r.alone ? "All \(n(r.unfinished))" : "\(n(r.unfinished)) of the \(n(r.wrote + r.alone))") still have some of their \(days) days left, so this will change."
            : r.unfinished > 0 ? "Counts only people whose \(days) days are over. \(n(r.unfinished)) more are still in theirs."
            : "Counts people whose \(days) days are over."
        return who + (r.skipped > 0 ? " Skipped people stay in, to keep it fair." : "")
            + (r.byHand > 0 ? " \(Format.plural(r.byHand, "person", "people")) you added yourself \(r.byHand == 1 ? "isn’t" : "aren’t") in it." : "")
    }

    public static func latestLine(_ p: DailyResults.Person, today: String) -> String { "\(p.called ? "Called" : "Emailed") \(DailyWords.short(p.contacted, now: today))" }
    public static func latestDay(_ p: DailyResults.Person, today: String) -> String { "\(p.joinedAgain ? "Rejoined" : "Visited") \(DailyWords.short(p.day, now: today))" }
}
