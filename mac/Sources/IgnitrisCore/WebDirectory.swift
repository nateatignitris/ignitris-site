import Foundation

// Reading a gym's own website for its locations, the way search engines do: robots.txt says what may be read, the
// sitemap lists the pages, and each location page describes its gym in schema.org data (an ExerciseGym with its
// address). Nothing here goes online; the app fetches the pages and hands them over.

// MARK: robots.txt

/// What a site's robots.txt allows a reader to fetch (RFC 9309): the group for this reader, else the group for every
/// reader; the longest rule that matches a path decides, and Allow wins a tie.
public struct Robots: Sendable {
    struct Rule: Sendable { let allow: Bool; let pattern: String }
    let rules: [Rule]
    public let sitemaps: [String]

    public init(_ text: String, agent: String = "ignitris") {
        var groups: [(agents: [String], rules: [Rule])] = []
        var sitemaps: [String] = []
        var agents: [String] = [], rules: [Rule] = [], inRules = false
        func close() { if !agents.isEmpty { groups.append((agents, rules)) }; agents = []; rules = []; inRules = false }
        for raw in text.replacingOccurrences(of: "\u{FEFF}", with: "").components(separatedBy: .newlines) {
            let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init)?.trimmed ?? ""
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmed.lowercased(), value = String(line[line.index(after: colon)...]).trimmed
            switch key {
            case "user-agent":
                if inRules { close() }
                agents.append(value.lowercased())
            case "allow", "disallow":
                inRules = true
                if !value.isEmpty || key == "allow" { rules.append(Rule(allow: key == "allow", pattern: value)) }
            case "sitemap":
                if !value.isEmpty { sitemaps.append(value) }
            default: break
            }
        }
        close()
        let me = agent.lowercased()
        let mine = groups.filter { $0.agents.contains { !$0.isEmpty && $0 != "*" && me.hasPrefix($0) } }
        let chosen = mine.isEmpty ? groups.filter { $0.agents.contains("*") } : mine
        self.rules = chosen.flatMap(\.rules)
        self.sitemaps = sitemaps
    }

    /// The part of an address robots.txt rules are matched against: its path as written, with its query.
    public static func path(of url: URL) -> String {
        var p = url.path(percentEncoded: true)
        if p.isEmpty { p = "/" }
        if let q = url.query(percentEncoded: true) { p += "?" + q }
        return p
    }

    public func allows(_ url: URL) -> Bool { allows(Self.path(of: url)) }

    public func allows(_ path: String) -> Bool {
        var best: (length: Int, allow: Bool)? = nil
        for r in rules where Self.matches(r.pattern, path) {
            let len = r.pattern.count
            if best == nil || len > best!.length || (len == best!.length && r.allow) { best = (len, r.allow) }
        }
        return best?.allow ?? true
    }

    /// A robots pattern against a path: `*` is any run of characters, `$` at the end anchors it.
    static func matches(_ pattern: String, _ path: String) -> Bool {
        guard !pattern.isEmpty else { return false }
        var p = pattern
        let anchored = p.hasSuffix("$")
        if anchored { p.removeLast() }
        let pieces = p.components(separatedBy: "*")
        var rest = Substring(path)
        for (i, piece) in pieces.enumerated() {
            let last = i == pieces.count - 1
            if i == 0 {
                guard rest.hasPrefix(piece) else { return false }
                rest = rest.dropFirst(piece.count)
                if last && anchored { return rest.isEmpty }
            } else if last && anchored {
                // "/*/$": whatever the star takes, the path must end with the last piece.
                return rest.hasSuffix(piece)
            } else if !piece.isEmpty {
                guard let r = rest.range(of: piece) else { return false }
                rest = rest[r.upperBound...]
            }
        }
        return true
    }
}

// MARK: Sitemaps

public enum Sitemap {
    /// The page addresses in a sitemap, and the further sitemaps in a sitemap index.
    public static func read(_ xml: String) -> (pages: [String], sitemaps: [String]) {
        var pages: [String] = [], maps: [String] = []
        let isIndex = xml.range(of: "<sitemapindex", options: .caseInsensitive) != nil
        var rest = Substring(xml)
        while let open = rest.range(of: "<loc>", options: .caseInsensitive),
              let close = rest.range(of: "</loc>", options: .caseInsensitive, range: open.upperBound..<rest.endIndex) {
            var loc = String(rest[open.upperBound..<close.lowerBound]).trimmed
            if loc.hasPrefix("<![CDATA["), loc.hasSuffix("]]>") { loc = String(loc.dropFirst(9).dropLast(3)).trimmed }
            loc = HTML.unescape(loc)
            if !loc.isEmpty { if isIndex { maps.append(loc) } else { pages.append(loc) } }
            rest = rest[close.upperBound...]
        }
        return (pages, maps)
    }

    /// From a sitemap index, the sitemaps to read: one per country where a site keeps one per language
    /// ("en-ca" and "fr-ca"), in the language asked for when there is one. Others are kept.
    public static func pick(_ sitemaps: [String], language: String = "en") -> [String] {
        var byCountry: [String: [String]] = [:], plain: [String] = []
        for s in sitemaps {
            if let loc = locale(of: s) { byCountry[loc.country, default: []].append(s) } else { plain.append(s) }
        }
        let chosen = byCountry.keys.sorted().compactMap { c -> String? in
            let maps = byCountry[c]!
            return maps.first { locale(of: $0)?.language == language } ?? maps.first { locale(of: $0)?.language == "en" } ?? maps.first
        }
        return plain + chosen
    }

    /// "en-us" in ".../en-us/sitemap.xml" or ".../sitemap-en-us.xml": its language and country.
    public static func locale(of url: String) -> (language: String, country: String)? {
        guard let path = URL(string: url)?.path.lowercased() else { return nil }
        let pattern = #"(?:^|[/_.-])([a-z]{2})[-_]([a-z]{2})(?:[/_.-]|$)"#
        guard let r = try? NSRegularExpression(pattern: pattern),
              let m = r.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)),
              let l = Range(m.range(at: 1), in: path), let c = Range(m.range(at: 2), in: path) else { return nil }
        return (String(path[l]), String(path[c]))
    }

    /// Unpacks a gzip file (sitemap.xml.gz). Nil when it isn't one or can't be read.
    public static func gunzip(_ data: Data) -> Data? {
        let b = [UInt8](data.prefix(4096))
        guard b.count > 18, b[0] == 0x1f, b[1] == 0x8b, b[2] == 8 else { return nil }
        let flags = b[3]
        var i = 10
        if flags & 4 != 0 { guard b.count > i + 2 else { return nil }; i += 2 + Int(b[i]) + Int(b[i + 1]) << 8 }
        if flags & 8 != 0 { while i < b.count, b[i] != 0 { i += 1 }; i += 1 }
        if flags & 16 != 0 { while i < b.count, b[i] != 0 { i += 1 }; i += 1 }
        if flags & 2 != 0 { i += 2 }
        guard i < data.count - 8 else { return nil }
        return try? (data.subdata(in: data.startIndex + i ..< data.endIndex - 8) as NSData).decompressed(using: .zlib) as Data
    }
}

// MARK: Which pages are locations

public enum LocationPages {
    /// Path words that start a site's locations: /locations/…, /clubs/…, /gyms/….
    static let starts: Set<String> = ["location", "locations", "club", "clubs", "gym", "gyms", "studio", "studios", "store",
                                      "stores", "branch", "branches", "facility", "facilities", "find-a-gym", "find-a-club",
                                      "find-a-location", "find-a-studio", "find-a-studio-near-you", "our-locations", "our-clubs",
                                      "our-gyms", "our-studios", "gym-locations", "club-locations", "fitness-centers", "fitness-clubs",
                                      "sites", "venues", "centres", "centers", "health-clubs", "studio-locations"]
    /// Last path words of pages about one part of a location, not the location itself.
    static let parts: Set<String> = ["classes", "class", "schedule", "schedules", "trainers", "trainer", "training", "careers",
                                     "jobs", "events", "event", "blog", "news", "amenities", "pricing", "prices", "membership",
                                     "memberships", "tour", "join", "offers", "offer", "faq", "faqs", "kids", "spa", "team",
                                     "staff", "coaches", "reviews", "contact", "hours", "photos", "gallery", "rates", "programs",
                                     "personal-training", "group-fitness", "childcare", "pool", "aquatics", "tennis", "pickleball",
                                     "cafe", "about", "promotions", "deals", "free-pass", "guest-pass", "day-pass", "waiver",
                                     "equipment", "equipment-list", "policies", "sitemap", "search", "map", "directions"]

    /// One group of pages that may be the gym's location pages: all under the same start word, the same number of
    /// steps below it.
    public struct Group: Sendable, Equatable {
        public let prefix: String
        public let depth: Int
        public var pages: [String]
    }

    /// The groups of pages under a location word, shallowest first and, at one depth, biggest first. Pages
    /// about part of a location (its classes, its trainers) are left out, and so are pages on other sites.
    public static func groups(_ pages: [String], site domain: String) -> [Group] {
        var found: [String: Group] = [:]
        var seen = Set<String>()
        for p in pages {
            guard let u = URL(string: p), let host = u.host, FoundSites.domain(host) == domain ||
                    FoundSites.domain(host).hasSuffix("." + domain) else { continue }
            guard let key = FoundSites.pageKey(p), seen.insert(key).inserted else { continue }
            var segs = u.path.split(separator: "/").map { String($0).lowercased() }
            if let last = segs.last { for end in [".html", ".htm", ".php", ".aspx"] where last.hasSuffix(end) { segs[segs.count - 1] = String(last.dropLast(end.count)) } }
            // A language first ("/en-us/locations/…") is part of where the locations start.
            guard let at = segs.firstIndex(where: { starts.contains($0) }) else { continue }
            let rest = segs[(at + 1)...]
            guard let last = rest.last, !rest.isEmpty, !parts.contains(last), !rest.contains(where: { parts.contains($0) }) else { continue }
            // A page whose last word is only a number or a state code is rarely a gym, but may be; it is still kept.
            let prefix = "/" + segs[...at].joined(separator: "/")
            let k = prefix + "#\(rest.count)"
            found[k, default: Group(prefix: prefix, depth: rest.count, pages: [])].pages.append(p)
        }
        let sorted = found.values.sorted { ($0.depth, -$0.pages.count, $0.prefix) < ($1.depth, -$1.pages.count, $1.prefix) }
        return withoutDirectoryLevels(sorted)
    }

    /// Leaves out a level that only leads to the next: state pages ("/gym-locations/ca/") above the gyms' own
    /// ("/gym-locations/ca/anaheim/"), each leading to several pages with names of their own. A state page lists
    /// addresses too, so without this it would stand for the gyms and they would never be read. Pages under each
    /// gym with the same names ("…/anaheim/pool", "…/irvine/pool") are a gym's parts, not a directory's.
    static func withoutDirectoryLevels(_ groups: [Group]) -> [Group] {
        func path(_ p: String) -> String {
            var s = (URL(string: p)?.path ?? p).lowercased()
            while s.hasSuffix("/") { s.removeLast() }
            for end in [".html", ".htm", ".php", ".aspx"] where s.hasSuffix(end) { s.removeLast(end.count) }
            return s
        }
        return groups.filter { g in
            guard let deeper = groups.first(where: { $0.prefix == g.prefix && $0.depth == g.depth + 1 }) else { return true }
            let parents = Set(g.pages.map(path))
            var under: [String: Int] = [:], names: [String] = []
            for p in deeper.pages {
                let full = path(p)
                guard let cut = full.lastIndex(of: "/") else { continue }
                let parent = String(full[..<cut])
                guard parents.contains(parent) else { continue }
                under[parent, default: 0] += 1
                names.append(String(full[full.index(after: cut)...]))
            }
            let children = under.values.reduce(0, +)
            let leads = under.count * 2 >= parents.count && children >= max(2, parents.count * 3 / 2)
            let ownNames = Set(names).count * 5 >= names.count * 4
            return !(leads && ownNames)
        }
    }

    /// A link on a website's list of locations, with the number of locations its words give: "Illinois (113)",
    /// "Chicago (20)", "12 clubs".
    public struct Link: Sendable, Equatable {
        public let url: String
        public let count: Int?
    }

    /// What one page of a website's location directory leads to:
    /// - `children`: the directory's lower pages, whose address goes on from this page's own (a state's page under
    ///   the country's, a town's under the state's), each with the count its words give;
    /// - `next`: this page's next pages;
    /// - `pages`: every other link on the same site, among them the gyms' own pages.
    public static func directory(in html: String, base: URL) -> (children: [Link], next: [String], pages: [String]) {
        var own = base.path.lowercased()
        while own.hasSuffix("/") { own.removeLast() }
        let ownDepth = own.split(separator: "/").count
        guard let r = try? NSRegularExpression(pattern: #"<a\b([^>]*)>(.*?)</a\s*>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let counted = try? NSRegularExpression(pattern: #"(?:\(\s*(\d{1,5})\s*\)\s*$)|(?:^(\d{1,5})\s+(?:locations?|clubs?|gyms?|studios?|stores?)\b)"#,
                                                      options: .caseInsensitive) else { return ([], [], []) }
        var children: [String: Int?] = [:], order: [String] = [], next: [String] = [], pages: [String] = []
        let ns = html as NSString
        for m in r.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let head = ns.substring(with: m.range(at: 1)), inner = ns.substring(with: m.range(at: 2))
            guard let href = HTML.attribute("href", in: head),
                  let u = URL(string: HTML.unescape(href).trimmed, relativeTo: base)?.absoluteURL,
                  let host = u.host, FoundSites.domain(host) == FoundSites.domain(base.host ?? "") else { continue }
            var str = u.absoluteString
            if let hash = str.firstIndex(of: "#") { str = String(str[..<hash]) }
            var path = u.path.lowercased()
            while path.hasSuffix("/") { path.removeLast() }
            // The same list, further on: rel="next", "?page=2", "?limit=12" ("Show more clubs").
            let isNext = head.range(of: #"rel\s*=\s*["']?next"#, options: [.regularExpression, .caseInsensitive]) != nil
                || u.query?.range(of: #"(^|&)(page|p|pg|limit|offset|start|per_page|perpage|show|count|size)=\d+"#,
                                  options: [.regularExpression, .caseInsensitive]) != nil
            let segs = path.split(separator: "/").map(String.init)
            if isNext, path == own {
                next.append(str)
            } else if ownDepth > 0, path.hasPrefix(own + "/"), u.query == nil, segs.count - ownDepth <= 2,
                      let last = segs.last, !parts.contains(last) {
                let text = HTML.text(inner.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: "", options: .regularExpression)).trimmed
                let t = text as NSString
                var count: Int? = nil
                if let c = counted.firstMatch(in: text, range: NSRange(location: 0, length: t.length)) {
                    for i in 1...2 where c.range(at: i).location != NSNotFound { count = Int(t.substring(with: c.range(at: i))) }
                }
                if children[str] == nil { order.append(str); children[str] = count } else if let count { children[str] = count }
            } else {
                pages.append(str)
            }
        }
        let kids = order.map { Link(url: $0, count: children[$0] ?? nil) }
        return (kids, Array(NSOrderedSet(array: next)) as? [String] ?? next, Array(NSOrderedSet(array: pages)) as? [String] ?? pages)
    }

    /// A "show more" address asking for `count` at once: "?limit=12" → "?limit=30", when the list said it has 30.
    public static func asking(for count: Int, in link: String) -> String {
        guard var c = URLComponents(string: link), var items = c.queryItems else { return link }
        var changed = false
        for i in items.indices where ["limit", "per_page", "perpage", "show", "count", "size"].contains(items[i].name.lowercased()) {
            if let v = Int(items[i].value ?? ""), v < count { items[i].value = String(count); changed = true }
        }
        guard changed else { return link }
        c.queryItems = items
        return c.string ?? link
    }

    /// The language a page's address starts with, when it is a copy of the locations in another language:
    /// "/es/clubs/ak" → "es", "/fr-ca/locations/x" → "fr". Nil for "/clubs/ak", and for "/in/indianapolis" (a
    /// two-letter word not followed by a locations word).
    public static func language(of page: String) -> String? {
        guard let u = URL(string: page) else { return nil }
        let segs = u.path.split(separator: "/").map { $0.lowercased() }
        guard segs.count >= 2, starts.contains(segs[1]) else { return nil }
        let first = segs[0].split(separator: "-").map(String.init)
        guard first[0].count == 2, first.count == 1 || (first.count == 2 && first[1].count == 2),
              Locale.LanguageCode.isoLanguageCodes.contains(Locale.LanguageCode(first[0])) else { return nil }
        return first[0]
    }

    /// Pages in one language only: where the same locations are also listed in another language ("/es/clubs"
    /// beside "/clubs"), those in the reader's language, or with no language in the address, are kept.
    public static func oneLanguage(_ pages: [String], reader: String) -> [String] {
        let langs = pages.map { language(of: $0) }
        guard langs.contains(where: { $0 != nil }), langs.contains(where: { $0 == nil || $0 == reader }) else { return pages }
        return zip(pages, langs).filter { $0.1 == nil || $0.1 == reader }.map(\.0)
    }

    /// Links on a page that lead further along the same site's locations: the gym pages a locations page lists, and
    /// its next pages ("?page=2", rel="next").
    public static func links(in html: String, base: URL) -> (pages: [String], next: [String]) {
        var pages: [String] = [], next: [String] = []
        let tags = html.components(separatedBy: "<a ").dropFirst() + html.components(separatedBy: "<link ").dropFirst()
        for tag in tags {
            let head = tag.prefix { $0 != ">" }
            guard let href = HTML.attribute("href", in: String(head)),
                  let u = URL(string: HTML.unescape(href), relativeTo: base)?.absoluteURL,
                  let host = u.host, FoundSites.domain(host) == FoundSites.domain(base.host ?? "") else { continue }
            var s = u.absoluteString
            if let hash = s.firstIndex(of: "#") { s = String(s[..<hash]) }
            let isNext = head.range(of: #"rel\s*=\s*["']?next"#, options: [.regularExpression, .caseInsensitive]) != nil
                || u.query?.range(of: #"(^|&)(page|p|pg)=\d+"#, options: .regularExpression) != nil
            if isNext { next.append(s) } else { pages.append(s) }
        }
        return (Array(NSOrderedSet(array: pages)) as? [String] ?? pages, Array(NSOrderedSet(array: next)) as? [String] ?? next)
    }

    /// Words a list of locations goes under in a website's paths: /locations/memphis, /gyms/katy.
    public static let listWords: Set<String> = ["locations", "location", "clubs", "club", "gyms", "gym", "studios", "studio",
                                         "our-locations", "find-a-gym", "find-a-location", "branches", "centers", "centres"]

    /// The branches a home page links to, for a website with no page listing them: two or more pages under a
    /// locations word (/locations/memphis, /locations/orlando), or sections that each have the same pages under them
    /// (/katy/classes, /katy/rates, /lehi/classes, /lehi/rates: Katy and Lehi are branches). Each once, as its own page.
    public static func branchLinks(_ links: [String]) -> [String] {
        var underList: [String: [String]] = [:]
        var children: [String: Set<String>] = [:], root: [String: String] = [:], order: [String] = []
        for l in links {
            guard let u = URL(string: l), let host = u.host else { continue }
            let segs = u.path.lowercased().split(separator: "/").map(String.init).filter { !$0.isEmpty }
            if segs.count == 2, u.query == nil, listWords.contains(segs[0]) {
                underList[segs[0], default: []].append("https://\(host)/\(segs[0])/\(segs[1])")
            }
            // Or the word joined to the branch: "/location-hudson", "/location-wadsworth".
            if segs.count == 1, u.query == nil, let dash = segs[0].firstIndex(of: "-") {
                let word = String(segs[0][..<dash]), rest = segs[0][segs[0].index(after: dash)...]
                if listWords.contains(word), !rest.isEmpty, !LocationPage.isSection(rest.replacingOccurrences(of: "-", with: " ")) {
                    underList[word + "-", default: []].append("https://\(host)/\(segs[0])/")
                }
            }
            if segs.count >= 1, root[segs[0]] == nil { root[segs[0]] = "https://\(host)/\(segs[0])/"; order.append(segs[0]) }
            if segs.count == 2 { children[segs[0], default: []].insert(segs[1]) }
        }
        var out: [String] = []
        for (_, list) in underList where Set(list).count >= 2 { out += list }
        // Pages under three or more sections each: the sections that have two of them are branches.
        var under: [String: Int] = [:]
        for (_, kids) in children { for k in kids { under[k, default: 0] += 1 } }
        let shared = Set(under.filter { $0.value >= 3 }.keys)
        var sections = children.filter { $0.value.intersection(shared).count >= 2 && !listWords.contains($0.key) }.keys.sorted()
        // And one with only one of those pages, linked among them in the menu (Momentum's "/trolleysquare/", with
        // just its rates page, between "/millcreek/" and "/katy/").
        if sections.count >= 2, let first = order.firstIndex(where: sections.contains), let last = order.lastIndex(where: sections.contains) {
            for k in order[first...last] where !sections.contains(k) && !(children[k] ?? []).intersection(shared).isEmpty && !listWords.contains(k) {
                sections.append(k)
            }
        }
        if sections.count >= 2 { out += sections.compactMap { root[$0] } }
        return Array(NSOrderedSet(array: out)) as? [String] ?? out
    }
}

// MARK: A location page

public enum LocationPage {
    static let gymTypes: Set<String> = ["exercisegym", "healthclub", "sportsactivitylocation", "sportsclub", "localbusiness",
                                        "place", "fitnesscenter", "gym", "dayspa", "store", "organization", "sportsorganization"]
    /// Words that say a location hasn't opened yet, in its title, heading or description.
    static let upcoming = ["coming soon", "opening soon", "now pre-selling", "presale", "pre-sale", "pre sale", "join the waitlist",
                           "waitlist", "wait list", "arriving", "opening in 20", "opening 20", "future location", "under construction",
                           "founding member", "coming to ", "coming in 20", "coming early 20", "coming late 20", "coming in early",
                           "coming in late", "coming in spring", "coming in summer", "coming in fall", "coming in winter",
                           "opening early 20", "opening late 20", "opening in spring", "opening in summer", "opening in fall",
                           "opening in winter", "opening spring", "opening summer", "opening fall", "opening winter"]
    /// Words that say it has closed.
    static let closing = ["permanently closed", "is now closed", "has closed", "closed permanently", "no longer open",
                          "location closed", "club closed", "studio closed", "has permanently", "closed its doors"]

    /// The gyms a page describes in its schema.org data, with the page's own words about opening or closing.
    /// A page with no such data but a street address in its text gives that address, marked as read from text.
    public static func sites(_ html: String, page: String) -> [FoundSite] {
        let head = headline(html)
        // "Coming soon" beside another gym in a list of all of them on every page (Momentum's) is that gym's, not
        // this page's: a page whose text lists three or more addresses takes nothing from such a line.
        let banner = banner(html).flatMap { placeLines(html) >= 3 ? nil : $0 }
        var raw: [FoundSite] = []
        for json in jsonBlocks(html) {
            for entity in entities(json) {
                guard var s = site(entity, page: page) else { continue }
                apply(status(of: [s.name, head.title, head.description, head.heading].joined(separator: " \n ")) ?? banner, to: &s)
                s.name = withoutNotes(s.name)
                raw.append(s)
            }
        }
        // Gyms at different addresses under one page (a list of gyms with no pages of their own, or each pointing to
        // the home page): each is known by its own address instead, so they are never taken for one gym.
        let shared = Set(Dictionary(grouping: raw.filter(\.hasAddress), by: \.id)
            .filter { Set($0.value.map { FoundSites.streetKey($0.street) + "|" + $0.postalCode.prefix(5) }).count > 1 }.keys)
        var out: [FoundSite] = []
        for var s in raw {
            if s.hasAddress, shared.contains(s.id) {
                s.sourceIDs[SiteSource.website.rawValue] = nil
                let own = s.page
                s.page = nil
                s.id = FoundSites.makeID(s)
                s.page = own
            }
            FoundSites.merge(&out, s)
        }
        // A page about one gym names only that one; extra entries are the company, its other brands or a list.
        let withAddress = out.filter(\.hasAddress)
        let here = withAddress.filter { FoundSites.pageKey($0.page ?? "") == FoundSites.pageKey(page) }
        if withAddress.count > 1, here.count == 1 { return here }
        if !withAddress.isEmpty { return withAddress }
        // Schema data with a name but no address (a gym not open yet), or none at all: the page's own words.
        let state = status(of: [head.title, head.description, head.heading].joined(separator: " \n ")) ?? banner
        if let a = pageAddress(html, page: page) {
            var s = FoundSite(name: out.first?.name ?? head.name, street: a.street, city: a.city, region: a.region,
                              postalCode: a.postalCode, country: "US", page: page, phone: out.first?.phone,
                              status: .uncertain, sources: [.website], sourceIDs: [SiteSource.website.rawValue: page],
                              note: "Address read from the page’s text")
            apply(state, to: &s)
            return [s]
        }
        if let s = out.first ?? (head.name.isEmpty || isSection(head.name) ? nil
                                 : FoundSite(name: head.name, page: page, status: .uncertain, sources: [.website],
                                             sourceIDs: [SiteSource.website.rawValue: page])) {
            var s = s
            // The company's entry (its page the home page) on a gym's own page: the gym is this page's, so two such
            // pages stay two gyms.
            if FoundSites.pageKey(s.page ?? "") != FoundSites.pageKey(page) {
                s.page = page
                s.sourceIDs[SiteSource.website.rawValue] = page
                s.id = FoundSites.makeID(s)
            }
            s.status = .uncertain
            s.note = "Its page gives no address"
            apply(state, to: &s)
            return [s]
        }
        return []
    }

    /// Words that name a part of a gym's website, not one of its gyms: a page called "Parties & Groups", "Yoga" or
    /// "Downtown Camps" with no address is about something the gym offers.
    static let sections: Set<String> = ["camp", "camps", "party", "parties", "group", "groups", "event", "events", "class",
                                        "classes", "membership", "memberships", "pricing", "prices", "rates", "career",
                                        "careers", "jobs", "blog", "news", "faq", "faqs", "schedule", "schedules", "program",
                                        "programs", "lesson", "lessons", "clinic", "clinics", "birthday", "birthdays",
                                        "rental", "rentals", "gift", "gifts", "yoga", "shop", "contact", "about", "policies",
                                        "policy", "waiver", "youth", "kids", "team", "teams", "league", "leagues", "login",
                                        "account", "privacy", "terms", "staff", "coaches", "instructors", "trainers", "store"]

    /// Whether a page's name is about a part of the website rather than a gym.
    public static func isSection(_ name: String) -> Bool {
        let w = name.lowercased().split { !$0.isLetter }.map(String.init)
        return !w.isEmpty && w.contains { sections.contains($0) }
    }

    /// How many different places a page's text names by town, state and postcode ("Houston, Texas 77007",
    /// "Sandy, UT 84070"): three or more is a list of gyms.
    static func placeLines(_ html: String) -> Int {
        let names = Regions.table.values.map(\.name).sorted { $0.count > $1.count }.joined(separator: "|")
        let pattern = #"\b([A-Za-z][A-Za-z .'\-]{1,28}),\s*(?:"# + names + #"|[A-Z]{2})\.?\s+(\d{5}|[A-Z]\d[A-Z]\s?\d[A-Z]\d)\b"#
        guard let r = try? NSRegularExpression(pattern: pattern) else { return 0 }
        let text = HTML.text(html)
        var seen = Set<String>()
        for m in r.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let z = Range(m.range(at: 2), in: text) { seen.insert(String(text[z])) }
        }
        return seen.count
    }

    /// Every distinct street address in a list page's text, each as a gym the page names but doesn't describe:
    /// "BIRKDALE | Huntersville 16620 Cranlyn Road Suite #110 Huntersville, NC 28078". Held as not sure, as any
    /// address read from text is, until Apple Maps has a gym there. Empty when the page has fewer than two.
    public static func textSites(_ html: String, page: String, name: String) -> [FoundSite] {
        let all = textAddresses(html)
        guard all.count >= 2 else { return [] }
        return all.map { a in
            // Known by its address: the page is the list's, not the gym's.
            var s = FoundSite(name: name, street: a.street, city: a.city, region: a.region, postalCode: a.postalCode, country: "US",
                              status: .uncertain, sources: [.website],
                              sourceIDs: [SiteSource.website.rawValue: page + "#" + FoundSites.streetKey(a.street)],
                              note: "Address read from the page’s text")
            s.id = FoundSites.makeID(s)
            s.page = page
            return s
        }
    }

    /// A name as written in a page's data, without its markup: "Sacramento:<br> Arden Creek<small> (Coming in
    /// 2027)</small>" is "Sacramento: Arden Creek (Coming in 2027)".
    static func plainName(_ raw: String) -> String {
        guard raw.contains("<") || raw.contains("&") else { return raw.trimmed }
        var t = raw.replacingOccurrences(of: "<br\\s*/?>", with: " ", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        t = HTML.unescape(t).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return t.replacingOccurrences(of: " :", with: ":").trimmed
    }

    /// A name without the note about opening it carries: "Fresno: West Shaw (Now Open!)" is "Fresno: West Shaw".
    /// The note has already said whether it is open.
    public static func withoutNotes(_ name: String) -> String {
        let note = #"\s*[(\[]\s*(?:now open|newly open|just opened|grand opening|coming|opening|open(?:ing)? soon|pre-?sale|presale)[^)\]]*[)\]]"#
        let t = name.replacingOccurrences(of: note, with: "", options: [.regularExpression, .caseInsensitive])
        let tidy = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmed
        return tidy.isEmpty ? name : tidy
    }

    static func apply(_ state: SiteStatus?, to s: inout FoundSite) {
        guard let state else { return }
        s.status = state
        s.note = state == .upcoming ? "Its page says it hasn’t opened yet" : "Its page says it has closed"
    }

    /// A short line standing on its own on the page that says the gym hasn't opened or has closed: Crunch's
    /// "Club Coming Soon" banner. Only a line that is nothing but this counts, so "New classes coming soon" doesn't.
    static let banners: [String: SiteStatus] = [
        "coming soon": .upcoming, "club coming soon": .upcoming, "gym coming soon": .upcoming, "studio coming soon": .upcoming,
        "location coming soon": .upcoming, "opening soon": .upcoming, "now pre-selling": .upcoming, "presale": .upcoming,
        "pre-sale": .upcoming, "presale now open": .upcoming, "pre-sale now open": .upcoming, "join our presale": .upcoming,
        "permanently closed": .closed, "club closed": .closed, "location closed": .closed, "studio closed": .closed,
        "this location is permanently closed": .closed, "this club is permanently closed": .closed,
    ]

    /// The status a page's own banner gives, from the lines before its footer.
    public static func banner(_ html: String, now: Date = Date()) -> SiteStatus? {
        // The page's body, without scripts, styles, navigation or footer, where other gyms are listed.
        var body = html
        for tag in ["script", "style", "nav", "footer", "noscript", "template"] { body = HTML.strip(tag, from: body) }
        var found: SiteStatus?
        var start = body.startIndex
        while let gt = body.range(of: ">", range: start..<body.endIndex) {
            guard let lt = body.range(of: "<", range: gt.upperBound..<body.endIndex) else { break }
            start = lt.upperBound
            let raw = body[gt.upperBound..<lt.lowerBound]
            guard raw.count < 300 else { continue }
            let line = HTML.unescape(String(raw)).lowercased().replacingOccurrences(of: "’", with: "'")
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            if raw.count < 60, let s = banners[line] {
                if s == .closed { return .closed }
                found = s
            } else if opensLater(line, now: now) {
                found = .upcoming
            }
        }
        return found
    }

    /// A line that opens with when the gym will open: "Arriving December 21. Become a member today…" (Life Time
    /// Dayton, a week before it opened), "Opening spring 2027", "Coming January 2027". Only the line's first few
    /// words, so "Opening hours" or "New classes coming in May" don't count. A day already gone, in the last four
    /// months, is a page not yet changed since it opened (Life Time Castle Pines, "Arriving November 18" in December).
    public static func opensLater(_ line: String, now: Date = Date()) -> Bool {
        let first = line.split(whereSeparator: { ".!\n".contains($0) }).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        guard first.count <= 40 else { return false }
        let month = "jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?"
        let when = "(?:(?:early|late|this|next) )?(?:" + month + "|spring|summer|fall|autumn|winter|20\\d\\d)"
        guard first.range(of: "^(?:now )?(?:arriving|opening|coming|opens)(?: on| in)? " + when + "\\b",
                          options: [.regularExpression, .caseInsensitive]) != nil else { return false }
        return !gone(first, now: now)
    }

    /// The month and day a line names have passed, within the last four months: "arriving november 18" read on
    /// December 15. A month alone counts to its last day. No year is read: a day further back is next year's.
    static func gone(_ line: String, now: Date) -> Bool {
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let words = line.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard let i = words.firstIndex(where: { w in names.contains { w.hasPrefix($0) } && w.count <= 9 }),
              let month = names.firstIndex(where: { words[i].hasPrefix($0) }).map({ $0 + 1 }) else { return false }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let day = i + 1 < words.count ? Int(words[i + 1]).flatMap { (1...31).contains($0) ? $0 : nil } : nil
        let parts = DateComponents(year: cal.component(.year, from: now), month: month, day: day ?? 1)
        guard var date = cal.date(from: parts) else { return false }
        if day == nil, let end = cal.date(byAdding: DateComponents(month: 1, day: -1), to: date) { date = end }
        date = cal.date(bySettingHour: 23, minute: 59, second: 0, of: date) ?? date
        let ago = now.timeIntervalSince(date)
        return ago > 0 && ago < 122 * 86_400
    }

    /// Upcoming or closed, from a few words of a page; nil when they say neither.
    public static func status(of text: String) -> SiteStatus? {
        let t = text.lowercased().replacingOccurrences(of: "’", with: "'")
        if closing.contains(where: t.contains) { return .closed }
        if upcoming.contains(where: t.contains) { return .upcoming }
        return nil
    }

    /// A page's title, description and first heading, and the name they give it.
    static func headline(_ html: String) -> (title: String, description: String, heading: String, name: String) {
        func between(_ open: String, _ close: String) -> String {
            guard let o = html.range(of: open, options: .caseInsensitive),
                  let gt = html.range(of: ">", range: o.upperBound..<html.endIndex),
                  let c = html.range(of: close, options: .caseInsensitive, range: gt.upperBound..<html.endIndex) else { return "" }
            return HTML.text(String(html[gt.upperBound..<c.lowerBound]))
        }
        let title = between("<title", "</title>"), heading = between("<h1", "</h1>")
        var description = ""
        for tag in html.components(separatedBy: "<meta ").dropFirst() {
            let head = String(tag.prefix { $0 != ">" })
            let n = (HTML.attribute("name", in: head) ?? HTML.attribute("property", in: head) ?? "").lowercased()
            if n == "description" || n == "og:description" { description = HTML.unescape(HTML.attribute("content", in: head) ?? ""); break }
        }
        // The title before " | Brand" and the first heading; whichever isn't a generic heading ("Holiday Hours",
        // "Join the Waitlist at …") names the gym.
        let titled = title.components(separatedBy: CharacterSet(charactersIn: "|")).first?.trimmed ?? ""
        let generic = ["hours", "holiday", "join", "waitlist", "wait list", "welcome", "menu", "sign up", "book", "free"]
        let name = [heading, titled].first { n in !n.isEmpty && !generic.contains { n.lowercased().contains($0) } } ?? (titled.isEmpty ? heading : titled)
        return (title, description, heading, name)
    }

    /// The schema.org blocks of a page, parsed.
    static func jsonBlocks(_ html: String) -> [Any] {
        var out: [Any] = []
        var rest = Substring(html)
        while let open = rest.range(of: "<script", options: .caseInsensitive) {
            guard let gt = rest.range(of: ">", range: open.upperBound..<rest.endIndex) else { break }
            let tag = rest[open.upperBound..<gt.lowerBound]
            guard let close = rest.range(of: "</script>", options: .caseInsensitive, range: gt.upperBound..<rest.endIndex) else { break }
            if tag.range(of: "ld+json", options: .caseInsensitive) != nil {
                var body = String(rest[gt.upperBound..<close.lowerBound]).trimmed
                if body.hasPrefix("<!--") { body = String(body.dropFirst(4)) }
                if body.hasSuffix("-->") { body = String(body.dropLast(3)) }
                if let d = body.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed]) {
                    out.append(j)
                }
            }
            rest = rest[close.upperBound...]
        }
        return out
    }

    /// Every object in a block, through @graph, lists and ItemLists.
    static func entities(_ json: Any) -> [[String: Any]] {
        if let list = json as? [Any] { return list.flatMap(entities) }
        guard let d = json as? [String: Any] else { return [] }
        var out = [d]
        if let g = d["@graph"] { out += entities(g) }
        if let items = d["itemListElement"] { out += entities(items) }
        if let item = d["item"] { out += entities(item) }
        for key in ["subOrganization", "department", "containsPlace", "location"] { if let x = d[key] { out += entities(x) } }
        return out
    }

    static func types(_ d: [String: Any]) -> [String] {
        if let t = d["@type"] as? String { return [t.lowercased()] }
        if let t = d["@type"] as? [Any] { return t.compactMap { ($0 as? String)?.lowercased() } }
        return []
    }

    static func string(_ v: Any?) -> String? {
        if let s = v as? String { return HTML.unescape(s).trimmed }
        if let n = v as? NSNumber { return n.stringValue }
        if let a = v as? [Any] { return a.lazy.compactMap { string($0) }.first }
        if let d = v as? [String: Any] { return string(d["name"] ?? d["@id"]) }
        return nil
    }

    static func number(_ v: Any?) -> Double? {
        let d = (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap { Double($0.trimmed) }
        return d.flatMap { $0.isFinite ? $0 : nil }
    }

    /// One gym from one schema.org object, when it is a place with a name.
    static func site(_ d: [String: Any], page: String) -> FoundSite? {
        let t = types(d)
        guard t.contains(where: gymTypes.contains) || d["address"] != nil, !t.contains("postaladdress"),
              let given = string(d["name"]), case let name = plainName(given), !name.isEmpty else { return nil }
        var street = "", city = "", region = "", code = "", country = ""
        if let a = (d["address"] as? [String: Any]) ?? ((d["address"] as? [Any])?.first as? [String: Any]) {
            street = string(a["streetAddress"]) ?? ""
            city = string(a["addressLocality"]) ?? ""
            region = string(a["addressRegion"]) ?? ""
            code = string(a["postalCode"]) ?? ""
            country = string(a["addressCountry"]) ?? ""
        } else if let line = string(d["address"]), let a = textAddress(line) {
            (street, city, region, code) = (a.street, a.city, a.region, a.postalCode)
        }
        if country.count > 2 || country.contains(".") { country = Self.countryCode(country) ?? country }
        country = country.uppercased()
        var lat: Double? = nil, lng: Double? = nil
        if let g = (d["geo"] as? [String: Any]) ?? ((d["geo"] as? [Any])?.first as? [String: Any]) {
            lat = number(g["latitude"]); lng = number(g["longitude"])
        }
        if let la = lat, let lo = lng, la == 0 && lo == 0 || abs(la) > 90 || abs(lo) > 180 { lat = nil; lng = nil }
        // A location's own page, when the data names one on the same site; else the page it came from.
        var own = string(d["url"]) ?? string(d["@id"]) ?? page
        if let hash = own.firstIndex(of: "#") { own = String(own[..<hash]) }
        if URL(string: own)?.host == nil { own = URL(string: own, relativeTo: URL(string: page))?.absoluteString ?? page }
        if FoundSites.siteName(FoundSites.domain(URL(string: own)?.host ?? "")) != FoundSites.siteName(FoundSites.domain(URL(string: page)?.host ?? "")) { own = page }
        // The website's home page is every gym's, not this one's own (but it is the company's, which has no address).
        if let path = URL(string: own)?.path, path.isEmpty || path == "/", !(street.isEmpty && city.isEmpty) { own = page }
        let alternates = (d["alternateName"] as? [Any])?.compactMap { string($0) } ?? [string(d["alternateName"])].compactMap { $0 }
        var s = FoundSite(name: name, street: street, city: city, region: region, postalCode: code, country: country,
                          latitude: lat, longitude: lng, page: own, phone: string(d["telephone"]), status: .open,
                          sources: [.website], sourceIDs: [SiteSource.website.rawValue: own], aliases: alternates)
        if let flag = string(d["permanentlyClosed"]) ?? string(d["isClosed"]), flag.lowercased() == "true" {
            s.status = .closed; s.note = "Its page says it has closed"
        }
        if let desc = string(d["description"]), let st = status(of: name + " \n " + desc.prefix(240)) { apply(st, to: &s) }
        if !s.hasAddress, s.status == .open { s.status = .uncertain; s.note = "Its page gives no address" }
        return s
    }

    /// "United States" → "US".
    static func countryCode(_ name: String) -> String? {
        let n = name.lowercased().trimmed
        if ["usa", "u.s.a.", "u.s.a", "u.s.", "u.s", "us", "united states of america", "united states", "america"].contains(n) { return "US" }
        if ["can", "canada"].contains(n) { return "CA" }
        return Locale.Region.isoRegions.first { Locale(identifier: "en_US").localizedString(forRegionCode: $0.identifier)?.lowercased() == n }?.identifier
    }

    /// The street address written most often in a page's text: "2301 Market Street, San Francisco, CA 94114". US and
    /// Canadian addresses with a postcode only; nil when there is none.
    public static func textAddress(_ html: String) -> (street: String, city: String, region: String, postalCode: String)? {
        textAddresses(html).first.map { (street: $0.street, city: $0.city, region: $0.region, postalCode: $0.postalCode) }
    }

    /// A gym page's own address, read from its words. A page that also lists the business's other gyms, at its foot
    /// ("MEMORIAL, TX, 10516 Katy Fwy, … SILVERSTREET, TX, 1401 Silver Street"), gives the one labelled with the
    /// page's own name ("/memorial/"); otherwise the one written most.
    static func pageAddress(_ html: String, page: String) -> (street: String, city: String, region: String, postalCode: String)? {
        let text = HTML.text(html)
        let found = addressMatches(text)
        func key(_ a: (String, String, String, String)) -> String { FoundSites.streetKey(a.0) + "|" + a.3 }
        if Set(found.map { key($0.a) }).count >= 3, let u = URL(string: page) {
            let slug = FoundSites.words(u.lastPathComponent).filter { $0.count > 2 && !LocationPages.listWords.contains($0) }
            if !slug.isEmpty {
                let labelled = found.filter { m in
                    let start = text.index(m.at.lowerBound, offsetBy: -30, limitedBy: text.startIndex) ?? text.startIndex
                    let before = FoundSites.words(String(text[start..<m.at.lowerBound]))
                    return slug.allSatisfy(before.contains) || before.contains(slug.joined())
                }
                if let first = labelled.first, Set(labelled.map { key($0.a) }).count == 1 {
                    return (street: first.a.0, city: first.a.1, region: first.a.2, postalCode: first.a.3)
                }
            }
        }
        return ranked(found).first
    }

    /// "New Hampshire|Illinois|…", longest first, for addresses that write the state out.
    private static let stateNames = Regions.table.values.map(\.name).sorted { $0.count > $1.count }.joined(separator: "|")

    /// The street addresses in a page's text, most often written first, each once.
    public static func textAddresses(_ html: String) -> [(street: String, city: String, region: String, postalCode: String)] {
        ranked(addressMatches(HTML.text(html)))
    }

    private static func ranked(_ found: [(a: (String, String, String, String), at: Range<String.Index>)])
        -> [(street: String, city: String, region: String, postalCode: String)] {
        var counts: [String: (Int, Int, (String, String, String, String))] = [:]
        for (i, m) in found.enumerated() {
            let key = FoundSites.streetKey(m.a.0) + "|" + m.a.3
            counts[key, default: (0, i, m.a)].0 += 1
        }
        return counts.values.sorted { ($0.0, -$0.1) > ($1.0, -$1.1) }
            .map { (street: $0.2.0, city: $0.2.1, region: $0.2.2, postalCode: $0.2.3) }
    }

    /// Every street address written in some text, in order, with where it stands.
    private static func addressMatches(_ text: String) -> [(a: (String, String, String, String), at: Range<String.Index>)] {
        let suffix = #"(?:Street|St|Road|Rd|Avenue|Ave|Boulevard|Blvd|Drive|Dr|Highway|Hwy|Parkway|Pkwy|Lane|Ln|Way|Court|Ct|Place|Pl|Circle|Cir|Plaza|Plz|Pike|Trail|Trl|Square|Sq|Terrace|Ter|Broadway|Center|Ctr|Loop|Row|Run|Expressway|Expy|Freeway|Fwy|Turnpike|Tpke|Crossing|Xing)"#
        // Written in capitals ("714 SHELBY LN, UNIT G AUSTIN, TX 78745") or with a comma before the ZIP
        // ("Austin, TX, 78745") as well, and a highway by its number ("745 N Hwy 67", "6705 US-290 E").
        // A street with its kind ("Wilson Blvd."), or, as Albuquerque writes them, only its quarter ("McLeod NE"), or
        // as Utah's grid does, two numbers ("220 W. 10600 S.", "602 East 500 South"). A suite may be two ("C & D").
        let point = #"(?:[NSEW]\b\.?|North\b|South\b|East\b|West\b)"#
        let pattern = #"(\b\d{1,6}[A-Za-z]?\s+(?:(?:(?:[A-Za-z][A-Za-z.'\-]*|\d+(?:st|nd|rd|th))\s+){0,5}?(?i:"# + suffix + #")\b\.?(?:,?\s+[NSEW]{1,2}\b)?|(?:[A-Za-z][A-Za-z.'\-]*\s+){1,4}?(?:NE|NW|SE|SW)\b|"# + point + #"\s+\d{1,6}\s+"# + point + #"|(?:[NSEW]\.?\s+)?(?i:Highway|Hwy|Route|Rte|State Road|State Route|SR|US|County Road|CR|FM)[\s\-]+\d{1,4}[A-Za-z]?(?:\s+[NSEW]{1,2}\b)?)(?:,?\s*(?i:Suite|Ste\.?|Unit|#)\s*#?\s*[A-Za-z0-9\-]+(?:\s*&\s*[A-Za-z0-9\-]+)?)?)(?:,\s*|\s+)([A-Za-z.'\- ]{2,30})(?:,\s*([A-Z]{2})|,?\s*("# + stateNames + #"))\.?,?\s+(\d{5}(?:-\d{4})?|[A-Z]\d[A-Z]\s?\d[A-Z]\d)"#
        guard let r = try? NSRegularExpression(pattern: pattern) else { return [] }
        var out: [(a: (String, String, String, String), at: Range<String.Index>)] = []
        for m in r.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            func g(_ i: Int) -> String { Range(m.range(at: i), in: text).map { String(text[$0]).trimmed } ?? "" }
            // "Bloomington, Illinois 61701" and "Chesterfield Missouri 63005" as well as "Charlotte, NC 28205".
            let state = g(3).isEmpty ? (Regions.code(slug: g(4)) ?? g(4)) : g(3)
            // "445 K Street, NW" is 445 K Street NW: the quarter of the city is part of the street.
            var street = g(1).replacingOccurrences(of: #",\s*([NSEW]{1,2})$"#, with: " $1", options: .regularExpression)
            var city = g(2)
            // The shortest street was read first; a town that still holds a street's end gives it back:
            // "3651 N St. | Peters Pkwy St. Peters" is 3651 N St. Peters Pkwy, St. Peters. Not after a comma, which
            // ends the street.
            if let end = Range(m.range(at: 1), in: text)?.upperBound, !text[end...].hasPrefix(","),
               let r = try? NSRegularExpression(pattern: #"^((?:[A-Za-z][A-Za-z.'\-]*\s+){1,4}?(?i:"# + suffix + #")\b\.?)\s+([A-Za-z.'\- ]{2,})$"#),
               let c = r.firstMatch(in: city, range: NSRange(city.startIndex..., in: city)),
               let head = Range(c.range(at: 1), in: city), let rest = Range(c.range(at: 2), in: city) {
                street += " " + String(city[head]); city = String(city[rest])
            }
            // A lettered road: "2947 Highway | K O'Fallon" is 2947 Highway K, O'Fallon.
            if street.range(of: #"(?i:\b(?:Highway|Hwy|Route|Rte|County Road)\.?)$"#, options: .regularExpression) != nil,
               let lettered = city.range(of: #"^[A-Z]{1,2}\s+(?=[A-Z])"#, options: .regularExpression) {
                street += " " + String(city[lettered]).trimmed; city = String(city[lettered.upperBound...])
            }
            guard let at = Range(m.range, in: text) else { continue }
            out.append(((street, city.trimmed, state, g(5)), at))
        }
        return out
    }
}

// MARK: HTML

public enum HTML {
    /// The value of an attribute in the inside of a tag.
    static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = #"(?:^|\s)"# + name + #"\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
        guard let r = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = r.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)) else { return nil }
        for i in 1...3 { if let rg = Range(m.range(at: i), in: tag) { return String(tag[rg]) } }
        return nil
    }

    /// The readable text of some HTML, on one line: no tags, scripts or styles, entities written out.
    public static func text(_ html: String) -> String {
        var s = html
        for tag in ["script", "style", "noscript", "svg"] {
            s = s.replacingOccurrences(of: "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)>", with: " ", options: [.regularExpression, .caseInsensitive])
        }
        s = s.replacingOccurrences(of: "<br\\s*/?>", with: ", ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        s = unescape(s)
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: " ,", with: ",")
        s = s.replacingOccurrences(of: ",(\\s*,)+", with: ",", options: .regularExpression)
        return s.trimmed
    }

    /// The HTML with every element of this kind taken out, contents and all.
    static func strip(_ tag: String, from html: String) -> String {
        html.replacingOccurrences(of: "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)>", with: " ", options: [.regularExpression, .caseInsensitive])
    }

    public static func unescape(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = s
        let named = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&nbsp;": " ",
                     "&rsquo;": "’", "&lsquo;": "‘", "&ndash;": "–", "&mdash;": "—", "&#x27;": "'", "&#038;": "&"]
        for (k, v) in named { out = out.replacingOccurrences(of: k, with: v) }
        guard let r = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") else { return out }
        let ns = out as NSString
        var result = "", last = 0
        for m in r.matches(in: out, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let hex = ns.substring(with: m.range(at: 1)) == "x"
            if let v = UInt32(ns.substring(with: m.range(at: 2)), radix: hex ? 16 : 10), let u = Unicode.Scalar(v) { result.unicodeScalars.append(u) }
            last = m.range.location + m.range.length
        }
        return result + ns.substring(from: last)
    }
}
