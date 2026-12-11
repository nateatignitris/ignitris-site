import Foundation
import Compression

// Member lists that come out of a gym's system as a spreadsheet rather than CSV: an Excel workbook (.xlsx),
// or the web page some systems save with an Excel name. Either way the first sheet is read as rows of text,
// as a CSV file would be, and goes through the same checks. Dates Excel stores as numbers come out as
// "YYYY-MM-DD".

public enum Spreadsheet {
    /// What the bytes of a file are.
    public enum Kind: Equatable { case xlsx, oldExcel, webPage, text }

    public static func kind(_ data: Data) -> Kind {
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) { return .xlsx }
        if data.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) { return .oldExcel }
        let head = String(decoding: data.prefix(2048), as: UTF8.self).lowercased()
        if head.contains("<table") || head.contains("<html") { return .webPage }
        // Mindbody's "Excel" files are web pages with no <html>, and can carry a long style block before the first
        // table. A file that opens with a tag and has a table further on is one too; a list of members never opens
        // with a tag.
        let opening = head.drop { $0.isWhitespace || $0 == "\u{FEFF}" }
        if opening.hasPrefix("<"), String(decoding: data.prefix(262_144), as: UTF8.self).lowercased().contains("<table") { return .webPage }
        return .text
    }

    // MARK: Excel workbooks

    /// The rows of the first sheet. Rows with nothing in them are left out, as blank lines are in CSV.
    public static func xlsxRows(_ data: Data) throws -> [[String]] {
        let zip = try Zip(data)
        if zip.names.contains(where: { $0.hasSuffix(".iwa") }) {
            throw ImportError("This is a Numbers file. In Numbers, choose File > Export To > CSV or Excel, then try again.")
        }
        guard let sheetPath = firstSheet(zip) else {
            throw ImportError("Ignitris couldn’t find a sheet in this workbook. Save it as CSV and try again.")
        }
        // A part that is there but can't be read whole means a damaged file: better no list than half of one.
        let damaged = ImportError("This workbook seems to be damaged, so Ignitris didn’t read it. Export it again, or save it as CSV, and try again.")
        func part<T>(_ name: String, _ read: (Data) -> T?) throws -> T? {
            guard zip.has(name) else { return nil }
            guard let data = zip.file(name), let out = read(data) else { throw damaged }
            return out
        }
        guard let sheet = zip.file(sheetPath) else { throw damaged }
        let strings = try part("xl/sharedStrings.xml", SharedStrings.read) ?? []
        let styles = try part("xl/styles.xml", Styles.read) ?? Styles()
        let base1904 = zip.file("xl/workbook.xml").map { String(decoding: $0, as: UTF8.self).range(of: #"date1904="(1|true)""#, options: .regularExpression) != nil } ?? false
        guard let rows = SheetReader.read(sheet, strings: strings, dateStyles: styles.dateStyles, base1904: base1904) else { throw damaged }
        return rows
    }

    /// The first sheet's path, through the workbook's own list of sheets.
    private static func firstSheet(_ zip: Zip) -> String? {
        if let wb = zip.file("xl/workbook.xml"), let rels = zip.file("xl/_rels/workbook.xml.rels") {
            let w = String(decoding: wb, as: UTF8.self), r = String(decoding: rels, as: UTF8.self)
            if let sheet = w.range(of: #"<sheet [^>]*>"#, options: .regularExpression).map({ String(w[$0]) }),
               let id = attribute(sheet, "r:id"),
               let rel = r.range(of: #"<Relationship [^>]*Id="\#(NSRegularExpression.escapedPattern(for: id))"[^>]*>"#, options: .regularExpression).map({ String(r[$0]) }),
               let target = attribute(rel, "Target") {
                let path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
                if zip.has(path) { return path }
            }
        }
        return zip.names.filter { $0.hasPrefix("xl/worksheets/") && $0.hasSuffix(".xml") }.sorted { a, b in
            a.count != b.count ? a.count < b.count : a < b
        }.first
    }

    private static func attribute(_ tag: String, _ name: String) -> String? {
        guard let r = tag.range(of: #"\#(name)="([^"]*)""#, options: .regularExpression) else { return nil }
        let s = tag[r]
        return String(s.dropFirst(name.count + 2).dropLast())
    }

    /// Days since 1899-12-30 (or 1904-01-01) as "YYYY-MM-DD"; nil for anything that isn't a sensible day.
    public static func day(serial: Double, base1904: Bool) -> String? {
        guard serial.isFinite, serial >= 1, serial < 2_958_466 else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let start = base1904 ? DateComponents(year: 1904, month: 1, day: 1) : DateComponents(year: 1899, month: 12, day: 30)
        guard let origin = cal.date(from: start), let d = cal.date(byAdding: .day, value: Int(serial.rounded(.down)), to: origin) else { return nil }
        let c = cal.dateComponents([.year, .month, .day], from: d)
        guard let y = c.year, let m = c.month, let dd = c.day else { return nil }
        return String(format: "%04d-%02d-%02d", y, m, dd)
    }

    /// True for a number format that shows a day: Excel's own date formats, or a custom one with days or years.
    public static func isDateFormat(id: Int, code: String?) -> Bool {
        if (14...22).contains(id) || (27...36).contains(id) || (50...58).contains(id) { return true }
        guard var c = code?.lowercased() else { return false }
        // Quoted text, [colours and locales] and escaped characters say nothing about what the number is.
        c = c.replacingOccurrences(of: #""[^"]*""#, with: "", options: .regularExpression)
        c = c.replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
        c = c.replacingOccurrences(of: #"\\."#, with: "", options: .regularExpression)
        return c.contains("d") || c.contains("y")
    }

    // MARK: Web pages saved as .xls

    /// The cells of every table row in the page, tags taken out and entities decoded.
    public static func webRows(_ text: String) -> [[String]] {
        let opts: String.CompareOptions = [.regularExpression, .caseInsensitive]
        var rows: [[String]] = []
        var i = text.startIndex
        while let tr = text.range(of: #"<tr[\s>]"#, options: opts, range: i..<text.endIndex) {
            // A row runs to its closing tag, or to the next row where the page leaves it out.
            let end = text.range(of: #"</tr\s*>|<tr[\s>]"#, options: opts, range: tr.upperBound..<text.endIndex)
            let stop = end?.lowerBound ?? text.endIndex
            var row: [String] = []
            var j = tr.lowerBound
            while let cell = text.range(of: #"<t[dh](\s[^>]*)?>"#, options: opts, range: j..<stop) {
                let close = text.range(of: #"</t[dh]\s*>|<t[dh][\s>]"#, options: opts, range: cell.upperBound..<stop)
                row.append(plain(String(text[cell.upperBound..<(close?.lowerBound ?? stop)])))
                guard let close else { break }
                j = text[close].hasPrefix("</") ? close.upperBound : close.lowerBound
            }
            if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
            i = end.map { text[$0].hasPrefix("</") ? $0.upperBound : $0.lowerBound } ?? text.endIndex
        }
        return rows
    }

    private static func plain(_ html: String) -> String {
        var s = html.replacingOccurrences(of: #"<br\s*/?>"#, with: " ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
        for (e, c) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'")] {
            s = s.replacingOccurrences(of: e, with: c, options: .caseInsensitive)
        }
        // Numbered entities, then ampersands last so "&amp;lt;" stays "&lt;".
        while let r = s.range(of: #"&#x?[0-9a-fA-F]+;"#, options: .regularExpression) {
            let body = s[r].dropFirst(2).dropLast()
            let n = body.first == "x" || body.first == "X" ? UInt32(body.dropFirst(), radix: 16) : UInt32(body)
            s.replaceSubrange(r, with: n.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? "")
        }
        s = s.replacingOccurrences(of: "&amp;", with: "&", options: .caseInsensitive)
        return s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

// MARK: The zip archive an .xlsx file is

struct Zip {
    private struct Entry { let method: UInt16; let compressed: Int; let size: Int; let local: Int }
    private let data: Data
    private var entries: [String: Entry] = [:]
    var names: [String] { Array(entries.keys) }

    init(_ data: Data) throws {
        self.data = data
        let bytes = [UInt8](data)
        func u16(_ o: Int) -> Int { o + 2 <= bytes.count ? Int(bytes[o]) | Int(bytes[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { o + 4 <= bytes.count ? u16(o) | u16(o + 2) << 16 : 0 }
        let bad = ImportError("Ignitris couldn’t open this workbook. Open it in Excel or Numbers, save it again, and try once more.")
        // The end record is within the last 64 KB, after any comment.
        var end = -1
        var o = bytes.count - 22
        while o >= max(0, bytes.count - 22 - 65_535) {
            if u32(o) == 0x0605_4B50 { end = o; break }
            o -= 1
        }
        guard end >= 0 else { throw bad }
        let count = u16(end + 10)
        var p = u32(end + 16)
        for _ in 0..<count {
            guard u32(p) == 0x0201_4B50 else { throw bad }
            let nameLen = u16(p + 28), extra = u16(p + 30), comment = u16(p + 32)
            guard p + 46 + nameLen <= bytes.count else { throw bad }
            let name = String(decoding: bytes[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)
            entries[name] = Entry(method: UInt16(u16(p + 10)), compressed: u32(p + 20), size: u32(p + 24), local: u32(p + 42))
            p += 46 + nameLen + extra + comment
        }
    }

    func has(_ name: String) -> Bool { entries[name] != nil }

    /// One file's bytes, inflated. Nil if it isn't there or can't be read.
    func file(_ name: String) -> Data? {
        guard let e = entries[name], e.size <= 400_000_000 else { return nil }
        let bytes = data
        func u16(_ o: Int) -> Int { o + 2 <= bytes.count ? Int(bytes[bytes.startIndex + o]) | Int(bytes[bytes.startIndex + o + 1]) << 8 : 0 }
        guard e.local + 30 <= bytes.count else { return nil }
        let start = e.local + 30 + u16(e.local + 26) + u16(e.local + 28)
        guard start + e.compressed <= bytes.count else { return nil }
        let raw = bytes.subdata(in: (bytes.startIndex + start)..<(bytes.startIndex + start + e.compressed))
        switch e.method {
        case 0: return raw
        case 8:
            guard e.size > 0 else { return Data() }
            // One byte more than the stated size, so a part bigger than it says is caught rather than cut short.
            var out = Data(count: e.size + 1)
            let n = out.withUnsafeMutableBytes { dst in
                raw.withUnsafeBytes { src in
                    compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, e.size + 1,
                                              src.bindMemory(to: UInt8.self).baseAddress!, raw.count, nil, COMPRESSION_ZLIB)
                }
            }
            return n == e.size ? out.prefix(e.size) : nil
        default: return nil
        }
    }
}

// MARK: The parts of a workbook

/// An element's name without its namespace prefix: some tools write <x:c> where Excel writes <c>.
private func local(_ name: String) -> Substring { name.split(separator: ":").last ?? Substring(name) }

private final class SharedStrings: NSObject, XMLParserDelegate {
    var out: [String] = []
    private var current = "", inItem = false, inText = false, phonetic = 0

    static func read(_ data: Data) -> [String]? {
        let d = SharedStrings()
        let p = XMLParser(data: data)
        p.delegate = d
        return p.parse() ? d.out : nil
    }

    func parser(_ parser: XMLParser, didStartElement qualified: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        switch local(qualified) {
        case "si": inItem = true; current = ""
        case "rPh": phonetic += 1
        case "t": inText = inItem && phonetic == 0
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement qualified: String, namespaceURI: String?, qualifiedName: String?) {
        switch local(qualified) {
        case "si": out.append(current); inItem = false
        case "rPh": phonetic -= 1
        case "t": inText = false
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { if inText { current += string } }
}

private final class Styles: NSObject, XMLParserDelegate {
    /// Which of the workbook's cell styles show a day.
    var dateStyles: Set<Int> = []
    private var codes: [Int: String] = [:]
    private var formats: [Int] = []
    private var inCellXfs = false

    static func read(_ data: Data) -> Styles? {
        let s = Styles()
        let p = XMLParser(data: data)
        p.delegate = s
        guard p.parse() else { return nil }
        for (i, id) in s.formats.enumerated() where Spreadsheet.isDateFormat(id: id, code: s.codes[id]) { s.dateStyles.insert(i) }
        return s
    }

    func parser(_ parser: XMLParser, didStartElement qualified: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        switch local(qualified) {
        case "numFmt":
            if let id = attributes["numFmtId"].flatMap(Int.init) { codes[id] = attributes["formatCode"] ?? "" }
        case "cellXfs": inCellXfs = true
        case "xf" where inCellXfs: formats.append(attributes["numFmtId"].flatMap(Int.init) ?? 0)
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement qualified: String, namespaceURI: String?, qualifiedName: String?) {
        if local(qualified) == "cellXfs" { inCellXfs = false }
    }
}

private final class SheetReader: NSObject, XMLParserDelegate {
    private let strings: [String], dateStyles: Set<Int>, base1904: Bool
    private var rows: [[String]] = []
    private var row: [String] = []
    private var column = 0, type = "", style = 0, value = "", inValue = false, inInline = false

    private init(strings: [String], dateStyles: Set<Int>, base1904: Bool) {
        self.strings = strings; self.dateStyles = dateStyles; self.base1904 = base1904
    }

    static func read(_ data: Data, strings: [String], dateStyles: Set<Int>, base1904: Bool) -> [[String]]? {
        let r = SheetReader(strings: strings, dateStyles: dateStyles, base1904: base1904)
        let p = XMLParser(data: data)
        p.delegate = r
        return p.parse() ? r.rows : nil
    }

    /// Columns past this are ignored: no member list is this wide, and a stray cell far to the right would
    /// otherwise widen every row.
    static let maxColumns = 1_024

    /// "BC12" → 54: the column letters, counted from zero.
    private static func columnIndex(_ ref: String) -> Int? {
        var n = 0, any = false
        for ch in ref.unicodeScalars {
            guard ("A"..."Z").contains(ch) else { break }
            n = n * 26 + Int(ch.value - 64); any = true
            if n > maxColumns { return maxColumns }
        }
        return any ? n - 1 : nil
    }

    func parser(_ parser: XMLParser, didStartElement qualified: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        switch local(qualified) {
        case "row": row = []; column = 0
        case "c":
            column = attributes["r"].flatMap(Self.columnIndex) ?? column
            type = attributes["t"] ?? "n"
            style = attributes["s"].flatMap(Int.init) ?? 0
            value = ""
        case "v": inValue = true
        case "is": inInline = true
        case "t" where inInline: inValue = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement qualified: String, namespaceURI: String?, qualifiedName: String?) {
        switch local(qualified) {
        case "v", "t": inValue = false
        case "is": inInline = false
        case "c":
            let text: String
            switch type {
            case "s": text = Int(value.trimmingCharacters(in: .whitespaces)).flatMap { strings.indices.contains($0) ? strings[$0] : nil } ?? ""
            case "b": text = value == "1" ? "TRUE" : "FALSE"
            case "e": text = ""
            case "d": text = String(value.prefix(10))
            case "n":
                if dateStyles.contains(style), let serial = Double(value), let d = Spreadsheet.day(serial: serial, base1904: base1904) { text = d }
                else { text = value }
            default: text = value
            }
            guard column < Self.maxColumns, !text.isEmpty else { column += 1; return }
            if row.count < column { row += Array(repeating: "", count: column - row.count) }
            if row.count == column { row.append(text) } else { row[column] = text }
            column += 1
        case "row":
            if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { if inValue { value += string } }
}
