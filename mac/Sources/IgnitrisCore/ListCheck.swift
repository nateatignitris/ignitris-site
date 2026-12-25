import Foundation

// A member list looked through before it is used: what is on it, what it would change, and what is missing or doubtful in
// it. Every warning says how many people it is about and what Ignitris does with them, so nobody is dropped or joined
// together without a word.

public struct ListCheck: Sendable {
    public enum Issue: Sendable, Hashable, Identifiable {
        /// Locations on the last list that this one has nobody from.
        case lostClubs([String])
        /// Far fewer members than last time, with no location missing.
        case fewer(was: Int, now: Int)
        /// Saved lately, with nothing in it from the last week or more.
        case oldExport(newest: String, saved: String)
        case noVisit(Int)
        case unknownStatus(Int)
        case noEndDate(Int)
        case noJoinDate(Int)
        case noWayToReach(Int)
        case standIns(Int)
        case unclear(Int)
        case merged(Int)
        case noName(Int)
        case badDates(Int)
        case noLocation(Int)
        case newClubs([String])
        case noMail

        public var id: String { title }

        /// It may make the numbers wrong, rather than only leave someone out.
        public var serious: Bool {
            switch self { case .lostClubs, .fewer, .oldExport, .noVisit, .unknownStatus, .noMail: true; default: false }
        }

        private static func people(_ n: Int) -> String { Format.plural(n, "person", "people") }

        public var title: String {
            switch self {
            case .lostClubs(let c): "Nobody from \(DailySays.and(c))"
            case .fewer(let was, let now): "\(Format.int(Double(now))) members, down from \(Format.int(Double(was)))"
            case .oldExport(let d, _): "Nothing newer than \(DailyWords.long(d))"
            case .noVisit(let n): "\(Format.plural(n, "member has", "members have")) no last visit"
            case .unknownStatus(let n): "\(Format.plural(n, "person has", "people have")) no clear status"
            case .noEndDate(let n): "\(Format.plural(n, "former member has", "former members have")) no cancel date"
            case .noJoinDate(let n): "\(Format.plural(n, "member has", "members have")) no join date"
            case .noWayToReach(let n): "\(Format.plural(n, "person", "people")) can’t be reached"
            case .standIns(let n): "\(Format.plural(n, "person has", "people have")) a shared placeholder email"
            case .unclear(let n): "\(Format.plural(n, "row", "rows")) could be two different people"
            case .merged(let n): "\(Format.plural(n, "duplicate row", "duplicate rows")) joined"
            case .noName(let n): "\(Format.plural(n, "row has", "rows have")) no name"
            case .badDates(let n): "\(Format.plural(n, "date", "dates")) couldn’t be read"
            case .noLocation(let n): "\(Format.plural(n, "person has", "people have")) no location"
            case .newClubs(let c): "New: \(DailySays.and(c))"
            case .noMail: "No email addresses"
            }
        }

        public var meaning: String {
            switch self {
            case .lostClubs(let c): "Your last list had \(c.count == 1 ? "it" : "them"). If the export left \(c.count == 1 ? "it" : "them") out, export again with every location. Nobody there is counted as gone."
            case .fewer: "Check that the export has everyone. Members who are missing aren’t counted as canceled."
            case .oldExport(let d, let saved): "The file was saved on \(DailyWords.long(saved)). Ignitris treats it as a list from \(DailyWords.long(d))."
            case .noVisit: "Ignitris can’t tell whether they still come in, so they aren’t called inactive or contacted."
            case .unknownStatus: "They may be members or not, so they aren’t counted or contacted."
            case .noEndDate: "They aren’t contacted, because it isn’t clear how long ago they left."
            case .noJoinDate: "They can’t be told apart as new members. Everything else works."
            case .noWayToReach: "They’re inactive or canceled lately, with no email or phone number in the list."
            case .standIns: "It isn’t theirs, so nobody is emailed at it."
            case .unclear: "Same name, with a number or email from each. They’re kept apart and never contacted."
            case .merged: "The same person, with the same number or email, on more than one row. Counted once."
            case .noName: "Left out."
            case .badDates: "Treated as blank."
            case .noLocation: "They’re only shown under All locations."
            case .newClubs: "Not on your last list. Check the name isn’t a new spelling of one you have."
            case .noMail: "Without them you can only call people. Export again with email addresses if you can."
            }
        }

        /// The people it is about, once the list is in use.
        public var filter: MemberFilter? {
            switch self {
            case .noVisit: MemberFilter(marks: [.noVisitDate])
            case .unknownStatus: MemberFilter(groups: [.unknown])
            case .noEndDate: MemberFilter(marks: [.noEndDate])
            case .noJoinDate: MemberFilter(marks: [.noJoinDate])
            case .noWayToReach: MemberFilter(marks: [.noWayToReach])
            case .unclear: MemberFilter(groups: [.again])
            case .noLocation: MemberFilter(marks: [.noLocation])
            default: nil
            }
        }
    }

    public let issues: [Issue]
    /// What it shows and what it changes. Stored with the list once it is used.
    public let record: ListRecord

    /// - Parameters:
    ///   - read: the list, on the day it stands for.
    ///   - saved: the day the file was saved, when the list stands for an earlier one.
    ///   - before: the locations' numbers on the list in use, and its people.
    public init(_ read: MemberRead, pool: DailyPool, saved: String? = nil, since old: DailyPool? = nil) {
        record = ListRecord.of(pool, file: read.file, since: old)
        var i: [Issue] = []
        let all = pool.everyone, before = old.map { ListRecord.tallies($0) } ?? []
        func count(_ f: (RosterMember) -> Bool) -> Int { all.reduce(0) { $0 + (f($1) ? 1 : 0) } }
        func add(_ n: Int, _ k: (Int) -> Issue) { if n > 0 { i.append(k(n)) } }
        let lost = old == nil ? [] : record.lost(since: before)
        if !lost.isEmpty { i.append(.lostClubs(lost)) }
        else if let old, old.members >= 20, pool.members * 4 < old.members * 3 { i.append(.fewer(was: old.members, now: pool.members)) }
        if let saved, saved > read.day { i.append(.oldExport(newest: read.day, saved: saved)) }
        if read.columns[MemberField.email.rawValue] == nil { i.append(.noMail) }
        add(pool.noVisit) { .noVisit($0) }
        add(count { $0.group == .unknown }) { .unknownStatus($0) }
        add(count { $0.group == .formerNoDate }) { .noEndDate($0) }
        add(count { $0.joined == nil && MemberGroup.members.contains($0.group) }) { .noJoinDate($0) }
        add(pool.held(.noContact)) { .noWayToReach($0) }
        add(count(\.standIn)) { .standIns($0) }
        add(count { $0.group == .again }) { .unclear($0) }
        add(read.merged) { .merged($0) }
        add(read.skippedNoName) { .noName($0) }
        add(read.unreadableDates) { .badDates($0) }
        if !pool.clubs.isEmpty { add(count { $0.club.isEmpty && $0.group != .again }) { .noLocation($0) } }
        if old != nil {
            let known = Set(before.map(\.club)), new = pool.clubs.filter { !known.contains($0) }
            if !new.isEmpty { i.append(.newClubs(new)) }
        }
        issues = i.filter(\.serious) + i.filter { !$0.serious }
    }
}
