import Foundation

// What the messages say, and how people and days are put into words. Every message is written for one person from
// what the member list knows about them, and signed by someone at their own location. The person sending it can
// change any word before it goes.
//
// A message never promises what the gym hasn't said it does: an offer is in it only once the gym has turned that
// offer on, and nothing else is offered (no saved spots, no one to meet them at the door).

public enum DailyWords {
    // MARK: Names

    /// "LINDGREN, AVA" and "Lindgren, Ava" become "Ava Lindgren". A name already written the usual way is left alone.
    public static func tidy(_ name: String) -> String {
        var n = name.trimmed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let parts = n.split(separator: ",", maxSplits: 1).map { String($0).trimmed }
        if parts.count == 2, !parts[1].isEmpty, !["jr", "jr.", "sr", "sr.", "ii", "iii", "iv", "md", "phd"].contains(parts[1].lowercased()) {
            n = "\(parts[1]) \(parts[0])"
        }
        guard n.contains(where: \.isLetter), n == n.uppercased() || n == n.lowercased() else { return n }
        return n.lowercased().capitalized
    }

    /// What to call them: "Ava". The whole name when the first word is only an initial.
    public static func first(_ name: String) -> String {
        let words = name.split(separator: " ").map(String.init)
        guard let f = words.first, f.filter(\.isLetter).count > 1 else { return name }
        return f
    }

    public static func initials(_ name: String) -> String {
        let words = name.split(separator: " ").filter { $0.first?.isLetter ?? false }
        guard let a = words.first?.first else { return "" }
        guard words.count > 1, let b = words.last?.first else { return String(a).uppercased() }
        return "\(a)\(b)".uppercased()
    }

    // MARK: Days

    static func count(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }

    /// How long someone has been away: "3 weeks", "4 months", "a year".
    public static func away(_ days: Int) -> String {
        if days < 14 { return count(max(days, 1), "day") }
        if days < 70 { return count(days / 7, "week") }
        if days < 360 { return count(max(2, days / 30), "month") }
        return "a year"
    }

    /// How long someone has been a member: "6 weeks", "8 months", "3 years".
    public static func tenure(_ days: Int) -> String {
        if days < 14 { return count(max(days, 1), "day") }
        if days < 60 { return count(days / 7, "week") }
        if days < 360 { return count(days / 30, "month") }
        if days < 420 { return "1 year" }
        if days < 720 { return count(days * 12 / 365, "month") }
        return count(max(2, days * 100 / 36525), "year")
    }

    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    private static func parts(_ day: String) -> (y: Int, m: Int, d: Int)? {
        let p = day.prefix(10).split(separator: "-").compactMap { Int($0) }
        return p.count == 3 && (1...12).contains(p[1]) ? (p[0], p[1], p[2]) : nil
    }

    /// "Nov 18", with the year when it isn't `now`'s and it was over ten months before it.
    public static func short(_ day: String, now: String? = nil) -> String {
        guard let p = parts(day) else { return day }
        let s = "\(months[p.m - 1].prefix(3)) \(p.d)"
        guard let now, let gap = DayNumber.between(day, now), gap > 300 else { return s }
        return "\(s), \(p.y)"
    }

    /// "January 20"
    public static func long(_ day: String) -> String { parts(day).map { "\(months[$0.m - 1]) \($0.d)" } ?? day }

    /// The last day an offer made on `day` is good: the end of that month, or of the next when under two weeks are left.
    public static func offerEnds(_ day: String) -> String {
        guard let p = parts(day) else { return day }
        func end(_ y: Int, _ m: Int) -> Int {
            let (ny, nm) = m == 12 ? (y + 1, 1) : (y, m + 1)
            return (DayNumber.of(String(format: "%04d-%02d-01", ny, nm)) ?? 1) - 1
        }
        let now = DayNumber.of(day) ?? 0, e = end(p.y, p.m)
        return DayNumber.text(e - now >= 14 ? e : p.m == 12 ? end(p.y + 1, 1) : end(p.y, p.m + 1))
    }

    /// The Monday after `day`: when the next member list is due.
    public static func nextMonday(_ day: String) -> String {
        let n = DayNumber.of(day) ?? 0
        // 1970-01-01 was a Thursday, so Mondays are 4 past a multiple of seven.
        let since = ((n - 4) % 7 + 7) % 7
        return DayNumber.text(n + 7 - since)
    }

    // MARK: Money

    /// "$59", "$29.50"
    public static func money(_ x: Double) -> String { abs(x - x.rounded()) < 0.005 ? Format.usd(x) : Format.usd(x, 2) }

    // MARK: Messages

    public static func kind(_ p: DailyPerson, today: String) -> DailyKind {
        if p.quit { return .quit }
        if p.isNew { return .new }
        if let d = parts(today), d.m == 12, d.d >= 10, p.days >= 42 { return .january }
        return .checkIn
    }

    public static func place(_ p: DailyPerson, _ s: DailySettings) -> String { p.club.isEmpty ? (s.gym.isEmpty ? "the gym" : s.gym) : p.club }
    public static func signer(_ p: DailyPerson, _ s: DailySettings) -> String {
        let local = (s.signers[p.club] ?? "").trimmed
        return local.isEmpty ? s.signer.trimmed : local
    }

    public static func subject(_ p: DailyPerson, _ s: DailySettings, today: String) -> String {
        switch kind(p, today: today) {
        case .checkIn: "Checking in from \(place(p, s))"
        case .new: "How’s it going so far?"
        case .january: "Checking in before the new year"
        case .quit: "Come back to \(place(p, s))?"
        }
    }

    /// The offer to someone who quit, in one sentence, or nil when the gym makes none.
    public static func offer(_ s: DailySettings, today: String) -> String? {
        guard s.offersHalf else { return nil }
        let price = s.samePrice && s.dues > 0 ? "half price: \(money(s.dues / 2)) instead of \(money(s.dues))" : "half price"
        let fee = s.waivesFee ? ", with no enrollment fee" : ""
        return "your first month back is \(price)\(fee). The offer is good through \(long(offerEnds(today)))."
    }

    /// What a message to them offers, word for word; "" for nothing. Kept with a message someone has changed, so it is
    /// known when the gym's offers have moved on from what it says.
    public static func terms(_ p: DailyPerson, _ s: DailySettings, today: String) -> String {
        guard p.quit else { return p.isNew && s.offersCoach ? "coach" : "" }
        guard let o = offer(s, today: today) else { return "" }
        return o + (s.state(of: p.club).flatMap { StateRules.notices[$0] } ?? "")
    }

    /// The same without the day it is good through, which moves by itself: what an owner agrees to when approving.
    static func agreed(_ p: DailyPerson, _ s: DailySettings) -> String {
        guard p.quit else { return p.isNew && s.offersCoach ? "coach" : "" }
        guard s.offersHalf else { return "" }
        return "half \(s.samePrice ? s.dues : 0) \(s.waivesFee) \(s.state(of: p.club).flatMap { StateRules.notices[$0] } ?? "")"
    }

    public static func body(_ p: DailyPerson, _ s: DailySettings, today: String) -> String {
        let me = signer(p, s), at = place(p, s)
        let hi = "Hi \(p.first),\n\n" + (me.isEmpty ? "This is the team at \(at). " : "This is \(me) from \(at). ")
        let words: String
        switch kind(p, today: today) {
        case .checkIn:
            words = "It’s been \(p.days < 60 ? "a few weeks" : "a while"), so I wanted to check in. How are you doing?\n\nIf something is getting in the way, just reply and let me know. If you’re ready to come back in, what day works for you?"
        case .new:
            words = "The first couple of months can be the hardest, so I wanted to see how it’s going.\n\n"
                + (s.offersCoach ? "Would a free 30-minute session with a coach help? If so, what day works for you?"
                           : "Is there anything that would make it easier to come in? Just reply and let me know.")
        case .january:
            words = "It’s been a while, so I wanted to check in before the new year. How are you doing?\n\nIf you’d like to get going again before January, what day works for you?"
        case .quit:
            let gone = "It’s been about \(away(p.days)) since you left, and I wanted to say you’re welcome back.\n\n"
            if let o = offer(s, today: today) {
                let notice = s.state(of: p.club).flatMap { StateRules.notices[$0] }.map { "\n\n\($0)." } ?? ""
                words = gone + "If you’ve been thinking about it, \(o)\(notice)\n\nIf you’d like to come back, just reply and let me know."
            } else {
                words = gone + "If you’ve been thinking about it, just reply and let me know."
            }
        }
        return hi + words + (me.isEmpty ? "" : "\n\n\(me)")
    }

    /// What to say on the phone, for someone with no email.
    public static func script(_ p: DailyPerson, _ s: DailySettings, today: String) -> String {
        let me = signer(p, s), at = place(p, s)
        let hi = "“Hi \(p.first), this is \(me.isEmpty ? "the team" : me) from \(at). "
        let end = "\n\nIf it’s not a good time:\n“No problem. Thanks for picking up.”"
        if p.quit {
            let notice = s.offersHalf ? s.state(of: p.club).flatMap { StateRules.notices[$0] }.map { "\n\nRead this out with the offer:\n“\($0).”" } ?? "" : ""
            let o = offer(s, today: today).map { "If you’d like to come back, \($0)" } ?? "Is there anything that would bring you back?"
            return hi + "It’s been about \(away(p.days)) since you left, and I wanted to say you’re welcome back.”\n\nIf they’re interested:\n“\(o)”" + notice + end
        }
        let ask = p.isNew ? "I wanted to see how your first couple of months are going.”" : "It’s been \(p.days < 60 ? "a few weeks" : "a while"), so I wanted to check in. How are you doing?”"
        let help = p.isNew && s.offersCoach ? "\n\nIf it’s been hard to get going:\n“Would a free 30-minute session with a coach help?”" : ""
        return hi + ask + help + "\n\nIf they’d like to come back in:\n“Great. What day works for you?”" + end
    }

    /// The foot of every email: who it is from, where they are, and how to stop them. Ignitris can't read
    /// replies, so the gym has to take someone off itself when they write back "stop" ("Don’t contact again").
    public static func foot(_ s: DailySettings) -> String {
        "\(s.gym)\n\(s.address.trimmed)\nDon’t want emails like this? Reply “stop” and we won’t send another."
    }

    // MARK: On screen

    /// "No visit in 5 weeks · Hawthorne"
    public static func why(_ p: DailyPerson) -> String {
        ([p.quit ? "Canceled \(away(p.days)) ago" : "No visit in \(away(p.days))", p.club].filter { !$0.isEmpty }).joined(separator: " · ")
    }

    /// "Active membership · Member for 3 years · Last visit Nov 18 · Hawthorne · $59 a month"
    public static func facts(_ p: DailyPerson, _ s: DailySettings, today: String) -> String {
        var out: [String] = []
        if p.quit {
            out.append("Former member")
            out.append("Canceled \(away(p.days)) ago" + (p.tenure.map { " after \(tenure($0))" } ?? ""))
        } else {
            out.append("Active membership")
            if let t = p.tenure { out.append("Member for \(tenure(t))") }
            out.append("Last visit \(short(p.since, now: today))")
        }
        if !p.club.isEmpty { out.append(p.club) }
        // What someone who left used to pay isn't known, only what a membership costs now.
        if s.samePrice, s.dues > 0, !p.quit { out.append("\(money(s.dues)) a month") }
        return out.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: " · ")
    }
}
