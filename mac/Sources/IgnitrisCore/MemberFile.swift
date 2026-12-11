import Foundation

// Reading a member list exported from a gym's system (Mindbody, ABC Fitness, Glofox or a spreadsheet), as CSV
// or as an Excel workbook (see Spreadsheet.swift).
// Ignitris keeps only the columns it matched to one of its fields. Everything else in the file, such as
// card details or staff notes, is ignored and never stored.

public enum CSV {
    /// Turns file bytes into text: UTF-8 first, then UTF-16 with a byte-order mark, then the encodings Excel
    /// uses on Windows and older Macs.
    public static func text(from data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16) }
        if let s = String(data: data, encoding: .utf8) { return s }
        return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .macOSRoman)
    }

    /// Splits delimited text into rows of fields. Handles quoted fields holding commas, line breaks and doubled
    /// quotes, a byte-order mark, and any line ending. The delimiter (comma, semicolon or tab) is guessed from
    /// the first line. Blank lines are dropped.
    public static func parse(_ text: String) -> [[String]] {
        var s = Array(text.unicodeScalars)
        if s.first == "\u{FEFF}" { s.removeFirst() }
        let delimiter = guessDelimiter(s)
        var rows: [[String]] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var quoted = false
        var i = 0
        while i < s.count {
            let c = s[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < s.count, s[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false }
                } else {
                    field.append(c)
                }
            } else if c == "\"", field.isEmpty {
                quoted = true
            } else if c == delimiter {
                row.append(String(field)); field = .init()
            } else if c == "\n" || c == "\r" {
                if c == "\r", i + 1 < s.count, s[i + 1] == "\n" { i += 1 }
                row.append(String(field)); field = .init()
                rows.append(row); row = []
            } else {
                field.append(c)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(String(field)); rows.append(row) }
        return rows.filter { r in !r.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
    }

    private static func guessDelimiter(_ s: [Unicode.Scalar]) -> Unicode.Scalar {
        var counts: [Unicode.Scalar: Int] = [",": 0, ";": 0, "\t": 0]
        var quoted = false
        for c in s {
            if c == "\"" { quoted.toggle(); continue }
            if quoted { continue }
            if c == "\n" || c == "\r" { break }
            if counts[c] != nil { counts[c, default: 0] += 1 }
        }
        let best = counts.max { a, b in a.value < b.value || (a.value == b.value && a.key != ",") }
        return (best?.value ?? 0) > 0 ? best!.key : ","
    }
}

/// The fields Ignitris can read from a member file.
public enum MemberField: String, CaseIterable, Codable, Sendable, Identifiable {
    case fullName, firstName, lastName, email, phone, club, status, plan, joined, lastVisit, ended
    /// The member's own number in the gym's system. With it, a person is told apart for certain from one list to the next.
    case memberID

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .fullName: "Full name"
        case .firstName: "First name"
        case .lastName: "Last name"
        case .email: "Email"
        case .phone: "Phone"
        case .club: "Home location"
        case .status: "Status"
        case .plan: "Membership"
        case .joined: "Joined"
        case .lastVisit: "Last visit"
        case .ended: "Ended or cancelled"
        case .memberID: "Member number"
        }
    }

    public var isDate: Bool { self == .joined || self == .lastVisit || self == .ended }

    /// Column headings this field is known by, in lower case with spaces and punctuation removed.
    var exact: [String] {
        switch self {
        case .fullName: ["name", "fullname", "clientname", "membername", "customername", "client", "member", "contactname"]
        case .firstName: ["firstname", "first", "givenname", "fname", "forename"]
        case .lastName: ["lastname", "last", "surname", "familyname", "lname"]
        case .email: ["email", "emailaddress", "mail"]
        case .phone: ["phone", "mobile", "mobilephone", "cellphone", "cell", "phonenumber", "mobilenumber", "homephone", "telephone"]
        case .club: ["location", "homelocation", "club", "homeclub", "site", "studio", "homestudio", "gym", "branch"]
        case .status: ["status", "membershipstatus", "memberstatus", "clientstatus", "agreementstatus", "contractstatus", "active"]
        case .plan: ["membership", "membershiptype", "membershipname", "plan", "contract", "contractname", "pricingoption", "agreement", "package"]
        case .joined: ["joined", "joinedon", "joineddate", "joindate", "datejoined", "membersince", "startedon", "startdate", "membershipstartdate", "contractstartdate", "creationdate", "datecreated", "created", "signupdate"]
        case .lastVisit: ["lastvisit", "lastvisitdate", "lastcheckin", "lastcheckindate", "lastattended", "lastclassdate", "lastattendance", "lastseen"]
        case .ended: ["enddate", "ended", "endedon", "canceldate", "cancellationdate", "cancelled", "canceled", "cancelledon", "canceledon",
                      "terminationdate", "terminatedon", "expirationdate", "expirydate", "expires", "expiredon", "membershipenddate", "contractenddate"]
        case .memberID: ["id", "clientid", "memberid", "customerid", "membernumber", "memberno", "clientnumber", "customernumber", "accountnumber", "barcodeid", "barcode", "mindbodyid", "uniqueid", "userid"]
        }
    }

    /// Longer words that, found inside a heading, point to this field ("Last Visit (any location)").
    var partial: [String] {
        switch self {
        case .email: ["email"]
        case .phone: ["phone", "mobile"]
        case .club: ["location", "homeclub"]
        case .plan: ["membership", "contract"]
        case .joined: ["startdate", "joindate", "membersince"]
        case .lastVisit: ["lastvisit", "lastcheckin", "lastattend"]
        case .ended: ["enddate", "canceldate", "cancellation", "termination", "expir"]
        default: []
        }
    }

    /// Words in a heading that mean its dates are about something else: a freeze, a failed payment, the next charge,
    /// or the reason for a change ("Suspension Start Date", "Reason for Termination"). Such a heading is never taken
    /// for a member's join, last visit or leaving on a partial match.
    static let notAboutTheMember = ["suspen", "freeze", "frozen", "hold", "pause", "declin", "reason", "next", "renew"]

    /// The order fields are matched in: specific names first, so "Last Visit" isn't taken for "Last Name".
    static let matchOrder: [MemberField] = [.memberID, .firstName, .lastName, .fullName, .email, .phone, .lastVisit, .joined, .ended, .club, .plan, .status]
}

public enum MemberStatus: String, Codable, Sendable, CaseIterable {
    case active, frozen, ended, unknown

    public var label: String {
        switch self {
        case .active: "Active"
        case .frozen: "Frozen"
        case .ended: "Left"
        case .unknown: "Not sure"
        }
    }
}

/// One member as Ignitris keeps them. Dates are calendar days, "YYYY-MM-DD".
public struct ImportedMember: Codable, Sendable, Hashable, Identifiable {
    /// The row number in the file, counting the heading as row 1.
    public var id: Int
    public var name: String
    public var email: String
    public var phone: String
    public var club: String
    public var status: MemberStatus
    public var plan: String
    public var joined: String?
    public var lastVisit: String?
    public var ended: String?
    /// Their number in the gym's system, when the list has one. Lists read before this was kept have none.
    public var number: String?

    public init(id: Int, name: String, email: String = "", phone: String = "", club: String = "", status: MemberStatus = .unknown,
                plan: String = "", joined: String? = nil, lastVisit: String? = nil, ended: String? = nil, number: String? = nil) {
        self.id = id; self.name = name; self.email = email; self.phone = phone; self.club = club; self.status = status
        self.plan = plan; self.joined = joined; self.lastVisit = lastVisit; self.ended = ended; self.number = number
    }
}

/// A member file as read, ready to store: the members plus a record of how the file was read.
public struct MemberRead: Codable, Sendable {
    public var format = "ignitris-members-v1"
    public var file: String
    /// Local time of the read, "YYYY-MM-DDTHH:MM:SS".
    public var readAt: String
    public var system: String
    /// Ignitris field → the file's column heading.
    public var columns: [String: String]
    /// Data rows in the file, not counting the heading.
    public var rows: Int
    public var skippedNoName: Int
    public var unreadableDates: Int
    public var members: [ImportedMember]

    public init(file: String, readAt: String, system: String, columns: [String: String], rows: Int,
                skippedNoName: Int, unreadableDates: Int, members: [ImportedMember]) {
        self.file = file; self.readAt = readAt; self.system = system; self.columns = columns; self.rows = rows
        self.skippedNoName = skippedNoName; self.unreadableDates = unreadableDates; self.members = members
    }

    public func count(_ status: MemberStatus) -> Int { members.reduce(0) { $0 + ($1.status == status ? 1 : 0) } }

    /// People still with the business: active, frozen or not sure.
    public var staying: Int { members.count - count(.ended) }

    /// "184 members", or "184 members and 96 former members" when the list has people who left in it: a list
    /// made for asking people back is partly people who are not members.
    /// The key in `columns` for further leaving columns that fill in for the chosen one.
    public static let endedAlso = "endedAlso"

    /// Rows that were further memberships of someone already counted.
    public var merged: Int { max(0, rows - skippedNoName - members.count) }

    public var countWords: String {
        let left = count(.ended)
        let now = Format.plural(staying, "member", "members")
        return left > 0 ? "\(now) and \(Format.plural(left, "former member", "former members"))" : now
    }

    /// Members still with the business (active or frozen, or not sure), by home location.
    public var byClub: [(club: String, count: Int)] {
        var c: [String: Int] = [:]
        for m in members where m.status != .ended { c[m.club.isEmpty ? "No location" : m.club, default: 0] += 1 }
        return c.map { ($0.key, $0.value) }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.club < $1.club }
    }

    public var hasVisits: Bool { columns[MemberField.lastVisit.rawValue] != nil }
}

public extension MemberRead {
    /// The day `days` before `asOf`, as "YYYY-MM-DD".
    static func cutoff(_ asOf: Date, days: Int, calendar cal: Calendar = WallClock.localCalendar) -> String {
        return DateText.iso(cal.date(byAdding: .day, value: -days, to: asOf) ?? asOf, calendar: cal)
    }

    /// Still a member, but no visit in `days` days or more.
    static func isQuiet(_ m: ImportedMember, cutoff: String) -> Bool {
        (m.status == .active || m.status == .unknown) && (m.lastVisit.map { $0 <= cutoff } ?? false)
    }

    func quietCount(asOf: Date, days: Int = 14, calendar: Calendar = WallClock.localCalendar) -> Int {
        let c = Self.cutoff(asOf, days: days, calendar: calendar)
        return members.reduce(0) { $0 + (Self.isQuiet($1, cutoff: c) ? 1 : 0) }
    }

    /// Home locations in the list that aren't one of the gym's locations, with how many members each.
    func unknownClubs(_ locations: [String]) -> [(club: String, count: Int)] {
        let known = Set(locations.map { $0.lowercased() })
        var c: [String: Int] = [:]
        for m in members where !m.club.isEmpty && !known.contains(m.club.lowercased()) { c[m.club, default: 0] += 1 }
        return c.map { ($0.key, $0.value) }.sorted { $0.count > $1.count }
    }
}

public struct ImportError: Error, LocalizedError, Sendable {
    public let message: String
    public init(_ m: String) { message = m }
    public var errorDescription: String? { message }
}

/// A member file as found on disk: its headings and rows, before Ignitris decides what each column means.
public struct MemberTable: Sendable {
    public let fileName: String
    public let headers: [String]
    /// Data rows, each padded to the number of headings.
    public let rows: [[String]]
    /// Row number of the heading in the file (some exports put a title above it).
    public let headerLine: Int

    public init(fileName: String, data: Data) throws {
        guard !data.isEmpty else { throw ImportError("This file is empty.") }
        let all: [[String]]
        switch Spreadsheet.kind(data) {
        case .xlsx:
            all = try Spreadsheet.xlsxRows(data)
        case .oldExcel:
            throw ImportError("This is an older Excel file (.xls). Open it in Excel or Numbers, save it as .xlsx or CSV, then try again.")
        case .webPage, .text:
            guard let text = CSV.text(from: data) else {
                throw ImportError("Ignitris couldn’t read this file as text. Save it as CSV from your system or from Excel, then try again.")
            }
            all = Spreadsheet.kind(data) == .webPage ? Spreadsheet.webRows(text) : CSV.parse(text)
        }
        guard !all.isEmpty else { throw ImportError("This file has no rows.") }
        // Some exports put a report title or date range above the headings: use the first of the top ten
        // rows that looks like headings.
        var h = 0, bestScore = 0
        for (i, r) in all.prefix(10).enumerated() {
            let score = Self.guess(r).count
            if score > bestScore { bestScore = score; h = i }
            if score >= 3 { break }
        }
        let headers = all[h].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard headers.count >= 2 else {
            throw ImportError("This file has only one column. Save it as CSV (comma separated) and try again.")
        }
        let width = headers.count
        let body = all.dropFirst(h + 1).map { r in r.count >= width ? Array(r.prefix(width)) : r + Array(repeating: "", count: width - r.count) }
        guard !body.isEmpty else { throw ImportError("This file has headings but no members under them.") }
        self.fileName = fileName
        self.headers = headers
        self.rows = body
        self.headerLine = h + 1
    }

    /// The column Ignitris thinks holds each field.
    public func guessMapping() -> [MemberField: Int] { Self.guess(headers) }

    static func normalize(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    static func guess(_ headers: [String]) -> [MemberField: Int] {
        let keys = headers.map(normalize)
        var out: [MemberField: Int] = [:]
        var used = Set<Int>()
        for f in MemberField.matchOrder {
            if let i = keys.indices.first(where: { !used.contains($0) && f.exact.contains(keys[$0]) }) { out[f] = i; used.insert(i) }
        }
        for f in MemberField.matchOrder where out[f] == nil {
            if let i = keys.indices.first(where: { k in
                !used.contains(k) && f.partial.contains { keys[k].contains($0) }
                    && !(f.isDate && MemberField.notAboutTheMember.contains { keys[k].contains($0) })
            }) {
                out[f] = i; used.insert(i)
            }
        }
        // Full name is only needed when first and last name aren't both there.
        if out[.firstName] != nil, out[.lastName] != nil, let i = out[.fullName], !["name", "fullname", "clientname", "membername"].contains(keys[i]) {
            out[.fullName] = nil
        }
        return out
    }

    /// The first non-empty value in a column, to show next to its heading.
    public func example(_ column: Int) -> String {
        for r in rows.prefix(200) where column < r.count {
            let v = r[column].trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty { return v }
        }
        return ""
    }

    /// True when the mapping can name every member.
    public static func canName(_ mapping: [MemberField: Int]) -> Bool {
        mapping[.fullName] != nil || mapping[.firstName] != nil || mapping[.lastName] != nil
    }

    /// Reads every row with the given mapping. Rows with no name are skipped and counted; dates that can't be
    /// read are left empty and counted.
    public func read(mapping: [MemberField: Int], system: String, now: Date, calendar: Calendar = WallClock.localCalendar) -> MemberRead {
        func col(_ f: MemberField) -> Int? { mapping[f].flatMap { $0 < headers.count ? $0 : nil } }
        func value(_ r: [String], _ f: MemberField) -> String {
            guard let c = col(f) else { return "" }
            return r[c].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // A date column is read day-first only if some value can't be month-first (like 25/12/2026).
        var dayFirst: [MemberField: Bool] = [:]
        for f in MemberField.allCases where f.isDate {
            guard let c = col(f) else { continue }
            dayFirst[f] = rows.contains { DateText.mustBeDayFirst($0[c]) }
        }
        // Some systems keep a leaving date in more than one column, one for each way of leaving (Mindbody's
        // "Expired On" and "Terminated On"). Any other column named for leaving fills in where the chosen one is empty.
        let taken = Set(mapping.values)
        let moreEnds: [(column: Int, dayFirst: Bool)] = col(.ended) == nil ? [] : headers.indices.compactMap { c in
            guard !taken.contains(c), MemberField.ended.exact.contains(Self.normalize(headers[c])) else { return nil }
            return (c, rows.contains { DateText.mustBeDayFirst($0[c]) })
        }
        let today = DateText.iso(now, calendar: calendar)

        var members: [ImportedMember] = []
        members.reserveCapacity(rows.count)
        var noName = 0, badDates = 0
        for (i, r) in rows.enumerated() {
            var name = value(r, .fullName)
            if name.isEmpty {
                name = [value(r, .firstName), value(r, .lastName)].filter { !$0.isEmpty }.joined(separator: " ")
            }
            name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !name.isEmpty else { noName += 1; continue }

            func date(_ f: MemberField) -> String? {
                let raw = value(r, f)
                guard !raw.isEmpty else { return nil }
                if let d = DateText.day(raw, dayFirst: dayFirst[f] ?? false) { return d }
                badDates += 1
                return nil
            }
            let joined = date(.joined), lastVisit = date(.lastVisit)
            var ended = date(.ended)
            var status = Self.status(value(r, .status))
            if status == .unknown, col(.status) == nil || value(r, .status).isEmpty {
                if let e = ended { status = e <= today ? .ended : .active }
                // A list with no status and no end dates is a list of current members.
                else if col(.status) == nil, col(.ended) == nil { status = .active }
            }
            // The other leaving columns count only for someone the file itself says has left: elsewhere an
            // expiry date can be a term that renewed. Of the dates, the first that has passed, which stays the
            // same however much later the file is read.
            if !moreEnds.isEmpty, status == .ended, !value(r, .status).isEmpty {
                var days = ended.map { [$0] } ?? []
                for m in moreEnds {
                    let raw = r[m.column].trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !raw.isEmpty else { continue }
                    if let d = DateText.day(raw, dayFirst: m.dayFirst) { days.append(d) } else { badDates += 1 }
                }
                ended = days.filter { $0 <= today }.min() ?? days.min()
            }
            members.append(ImportedMember(id: i + headerLine + 1, name: name, email: value(r, .email), phone: value(r, .phone),
                                          club: value(r, .club), status: status, plan: value(r, .plan),
                                          joined: joined, lastVisit: lastVisit, ended: ended,
                                          number: value(r, .memberID).isEmpty ? nil : value(r, .memberID)))
        }
        var columns: [String: String] = [:]
        for (f, c) in mapping where c < headers.count { columns[f.rawValue] = headers[c] }
        // Kept apart from the leaving column's own heading, which the next import looks up as it is.
        if !moreEnds.isEmpty { columns[MemberRead.endedAlso] = moreEnds.map { headers[$0.column] }.joined(separator: " or ") }
        return MemberRead(file: fileName, readAt: DateText.isoTime(now, calendar: calendar), system: system, columns: columns,
                          rows: rows.count, skippedNoName: noName, unreadableDates: badDates, members: Self.onePerPerson(members))
    }

    /// Some systems give a row for each membership, so one person can be on several rows: an old membership that
    /// ended and a new one that is current, or two at once. Rows that are plainly one person (the same name with the
    /// same member number, email or phone) become one member: a member if any of their memberships is
    /// current, with their first joining, their latest visit, and their latest leaving if all have ended.
    public static func onePerPerson(_ rows: [ImportedMember]) -> [ImportedMember] {
        // Rows joined through any key they share.
        var parent = Array(rows.indices)
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
        var owner: [String: Int] = [:]
        for (i, m) in rows.enumerated() {
            // A number joins rows only with the same name: some systems give a whole household one account number.
            let number = m.number.map(Identity.fold).flatMap { $0.isEmpty ? nil : "#\($0)|~\(Identity.anyOrder(m.name))" }
            for k in Identity.keys(m).filter({ !$0.hasPrefix("#") }) + (number.map { [$0] } ?? []) {
                if let j = owner[k] { let a = root(i), b = root(j); if a != b { parent[max(a, b)] = min(a, b) } } else { owner[k] = i }
            }
        }
        var groups: [Int: [Int]] = [:]
        for i in rows.indices { groups[root(i), default: []].append(i) }
        guard groups.count < rows.count else { return rows }
        let rank: [MemberStatus: Int] = [.active: 0, .frozen: 1, .unknown: 2, .ended: 3]
        return groups.keys.sorted().map { first in
            let all = groups[first]!.map { rows[$0] }
            guard all.count > 1 else { return all[0] }
            // The membership that says where they stand now: current before frozen before unknown before ended,
            // and of those, the latest to end.
            let lead = all.min { a, b in
                let ra = rank[a.status] ?? 2, rb = rank[b.status] ?? 2
                return ra != rb ? ra < rb : (a.ended ?? "") > (b.ended ?? "")
            }!
            var m = lead
            m.id = all[0].id
            m.name = all[0].name
            if m.email.trimmed.isEmpty { m.email = all.first { !$0.email.trimmed.isEmpty }?.email ?? "" }
            if m.phone.trimmed.isEmpty { m.phone = all.first { !$0.phone.trimmed.isEmpty }?.phone ?? "" }
            if m.number == nil { m.number = all.first { $0.number != nil }?.number }
            m.joined = all.compactMap(\.joined).min()
            m.lastVisit = all.compactMap(\.lastVisit).max()
            m.ended = m.status == .ended ? all.compactMap(\.ended).max() : lead.ended
            return m
        }
    }

    static func status(_ raw: String) -> MemberStatus {
        let s = raw.lowercased()
        guard !s.isEmpty else { return .unknown }
        if ["frozen", "freeze", "suspend", "on hold", "hold", "paused"].contains(where: s.contains) { return .frozen }
        if ["inactive", "cancel", "terminat", "expired", "ended", "former", "lapsed", "left", "closed", "non-member", "nonmember"].contains(where: s.contains) { return .ended }
        if ["active", "current", "member", "paid", "ok", "good standing", "yes", "true"].contains(where: s.contains) || s == "1" { return .active }
        if s == "no" || s == "false" || s == "0" { return .ended }
        return .unknown
    }
}

/// Dates as gym systems write them: 12/3/2026, 2026-12-03, 3 Dec 2026, Dec 3, 2026 10:00 AM, and so on.
public enum DateText {
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// True for a date like 25/12/2026 that can only be read day first.
    static func mustBeDayFirst(_ raw: String) -> Bool {
        let nums = numbers(datePart(raw))
        guard nums.count == 3, nums[0].count <= 2, let a = Int(nums[0]), let b = Int(nums[1]) else { return false }
        return a > 12 && b <= 12
    }

    private static func datePart(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(s.split(whereSeparator: { $0 == " " || $0 == "T" }).first ?? Substring(s))
    }

    private static func numbers(_ s: String) -> [String] { s.split(whereSeparator: { !$0.isNumber }).map(String.init) }

    /// A calendar day, "YYYY-MM-DD", or nil if the text isn't a date.
    public static func day(_ raw: String, dayFirst: Bool = false) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let nums = numbers(datePart(s))
        if nums.count == 3, datePart(s).allSatisfy({ $0.isNumber || "/-.".contains($0) }) {
            guard let a = Int(nums[0]), let b = Int(nums[1]), var c = Int(nums[2]) else { return nil }
            if nums[0].count == 4 { return valid(a, b, c) }
            if nums[2].count == 2 { c += c < 70 ? 2000 : 1900 }
            guard nums[2].count == 4 || nums[2].count == 2 else { return nil }
            return dayFirst ? valid(c, b, a) : valid(c, a, b)
        }
        // Month names: "Dec 3, 2026", "3 December 2026", "Thursday, December 3, 2026 10:00 AM".
        let words = s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard let m = words.firstIndex(where: { w in w.count >= 3 && months.contains(String(w.prefix(3))) && w.allSatisfy(\.isLetter) }),
              let month = months.firstIndex(of: String(words[m].prefix(3))) else { return nil }
        let ints = words.filter { $0.allSatisfy(\.isNumber) }
        guard let year = ints.first(where: { $0.count == 4 }).flatMap({ Int($0) }),
              let day = ints.first(where: { $0.count <= 2 }).flatMap({ Int($0) }) else { return nil }
        return valid(year, month + 1, day)
    }

    private static func valid(_ y: Int, _ m: Int, _ d: Int) -> String? {
        guard (1900...2100).contains(y), (1...12).contains(m), d >= 1 else { return nil }
        let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1]
        guard d <= days else { return nil }
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    public static func iso(_ d: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func isoTime(_ d: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d)
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }
}
