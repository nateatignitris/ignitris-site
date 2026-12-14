import Foundation

// Member-list import from vendor exports (Mindbody, ABC Fitness, Glofox, etc.), CSV or Excel (see Spreadsheet.swift).
// Only mapped columns are retained. Unmapped data such as card details or staff notes is never persisted.

public enum CSV {
    /// RFC 4180 quoting; also quotes on ';' and tab so output survives any delimiter guess.
    public static func quoted(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" || $0 == ";" || $0 == "\t" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Decode order: UTF-16 by BOM, UTF-8, then CP1252 / MacRoman (Excel's legacy CSV encodings).
    public static func text(from data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16) }
        if let s = String(data: data, encoding: .utf8) { return s }
        return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .macOSRoman)
    }

    /// Quote-aware parser; strips BOM, accepts CR/LF/CRLF, drops blank rows. Delimiter is sniffed from line 1.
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

public enum MemberField: String, CaseIterable, Codable, Sendable, Identifiable {
    case fullName, firstName, lastName, email, phone, club, status, plan, joined, lastVisit, ended
    /// Vendor member ID; the only identity key that is stable across exports.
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

    /// Normalized headings (lower-case, alphanumerics only) that map to this field.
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
                         // ABC "Agreement #". Shared by households, so it is only an identity key together with name.
                         "agreement", "agreementnumber", "agreementno", "agreementid"]
        }
    }

    /// Fallback headings, used only when no `exact` match exists. E.g. ClubReady "Date Added" (profile creation)
    /// loses to "Member Since"; ABC "Membership State" loses to "Member Status".
    var weak: [String] {
        switch self {
        case .fullName: ["client", "member", "customer"]
        case .status: ["active", "customerstatus", "membershipstate", "personalstatus"]
        case .joined: ["creationdate", "datecreated", "created", "createddate", "clientcreationdate", "createdatdate", "dateadded",
                       "datesigned", "begindate", "purchasedate"]
        // Bookings can be in the future; a bare check-in date may be any visit, not the last.
        case .lastVisit: ["lastbooking", "lastbookingdate", "checkindate"]
        case .memberID: ["userid", "recordid"]
        default: []
        }
    }

    /// Substring matches, e.g. "Last Visit (any location)".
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

    /// Blocks partial matches on date headings about freezes, declines, renewals or reasons
    /// ("Suspension Start Date", "Reason for Termination").
    static let notAboutTheMember = ["suspen", "freeze", "frozen", "hold", "pause", "declin", "reason", "next", "renew",
                                    "dayssince", "type", "location", "upcoming", "initiated"]

    /// Status-change dates (e.g. Mariana Tek "Last Status Change") mean an end date only when the row's status is ended.
    static let endedOnlyIfLeft: Set<String> = ["laststatuschange", "laststatuschangedate", "statuschangedate", "statusdate"]

    /// Most specific first, so "Last Visit" isn't claimed by `.lastName`.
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

/// Persisted member row. Dates are "YYYY-MM-DD".
public struct ImportedMember: Codable, Sendable, Hashable, Identifiable {
    /// 1-based file row, header included.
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
    /// Vendor member ID. Nil in legacy reads.
    public var number: String?
    /// Status indicates pending exit (cancelling, collections, no current plan). Nil if not, or in legacy reads.
    public var leaving: Bool?

    public init(id: Int, name: String, email: String = "", phone: String = "", club: String = "", status: MemberStatus = .unknown,
                plan: String = "", joined: String? = nil, lastVisit: String? = nil, ended: String? = nil, number: String? = nil,
                leaving: Bool? = nil) {
        self.id = id; self.name = name; self.email = email; self.phone = phone; self.club = club; self.status = status
        self.plan = plan; self.joined = joined; self.lastVisit = lastVisit; self.ended = ended; self.number = number
        self.leaving = leaving
    }
}

/// Persisted import: members plus read provenance.
public struct MemberRead: Codable, Sendable {
    public var format = "ignitris-members-v1"
    public var file: String
    /// Local "YYYY-MM-DDTHH:MM:SS".
    public var readAt: String
    /// File mtime day, an upper bound on export date; min across files for multi-file reads. Nil in legacy reads.
    public var savedOn: String?
    public var system: String
    /// `MemberField.rawValue` -> source heading.
    public var columns: [String: String]
    /// Data rows, header excluded.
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

    /// Active + frozen. `.unknown` (prospects, plan-less clients) excluded.
    public var staying: Int { count(.active) + count(.frozen) }

    /// `columns` key for secondary end-date columns that backfill the primary.
    public static let endedAlso = "endedAlso"
    /// `columns` key set when last visit stands in for a missing end date on ended members.
    public static let endedFromVisit = "endedFromVisit"

    /// Extra membership rows folded into an existing person.
    public var merged: Int { max(0, rows - skippedNoName - members.count) }
    /// Effective list date: min(read day, saved day).
    public var day: String { min(String(readAt.prefix(10)), savedOn ?? "9999-12-31") }

    /// Rejection reasons for a follow-up list. Newer lists settle rounds irreversibly, so anything that can't be
    /// strictly newer or lacks status data is refused.
    public enum NotNewer: Equatable, Sendable {
        case older(saved: String, earlier: String)
        /// Identical membership state to `earlier`.
        case same(earlier: String)
        /// `earlier` had status/end columns and this file doesn't; everyone would read as active.
        case noStatus(heading: String)
    }

    public func notNewer(than earlier: MemberRead?) -> NotNewer? {
        guard let earlier else { return nil }
        if let saved = savedOn, saved < earlier.day { return .older(saved: saved, earlier: earlier.day) }
        let said = [MemberField.status, .ended].compactMap { earlier.columns[$0.rawValue] }
        if let heading = said.first, columns[MemberField.status.rawValue] == nil, columns[MemberField.ended.rawValue] == nil {
            return .noStatus(heading: heading)
        }
        func who(_ r: MemberRead) -> [String] {
            r.members.map { [$0.name, $0.email, $0.phone, $0.club, $0.status.rawValue, $0.lastVisit ?? "", $0.number ?? ""].joined(separator: "|") }.sorted()
        }
        if !members.isEmpty, who(self) == who(earlier) { return .same(earlier: earlier.day) }
        return nil
    }

    /// "184 members", or "184 members and 96 former members" when ended rows are present.
    public var countWords: String {
        let parts = [Format.plural(staying, "member", "members")]
            + (count(.ended) > 0 ? [Format.plural(count(.ended), "former member", "former members")] : [])
            + (count(.unknown) > 0 ? [Format.plural(count(.unknown), "other person", "other people")] : [])
        return parts.count == 1 ? parts[0] : parts.dropLast().joined(separator: ", ") + " and " + parts.last!
    }

    /// Active + frozen counts per club, descending.
    public var byClub: [(club: String, count: Int)] {
        var c: [String: Int] = [:]
        for m in members where m.status == .active || m.status == .frozen { c[m.club.isEmpty ? "No location" : m.club, default: 0] += 1 }
        return c.map { ($0.key, $0.value) }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.club < $1.club }
    }

    public var hasVisits: Bool { columns[MemberField.lastVisit.rawValue] != nil }
}

public extension MemberRead {
    /// `asOf` minus `days`, "YYYY-MM-DD".
    static func cutoff(_ asOf: Date, days: Int, calendar cal: Calendar = WallClock.localCalendar) -> String {
        return DateText.iso(cal.date(byAdding: .day, value: -days, to: asOf) ?? asOf, calendar: cal)
    }

    /// Active with last visit on or before `cutoff`.
    static func isQuiet(_ m: ImportedMember, cutoff: String) -> Bool {
        m.status == .active && (m.lastVisit.map { $0 <= cutoff } ?? false)
    }

    /// Refines visit-derived end dates (`endedFromVisit`) against the previous read: members who were active then
    /// left after it; members already ended keep their earlier date regardless of later drop-in visits.
    public func leavingDated(after earlier: MemberRead?) -> MemberRead {
        guard columns[Self.endedFromVisit] != nil, let earlier else { return self }
        // Exit falls somewhere between the two reads; use the latest possible day so the 30-day minimum is never
        // cut short.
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

    /// Clubs in the file that don't match a configured location, with counts.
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

/// Raw parsed table, pre-mapping.
public struct MemberTable: Sendable {
    public let fileName: String
    public let headers: [String]
    /// Padded/truncated to `headers.count`.
    public let rows: [[String]]
    /// 1-based header row; some exports put a title block above it.
    public let headerLine: Int
    /// Per-file read stats from `combining`, which the merged table can't recompute.
    public var carried: Carried?
    /// See `MemberRead.savedOn`.
    public var savedOn: String?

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
        // Skip report title / date-range rows: pick the best-scoring header candidate in the first 10 rows.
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

    public func guessMapping() -> [MemberField: Int] { Self.guess(headers) }

    /// Report summary rows: "Total", "Grand total", "Total for Eastgate", "Subtotal", "Totals".
    static func isTotal(_ name: String) -> Bool {
        let s = name.lowercased().trimmingCharacters(in: .whitespaces)
        return ["total", "grand total", "subtotal", "sub-total", "sub total", "totals"].contains { s == $0 || s.hasPrefix($0 + " ") || s.hasPrefix($0 + ":") }
    }

    /// Group-header row with a single filled cell: "Club: 01234 Midtown" -> "Midtown".
    static func placeLabel(_ r: [String]) -> String? {
        let filled = r.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard filled.count == 1 else { return nil }
        let text = filled[0]
        guard let colon = text.firstIndex(of: ":") else { return nil }
        let label = normalize(String(text[..<colon]))
        guard ["club", "clubname", "homeclub", "location", "locationname", "site", "studio", "gym"].contains(label) else { return nil }
        let place = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        // ABC prefixes the club number.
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
                    // "Last Visit Location", "Upcoming Visit Location" are not the home club.
                    && !(f == .club && ["visit", "upcoming", "next", "type"].contains { keys[k].contains($0) })
                    // "Membership Duration (Days)", "Membership Price" are attributes, not the plan name.
                    && !(f == .plan && ["duration", "days", "count", "price", "amount", "paid", "visit"].contains { keys[k].contains($0) })
            }) {
                out[f] = i; used.insert(i)
            }
        }
        // Drop a loosely matched full name when first and last are both mapped.
        if out[.firstName] != nil, out[.lastName] != nil, let i = out[.fullName], !["name", "fullname", "clientname", "membername"].contains(keys[i]) {
            out[.fullName] = nil
        }
        return out
    }

    /// First non-empty value in the first 200 rows, for the mapping preview.
    public func example(_ column: Int) -> String {
        for r in rows.prefix(200) where column < r.count {
            let v = r[column].trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty { return v }
        }
        return ""
    }

    public static func canName(_ mapping: [MemberField: Int]) -> Bool {
        mapping[.fullName] != nil || mapping[.firstName] != nil || mapping[.lastName] != nil
    }

    /// Applies the mapping. Nameless rows are skipped and unparseable dates nulled; both are counted.
    public func read(mapping: [MemberField: Int], system: String, now: Date, calendar: Calendar = WallClock.localCalendar) -> MemberRead {
        func col(_ f: MemberField) -> Int? { mapping[f].flatMap { $0 < headers.count ? $0 : nil } }
        func value(_ r: [String], _ f: MemberField) -> String {
            guard let c = col(f) else { return "" }
            return r[c].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Day-first only when a value is unambiguous (25/12/2026). Exports use one convention file-wide, so an
        // unambiguous column decides for ambiguous ones unless another column contradicts it.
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
        // Vendors may split end dates by exit type (Mindbody "Expired On" / "Terminated On"); unmapped end-date
        // columns backfill the mapped one.
        let taken = Set(mapping.values)
        let moreEnds: [(column: Int, dayFirst: Bool)] = col(.ended) == nil ? [] : headers.indices.compactMap { c in
            guard !taken.contains(c), MemberField.ended.exact.contains(Self.normalize(headers[c])) else { return nil }
            return (c, fileDayFirst || rows.contains { DateText.mustBeDayFirst($0[c]) })
        }
        let today = DateText.iso(now, calendar: calendar)
        // A status-change date is the exit date only for ended rows, and then it outranks any expiry date
        // (ABC "Status Date" vs "Expiration Date": expiry can be a term end that later renewed).
        let isWeak = { (c: Int) in MemberField.endedOnlyIfLeft.contains(Self.normalize(headers[c])) }
        let weakEnd = col(.ended).map(isWeak) ?? false
        let changeDay = ([col(.ended)].compactMap { $0 } + moreEnds.map(\.column)).first(where: isWeak)
        let changeDayFirst = changeDay.map { c in fileDayFirst || rows.contains { DateText.mustBeDayFirst($0[c]) } } ?? false
        // No end-date column: use last visit as the exit date for ended rows. It is the closest available proxy and
        // stable across later exports.
        let endFromVisit = col(.ended) == nil && col(.status) != nil && col(.lastVisit) != nil
        // "Last, First" names: ABC "Member Name (last, first)", or >=80% single-comma values (ABC, Mindbody, Redpoint).
        let lastFirst = col(.fullName).map { c in
            if Self.normalize(headers[c]).contains("lastfirst") { return true }
            let names = rows.lazy.map { $0[c].trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(200)
            let comma = names.filter { $0.filter { $0 == "," }.count == 1 }.count
            return names.count >= 3 && comma * 5 >= names.count * 4
        } ?? false
        // Secondary phone columns backfill (ClubReady "Phone" beside "Cell Phone").
        let morePhones: [Int] = col(.phone) == nil ? [] : headers.indices.filter { c in
            !taken.contains(c) && { let k = Self.normalize(headers[c]); return MemberField.phone.exact.contains(k) || k.contains("phone") || k.contains("mobile") }()
        }
        // Grouped reports with no club column use label rows instead (ABC "Club: 01234 Midtown").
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
            // Skip totals rows and repeated headers from paginated reports.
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
            // Future "last visit" values are bookings.
            let lastVisit = date(.lastVisit).flatMap { $0 <= today ? $0 : nil }
            var ended = date(.ended)
            var status = Self.status(value(r, .status))
            // Expired intro/trial passes were never memberships.
            if status == .ended, ["intro", "trial"].contains(where: value(r, .plan).lowercased().contains) { status = .unknown }
            if weakEnd, status != .ended { ended = nil }
            if endFromVisit, status == .ended { ended = lastVisit }
            if status == .unknown, col(.status) == nil || value(r, .status).isEmpty {
                if let e = ended { status = e <= today ? .ended : .active }
                // No status column and no end date: treat as active.
                else if col(.status) == nil { status = .active }
            }
            // Secondary end dates apply only to explicitly ended rows (expiry may be a renewed term). Take the
            // earliest past date, which is stable across later reads.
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
        // Separate key: the next import matches `columns[ended]` verbatim, so don't concatenate into it.
        if !moreEnds.isEmpty { columns[MemberRead.endedAlso] = moreEnds.map { headers[$0.column] }.joined(separator: " or ") }
        var out = MemberRead(file: fileName, readAt: DateText.isoTime(now, calendar: calendar), system: system, columns: columns,
                             rows: carried?.rows ?? rows.count, skippedNoName: noName + (carried?.skippedNoName ?? 0),
                             unreadableDates: badDates + (carried?.unreadableDates ?? 0), members: Self.onePerPerson(members))
        out.savedOn = savedOn
        return out
    }

    /// Collapses per-membership rows into one person (union-find over identity keys). Status from the most current
    /// membership; earliest join, latest visit, latest end if all ended.
    public static func onePerPerson(_ rows: [ImportedMember]) -> [ImportedMember] {
        // Union-find with path halving.
        var parent = Array(rows.indices)
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
        var owner: [String: Int] = [:]
        for (i, m) in rows.enumerated() {
            // Member numbers key with the name; some vendors give a household one account number.
            let number = m.number.map(Identity.fold).flatMap { $0.isEmpty ? nil : "#\($0)|~\(Identity.anyOrder(m.name))" }
            for k in Identity.keys(m).filter({ !$0.hasPrefix("#") }) + (number.map { [$0] } ?? []) {
                if let j = owner[k] { let a = root(i), b = root(j); if a != b { parent[max(a, b)] = min(a, b) } } else { owner[k] = i }
            }
        }
        var groups: [Int: [Int]] = [:]
        for i in rows.indices { groups[root(i), default: []].append(i) }
        guard groups.count < rows.count else { return rows }
        // `.unknown` (e.g. a client list merged with memberships) must not outrank `.ended`.
        let rank: [MemberStatus: Int] = [.active: 0, .frozen: 1, .ended: 2, .unknown: 3]
        return groups.keys.sorted().map { first in
            let all = groups[first]!.map { rows[$0] }
            guard all.count > 1 else { return all[0] }
            // Lead row: lowest rank, ties broken by latest end date.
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

    /// Merges a multi-file export (e.g. people with last visits + memberships with end dates). Each file is
    /// auto-mapped, re-emitted as a normalized CSV, and re-read so `onePerPerson` dedupes across files.
    ///
    /// Files without a club column (Rock Gym Pro, exported per location) infer it from the file name.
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
        // Identical headers means the same report run per location or per status. >50% overlap means a duplicate
        // export, where the older copy would undo the newer. Overlap uses email/phone+name keys (name only as a
        // last resort, since common names collide across locations) and ignores member numbers, which can restart
        // per location.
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
        // Member numbers are only unique within one system instance. Same-header files that map one number to
        // different names are separate instances, so both lose their numbers. Same-instance splits (ClubReady
        // active/inactive) keep them. Any number mapped to two names across files is dropped.
        var sameReport = Set<Int>()
        let numbered = reads.map { r in
            Dictionary(r.members.compactMap { m in m.number.map(Identity.fold).flatMap { $0.isEmpty ? nil : ($0, Identity.anyOrder(m.name)) } },
                       uniquingKeysWith: { a, _ in a })
        }
        for i in reads.indices { for j in reads.indices where j > i && tables[i].headers == tables[j].headers {
            if numbered[i].contains(where: { pair in numbered[j][pair.key].map { $0 != pair.value } ?? false }) { sameReport.formUnion([i, j]) }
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
        // If any file carries status, status-less files (e.g. check-in logs) don't assert membership.
        let someSay = reads.contains { hasStatus($0) || hasEnded($0) }
        // Omit the Ended column entirely when no file has one, so `endFromVisit` still applies.
        let anyEnded = reads.contains(where: hasEnded)
        var out = [["Name", "Email", "Phone", "Location", "Status", "Membership", "Joined", "Last Visit"] + (anyEnded ? ["Ended"] : []) + ["Member ID"]]
        for (i, read) in reads.enumerated() {
            let place = read.columns[MemberField.club.rawValue] == nil ? location(named: files[i].name, among: locations) : nil
            for var m in read.members {
                if m.club.isEmpty, let place { m.club = place }
                // Explicit status passes through. Date-derived status is left blank so it is recomputed on each read
                // and future end dates take effect once they pass.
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

    /// Best-matching location by distinctive tokens (those not common to all names). "Contacts - Denver.csv" ->
    /// "Movement Denver RiNo" among {"Movement Boulder", "Movement Denver RiNo"}. Nil on no match or a tie.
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

    /// Pre-exit statuses that don't count as retained: "Pending Cancel", "Set to cancel", "Expiring",
    /// "Terminated - Collections", "Non-Member".
    public static func leaving(_ raw: String) -> Bool {
        let s = raw.lowercased()
        // Tokenize so "Pending" doesn't match "ending".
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
        // Non-members: prospects, leads, guests, trial/intro.
        if has(["non-member", "nonmember", "non member", "no member", "prospect", "lead", "guest", "trial", "intro"]) { return .unknown }
        // Collections: never target with a discount.
        if s.contains("collection") || s == "rfc" { return .unknown }
        // Frozen, including "Pending Hold". Guard "household".
        if has(["frozen", "freeze", "suspend", "pause"]) || s.contains("hold") && !s.contains("household") { return .frozen }
        // Not yet started, or cancelling but not yet ended: still active. Must precede the `.ended` check.
        if has(["pending", "not started", "upcoming", "requested", "scheduled", "soon", "set to cancel",
                "canceling", "cancelling", "terminating", "expiring", "dropping"]) || s == "new" { return .active }
        if has(["inactive", "deactivat", "cancel", "terminat", "expire", "ended", "former", "lapsed", "left", "closed",
                "alumni", "ex-member", "exmember", "ex member", "past member", "previous member", "dropped", "concluded",
                "completed", "finished", "lost", "quit", "resigned", "churned"]) || s == "done" { return .ended }
        // Payment failures are still members.
        if has(["failure", "failed", "declined", "past due", "overdue", "billing issue", "unpaid", "delinquent"]) { return .active }
        // Zen Planner allows custom member labels such as "Student", "Athlete".
        if has(["active", "activated", "current", "member", "paid", "good standing", "on-ramp", "onramp", "enrolled", "student", "athlete"])
            || ["ok", "yes", "true", "1"].contains(s) { return .active }
        if ["no", "false", "0"].contains(s) { return .ended }
        return .unknown
    }
}

/// Lenient date parsing for vendor exports: 12/3/2026, 2026-12-03, 3 Dec 2026, "Dec 3, 2026 10:00 AM", etc.
public enum DateText {
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// e.g. 25/12/2026.
    static func mustBeDayFirst(_ raw: String) -> Bool {
        let nums = numbers(datePart(raw))
        guard nums.count == 3, nums[0].count <= 2, let a = Int(nums[0]), let b = Int(nums[1]) else { return false }
        return a > 12 && b <= 12
    }

    /// e.g. 12/25/2026.
    static func mustBeMonthFirst(_ raw: String) -> Bool {
        let nums = numbers(datePart(raw))
        guard nums.count == 3, nums[0].count <= 2, let a = Int(nums[0]), let b = Int(nums[1]) else { return false }
        return a <= 12 && b > 12
    }

    /// Null placeholders: ABC "-", "N/A", "None", etc.
    static func isBlank(_ raw: String) -> Bool {
        ["-", "--", "—", "–", "n/a", "na", "none", "null", "never", "not set"].contains(raw.trimmingCharacters(in: .whitespaces).lowercased())
    }

    private static func datePart(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(s.split(whereSeparator: { $0 == " " || $0 == "T" }).first ?? Substring(s))
    }

    private static func numbers(_ s: String) -> [String] { s.split(whereSeparator: { !$0.isNumber }).map(String.init) }

    /// "YYYY-MM-DD" or nil. Two-digit years pivot at 70.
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
        // Named months: "Dec 3, 2026", "3 December 2026", "Thursday, December 3, 2026 10:00 AM".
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
