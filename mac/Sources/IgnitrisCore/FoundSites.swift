import Foundation

// Finding a gym's locations from its name. The app asks two places: the gym's own website (its sitemap and the
// location pages it lists, read the way search engines read them) and Apple Maps. This file holds what both
// answers become, and the rules for putting them together, without going online.
//
// Two answers are one gym only when they stand at the same address or within a few steps of each other. A shared
// name never makes two gyms one: a group's branches often share it.

/// What a found location is, as far as the sources say.
public enum SiteStatus: String, Codable, Sendable, CaseIterable {
    case open, upcoming, closed, unrelated, uncertain

    /// The heading its list goes under.
    public var title: String {
        switch self {
        case .open: "Open"
        case .upcoming: "Opening soon"
        case .closed: "Closed"
        case .unrelated: "Other businesses with this name"
        case .uncertain: "Not sure"
        }
    }
}

/// Where a location was found.
public enum SiteSource: String, Codable, Sendable, CaseIterable, Comparable {
    case website, appleMaps, file, typed

    public var label: String {
        switch self {
        case .website: "Website"
        case .appleMaps: "Apple Maps"
        case .file: "Your file"
        case .typed: "Typed"
        }
    }

    public static func < (a: SiteSource, b: SiteSource) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

/// One location found for a gym.
public struct FoundSite: Codable, Sendable, Hashable, Identifiable {
    /// Kept from the first time it was found, through later searches and once it is added: "web:lifetime.life/
    /// locations/az/gilbert", "apple:16303466523881063601" or "addr:381 e warner rd|85296".
    public var id: String
    public var name: String
    public var street: String
    public var city: String
    /// The state or province as the source writes it: "AZ".
    public var region: String
    public var postalCode: String
    /// Two letters, "US", when known.
    public var country: String
    public var latitude: Double?
    public var longitude: Double?
    /// The location's own page on the gym's website.
    public var page: String?
    /// The website a map listing points to, as a domain: "planetfitness.com".
    public var website: String?
    public var phone: String?
    public var status: SiteStatus
    public var sources: [SiteSource]
    /// Each source's own name for it: "website" → its page, "appleMaps" → Apple's identifier.
    public var sourceIDs: [String: String]
    /// Other names it goes by, for matching the location column of a member file.
    public var aliases: [String]
    /// Why it is where it is, when that isn't plain: "No website listed".
    public var note: String?

    public init(id: String = "", name: String, street: String = "", city: String = "", region: String = "",
                postalCode: String = "", country: String = "", latitude: Double? = nil, longitude: Double? = nil,
                page: String? = nil, website: String? = nil, phone: String? = nil, status: SiteStatus = .open,
                sources: [SiteSource], sourceIDs: [String: String] = [:], aliases: [String] = [], note: String? = nil) {
        self.name = name.trimmed; self.street = street.trimmed; self.city = city.trimmed; self.region = region.trimmed
        self.postalCode = postalCode.trimmed; self.country = country.trimmed; self.latitude = latitude; self.longitude = longitude
        self.page = page; self.website = website; self.phone = phone; self.status = status
        self.sources = Array(Set(sources)).sorted(); self.sourceIDs = sourceIDs; self.aliases = aliases; self.note = note
        self.id = id
        if id.isEmpty { self.id = FoundSites.makeID(self) }
    }

    public var hasAddress: Bool { !street.isEmpty && (!city.isEmpty || !postalCode.isEmpty) }

    /// One line, as the setup list shows it: "381 East Warner Rd, Gilbert, AZ".
    public var address: String {
        let place = [city, region].filter { !$0.isEmpty }.joined(separator: ", ")
        return [street, place].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// The heading it is listed under: the state's name in the US, else the region and country.
    public var area: String {
        let r = region.uppercased()
        if country.isEmpty || country == "US" { if let n = StateRules.names[r] { return n } }
        let land = country.isEmpty ? "" : (Locale(identifier: "en_US").localizedString(forRegionCode: country) ?? country)
        let parts = [region, land].filter { !$0.isEmpty }
        return parts.isEmpty ? "Somewhere not given" : parts.joined(separator: ", ")
    }
}

public enum FoundSites {
    // MARK: Identity

    /// The id a location is first given: its own page if it has one, else Apple's id for it, else its address.
    static func makeID(_ s: FoundSite) -> String {
        if let p = s.page, let key = pageKey(p) { return "web:" + key }
        if let a = s.sourceIDs[SiteSource.appleMaps.rawValue] { return "apple:" + a }
        let street = streetKey(s.street)
        if !street.isEmpty { return "addr:" + street + "|" + (s.postalCode.isEmpty ? s.city.lowercased() : s.postalCode.prefix(5).lowercased()) }
        return "name:" + words(s.name).joined(separator: " ") + "|" + s.city.lowercased()
    }

    /// A page address without its scheme, "www.", query, ending or closing slash: the same page however it is linked.
    public static func pageKey(_ page: String) -> String? {
        guard let u = URL(string: page), let host = u.host?.lowercased() else { return nil }
        var path = u.path.lowercased()
        for end in [".html", ".htm", ".php", ".aspx"] where path.hasSuffix(end) { path.removeLast(end.count) }
        while path.hasSuffix("/") { path.removeLast() }
        return domain(host) + path
    }

    /// A host without "www.": "lifetime.life".
    public static func domain(_ host: String) -> String {
        var h = host.lowercased()
        if h.hasPrefix("www.") { h.removeFirst(4) }
        return h
    }

    /// Hosts that are a listing on someone else's site, not a gym's own website.
    public static let elsewhere = ["facebook.com", "instagram.com", "linktr.ee", "yelp.com", "google.com", "goo.gl",
                                   "mindbodyonline.com", "mindbody.io", "square.site", "wixsite.com", "squarespace.com",
                                   "gyminsight.com", "business.site", "tiktok.com", "x.com", "twitter.com", "youtube.com",
                                   "classpass.com", "groupon.com", "yellowpages.com", "mapquest.com"]

    /// The gym's own website from a link, or nil when it points somewhere else.
    public static func ownSite(_ host: String?) -> String? {
        guard let host, !host.isEmpty else { return nil }
        let d = domain(host)
        return elsewhere.contains(where: { d == $0 || d.hasSuffix("." + $0) }) ? nil : d
    }

    /// Whether two websites are the same business's: clubfitness.us and www.clubfitness.us, planetfitness.com and
    /// planetfitness.ca. False when either is missing.
    /// A website named like another, longer: "cityfitnessphilly.com" is named like cityfitness.com. Not the same one.
    public static func namedLike(_ a: String, _ b: String) -> Bool {
        let x = siteName(domain(a)), y = siteName(domain(b))
        return y.count >= 6 && x.count > y.count && x.hasPrefix(y)
    }

    public static func sameWebsite(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b, !a.isEmpty, !b.isEmpty else { return false }
        return siteName(domain(a)) == siteName(domain(b))
    }

    /// The name a website goes by, without "www." or its last part: "lifetime" for lifetime.life, "planetfitness"
    /// for planetfitness.com and planetfitness.ca, "co" never.
    public static func siteName(_ domain: String) -> String {
        let parts = domain.split(separator: ".").map(String.init)
        let short = ["co", "com", "org", "net", "gov", "ac"]
        if parts.count >= 3, short.contains(parts[parts.count - 2]) { return parts[parts.count - 3] }
        return parts.count >= 2 ? parts[parts.count - 2] : domain
    }

    // MARK: Addresses

    /// Plain lower-case words, without accents; an apostrophe joins ("Gold’s" is golds).
    public static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "&", with: " and ")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static let shortWords: [String: String] = [
        "street": "st", "str": "st", "road": "rd", "avenue": "ave", "av": "ave", "boulevard": "blvd", "drive": "dr",
        "highway": "hwy", "parkway": "pkwy", "pky": "pkwy", "lane": "ln", "court": "ct", "place": "pl", "circle": "cir",
        "terrace": "ter", "trail": "trl", "square": "sq", "plaza": "plz", "expressway": "expy", "freeway": "fwy",
        "center": "ctr", "centre": "ctr", "crossing": "xing", "mount": "mt", "saint": "st", "turnpike": "tpke",
        "north": "n", "south": "s", "east": "e", "west": "w", "northeast": "ne", "northwest": "nw", "southeast": "se",
        "southwest": "sw", "first": "1st", "second": "2nd", "third": "3rd", "fourth": "4th", "fifth": "5th",
        "route": "rte", "rt": "rte", "us": "us", "state": "state", "interstate": "i",
    ]
    private static let unitWords: Set<String> = ["suite", "ste", "unit", "apt", "bldg", "building", "space", "spc", "floor",
                                                 "fl", "level", "lvl", "room", "rm", "store", "shop", "box", "lot", "pad"]

    /// A street the same way however it is written: "381 East Warner Road, Suite 100" and "381 E Warner Rd" are both
    /// "381 e warner rd". Suites, units and buildings are left out: two listings of one gym often differ there.
    /// The street without its number: "80 Old Ridgefield Rd" and "84 Old Ridgefield Road" are both "old ridgefield rd".
    public static func streetName(_ street: String) -> String {
        streetKey(street).split(separator: " ").drop { $0.first?.isNumber == true }.joined(separator: " ")
    }

    /// A street that starts with a range of numbers, as the street at each of them: "2001-2215 W Patapsco Ave" is
    /// 2001 W Patapsco Ave and 2215 W Patapsco Ave. Empty for any other street.
    static func numberRange(_ street: String) -> [String] {
        guard let r = try? NSRegularExpression(pattern: #"^\s*(\d{1,6}[A-Za-z]?)\s*[-–]\s*(\d{1,6}[A-Za-z]?)\s+(\S.*)$"#),
              let m = r.firstMatch(in: street, range: NSRange(street.startIndex..., in: street)),
              let a = Range(m.range(at: 1), in: street), let b = Range(m.range(at: 2), in: street),
              let rest = Range(m.range(at: 3), in: street) else { return [] }
        return [streetKey("\(street[a]) \(street[rest])"), streetKey("\(street[b]) \(street[rest])")]
    }

    public static func streetKey(_ street: String) -> String {
        // The street line only: "390 Hackensack Avenue, Lower Level, Suite #010" is 390 Hackensack Avenue.
        let line = street.split(separator: ",").first.map(String.init) ?? street
        var w = words(line.replacingOccurrences(of: "#", with: " unit "))
        var out: [String] = []
        var i = 0
        while i < w.count {
            // "Suite #103" is "suite unit 103" by now: every unit word, then its number.
            if unitWords.contains(w[i]) {
                while i < w.count, unitWords.contains(w[i]) { i += 1 }
                i += 1
                continue
            }
            out.append(shortWords[w[i]] ?? w[i])
            i += 1
        }
        // "Bldg 2 3701 W Northwest Hwy": a building number ahead of the street number.
        if let first = out.firstIndex(where: { $0.first?.isNumber == true }), first > 0 { out.removeFirst(first) }
        w = out
        return w.joined(separator: " ")
    }

    /// The kinds of street, as `streetKey` writes them.
    private static let streetKinds: Set<String> = ["st", "rd", "ave", "blvd", "dr", "hwy", "pkwy", "ln", "ct", "pl", "cir", "ter",
                                                   "trl", "sq", "plz", "expy", "fwy", "ctr", "xing", "tpke", "way", "loop", "row", "run"]

    private static let quarters: Set<String> = ["n", "s", "e", "w", "ne", "nw", "se", "sw"]

    /// The same street number on the same street, written two ways: "4930 McLeod NE" and "4930 McLeod Rd NE",
    /// "2499 Keith St NW" and "2499 NW Keith St", "300 Ken Mar Pkwy" and "300 Ken Mar Ind Pkwy". The number and the
    /// street's own first word have to agree; its kind and quarter may be left out or moved.
    public static func sameStreet(_ a: String, _ b: String) -> Bool {
        let ka = streetKey(a), kb = streetKey(b)
        if !ka.isEmpty, ka == kb { return true }
        let na = houseNumber(a), nb = houseNumber(b)
        guard !na.isEmpty, na == nb else { return false }
        func name(_ k: String) -> String? {
            k.split(separator: " ").dropFirst().map(String.init).first { !quarters.contains($0) && !streetKinds.contains($0) }
        }
        guard let x = name(ka), let y = name(kb) else { return false }
        return x == y
    }

    /// The street number: "381" of "381 East Warner Rd". Empty when it doesn't start with one.
    public static func houseNumber(_ street: String) -> String {
        guard let first = streetKey(street).split(separator: " ").first, first.first?.isNumber == true else { return "" }
        return String(first)
    }

    /// Metres between two points on the earth.
    public static func metres(_ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let r = 6_371_000.0, p = Double.pi / 180
        let dLat = (b.0 - a.0) * p, dLng = (b.1 - a.1) * p
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.0 * p) * cos(b.0 * p) * sin(dLng / 2) * sin(dLng / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    /// Whether two listings are the same gym: the same street at the same postcode or town, or within a few steps,
    /// or close by at the same street number. Never by name alone.
    public static func sameSite(_ a: FoundSite, _ b: FoundSite) -> Bool {
        // Apple's own id for a place is the place. A page can describe more than one gym (a list of locations), so
        // the same page is the same gym only when the two don't stand at different street numbers.
        if let x = a.sourceIDs[SiteSource.appleMaps.rawValue], x == b.sourceIDs[SiteSource.appleMaps.rawValue] { return true }
        let numbersDiffer = { let na = houseNumber(a.street), nb = houseNumber(b.street); return !na.isEmpty && !nb.isEmpty && na != nb }()
        if !numbersDiffer {
            if a.id == b.id { return true }
            for (k, v) in a.sourceIDs where b.sourceIDs[k] == v { return true }
        }
        let sa = streetKey(a.street), sb = streetKey(b.street)
        let townA = a.city.lowercased(), townB = b.city.lowercased()
        let codeA = String(a.postalCode.prefix(5)), codeB = String(b.postalCode.prefix(5))
        if !sa.isEmpty, sa == sb, (!codeA.isEmpty && codeA == codeB) || (!townA.isEmpty && townA == townB) { return true }
        // A gym written by its range of numbers on one page and by one of them on another: "2001-2215 W Patapsco
        // Ave" and "2215 W Patapsco Ave", "6475- 101H East Dobbin Rd" and "101H East Dobbin Rd".
        if (!codeA.isEmpty && codeA == codeB) || (!townA.isEmpty && townA == townB),
           numberRange(a.street).contains(sb) || numberRange(b.street).contains(sa) { return true }
        // "4930 McLeod NE" and "4930 McLeod Rd NE" in one ZIP: one leaves the kind of street out.
        if !codeA.isEmpty, codeA == codeB, sameStreet(a.street, b.street) { return true }
        // An address read from a page, with no map point, and a map listing at the same number in the same ZIP: one
        // place, its street named two ways ("10516 Katy Fwy" and "10516 IH-10 W").
        if !codeA.isEmpty, codeA == codeB, (a.latitude == nil) != (b.latitude == nil) {
            let na = houseNumber(a.street)
            if na.count >= 2, na == houseNumber(b.street) { return true }
        }
        guard let la = a.latitude, let lo = a.longitude, let lb = b.latitude, let lob = b.longitude else { return false }
        let d = metres((la, lo), (lb, lob))
        let na = houseNumber(a.street), nb = houseNumber(b.street)
        // Two numbers that differ are two places, however close: a group can have two gyms in one block.
        if !na.isEmpty, !nb.isEmpty, na != nb { return false }
        if d < 60 { return true }
        return d < 300 && !na.isEmpty && na == nb
    }

    // MARK: Putting answers together

    /// Adds one answer to the list: into the gym it is the same as, or as a new one. The gym keeps its first id;
    /// the website's name and address win over a map's, and a map's point fills in where the website has none.
    public static func merge(_ list: inout [FoundSite], _ site: FoundSite) {
        guard let i = list.firstIndex(where: { sameSite($0, site) }) else { list.append(site); return }
        list[i] = combine(list[i], site)
    }

    /// Whether a map's address of a place should stand for the one read off its website: the same house, but the
    /// website's street cut short ("2947 Highway" of 2947 Highway K) or its town an end of the map's ("Louis" of
    /// St. Louis). Text on a page can't always tell where a street ends and a town begins; a map's fields can.
    public static func mapReadsBetter(web: FoundSite, map: FoundSite) -> Bool {
        guard web.hasAddress, map.hasAddress, !map.city.isEmpty, !houseNumber(web.street).isEmpty,
              houseNumber(web.street) == houseNumber(map.street) else { return false }
        let wc = words(web.city).joined(separator: " "), mc = words(map.city).joined(separator: " ")
        if wc != mc, !wc.isEmpty, (mc.hasSuffix(" " + wc) || wc.hasSuffix(" " + mc)) { return true }
        let ws = streetKey(web.street), ms = streetKey(map.street)
        return ws != ms && ms.hasPrefix(ws + " ")
    }

    /// One gym from two listings of it: `site` added to `kept`, which keeps its id.
    public static func combine(_ kept: FoundSite, _ site: FoundSite) -> FoundSite {
        var m = kept
        let web = site.sources.contains(.website) && !m.sources.contains(.website)
        if web {
            if !site.name.isEmpty { m.aliases.append(m.name); m.name = site.name }
            if site.hasAddress {
                m.street = site.street; m.city = site.city; m.region = site.region
                m.postalCode = site.postalCode; m.country = site.country.isEmpty ? m.country : site.country
            }
            m.page = site.page ?? m.page
        } else if site.name != m.name {
            m.aliases.append(site.name)
        }
        if !m.hasAddress, site.hasAddress {
            m.street = site.street; m.city = site.city; m.region = site.region; m.postalCode = site.postalCode
            if m.country.isEmpty { m.country = site.country }
        }
        // The website's address, as a map writes it, where the page's text left it unclear.
        let map = web ? kept : (m.sources.contains(.website) && !site.sources.contains(.website) ? site : nil)
        if let map, mapReadsBetter(web: m, map: map) { m.street = map.street; m.city = map.city }
        if m.latitude == nil || (web && site.latitude != nil) { m.latitude = site.latitude ?? m.latitude; m.longitude = site.longitude ?? m.longitude }
        m.website = m.website ?? site.website
        m.phone = m.phone ?? site.phone
        m.aliases = unique(m.aliases + site.aliases, besides: m.name)
        m.sources = Array(Set(m.sources + site.sources)).sorted()
        m.sourceIDs.merge(site.sourceIDs) { old, _ in old }
        // What the gym's own website says about opening or closing beats a map; a map finding it open settles a
        // listing that was only uncertain.
        if site.sources.contains(.website), site.status == .upcoming || site.status == .closed { m.status = site.status; m.note = site.note }
        else if m.status == .uncertain, site.status == .open { m.status = .open; m.note = nil }
        return m
    }

    /// Listings put together as they arrive, quickly however many there are: each new one is compared only with
    /// those near it, at the same street or under the same source's id.
    public struct Pool: Sendable {
        public private(set) var sites: [FoundSite] = []
        private var cells: [String: [Int]] = [:]
        private var keys: [String: [Int]] = [:]

        public init() {}

        static func cell(_ lat: Double, _ lng: Double) -> (Int, Int) { (Int((lat * 200).rounded(.down)), Int((lng * 200).rounded(.down))) }

        static func keys(_ s: FoundSite) -> [String] {
            var out = ["id:" + s.id] + s.sourceIDs.map { "src:\($0.key)=\($0.value)" }
            // A street written by a range of numbers is filed under each of them too.
            for street in [streetKey(s.street)] + numberRange(s.street) where !street.isEmpty {
                if !s.postalCode.isEmpty { out.append("st:\(street)|\(s.postalCode.prefix(5))") }
                if !s.city.isEmpty { out.append("st:\(street)|\(s.city.lowercased())") }
            }
            // The street number in its ZIP: to compare an address read from a page with no map point against a map's
            // listing of the same place written another way.
            let number = houseNumber(s.street)
            if !number.isEmpty, !s.postalCode.isEmpty { out.append("no:\(number)|\(s.postalCode.prefix(5))") }
            return out
        }

        /// Where the gym a listing is the same as stands in `sites`, or nil when none is.
        public func index(of site: FoundSite) -> Int? {
            var near = Set(Self.keys(site).flatMap { keys[$0] ?? [] })
            if let lat = site.latitude, let lng = site.longitude {
                let (a, b) = Self.cell(lat, lng)
                for i in -1...1 { for j in -1...1 { near.formUnion(cells["\(a + i),\(b + j)"] ?? []) } }
            }
            return near.sorted().first { FoundSites.sameSite(sites[$0], site) }
        }

        /// Adds a listing that ties two known ones together (a map place found for a gym the website names without
        /// an address): every listing it is the same as becomes one gym, the website's first.
        public mutating func addJoining(_ site: FoundSite) {
            var near = Set(Self.keys(site).flatMap { keys[$0] ?? [] })
            if let lat = site.latitude, let lng = site.longitude {
                let (a, b) = Self.cell(lat, lng)
                for i in -1...1 { for j in -1...1 { near.formUnion(cells["\(a + i),\(b + j)"] ?? []) } }
            }
            let same = near.sorted().filter { FoundSites.sameSite(sites[$0], site) }
            guard same.count > 1 else { add(site); return }
            let keep = same.first { sites[$0].sources.contains(.website) } ?? same[0]
            var one = FoundSites.combine(sites[keep], site)
            for i in same where i != keep { one = FoundSites.combine(one, sites[i]) }
            var all = sites
            all[keep] = one
            for i in same.sorted(by: >) where i != keep { all.remove(at: i) }
            // Rebuilt, as the places of those after the removed ones have moved.
            sites = []; cells = [:]; keys = [:]
            for s in all { _ = add(s) }
        }

        /// Says how sure one gym is, without moving it.
        public mutating func mark(_ i: Int, status: SiteStatus, note: String?) {
            sites[i].status = status
            sites[i].note = note
        }

        /// Adds a listing: into the gym it is the same as, or as a new one. Returns where it is in `sites`.
        @discardableResult
        public mutating func add(_ site: FoundSite) -> Int {
            let index: Int
            if let i = self.index(of: site) {
                sites[i] = FoundSites.combine(sites[i], site)
                index = i
            } else {
                // A page that gives two gyms (two street numbers) gave them one id: the second gets its street too.
                var site = site
                if keys["id:" + site.id]?.isEmpty == false {
                    let street = streetKey(site.street).replacingOccurrences(of: " ", with: "-")
                    var id = site.id + "#" + (street.isEmpty ? "2" : street), n = 2
                    while keys["id:" + id]?.isEmpty == false { n += 1; id = site.id + "#\(n)" }
                    site.id = id
                }
                sites.append(site)
                index = sites.count - 1
            }
            let s = sites[index]
            for k in Self.keys(s) where !(keys[k]?.contains(index) ?? false) { keys[k, default: []].append(index) }
            if let lat = s.latitude, let lng = s.longitude {
                let (a, b) = Self.cell(lat, lng)
                if !(cells["\(a),\(b)"]?.contains(index) ?? false) { cells["\(a),\(b)", default: []].append(index) }
            }
            return index
        }
    }

    static func unique(_ names: [String], besides name: String) -> [String] {
        var seen: Set<String> = [words(name).joined(separator: " ")]
        return names.filter { !$0.trimmed.isEmpty && seen.insert(words($0).joined(separator: " ")).inserted }
    }

    // MARK: Names

    /// How well a listing's name fits the brand typed.
    public enum Fit: Int, Comparable, Sendable {
        case none, partial, full
        public static func < (a: Fit, b: Fit) -> Bool { a.rawValue < b.rawValue }
    }

    /// Whether a listing's name is the brand's: its words appear together in the name ("Life Time Gilbert",
    /// "LIFETIME" for "Life Time", "Orangetheory Fitness - Acworth" for "Orangetheory"); partly, when the brand's main
    /// word is there ("Elevate Interval Fitness" for "Elevate Fitness").
    public static func fit(_ name: String, brand: String, aliases: [String] = []) -> Fit {
        let n = words(name), squashed = n.joined()
        for b in [brand] + aliases {
            let bw = words(b).filter { $0 != "the" }
            guard !bw.isEmpty else { continue }
            let joined = bw.joined()
            if squashed.contains(joined) { return .full }
            if bw.count > 1, n.count >= bw.count, (0...(n.count - bw.count)).contains(where: { Array(n[$0..<($0 + bw.count)]) == bw }) { return .full }
        }
        let common: Set<String> = ["fitness", "gym", "gyms", "club", "clubs", "studio", "studios", "athletic", "athletics",
                                   "health", "wellness", "training", "the", "and", "of", "sports", "center", "centre", "yoga", "pilates"]
        let main = Set(words(brand)).subtracting(common)
        if !main.isEmpty, main.allSatisfy({ m in n.contains { $0.hasPrefix(m) } }) { return .partial }
        // The name typed with the kind of place after it, run together or not: "Lifetime fit" is partly Life Time.
        var core = words(brand).filter { !common.contains($0) }
        while core.count > 1, let last = core.last, GymSetup.isKindWord(last) { core.removeLast() }
        if !core.isEmpty, core.joined().count >= 4, squashed.contains(core.joined()) { return .partial }
        return .none
    }

    /// The business's name from one location's: "Planet Fitness" from "Planet Fitness Anchorage", "Orangetheory
    /// Fitness" from "Orangetheory Fitness - Acworth".
    public static func businessName(_ title: String, city: String) -> String {
        var t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = t.range(of: #"\s+[-–—|:]\s+|\s*[|(]"#, options: .regularExpression), r.lowerBound > t.startIndex {
            t = String(t[..<r.lowerBound])
        }
        let c = city.trimmingCharacters(in: .whitespaces)
        if !c.isEmpty, t.count > c.count + 3, t.lowercased().hasSuffix(" " + c.lowercased()) { t = String(t.dropLast(c.count + 1)) }
        if t.lowercased().hasSuffix(" at") || t.lowercased().hasSuffix(" of") { t = String(t.dropLast(3)) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What a location goes by among the business's others: "Gilbert" of "Life Time Gilbert", else its town, else
    /// its street. Never just its state: "Chuze Fitness | Arizona" is in Arizona, which the heading already says.
    public static func shortName(_ name: String, city: String, street: String, region: String, brand: String) -> String {
        let part = FoundSites.branchPart(name, brand: brand)
        let state = Regions.name(region.uppercased())?.lowercased()
        // What is left only says what kind of place it is ("Gym" of "Momentum Climbing Gym"): its town says more.
        let kind = !words(part).isEmpty && words(part).allSatisfy(kindWords.contains)
        if !part.isEmpty, !kind, part.count <= 22, part.lowercased() != state, part.lowercased() != region.lowercased(),
           FoundSites.fit(part, brand: brand) == .none { return part }
        if !city.isEmpty { return city }
        return street.isEmpty ? name : street
    }

    /// A street without its suite: "10516 Katy Fwy, Suite C & D" is 10516 Katy Fwy, "602 East 500 South Suite P103"
    /// 602 East 500 South.
    public static func streetLine(_ street: String) -> String {
        let line = street.split(separator: ",").first.map(String.init) ?? street
        let cut = line.replacingOccurrences(of: #"\s+(?i:Suite|Ste\.?|Unit|Bldg|Building|#)\s*#?\s*\S.*$"#, with: "", options: .regularExpression)
        return (cut.isEmpty ? line : cut).trimmed
    }

    /// Words that say what kind of place a gym is, never which one.
    static let kindWords: Set<String> = ["gym", "gyms", "club", "clubs", "center", "centre", "fitness", "climbing", "indoor",
                                         "health", "athletic", "athletics", "studio", "studios", "location", "the", "and"]

    /// The words of a location's name that tell it from the gym's others: "Gilbert" of "Life Time Gilbert", "Acworth"
    /// of "Orangetheory Fitness - Acworth". Empty when the name is only the brand.
    public static func branchPart(_ name: String, brand: String) -> String {
        let brandWords = Set(words(brand))
        let squashedBrand = words(brand).joined()
        let parts = name.components(separatedBy: CharacterSet(charactersIn: "-–—|:,()"))
            .map { $0.trimmed }.filter { !$0.isEmpty }
        // "Orangetheory Fitness - Acworth": the part that isn't the brand.
        if parts.count > 1, let rest = parts.first(where: { fit($0, brand: brand) == .none }) { return rest }
        // A brand written as one word or as two ("Orangetheory", "Orange Theory") is still the brand. A word only
        // inside it is not: "Des" of "Des Moines" is in "northsiDEStrength", and is the town's.
        let kept = name.split(separator: " ").map(String.init).filter { w in
            let lw = words(w).joined()
            let piece = lw.count >= 3 && (squashedBrand.hasPrefix(lw) || squashedBrand.hasSuffix(lw))
            return !lw.isEmpty && !brandWords.contains(lw) && !piece && lw != "fitness"
        }
        return kept.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " -–—|:,"))
    }

    // MARK: Which gym is this?

    /// One business that goes by the name typed, as the listings show it: its website, how many places, where.
    public struct Brand: Sendable, Hashable, Identifiable {
        /// Its website's domain, or "" for listings with none of their own.
        public var website: String
        public var name: String
        public var count: Int
        /// A few towns, most listed first: "San Francisco, CA".
        public var towns: [String]
        public var id: String { website.isEmpty ? "none:" + name : website }
    }

    /// The businesses among the listings whose names fit the brand, biggest first. Websites with the same name
    /// ("planetfitness.com", "planetfitness.ca") are one business.
    public static func brands(_ found: [FoundSite], brand: String) -> [Brand] {
        var groups: [String: [FoundSite]] = [:]
        for s in found where fit(s.name, brand: brand) != .none {
            let key = s.website.map(siteName) ?? ""
            groups[key, default: []].append(s)
        }
        return groups.map { key, sites in
            let sites = dedupe(sites)
            var hosts: [String: Int] = [:], names: [String: Int] = [:], towns: [String: Int] = [:]
            for s in sites {
                if let w = s.website { hosts[w, default: 0] += 1 }
                names[s.name, default: 0] += 1
                let t = [s.city, s.region].filter { !$0.isEmpty }.joined(separator: ", ")
                if !t.isEmpty { towns[t, default: 0] += 1 }
            }
            func top(_ d: [String: Int]) -> [String] { d.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key) }
            return Brand(website: key.isEmpty ? "" : (top(hosts).first ?? key), name: top(names).first ?? brand,
                         count: sites.count, towns: Array(top(towns).prefix(3)))
        }
        .sorted { ($0.website.isEmpty ? 0 : 1, $0.count) > ($1.website.isEmpty ? 0 : 1, $1.count) }
    }

    /// Whether to ask which business is the gym's. Not when one website has nearly all the listings that have one.
    public static func isAmbiguous(_ brands: [Brand]) -> Bool {
        let withSite = brands.filter { !$0.website.isEmpty }
        guard withSite.count > 1 else { return false }
        let total = withSite.reduce(0) { $0 + $1.count }
        return Double(withSite[0].count) < 0.8 * Double(total) || withSite[0].count < 3
    }

    /// Listings put together, as `merge` would.
    public static func dedupe(_ sites: [FoundSite]) -> [FoundSite] {
        var out: [FoundSite] = []
        for s in sites { merge(&out, s) }
        return out
    }

    /// Sorts the listings into what they are for a chosen business: its own, or another business with the name, or
    /// unsure. `websites` are the chosen business's domains.
    /// A name without a leading "The": Apple Maps finds nothing for "The Village Health Clubs" and all of them for
    /// "Village Health Clubs".
    public static func withoutThe(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t.lowercased().hasPrefix("the "), t.count > 6 else { return t }
        return String(t.dropFirst(4)).trimmingCharacters(in: .whitespaces)
    }

    /// A map listing for the company rather than a gym: "Upper Limits Midwest, Inc.", "Crunch Corporate Office".
    public static func isOffice(_ name: String) -> Bool {
        let w = words(name)
        guard let last = w.last else { return false }
        if ["inc", "llc", "corp", "corporation", "ltd", "incorporated"].contains(last) { return true }
        let text = " " + w.joined(separator: " ") + " "
        return [" corporate office ", " corporate offices ", " headquarters ", " head office ", " home office ",
                " corporate hq ", " support center "].contains { text.contains($0) }
    }

    public static func classify(_ site: FoundSite, brand: String, websites: Set<String>) -> FoundSite {
        var s = site
        guard !s.sources.contains(.website) else { return s }
        if isOffice(s.name) {
            s.status = .unrelated
            s.note = "A company’s office, not a gym"
            return s
        }
        let own = s.website.map { w in websites.contains { siteName($0) == siteName(w) } }
        let named = fit(s.name, brand: brand)
        if own == true {
            if s.status == .uncertain { s.status = .open; s.note = nil }
        } else if own == false {
            s.status = .unrelated
            s.note = "Its listing points to \(s.website ?? "another website")"
        } else if named == .full {
            if s.status == .open { s.status = .uncertain; s.note = "Its map listing has no website" }
        } else if named == .partial, Set(words(s.name)).isSubset(of: Set(words(brand))) {
            // "Orangetheory" for Orangetheory Fitness: the brand, shortened, with no website to tell.
            s.status = .uncertain
            s.note = "Its map listing has no website"
        } else {
            s.status = .unrelated
            s.note = "Its name only partly matches"
        }
        return s
    }

    // MARK: The gym's own list

    /// Names for a location, to recognise it by in the location column of a member file: its name, the part that
    /// isn't the brand ("Gilbert"), its town, and the brand and town together.
    public static func aliases(for s: FoundSite, brand: String) -> [String] {
        let part = branchPart(s.name, brand: brand)
        var out = s.aliases + [part]
        if !s.city.isEmpty { out += [s.city, brand + " " + s.city, brand + " - " + s.city] }
        return unique(out, besides: s.name)
    }

    /// The name a found location goes by in the gym's list: its own name when that tells it from the others, else
    /// the brand with its town, else with its street.
    public static func listName(_ s: FoundSite, brand: String, among all: [FoundSite]) -> String {
        listName(s, brand: brand, index: NameIndex(all))
    }

    /// Found locations by the words of their names, to name hundreds at once without comparing each with each.
    public struct NameIndex {
        var byName: [[String]: [(id: String, city: String)]] = [:]
        public init(_ sites: [FoundSite] = []) { for s in sites { add(s) } }
        public mutating func add(_ s: FoundSite) { byName[FoundSites.words(s.name), default: []].append((s.id, s.city.lowercased())) }
    }

    public static func listName(_ s: FoundSite, brand: String, index: NameIndex) -> String {
        let clash = (index.byName[words(s.name)] ?? []).filter { $0.id != s.id }
        if clash.isEmpty, !branchPart(s.name, brand: brand).isEmpty { return s.name }
        if !s.city.isEmpty, !clash.contains(where: { $0.city == s.city.lowercased() }) { return s.name + " – " + s.city }
        let street = GymSetup.street(s.street)
        return street.isEmpty ? s.name : s.name + " – " + street
    }
}

/// What Return does in the gym search when no arrow has been pressed. It adds a place only when it is sure which one
/// the owner means: Apple Maps has answered for exactly what was typed, the list has stood still a moment, and one
/// place in it fits the words, filed as a gym. Otherwise it adds nothing and says why, and the owner clicks their own.
/// A lone lookalike (another business by a like name, listed first) is never added for them, nor the words as typed.
public enum ReturnKey {
    public enum Why: String, Equatable, Sendable {
        /// Two places or more fit the words: which is theirs is the owner's to say.
        case several
        /// One fits, but Apple Maps files it as something other than a gym.
        case notAGym
        /// Apple Maps refused (asked too often) or didn't answer in time.
        case noAnswer
        /// Apple Maps answered, and nothing in the list fits the words.
        case noneFits
        /// One letter is too little to look up.
        case tooShort
    }

    public enum Then: Equatable, Sendable { case add, wait, ask(Why) }

    /// - typed: letters in the box, without the spaces round them.
    /// - fits: for each place in the list that fits what was typed, whether Apple Maps files it as a gym.
    /// - answered: Apple Maps' list for exactly what was typed is in and has stood still a moment.
    /// - refused: Apple Maps refused it, or failed.
    /// - more: another list for it is still to come (every kind of place, or the full search).
    /// - waited: Return has already waited its moment for the answer.
    /// - confirmed: the one place that fits is in Apple Maps' answer for exactly what was typed, not only left over
    ///   from the gym's own name looked up ahead. An answer without it (an empty list, as Apple Maps may send when
    ///   asked too often) says nothing for it.
    public static func decide(typed: Int, fits: [Bool], answered: Bool, refused: Bool, more: Bool, waited: Bool,
                              confirmed: Bool = true) -> Then {
        guard typed >= 2 else { return .ask(.tooShort) }
        if refused { return .ask(.noAnswer) }
        if fits.count >= 2 { return .ask(.several) }
        if !answered || more { return waited ? .ask(.noAnswer) : .wait }
        guard let one = fits.first else { return .ask(.noneFits) }
        guard confirmed else { return .ask(.noAnswer) }
        return one ? .add : .ask(.notAGym)
    }
}

// MARK: - The business of a clicked location

public extension FoundSites {
    /// Words after a business's name that only say which of its locations this is: "Downtown", "North", "Express".
    static let localWords: Set<String> = ["downtown", "uptown", "midtown", "north", "south", "east", "west", "northeast",
                                          "northwest", "southeast", "southwest", "central", "express", "plaza", "village",
                                          "square", "heights", "station", "crossing", "commons", "landing"]

    /// The business's name from one location's listing, for finding its others: what the location is called with the
    /// part that only says which location it is taken off.
    /// - "Orangetheory Fitness - Acworth", "Planet Fitness Anchorage" (its town), "Iron Gym Downtown", "Brax Fitness
    ///   at The Yards": the part before.
    /// - With its website known, the first words that spell the website's name: "VASA Fitness" of "VASA Fitness
    ///   Sandy" for vasafitness.com, "Life Time" of "Life Time South Jordan", "Lifetime" of "Lifetime Fitness Cherry
    ///   Creek" for lifetime.life.
    static func businessName(_ title: String, city: String, website: String?) -> String {
        var t = businessName(title, city: city)
        if let website, !website.isEmpty {
            let site = siteName(domain(website)).filter { $0.isLetter || $0.isNumber }
            let tokens = t.split(whereSeparator: \.isWhitespace).map(String.init)
            var joined = ""
            for (k, token) in tokens.enumerated() {
                joined += words(token).joined()
                if joined == site, site.count >= 3 { return tokens[...k].joined(separator: " ") }
                if !site.hasPrefix(joined) { break }
            }
        }
        // "… at The Yards", "… @ Midtown": a place inside a place.
        if let r = t.range(of: #"\s+(?i:at|@)\s+\S"#, options: .regularExpression), r.lowerBound > t.startIndex {
            let before = String(t[..<r.lowerBound])
            if words(before).contains(where: { !kindWords.contains($0) }) { t = before }
        }
        // A word that only says which location, at the end, while a word of the name is left.
        var tokens = t.split(whereSeparator: \.isWhitespace).map(String.init)
        while tokens.count > 1, let last = tokens.last.map({ words($0).joined() }), localWords.contains(last),
              words(tokens.dropLast().joined(separator: " ")).contains(where: { !kindWords.contains($0) }) {
            tokens.removeLast()
        }
        return tokens.joined(separator: " ")
    }

    /// Whether a location is one of these: the same gym (`sameSite`), or a place within 400 m at the same street
    /// number, the way a website and a map write one address differently.
    static func isAmong(_ s: FoundSite, _ list: [FoundSite]) -> Bool {
        if list.contains(where: { sameSite($0, s) }) { return true }
        guard let la = s.latitude, let lo = s.longitude else { return false }
        let n = houseNumber(s.street)
        return list.contains { o in
            guard let a = o.latitude, let b = o.longitude, metres((la, lo), (a, b)) < 400 else { return false }
            let m = houseNumber(o.street)
            return n.isEmpty || m.isEmpty || n == m
        }
    }
}

/// How far the search for a clicked location's business has got, as the owner is told it.
public enum Reach: Equatable, Sendable {
    /// Still looking.
    case looking
    /// Only the one clicked. Confirmed when everything asked answered; partial when something didn't (Apple Maps
    /// refused, the website turned the app away or didn't load, the search was stopped).
    case single(confirmed: Bool)
    /// The one clicked and this many more, in all.
    case group(Int, confirmed: Bool)

    /// - working: still searching.
    /// - others: open locations found besides the one clicked.
    /// - failed: something asked didn't answer, or was left out.
    public static func of(working: Bool, others: Int, failed: Bool) -> Reach {
        if working { return .looking }
        return others == 0 ? .single(confirmed: !failed) : .group(others + 1, confirmed: !failed)
    }
}

public extension FoundSites {
    /// A place known only by its name and its address on one line ("10220 S River Heights Dr, South Jordan, UT
    /// 84095, United States"): its street, town, state and postcode, as far as the line says them.
    static func fromLine(name: String, address: String) -> FoundSite {
        var parts = address.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if let last = parts.last, ["united states", "usa", "us", "canada"].contains(last.lowercased()) { parts.removeLast() }
        let region = StateRules.state(in: address) ?? ""
        var street = "", city = "", postal = ""
        if let last = parts.last, let zip = last.range(of: #"\b\d{5}(-\d{4})?\b|\b[A-Z]\d[A-Z] ?\d[A-Z]\d\b"#, options: .regularExpression) {
            postal = String(last[zip])
        }
        // The state's part ("UT 84095") last; the town before it; the street first, when it has a number.
        let stateLast = parts.last.map { p in !region.isEmpty && (p.uppercased().hasPrefix(region.uppercased()) || p.split(separator: " ").count <= 3 && !postal.isEmpty) } ?? false
        let body = stateLast ? Array(parts.dropLast()) : parts
        if let first = body.first, first.contains(where: \.isNumber) {
            street = first
            if body.count >= 2 { city = body[body.count - 1] }
        } else if body.count >= 1, stateLast {
            city = body[body.count - 1]
        }
        return FoundSite(name: name, street: street, city: city, region: region, postalCode: postal, sources: [])
    }
}
