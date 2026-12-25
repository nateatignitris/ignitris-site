import Foundation

// Reading a member list exported from a gym's system (Mindbody, ABC Fitness, Glofox or a spreadsheet), as CSV
// or as an Excel workbook (see Spreadsheet.swift).
// Ignitris keeps only the columns it matched to one of its fields. Everything else in the file, such as
// card details or staff notes, is ignored and never stored.

public enum CSV {
    /// One field as it is written in a CSV file: in quotes, with quotes doubled, where it holds a comma, a quote or a
    /// line break.
    public static func quoted(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" || $0 == ";" || $0 == "\t" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Text for a cell, kept as text when a spreadsheet opens the file. Excel, Numbers and Google Sheets run a cell that
    /// starts with =, +, - or @ as a formula, wherever it came from, and turn a member number like 00417 into 417. Those
    /// get the mark spreadsheets themselves use for "this is text".
    public static func text(_ s: String) -> String {
        let start = s.unicodeScalars.first { !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.controlCharacters.contains($0) && $0 != "\u{FEFF}" && $0 != "\u{200B}" }
        let runs = start.map { "=+-@＝＋－＠".unicodeScalars.contains($0) } ?? false
        let first = s.unicodeScalars.first.map { CharacterSet.controlCharacters.contains($0) } ?? false
        let number = s.count > 1 && s.allSatisfy(\.isNumber) && (s.hasPrefix("0") || s.count > 11)
        return runs || first || number ? "'" + s : s
    }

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
        case .fullName: ["name", "fullname", "clientname", "membername", "customername", "contactname",
                         "clientfullname", "customerfullname", "memberfullname", "membernamelastfirst", "namelastfirst"]
        case .firstName: ["firstname", "first", "givenname", "fname", "forename", "clientfirstname", "customerfirstname", "memberfirstname", "membernamefirst", "clientfirst"]
        case .lastName: ["lastname", "last", "surname", "familyname", "lname", "clientlastname", "customerlastname", "memberlastname", "membernamelast", "clientlast"]
        case .email: ["email", "emailaddress", "mail"]
        case .phone: ["phone", "mobile", "mobilephone", "cellphone", "cell", "phonenumber", "mobilenumber", "homephone", "telephone",
                      "clientphone", "customerphone", "clientphonenumber", "customerphonenumber", "primaryphone"]
        case .club: ["location", "homelocation", "club", "homeclub", "site", "studio", "homestudio", "gym", "branch", "clubname", "homefacility", "locationname"]
        case .status: ["status", "membershipstatus", "memberstatus", "clientstatus", "agreementstatus", "contractstatus",
                       "currentstatus", "planstatus", "subscriptionstatus", "statusatconclusion", "mbrstatus"]
        case .plan: ["membership", "membershiptype", "membershipname", "membertype", "plan", "contract", "contractname", "pricingoption", "agreementtype", "agreementname", "package",
                     "planname", "currentpricingoption", "membershipplan", "membershipcontract", "subscription", "passtype"]
        case .joined: ["joined", "joinedon", "joineddate", "joindate", "datejoined", "membersince", "startedon", "startdate", "membershipstartdate", "contractstartdate", "signupdate",
                       "membersincedate", "clientsince", "clientsincedate", "customersince", "commenceddate", "commencedat",
                       "mbrbegindate", "membershipbegindate"]
        case .lastVisit: ["lastvisit", "lastvisitdate", "lastcheckin", "lastcheckindate", "lastattended", "lastclassdate", "lastattendance", "lastseen",
                          "lastattendancedate", "lastattdate", "mostrecentvisit", "lastvisited", "lastvisitdatetime"]
        case .ended: ["enddate", "ended", "endedon", "canceldate", "cancellationdate", "cancelled", "canceled", "cancelledon", "canceledon",
                      "terminationdate", "terminatedon", "expirationdate", "expirydate", "expires", "expiredon", "membershipenddate", "contractenddate",
                      "concludeddate", "concludedon", "finishat", "finishedat", "finishdate", "dropdate", "droppedon", "cancelatdate", "cancelat",
                      "membershipended", "membershipeffectiveend", "laststatuschange", "laststatuschangedate", "statuschangedate", "statusdate",
                      "mbrenddate"]
        case .memberID: ["id", "clientid", "memberid", "customerid", "membernumber", "memberno", "clientnumber", "customernumber", "accountnumber", "barcodeid", "barcode", "mindbodyid", "uniqueid",
                         "wallaclientid", "clientuserid", "ordinalidentifier", "clubreadymemberid",
                         // ABC's "Agreement #". A household can share one; a number only ever counts with the name.
                         "agreement", "agreementnumber", "agreementno", "agreementid"]
        }
    }

    /// Headings that mean this field only when no heading in `exact` is in the file: ClubReady's "Date Added" (the
    /// day the profile was made) beside its "Member Since", ABC's "Membership State" beside its "Member Status".
    var weak: [String] {
        switch self {
        case .fullName: ["client", "member", "customer"]
        case .status: ["active", "customerstatus", "membershipstate", "personalstatus"]
        case .joined: ["creationdate", "datecreated", "created", "createddate", "clientcreationdate", "createdatdate", "dateadded",
                       "datesigned", "begindate", "purchasedate"]
        // A booking can be one still to come; a check-in date is one visit of many.
        case .lastVisit: ["lastbooking", "lastbookingdate", "checkindate"]
        case .memberID: ["userid", "recordid"]
        default: []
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
    static let notAboutTheMember = ["suspen", "freeze", "frozen", "hold", "pause", "declin", "reason", "next", "renew",
                                    "dayssince", "type", "location", "upcoming", "initiated"]

    /// Headings for the day a membership last changed. That is the day it ended only for someone the file says has
    /// left (Mariana Tek's "Last Status Change"); for anyone else it is some other change.
    static let endedOnlyIfLeft: Set<String> = ["laststatuschange", "laststatuschangedate", "statuschangedate", "statusdate"]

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
    /// The file's status says they are on their way out though not gone: cancelling, sent to collections, or no
    /// longer on a membership. Nil when it doesn't, and in lists read before this was kept.
    public var leaving: Bool?

    public init(id: Int, name: String, email: String = "", phone: String = "", club: String = "", status: MemberStatus = .unknown,
                plan: String = "", joined: String? = nil, lastVisit: String? = nil, ended: String? = nil, number: String? = nil,
                leaving: Bool? = nil) {
        self.id = id; self.name = name; self.email = email; self.phone = phone; self.club = club; self.status = status
        self.plan = plan; self.joined = joined; self.lastVisit = lastVisit; self.ended = ended; self.number = number
        self.leaving = leaving
    }
}

/// A member file as read, ready to store: the members plus a record of how the file was read.
public struct MemberRead: Codable, Sendable {
    public var format = "ignitris-members-v1"
    public var file: String
    /// Local time of the read, "YYYY-MM-DDTHH:MM:SS".
    public var readAt: String
    /// The day the file was last saved on this Mac, "YYYY-MM-DD": the latest it can have been exported. The oldest
    /// of them for a list made from several files. Nil for lists read before this was kept.
    public var savedOn: String?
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

    /// Members still with the business: active or frozen. Someone the file doesn't mark as a member (a client with
    /// no membership, a prospect) is not one.
    public var staying: Int { count(.active) + count(.frozen) }

    /// "184 members", or "184 members and 96 former members" when the list has people who left in it: a list
    /// made for asking people back is partly people who are not members.
    /// The key in `columns` for further leaving columns that fill in for the chosen one.
    public static let endedAlso = "endedAlso"
    /// The key in `columns` for the last-visit column, when the file has no leaving dates and a former member's last
    /// visit is taken as the day they left.
    public static let endedFromVisit = "endedFromVisit"

    /// Rows that were further memberships of someone already counted.
    public var merged: Int { max(0, rows - skippedNoName - members.count) }
    /// The day this list's file stands for: the day it was saved, or the day it was read if that came first.
    public var day: String { min(String(readAt.prefix(10)), savedOn ?? "9999-12-31") }

    /// The newest visit in it.
    public var newestVisit: String? { members.compactMap(\.lastVisit).filter { $0 <= day }.max() }

    /// A file saved lately but with nothing newer than weeks ago in it, no visit, joining or cancellation, is an old
    /// export: it stands for the newest day in it. Taken for today's, it would say that nobody came back since.
    public var trueDay: String {
        // A handful of people may really have stayed away for a week.
        guard members.lazy.filter({ $0.lastVisit != nil }).prefix(25).count == 25, let v = members.lazy.flatMap({ [$0.lastVisit, $0.joined, $0.ended] }).compactMap({ $0 }).filter({ $0 <= day }).max(),
              let gap = DayNumber.between(v, day), gap > 7 else { return day }
        return v
    }

    /// Why this list can't follow `earlier`, if it can't. Each newer list decides who came back, and a list once
    /// settled can't be counted again, so a file that can't be newer, or can't tell who left, is turned away.
    public enum NotNewer: Equatable, Sendable {
        /// The file was saved before the day the earlier list stands for.
        case older(saved: String, earlier: String)
        /// The same people, with the same statuses and visits, as the earlier list.
        case same(earlier: String)
        /// The earlier list said who had left and this file doesn't: everyone in it would read as a member.
        case noStatus(heading: String)
        /// It is a week or more newer, and no visit in it is newer than the earlier list's newest, so it can't show who came back since.
        case nothingNew(visit: String)
    }

    public func notNewer(than earlier: MemberRead?) -> NotNewer? {
        guard let earlier else { return nil }
        if day < earlier.day { return .older(saved: day, earlier: earlier.day) }
        let said = [MemberField.status, .ended].compactMap { earlier.columns[$0.rawValue] }
        if let heading = said.first, columns[MemberField.status.rawValue] == nil, columns[MemberField.ended.rawValue] == nil {
            return .noStatus(heading: heading)
        }
        func who(_ r: MemberRead) -> [String] {
            r.members.map { [$0.name, $0.email, $0.phone, $0.club, $0.status.rawValue, $0.lastVisit ?? "", $0.number ?? ""].joined(separator: "|") }.sorted()
        }
        if !members.isEmpty, who(self) == who(earlier) { return .same(earlier: earlier.day) }
        if let mine = newestVisit, let theirs = earlier.newestVisit, mine <= theirs, (DayNumber.between(earlier.day, day) ?? 0) >= 7 { return .nothingNew(visit: mine) }
        return nil
    }

    public var countWords: String {
        let parts = [Format.plural(staying, "member", "members")]
            + (count(.ended) > 0 ? [Format.plural(count(.ended), "former member", "former members")] : [])
            + (count(.unknown) > 0 ? [Format.plural(count(.unknown), "other person", "other people")] : [])
        return parts.count == 1 ? parts[0] : parts.dropLast().joined(separator: ", ") + " and " + parts.last!
    }

    /// Members still with the business (active or frozen), by home location.
    public var byClub: [(club: String, count: Int)] {
        var c: [String: Int] = [:]
        for m in members where m.status == .active || m.status == .frozen { c[m.club.isEmpty ? "No location" : m.club, default: 0] += 1 }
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
        m.status == .active && (m.lastVisit.map { $0 <= cutoff } ?? false)
    }

    /// With no leaving dates in the file, a former member's last visit stands for the day they left (see
    /// `endedFromVisit`). The list stored before this one narrows that down: someone it showed as a member left
    /// after it was read, and someone it already showed as gone keeps the day given then, however often they have
    /// dropped in since.
    public func leavingDated(after earlier: MemberRead?) -> MemberRead {
        guard columns[Self.endedFromVisit] != nil, let earlier else { return self }
        // Someone the earlier list showed as a member left after it, on a day this list can't tell. They are taken
        // to have left on this list's day, the latest they can have, so nobody is asked back before their 30 days.
        let thisDay = String(readAt.prefix(10))
        var stayed = Set<String>(), gone: [String: String] = [:]
        for m in earlier.members {
            let keys = Identity.keys(m)
            if m.status == .active || m.status == .frozen { stayed.formUnion(keys) }
            else if m.status == .ended, let e = m.ended { for k in keys { gone[k] = min(gone[k] ?? e, e) } }
        }
        var out = self
        out.members = members.map { m in
            guard m.status == .ended else { return m }
            var m = m
            let keys = Identity.keys(m)
            if keys.contains(where: stayed.contains) { m.ended = thisDay }
            else if let e = keys.compactMap({ gone[$0] }).min() { m.ended = e }
            return m
        }
        return out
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
    /// For a list made from several files (see `combining`): what reading those files found, which reading the
    /// list made from them can't see again.
    public var carried: Carried?
    /// The day the file was last saved on this Mac (see `MemberRead.savedOn`), when the app knows it.
    public var savedOn: String?

    /// Rows read across the files a combined list was made from, with the rows skipped there for having no name and
    /// the dates there that couldn't be read.
    public struct Carried: Codable, Sendable, Equatable {
        public var rows: Int
        public var skippedNoName: Int
        public var unreadableDates: Int
        public init(rows: Int, skippedNoName: Int, unreadableDates: Int) {
            self.rows = rows; self.skippedNoName = skippedNoName; self.unreadableDates = unreadableDates
        }
    }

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

    /// "Total", "Grand total", "Total for Eastgate", "Subtotal", "Totals": a report's sum, not a person.
    static func isTotal(_ name: String) -> Bool {
        let s = name.lowercased().trimmingCharacters(in: .whitespaces)
        return ["total", "grand total", "subtotal", "sub-total", "sub total", "totals"].contains { s == $0 || s.hasPrefix($0 + " ") || s.hasPrefix($0 + ":") }
    }

    /// The location a label row names, for a row with one cell filled: "Club: 01234 Midtown" is Midtown.
    static func placeLabel(_ r: [String]) -> String? {
        let filled = r.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard filled.count == 1 else { return nil }
        let text = filled[0]
        guard let colon = text.firstIndex(of: ":") else { return nil }
        let label = normalize(String(text[..<colon]))
        guard ["club", "clubname", "homeclub", "location", "locationname", "site", "studio", "gym"].contains(label) else { return nil }
        let place = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        // ABC puts the club's number first.
        let words = place.split(separator: " ")
        let named = words.first.map { $0.allSatisfy(\.isNumber) } == true && words.count > 1 ? words.dropFirst().joined(separator: " ") : place
        return named.isEmpty ? nil : named
    }

    static func normalize(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    static func guess(_ headers: [String]) -> [MemberField: Int] {
        let keys = headers.map(normalize)
        var out: [MemberField: Int] = [:]
        var used = Set<Int>()
        for names in [\MemberField.exact, \MemberField.weak] {
            for f in MemberField.matchOrder where out[f] == nil {
                if let i = keys.indices.first(where: { !used.contains($0) && f[keyPath: names].contains(keys[$0]) }) { out[f] = i; used.insert(i) }
            }
        }
        for f in MemberField.matchOrder where out[f] == nil {
            if let i = keys.indices.first(where: { k in
                !used.contains(k) && f.partial.contains { keys[k].contains($0) }
                    && !(f.isDate && MemberField.notAboutTheMember.contains { keys[k].contains($0) })
                    // "Last Visit Location", "Upcoming Visit Location": where a visit was, not where they belong.
                    && !(f == .club && ["visit", "upcoming", "next", "type"].contains { keys[k].contains($0) })
                    // "Membership Duration (Days)", "Membership Price": about the membership, not which one it is.
                    && !(f == .plan && ["duration", "days", "count", "price", "amount", "paid", "visit"].contains { keys[k].contains($0) })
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
        // A date column is read day-first only if some value can't be month-first (like 25/12/2026). A file writes
        // all its dates one way, so one column that shows it decides for a column that can't (01/02/2025 beside
        // 30/09/2026), unless some column shows the other way.
        var dayFirst: [MemberField: Bool] = [:]
        for f in MemberField.allCases where f.isDate {
            guard let c = col(f) else { continue }
            dayFirst[f] = rows.contains { DateText.mustBeDayFirst($0[c]) }
        }
        let dateColumns = headers.indices.filter { c in
            mapping.contains { $0.key.isDate && $0.value == c } || MemberField.ended.exact.contains(Self.normalize(headers[c]))
        }
        let fileDayFirst = dateColumns.contains { c in rows.contains { DateText.mustBeDayFirst($0[c]) } }
            && !dateColumns.contains { c in rows.contains { DateText.mustBeMonthFirst($0[c]) } }
        if fileDayFirst { for f in dayFirst.keys { dayFirst[f] = true } }
        // Some systems keep a leaving date in more than one column, one for each way of leaving (Mindbody's
        // "Expired On" and "Terminated On"). Any other column named for leaving fills in where the chosen one is empty.
        let taken = Set(mapping.values)
        let moreEnds: [(column: Int, dayFirst: Bool)] = col(.ended) == nil ? [] : headers.indices.compactMap { c in
            guard !taken.contains(c), MemberField.ended.exact.contains(Self.normalize(headers[c])) else { return nil }
            return (c, fileDayFirst || rows.contains { DateText.mustBeDayFirst($0[c]) })
        }
        let today = DateText.iso(now, calendar: calendar)
        // A status-change day stands for leaving only where the file says the person has left; there it is the
        // day itself, so it comes before any expiry date (ABC's "Status Date" beside its "Expiration Date").
        let isWeak = { (c: Int) in MemberField.endedOnlyIfLeft.contains(Self.normalize(headers[c])) }
        let weakEnd = col(.ended).map(isWeak) ?? false
        let changeDay = ([col(.ended)].compactMap { $0 } + moreEnds.map(\.column)).first(where: isWeak)
        let changeDayFirst = changeDay.map { c in fileDayFirst || rows.contains { DateText.mustBeDayFirst($0[c]) } } ?? false
        // With no leaving column at all, someone the file says has left left when they last came in: the nearest day
        // the file has, and one that doesn't move once they've gone.
        let endFromVisit = col(.ended) == nil && col(.status) != nil && col(.lastVisit) != nil
        // ABC's "Member Name (last, first)", or a plain "Member Name" written "Smith, John A" (ABC, Mindbody,
        // Redpoint): turned round to be written as people say it.
        let lastFirst = col(.fullName).map { c in
            if Self.normalize(headers[c]).contains("lastfirst") { return true }
            let names = rows.lazy.map { $0[c].trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(200)
            let comma = names.filter { $0.filter { $0 == "," }.count == 1 }.count
            return names.count >= 3 && comma * 5 >= names.count * 4
        } ?? false
        // Another phone column fills in where the chosen one is empty (ClubReady's "Phone" beside "Cell Phone").
        let morePhones: [Int] = col(.phone) == nil ? [] : headers.indices.filter { c in
            !taken.contains(c) && { let k = Self.normalize(headers[c]); return MemberField.phone.exact.contains(k) || k.contains("phone") || k.contains("mobile") }()
        }
        // Some reports have no location column and put a label row above each location's members instead
        // (ABC's "Club: 01234 Midtown").
        var labelled = ""

        var members: [ImportedMember] = []
        members.reserveCapacity(rows.count)
        var noName = 0, badDates = 0
        for (i, r) in rows.enumerated() {
            if col(.club) == nil, let place = Self.placeLabel(r) { labelled = place; noName += 1; continue }
            var name = value(r, .fullName)
            if lastFirst, case let parts = name.split(separator: ",", omittingEmptySubsequences: true), parts.count == 2 {
                name = parts[1].trimmingCharacters(in: .whitespaces) + " " + parts[0].trimmingCharacters(in: .whitespaces)
            }
            if name.isEmpty {
                name = [value(r, .firstName), value(r, .lastName)].filter { !$0.isEmpty }.joined(separator: " ")
            }
            name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            // A totals row, or the headings again (reports printed a page at a time): not a person.
            guard !name.isEmpty, !Self.isTotal(name), !(col(.fullName).map { Self.normalize(name) == Self.normalize(headers[$0]) } ?? false),
                  !(col(.firstName).map { Self.normalize(value(r, .firstName)) == Self.normalize(headers[$0]) } ?? false) else { noName += 1; continue }

            func date(_ f: MemberField) -> String? {
                let raw = value(r, f)
                guard !raw.isEmpty, !DateText.isBlank(raw) else { return nil }
                if let d = DateText.day(raw, dayFirst: dayFirst[f] ?? false) { return d }
                badDates += 1
                return nil
            }
            let joined = date(.joined)
            // A "last visit" still to come is a booking, not a visit.
            let lastVisit = date(.lastVisit).flatMap { $0 <= today ? $0 : nil }
            var ended = date(.ended)
            var status = Self.status(value(r, .status))
            // An intro offer or a trial that ran out was never a membership to come back to.
            if status == .ended, ["intro", "trial"].contains(where: value(r, .plan).lowercased().contains) { status = .unknown }
            if weakEnd, status != .ended { ended = nil }
            if endFromVisit, status == .ended { ended = lastVisit }
            if status == .unknown, col(.status) == nil || value(r, .status).isEmpty {
                if let e = ended { status = e <= today ? .ended : .active }
                // With no status column, someone with no leaving date hasn't left: a list with no status is a list of members.
                else if col(.status) == nil { status = .active }
            }
            // The other leaving columns count only for someone the file itself says has left: elsewhere an
            // expiry date can be a term that renewed. Of the dates, the first that has passed, which stays the
            // same however much later the file is read.
            if status == .ended, !value(r, .status).isEmpty, let c = changeDay,
               let d = DateText.day(r[c].trimmingCharacters(in: .whitespacesAndNewlines), dayFirst: changeDayFirst) {
                ended = d
            } else if !moreEnds.isEmpty, status == .ended, !value(r, .status).isEmpty {
                var days = weakEnd ? [] : ended.map { [$0] } ?? []
                for m in moreEnds where !isWeak(m.column) {
                    let raw = r[m.column].trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !raw.isEmpty else { continue }
                    if let d = DateText.day(raw, dayFirst: m.dayFirst) { days.append(d) } else { badDates += 1 }
                }
                ended = days.filter { $0 <= today }.min() ?? days.min()
            }
            let phone = value(r, .phone).isEmpty
                ? morePhones.lazy.map { r[$0].trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? "" : value(r, .phone)
            members.append(ImportedMember(id: i + headerLine + 1, name: name, email: value(r, .email), phone: phone,
                                          club: col(.club) == nil ? labelled : value(r, .club), status: status, plan: value(r, .plan),
                                          joined: joined, lastVisit: lastVisit, ended: ended,
                                          number: value(r, .memberID).isEmpty ? nil : value(r, .memberID),
                                          leaving: status != .ended && Self.leaving(value(r, .status)) ? true : nil))
        }
        var columns: [String: String] = [:]
        for (f, c) in mapping where c < headers.count { columns[f.rawValue] = headers[c] }
        if endFromVisit, let c = col(.lastVisit) { columns[MemberRead.endedFromVisit] = headers[c] }
        // Kept apart from the leaving column's own heading, which the next import looks up as it is.
        if !moreEnds.isEmpty { columns[MemberRead.endedAlso] = moreEnds.map { headers[$0.column] }.joined(separator: " or ") }
        var out = MemberRead(file: fileName, readAt: DateText.isoTime(now, calendar: calendar), system: system, columns: columns,
                             rows: carried?.rows ?? rows.count, skippedNoName: noName + (carried?.skippedNoName ?? 0),
                             unreadableDates: badDates + (carried?.unreadableDates ?? 0), members: Self.onePerPerson(members))
        out.savedOn = savedOn
        return out
    }

    /// Some systems give a row for each membership, so one person can be on several rows: an old membership that
    /// ended and a new one that is current, or two at once. Rows that are plainly one person (the same name with the
    /// same member number, email or phone) become one member: a member if any of their memberships is
    /// current, with their first joining, their latest visit, and their latest leaving if all have ended.
    public static func onePerPerson(_ rows: [ImportedMember]) -> [ImportedMember] {
        // Rows joined through any key they share.
        var parent = Array(rows.indices)
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
        var owner: [String: Int] = [:], within = rows.indices.map { [$0] }
        let keysOf = rows.map(Identity.keys)
        /// Joins two rows and all that go with them, unless two of those are plainly different people: a row with one
        /// person's number and the other's address doesn't make them one.
        func join(_ i: Int, _ j: Int) {
            let a = root(i), b = root(j)
            guard a != b, !within[a].contains(where: { x in within[b].contains { Identity.apart(keysOf[x], keysOf[$0]) } }) else { return }
            parent[max(a, b)] = min(a, b)
            within[min(a, b)] += within[max(a, b)]
            within[max(a, b)] = []
        }
        // A parent and a child can have one name and one phone. With a number and an address of their own each they are
        // two people, and a row that could be either of them is left as it is.
        let split = Identity.shared(keysOf, oneList: true)
        for (i, m) in rows.enumerated() {
            // A number joins rows only with the same name: some systems give a whole household one account number.
            let number = m.number.map(Identity.fold).flatMap { $0.isEmpty ? nil : "#\($0)|~\(Identity.anyOrder(m.name))" }
            for k in keysOf[i].filter({ !$0.hasPrefix("#") && !split.contains($0) }) + (number.map { [$0] } ?? []) {
                if let j = owner[k] { join(i, j) } else { owner[k] = i }
            }
        }
        var groups: [Int: [Int]] = [:]
        for i in rows.indices { groups[root(i), default: []].append(i) }
        guard groups.count < rows.count else { return rows }
        // A row that says nothing of where they stand (a client list beside a list of memberships) doesn't outrank
        // one that says they left.
        let rank: [MemberStatus: Int] = [.active: 0, .frozen: 1, .ended: 2, .unknown: 3]
        return groups.keys.sorted().map { first in
            let all = groups[first]!.map { rows[$0] }
            guard all.count > 1 else { return all[0] }
            // The membership that says where they stand now: current before frozen before ended before unknown,
            // and of those, the latest to end.
            let lead = all.min { a, b in
                let ra = rank[a.status] ?? 3, rb = rank[b.status] ?? 3
                return ra != rb ? ra < rb : (a.ended ?? "") > (b.ended ?? "")
            }!
            var m = lead
            m.id = all[0].id
            m.name = all[0].name
            if m.email.trimmed.isEmpty { m.email = all.first { !$0.email.trimmed.isEmpty }?.email ?? "" }
            if m.phone.trimmed.isEmpty { m.phone = all.first { !$0.phone.trimmed.isEmpty }?.phone ?? "" }
            if m.number == nil { m.number = all.first { $0.number != nil }?.number }
            if m.club.trimmed.isEmpty { m.club = all.first { !$0.club.trimmed.isEmpty }?.club ?? "" }
            if m.plan.trimmed.isEmpty { m.plan = all.first { !$0.plan.trimmed.isEmpty }?.plan ?? "" }
            m.joined = all.compactMap(\.joined).min()
            m.lastVisit = all.compactMap(\.lastVisit).max()
            m.ended = m.status == .ended ? all.compactMap(\.ended).max() : lead.ended
            return m
        }
    }

    /// Several files from one system, made into one: many systems keep last visits in a list of people and leaving
    /// days in a list of memberships. Each file is read with the columns Ignitris finds in it, and the people in all
    /// of them are written out as one plain table, which is read like any other file. Rows that are plainly one
    /// person then become one member, standing as the files together say.
    ///
    /// A file with no location column (Rock Gym Pro's, run at each location) takes its location from its own name,
    /// where that names one of the gym's `locations` and no other.
    public static func combining(_ files: [(name: String, data: Data)], locations: [String] = [], now: Date,
                                 calendar: Calendar = WallClock.localCalendar) throws -> (table: MemberTable, data: Data) {
        guard files.count > 1 else { throw ImportError("Choose two or more files to read together.") }
        var tables: [MemberTable] = [], reads: [MemberRead] = []
        for f in files {
            let t = try MemberTable(fileName: f.name, data: f.data)
            let mapping = t.guessMapping()
            guard [MemberField.fullName, .firstName, .lastName].contains(where: { mapping[$0] != nil }) else {
                throw ImportError("Ignitris couldn’t find your members’ names in \(f.name). Check it is a list of people or memberships, with a heading on each column.")
            }
            tables.append(t)
            reads.append(t.read(mapping: mapping, system: "", now: now, calendar: calendar))
        }
        // Two files with the same headings are the same report: run for each location, or for active and for
        // inactive members. Mostly the same people in both means the same list exported twice, where the older
        // one would undo the newer.
        // People are known by email or phone with their name, as the next list will know them; by name alone only
        // where a row has neither. Names alone would match strangers: a group's locations share plenty of common
        // names. Member numbers are left out, since each location can number its people from the same start.
        let people = reads.map { r in r.members.map { m -> Set<String> in
            let k = Set(Identity.keys(m).filter { !$0.hasPrefix("#") })
            return k.isEmpty ? ["n:" + Identity.anyOrder(m.name)] : k
        } }
        for i in reads.indices { for j in reads.indices where j > i && tables[i].headers == tables[j].headers {
            let (few, many) = people[i].count <= people[j].count ? (people[i], people[j]) : (people[j], people[i])
            let known = many.reduce(into: Set<String>()) { $0.formUnion($1) }
            if !few.isEmpty, few.filter({ !$0.isDisjoint(with: known) }).count * 2 > few.count {
                throw ImportError("\(files[i].name) and \(files[j].name) look like the same list exported twice. Choose only the newest one.")
            }
        } }
        // Member numbers are only one person's within one system. The same report from separate locations can be
        // separate systems, where 5001 at one is someone else at another: where two such files give one number to
        // different people, neither file's numbers are kept. The same report run for active and for inactive
        // members (ClubReady's) is one system, and its numbers stay. And a number given to two people in different
        // files can't say who either is.
        var sameReport = Set<Int>()
        let numbered = reads.map { r in
            Dictionary(r.members.compactMap { m in m.number.map(Identity.fold).flatMap { $0.isEmpty ? nil : ($0, Identity.anyOrder(m.name)) } },
                       uniquingKeysWith: { a, _ in a })
        }
        for i in reads.indices { for j in reads.indices where j > i && tables[i].headers == tables[j].headers {
            if numbered[i].contains(where: { pair in numbered[j][pair.key].map { $0 != pair.value } ?? false }) { sameReport.formUnion([i, j]) }
        } }
        // A list of people and a list of memberships can each have a number of its own kind: Ana is client 12 in one and
        // membership 9071 in the other. Where the people in both mostly have two numbers, only the fuller file's stay.
        for i in reads.indices { for j in reads.indices where j > i && tables[i].headers != tables[j].headers {
            var number: [String: String] = [:], same = 0, other = 0
            for m in reads[i].members { if let n = m.number.map(Identity.fold), !n.isEmpty { for k in Identity.keys(m) where !k.hasPrefix("#") { number[k] = n } } }
            for m in reads[j].members {
                guard let n = m.number.map(Identity.fold), !n.isEmpty, let o = Identity.keys(m).lazy.compactMap({ number[$0] }).first else { continue }
                if n == o { same += 1 } else { other += 1 }
            }
            guard other > same else { continue }
            let emails = [i, j].map { f in reads[f].members.count { !$0.email.trimmed.isEmpty } }
            sameReport.insert(emails[1] > emails[0] ? i : j)
        } }
        var namesOf: [String: Set<String>] = [:]
        for (i, r) in reads.enumerated() where !sameReport.contains(i) {
            for m in r.members { if let n = m.number.map(Identity.fold), !n.isEmpty { namesOf[n, default: []].insert(Identity.anyOrder(m.name)) } }
        }
        func number(_ m: ImportedMember, file i: Int) -> String {
            guard !sameReport.contains(i), let n = m.number, namesOf[Identity.fold(n)]?.count == 1 else { return "" }
            return n
        }

        let words: [MemberStatus: String] = [.active: "Active", .frozen: "Frozen", .ended: "Ended", .unknown: "Unknown"]
        let hasStatus = { (r: MemberRead) in r.columns[MemberField.status.rawValue] != nil }
        let hasEnded = { (r: MemberRead) in r.columns[MemberField.ended.rawValue] != nil }
        // Where some file says who is a member, a file that doesn't (a list of check-ins, say) makes nobody one.
        let someSay = reads.contains { hasStatus($0) || hasEnded($0) }
        // With no leaving dates in any file, the combined list has none either, and is read as such a file is.
        let anyEnded = reads.contains(where: hasEnded)
        var out = [["Name", "Email", "Phone", "Location", "Status", "Membership", "Joined", "Last Visit"] + (anyEnded ? ["Ended"] : []) + ["Member ID"]]
        for (i, read) in reads.enumerated() {
            let place = read.columns[MemberField.club.rawValue] == nil ? location(named: files[i].name, among: locations) : nil
            for var m in read.members {
                if m.club.isEmpty, let place { m.club = place }
                // A status the file gave stands as it is; one taken from a leaving date is worked out again from the
                // date each time the list is read, so a leaving still to come counts once its day has passed.
                let status = hasStatus(read) ? words[m.status] ?? ""
                    : hasEnded(read) ? (m.ended == nil ? "Active" : "")
                    : someSay ? "" : "Active"
                out.append([m.name, m.email, m.phone, m.club, status, m.plan, m.joined ?? "", m.lastVisit ?? ""]
                           + (anyEnded ? [m.ended ?? ""] : []) + [number(m, file: i)])
            }
        }
        let text = out.map { $0.map(CSV.quoted).joined(separator: ",") }.joined(separator: "\n") + "\n"
        let data = Data(text.utf8)
        var table = try MemberTable(fileName: files.map(\.name).joined(separator: " + "), data: data)
        table.carried = Carried(rows: reads.reduce(0) { $0 + $1.rows }, skippedNoName: reads.reduce(0) { $0 + $1.skippedNoName },
                                unreadableDates: reads.reduce(0) { $0 + $1.unreadableDates })
        return (table, data)
    }

    /// The one location a file's name points to: the location whose own words (those not shared by every location,
    /// like the gym's name) appear most in the file name. "Contacts - Denver.csv" is Denver RiNo among Movement
    /// Boulder and Movement Denver RiNo. Nil when no location's words are there, or two match equally.
    public static func location(named fileName: String, among locations: [String]) -> String? {
        func words(_ s: String) -> Set<String> {
            Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 1 })
        }
        let file = words((fileName as NSString).deletingPathExtension)
        let each = locations.map(words)
        let shared = locations.count > 1 ? each.dropFirst().reduce(each.first ?? []) { $0.intersection($1) } : []
        let scored = locations.indices.map { (i: $0, score: each[$0].subtracting(shared).intersection(file).count) }
        guard let best = scored.max(by: { $0.score < $1.score }), best.score > 0,
              scored.filter({ $0.score == best.score }).count == 1 else { return nil }
        return locations[best.i]
    }

    /// A status that is not "left" yet says the person is on their way out: "Pending Cancel", "Set to cancel",
    /// "Expiring", "Terminated - Collections", "Non-Member". Such a person has not stayed.
    public static func leaving(_ raw: String) -> Bool {
        let s = raw.lowercased()
        // Word by word, so "Pending" (bought, not started) is not "ending".
        let words = s.split(whereSeparator: { !$0.isLetter && $0 != "-" }).map(String.init)
        let starts = ["cancel", "terminat", "expir", "dropp", "ending", "leaving", "collection", "non-member", "nonmember",
                      "prospect", "guest", "trial", "intro"]
        return words.contains { w in starts.contains(where: w.hasPrefix) } || s.contains("non member") || s.contains("no member")
            || s.trimmed == "rfc"
    }

    public static func status(_ raw: String) -> MemberStatus {
        let s = raw.lowercased().replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, s != "unknown", s != "not sure" else { return .unknown }
        func has(_ words: [String]) -> Bool { words.contains(where: s.contains) }
        // Never a member, or not one now: a prospect, a lead, a guest, someone with no membership, or someone on
        // a trial or intro offer.
        if has(["non-member", "nonmember", "non member", "no member", "prospect", "lead", "guest", "trial", "intro"]) { return .unknown }
        // Sent to collections for an unpaid balance: not a member, and not someone to offer a discount to.
        if s.contains("collection") || s == "rfc" { return .unknown }
        // On hold, or about to be ("Pending Hold"): nobody to chase for not coming in.
        if has(["frozen", "freeze", "suspend", "pause"]) || s.contains("hold") && !s.contains("household") { return .frozen }
        // Bought and not started yet, or leaving but not gone yet: a member until the day comes.
        if has(["pending", "not started", "upcoming", "requested", "scheduled", "soon", "set to cancel",
                "canceling", "cancelling", "terminating", "expiring", "dropping"]) || s == "new" { return .active }
        if has(["inactive", "deactivat", "cancel", "terminat", "expire", "ended", "former", "lapsed", "left", "closed",
                "alumni", "ex-member", "exmember", "ex member", "past member", "previous member", "dropped", "concluded",
                "completed", "finished", "lost", "quit", "resigned", "churned"]) || s == "done" { return .ended }
        // Behind on payment is still a member.
        if has(["failure", "failed", "declined", "past due", "overdue", "billing issue", "unpaid", "delinquent"]) { return .active }
        // Zen Planner lets a gym rename its members: "Student", "Athlete".
        if has(["active", "activated", "current", "member", "paid", "good standing", "on-ramp", "onramp", "enrolled", "student", "athlete"])
            || ["ok", "yes", "true", "1"].contains(s) { return .active }
        if ["no", "false", "0"].contains(s) { return .ended }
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

    /// Like 12/25/2026: can't be day-first.
    static func mustBeMonthFirst(_ raw: String) -> Bool {
        let nums = numbers(datePart(raw))
        guard nums.count == 3, nums[0].count <= 2, let a = Int(nums[0]), let b = Int(nums[1]) else { return false }
        return a <= 12 && b > 12
    }

    /// What some exports write where there is no date: ABC's "-", "N/A", "None".
    static func isBlank(_ raw: String) -> Bool {
        ["-", "--", "—", "–", "n/a", "na", "none", "null", "never", "not set"].contains(raw.trimmingCharacters(in: .whitespaces).lowercased())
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
