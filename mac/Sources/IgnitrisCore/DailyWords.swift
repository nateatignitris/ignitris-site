import Foundation

// What the messages say, and how people and days are put into words. Every message is written for one person from
// what the member list knows about them, and signed by someone at their own location. The person sending it can
// change any word before it goes.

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
        case .new: "How is it going so far?"
        case .january: "Before January gets busy"
        case .quit: "Your spot at \(place(p, s))"
        }
    }

    /// The offer to someone who quit, in one sentence, or nil when the gym makes none.
    static func offer(_ s: DailySettings, today: String) -> String? {
        guard s.half else { return nil }
        let price = s.samePrice && s.dues > 0 ? "half price: \(money(s.dues / 2)) instead of \(money(s.dues))" : "half price"
        let fee = (s.joiningFee ?? 0) > 0 ? ", with no joining fee" : ""
        return "your first month is \(price)\(fee). The offer is good through \(long(offerEnds(today)))."
    }

    public static func body(_ p: DailyPerson, _ s: DailySettings, today: String) -> String {
        let me = signer(p, s), at = place(p, s)
        let hi = "Hi \(p.first),\n\n" + (me.isEmpty ? "It’s the team at \(at). " : "It’s \(me) at \(at). ")
        let words: String
        switch kind(p, today: today) {
        case .checkIn:
            words = "We haven’t seen you in \(p.days < 60 ? "a few weeks" : "a while") and wanted to check in. Is everything okay?\n\nIf getting started again is the hard part, I’d be glad to meet you for your first session back and keep it easy.\n\nJust reply with a day and I’ll save you a time."
        case .new:
            words = "The first couple of months are the hardest part of joining a gym, so I wanted to ask how it’s going.\n\n"
                + (s.coach ? "Would a free half hour with a coach help? You’d leave with a simple plan you can follow on your own.\n\nReply with a day that suits you and I’ll book it."
                           : "Is there anything we can do to make it easier to come in?\n\nJust reply. I read every one.")
        case .january:
            words = "It’s been a little while! January gets busy here, so this is a good week to ease back in.\n\nWant me to put you down for a class? Tell me a day and I’ll save you a spot."
        case .quit:
            let gone = "It’s been about \(away(p.days)) since you left, and you’d be very welcome back.\n\n"
            if let o = offer(s, today: today) {
                let notice = s.state(of: p.club).flatMap { StateRules.notices[$0] }.map { "\n\n\($0)." } ?? ""
                words = gone + "If you’d like to give it another go, \(o)\(notice)\n\nReply and I’ll set it up."
            } else {
                words = gone + "If you’d like to give it another go, just reply and I’ll set it up."
            }
        }
        return hi + words + (me.isEmpty ? "" : "\n\n\(me)")
    }

    /// What to say on the phone, for someone with no email.
    public static func script(_ p: DailyPerson, _ s: DailySettings, today: String) -> String {
        let me = signer(p, s), at = place(p, s)
        let hi = "“Hi \(p.first), it’s \(me.isEmpty ? "the team" : me) at \(at). "
        let end = "\n\nIf now isn’t a good time:\n“No problem at all. We’ll be here when you’re ready.”"
        if p.quit {
            let o = offer(s, today: today).map { "If you’d like to try again, \($0)" } ?? "Is there anything that would bring you back?"
            return hi + "It’s been about \(away(p.days)) since you left, and I wanted to say you’d be welcome back.”\n\nIf they’re interested:\n“\(o)”" + end
        }
        return hi + "We haven’t seen you for a few weeks, so I wanted to check in. Is everything okay?”\n\nIf they’d like to come back:\n“Would it help if I met you for your first session? What day is good for you?”" + end
    }

    /// The foot of every email: who it is from, where they are, and how to stop them. The law asks for all three.
    public static func foot(_ s: DailySettings) -> String {
        "\(s.gym)\n\(s.address.trimmed)\nDon’t want emails like this? Reply “stop” and we won’t send another."
    }

    // MARK: On screen

    /// "Not in for 5 weeks · Hawthorne"
    public static func why(_ p: DailyPerson) -> String {
        ([p.quit ? "Quit \(away(p.days)) ago" : "Not in for \(away(p.days))", p.club].filter { !$0.isEmpty }).joined(separator: " · ")
    }

    /// "Member for 3 years · Last in Nov 18 · Hawthorne · Pays $59 a month"
    public static func facts(_ p: DailyPerson, _ s: DailySettings, today: String) -> String {
        var out: [String] = []
        if p.quit {
            out.append("Quit \(away(p.days)) ago" + (p.tenure.map { " after \(tenure($0))" } ?? ""))
        } else {
            if let t = p.tenure { out.append("Member for \(tenure(t))") }
            out.append("Last in \(short(p.since, now: today))")
        }
        if !p.club.isEmpty { out.append(p.club) }
        if s.samePrice, s.dues > 0 { out.append("\(p.quit ? "Paid" : "Pays") \(money(s.dues)) a month") }
        return out.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: " · ")
    }
}
