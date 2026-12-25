import Foundation
import MapKit
import IgnitrisCore

/// Made-up gym businesses for the click test (`--network-cases`, with `--preview-data`), answering in place of
/// Apple Maps and the web, so every click can be checked against what is really there. Each seed makes businesses
/// never seen before: names, towns, streets and websites all made up. Off unless the test turns it on.
///
/// - chain: dozens of clubs across many states, each with a page on its website (a sitemap, schema.org addresses);
/// - regional: a dozen in two or three neighbouring states; small: three to five in one area;
/// - single: one gym with a website that lists no others; bare: one gym with no website, and another gym of the
///   same name far away;
/// - lookalike: two gyms named like the chain, with a website of their own, far from all of the chain's;
/// - moved: two gyms whose old website now leads to the chain's (as if bought), which doesn't list them;
/// - blocked: a handful whose website turns programs away, found on the map only.
///
/// Moods: `calm` answers at once; `slow` answers Maps searches in about a second and a clicked place's listing in
/// six (past the two and a half a click waits); `flaky` refuses every fifth Maps search as Apple does when asked too often,
/// gives no listing for every third click, and fails some pages once or for good.
@MainActor
final class FinderWorld {
    static var current: FinderWorld?

    enum Mood: String { case calm, slow, flaky }
    enum Kind: String, CaseIterable { case chain, regional, small, single, bare, lookalike, moved, blocked, rapidA, rapidB }

    struct Business {
        let kind: Kind
        let name: String
        let website: String?
        /// Where its old website now leads.
        var leadsTo: String? = nil
        var blocked = false
        /// The path its location pages are under ("locations", "clubs", "gyms").
        var under = "locations"
        var sites: [FoundSite] = []
    }

    let seed: UInt64
    let mood: Mood
    private(set) var businesses: [Business] = []
    /// Same-name gyms that are no business's of the test: the bare gym's namesake far away.
    private(set) var strangers: [FoundSite] = []
    private var rng: Rng
    /// Whether it answers what is typed too. The Return test's doesn't: that test has a list of its own, which
    /// answers, stalls or refuses as each case needs (`PlaceSearch.StandIn`).
    let answersTyping: Bool
    private(set) var searches = 0, fetches = 0, refused = 0, listingsAsked = 0
    private var hits: [String: FoundSite] = [:]
    /// Where the person at the Mac is: the middle of the country unless the test says.
    var user: (Double, Double) = (39.5, -98.35)

    init(seed: UInt64, mood: Mood) {
        self.seed = seed
        self.mood = mood
        answersTyping = true
        rng = Rng(seed)
        make()
    }

    /// The Return test's world: the places its list shows (`PlaceSearch.standInPlaces`), with everything a click on
    /// one of them goes on to ask. Four of them are Life Time's, whose website lists three more clubs that are nowhere
    /// but here, so what comes in after a click can be told from anything real. Richfield's "Life Time Fitness" is
    /// not one of them, though its old website now leads to theirs, and neither is VASA.
    init(returnTest places: [(hit: PlaceHit, site: String)]) {
        seed = 0
        mood = .calm
        answersTyping = false
        rng = Rng(0)
        let points = ["Richfield": (38.7830, -112.0840), "South Jordan": (40.5560, -111.9080), "Henderson": (36.0330, -115.0860),
                      "Denver": (39.7120, -104.9410), "Peoria": (33.7010, -112.2010), "Sandy": (40.6090, -111.8530)]
        func gym(_ name: String, _ street: String, _ city: String, _ region: String, _ at: (Double, Double), _ website: String) -> FoundSite {
            var s = FoundSite(name: name, street: street, city: city, region: region, postalCode: "", country: "US",
                              latitude: at.0, longitude: at.1, website: website, status: .open, sources: [.appleMaps])
            s.id = "world:return:\(street), \(city)"
            s.sourceIDs = [SiteSource.appleMaps.rawValue: s.id]
            return s
        }
        var byWebsite: [String: [FoundSite]] = [:]
        for p in places {
            let a = p.hit.address.components(separatedBy: ", ")
            guard a.count == 3, let at = points[a[1]] else { fatalError("The Return test has no point for \(p.hit.address)") }
            let s = gym(p.hit.title, a[0], a[1], a[2], at, p.site)
            hits[p.hit.id] = s
            byWebsite[p.site, default: []].append(s)
        }
        let more = [gym("Life Time Korville", "410 Harbor Dr", "Korville", "UT", (41.1600, -112.0200), "lifetime.life"),
                    gym("Life Time Brinport", "88 Mill Pond Rd", "Brinport", "NV", (39.5400, -119.8000), "lifetime.life"),
                    gym("Life Time Veldale", "2300 Station Way", "Veldale", "TX", (32.9000, -97.0400), "lifetime.life")]
        businesses = [
            Business(kind: .chain, name: "Life Time", website: "lifetime.life", sites: (byWebsite["lifetime.life"] ?? []) + more),
            Business(kind: .moved, name: "Life Time Fitness", website: "lifetimefitness.com", leadsTo: "lifetime.life", sites: byWebsite["lifetimefitness.com"] ?? []),
            Business(kind: .single, name: "VASA Fitness", website: "vasafitness.com", sites: byWebsite["vasafitness.com"] ?? []),
        ]
    }

    var listings: [FoundSite] { businesses.flatMap(\.sites) + strangers }

    func business(_ kind: Kind) -> Business? { businesses.first { $0.kind == kind } }

    /// Whose a listing is.
    func owner(of s: FoundSite) -> Business? { businesses.first { b in b.sites.contains { FoundSites.sameSite($0, s) } } }

    /// A branch of the business to click: any of them, by the seed.
    func target(_ b: Business, avoiding: [FoundSite] = []) -> FoundSite {
        let free = b.sites.filter { s in !avoiding.contains { FoundSites.sameSite($0, s) } }
        let from = free.isEmpty ? b.sites : free
        return from[Int(rng.next() % UInt64(from.count))]
    }

    /// What a person types for it: the business's first word and the start of the town.
    /// What an owner types for a branch: the first word of the name and the start of the town, long enough that it
    /// can't be read as a word of any gym's name ("Stre" fits "Strength" as well as "Strellton").
    func typing(for s: FoundSite) -> String {
        let first = s.name.split(separator: " ").first.map(String.init) ?? s.name
        let nameWords = Set(listings.flatMap { FoundSites.words($0.name) })
        var n = 4
        while n < s.city.count, nameWords.contains(where: { $0.hasPrefix(FoundSites.words(String(s.city.prefix(n))).last ?? "") }) { n += 1 }
        return first + " " + String(s.city.prefix(n))
    }

    var summary: String {
        businesses.map { b in "\(b.kind.rawValue): \(b.name) (\(b.sites.count), \(b.website ?? "no website")\(b.leadsTo.map { " → " + $0 } ?? "")\(b.blocked ? ", turns programs away" : ""))" }
            .joined(separator: "; ") + "; \(strangers.count) namesake far away"
    }

    // MARK: Making them

    private static let starts = ["Kor", "Vel", "Brin", "Tal", "Mor", "Quen", "Dra", "Sel", "Orv", "Pell", "Zan", "Thal", "Wyn", "Bex",
                                 "Cael", "Dun", "Fen", "Gar", "Isk", "Jor", "Lum", "Nev", "Ost", "Prax", "Rook", "Sab", "Tor", "Ulm",
                                 "Vor", "Yar", "Hux", "Kesh", "Lorn", "Merr", "Nox", "Pim", "Rask", "Strell", "Tavv", "Wend"]
    private static let ends = ["vath", "dris", "ton", "mere", "holt", "wick", "ridge", "stone", "ford", "lyn", "dale", "crest",
                               "haven", "field", "gate", "mont", "ley", "brook", "shaw", "wyn"]
    private static let kinds = ["Fitness", "Strength", "Athletic Club", "Gym", "Training", "Barbell"]
    private static let townEnds = ["ville", "port", "field", "burg", "ton", "wood", " Springs", " Falls", "dale", " Heights", "mouth", " Creek"]
    private static let streets = ["Main St", "Oak Ave", "Lake St", "River Rd", "Park Blvd", "Grand Ave", "Elm St", "Market St",
                                  "Cedar Ln", "Hill Rd", "Mill Pond Rd", "Union St", "Ridge Pkwy", "Harbor Dr", "Station Way"]
    private static let states = ["AL", "AZ", "AR", "CA", "CO", "CT", "DE", "FL", "GA", "ID", "IL", "IN", "IA", "KS", "KY", "LA", "ME",
                                 "MD", "MA", "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH", "OK",
                                 "OR", "PA", "RI", "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV", "WI", "WY"]
    private static let localWords = ["Downtown", "North", "South", "East", "West", "Express", "Central", "Uptown"]
    private static let insides = ["The Commons", "Station Square", "The Yards", "Riverside Plaza", "Old Mill"]

    private var usedWords = Set<String>(), usedTowns = Set<String>()

    private func word() -> String {
        while true {
            let w = Self.starts[pick(Self.starts.count)] + Self.ends[pick(Self.ends.count)]
            if usedWords.insert(w).inserted { return w }
        }
    }

    private func town() -> String {
        while true {
            let t = Self.starts[pick(Self.starts.count)] + Self.townEnds[pick(Self.townEnds.count)].lowercased().replacingOccurrences(of: " s", with: " S")
                .replacingOccurrences(of: " f", with: " F").replacingOccurrences(of: " h", with: " H").replacingOccurrences(of: " c", with: " C")
            if usedTowns.insert(t).inserted { return t }
        }
    }

    private func pick(_ n: Int) -> Int { Int(rng.next() % UInt64(max(1, n))) }
    private func between(_ a: Double, _ b: Double) -> Double { a + (b - a) * Double(rng.next() % 10_000) / 10_000 }

    /// A gym in this state near this point, listed on the map under a name that often says which location it is.
    private func site(_ name: String, website: String?, state: String, near p: (Double, Double), spread: Double, page: String? = nil) -> FoundSite {
        let t = town()
        let number = 100 + pick(9800)
        let street = "\(number) \(Self.streets[pick(Self.streets.count)])"
        let listed: String
        switch pick(10) {
        case 0, 1, 2: listed = name
        case 3, 4, 5: listed = name + " " + t
        case 6: listed = name + " - " + t
        case 7, 8: listed = name + " " + Self.localWords[pick(Self.localWords.count)]
        default: listed = name + " at " + Self.insides[pick(Self.insides.count)]
        }
        let postal = String(format: "%05d", 10_000 + pick(89_000))
        var s = FoundSite(name: listed, street: street, city: t, region: state, postalCode: postal, country: "US",
                          latitude: p.0 + between(-spread, spread), longitude: p.1 + between(-spread * 1.3, spread * 1.3),
                          website: website, status: .open, sources: [.appleMaps])
        s.id = "world:\(seed):\(usedTowns.count)"
        s.sourceIDs = [SiteSource.appleMaps.rawValue: s.id]
        return s
    }

    private func make() {
        // The chain: across many states.
        let chainWord = word(), chainKind = Self.kinds[pick(Self.kinds.count)]
        let chainSite = chainWord.lowercased() + (pick(2) == 0 ? ".fit" : chainKind.split(separator: " ")[0].lowercased() + ".com")
        var chain = Business(kind: .chain, name: chainWord + " " + chainKind, website: chainSite, under: "locations")
        let chainStates = Array(Self.states.shuffled(using: &rng).prefix(10 + pick(10)))
        let chainCount = 45 + pick(26)
        for k in 0..<chainCount {
            let st = chainStates[k % chainStates.count]
            guard let c = Regions.point(st) else { continue }
            // Some listings give no website; the website still lists them.
            chain.sites.append(site(chain.name, website: pick(10) == 0 ? nil : chainSite, state: st, near: c, spread: 1.4))
        }
        businesses.append(chain)

        // A regional group in a part of the country the chain isn't.
        func farFromChain(_ p: (Double, Double), _ km: Double) -> Bool {
            chain.sites.allSatisfy { s in FoundSites.metres(p, (s.latitude!, s.longitude!)) > km * 1000 }
        }
        func freeState(_ km: Double) -> String {
            let order = Self.states.shuffled(using: &rng)
            return order.first { st in Regions.point(st).map { farFromChain($0, km) } ?? false } ?? order[0]
        }
        func group(_ kind: Kind, count: Int, spread: Double, under: String, state: String? = nil) -> Business {
            let w = word(), k = Self.kinds[pick(Self.kinds.count)]
            let website = w.lowercased() + k.split(separator: " ")[0].lowercased() + ".com"
            var b = Business(kind: kind, name: w + " " + k, website: website, under: under)
            let st = state ?? freeState(300)
            let c = Regions.point(st) ?? (39, -98)
            for _ in 0..<count { b.sites.append(site(b.name, website: website, state: st, near: c, spread: spread)) }
            return b
        }
        businesses.append(group(.regional, count: 8 + pick(7), spread: 2.4, under: "clubs"))
        businesses.append(group(.small, count: 3 + pick(3), spread: 0.6, under: "gyms"))
        var single = group(.single, count: 1, spread: 0.3, under: "locations")
        single.sites[0].name = single.name
        businesses.append(single)
        // One gym with no website, and another of the same name far from it.
        let bareName = word() + " " + Self.kinds[pick(Self.kinds.count)]
        let bareState = freeState(300)
        let bareAt = Regions.point(bareState) ?? (39, -98)
        var bare = Business(kind: .bare, name: bareName, website: nil)
        var one = site(bareName, website: nil, state: bareState, near: bareAt, spread: 0.3)
        one.name = bareName
        bare.sites = [one]
        businesses.append(bare)
        let away = Self.states.shuffled(using: &rng).first { st in
            Regions.point(st).map { FoundSites.metres($0, bareAt) > 900_000 } ?? false
        } ?? "ME"
        var namesake = site(bareName, website: nil, state: away, near: Regions.point(away) ?? (44, -69), spread: 0.3)
        namesake.name = bareName
        strangers = [namesake]
        // Gyms named like the chain, with a website of their own, far from all of the chain's.
        let lookState = freeState(500)
        var look = Business(kind: .lookalike, name: chain.name, website: chainWord.lowercased() + "club.com", under: "locations")
        for _ in 0..<2 { look.sites.append(site(chain.name, website: look.website, state: lookState, near: Regions.point(lookState) ?? (39, -98), spread: 0.4)) }
        businesses.append(look)
        // Two gyms whose old website now leads to the chain's, which doesn't list them.
        var moved = group(.moved, count: 2, spread: 0.4, under: "locations", state: freeState(300))
        moved.leadsTo = chainSite
        businesses.append(moved)
        var blocked = group(.blocked, count: 5 + pick(4), spread: 0.9, under: "locations")
        blocked.blocked = true
        businesses.append(blocked)
        businesses.append(group(.rapidA, count: 4 + pick(3), spread: 0.8, under: "gyms"))
        businesses.append(group(.rapidB, count: 6 + pick(4), spread: 1.6, under: "clubs"))
    }

    // MARK: Apple Maps, made up

    private func wait(_ calm: Double, _ slow: Double, _ flaky: Double) async {
        let s = mood == .calm ? calm : mood == .slow ? slow : flaky
        try? await Task.sleep(for: .milliseconds(Int(s * 1000 * between(0.7, 1.3))))
    }

    private static func fits(_ l: FoundSite, _ q: String) -> Bool {
        let qw = FoundSites.words(q)
        guard !qw.isEmpty else { return false }
        let name = FoundSites.words(l.name), all = name + FoundSites.words(l.city) + FoundSites.words(l.street)
        return qw.allSatisfy { w in all.contains { $0.hasPrefix(w) } } && qw.contains { w in name.contains { $0.hasPrefix(w) } }
    }

    private func distance(_ s: FoundSite, _ p: (Double, Double)) -> Double {
        guard let la = s.latitude, let lo = s.longitude else { return .infinity }
        return FoundSites.metres((la, lo), p)
    }

    func search(area: MapsArea?, filtered: Bool, query: String) async throws -> (sites: [FoundSite], raw: Int, notGyms: Set<String>) {
        searches += 1
        await wait(0.08, 0.7, 0.12)
        if mood == .flaky, searches % 5 == 0 { refused += 1; throw MKError(.loadingThrottled) }
        var got = listings.filter { Self.fits($0, query) }
        if let area { got = got.filter { area.contains($0) } }
        let middle = area.map { (($0.south + $0.north) / 2, ($0.west + $0.east) / 2) } ?? user
        got.sort { distance($0, middle) < distance($1, middle) }
        let out = Array(got.prefix(25))
        return (out, out.count, [])
    }

    /// Apple Maps' quick list as the owner types.
    func complete(_ typed: String) -> [PlaceHit] {
        let got = listings.filter { GymSetup.placeFits(title: $0.name, address: $0.address, typed: typed) }
            .sorted { distance($0, user) < distance($1, user) }.prefix(8)
        return got.map { l in
            let h = PlaceHit(id: PlaceSearch.key(l.name + " | " + l.address), title: l.name, address: l.address)
            hits[h.id] = l
            return h
        }
    }

    var completeWait: Double { mood == .slow ? 1.2 : 0.25 }

    func website(forHit id: String) -> String? { hits[id].map { $0.website ?? "" } }

    /// A clicked place's own listing.
    func resolve(_ hit: PlaceHit, refusing: Bool = false) async -> FoundSite? {
        listingsAsked += 1
        // The networks test sets its own refusals, by its mood.
        if refusing, !answersTyping { refused += 1; return nil }
        await wait(0.15, 6.0, 0.5)
        if mood == .flaky, listingsAsked % 3 == 0 { return nil }
        return hits[hit.id]
    }

    func identify(_ site: FoundSite) async -> FoundSite? {
        listingsAsked += 1
        await wait(0.15, 5.0, 0.5)
        if mood == .flaky, listingsAsked % 3 == 0 { return nil }
        return listings.first { FoundSites.sameSite($0, site) }
            ?? listings.first { FoundSites.fit($0.name, brand: FoundSites.businessName(site.name, city: site.city)) == .full
                && !FoundSites.houseNumber(site.street).isEmpty && FoundSites.houseNumber($0.street) == FoundSites.houseNumber(site.street) }
    }

    func geocode(_ line: String) async -> (Double, Double)? {
        await wait(0.08, 0.5, 0.12)
        return listings.first { line.contains($0.street) && line.contains($0.city) }.flatMap { s in s.latitude.map { ($0, s.longitude!) } }
    }

    // MARK: The web, made up

    /// A page's path for a gym: "/locations/oh/millbrook-120-oak-st".
    private func path(_ b: Business, _ s: FoundSite) -> String {
        let slug = (s.city + " " + s.street).lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        return b.under == "locations" ? "/locations/\(s.region.lowercased())/\(slug)" : "/\(b.under)/\(slug)"
    }

    private func jsonLD(_ b: Business, _ s: FoundSite, host: String) -> String {
        let name = b.name + " " + s.city
        return """
        {"@context":"https://schema.org","@type":"ExerciseGym","name":"\(name)","url":"https://\(host)\(path(b, s))",\
        "address":{"@type":"PostalAddress","streetAddress":"\(s.street)","addressLocality":"\(s.city)","addressRegion":"\(s.region)",\
        "postalCode":"\(s.postalCode)","addressCountry":"US"},"geo":{"@type":"GeoCoordinates","latitude":\(s.latitude!),"longitude":\(s.longitude!)}}
        """
    }

    private static func stable(_ s: String) -> UInt64 { s.utf8.reduce(1469598103934665603) { ($0 ^ UInt64($1)) &* 1099511628211 } }
    private var failedOnce = Set<String>()

    func fetch(_ url: URL) async throws -> (Data, URLResponse) {
        fetches += 1
        await wait(0.03, 0.2, 0.05)
        guard var host = url.host?.lowercased() else { throw URLError(.badURL) }
        var domain = FoundSites.domain(host)
        var p = url.path.isEmpty ? "/" : url.path
        // An old website leads to the one it now belongs to, page for page.
        if let from = businesses.first(where: { $0.website == domain }), let to = from.leadsTo {
            domain = to
            host = "www." + to
        }
        guard let b = businesses.first(where: { $0.website == domain && $0.leadsTo == nil }) else { throw URLError(.cannotFindHost) }
        let at = URL(string: "https://\(host)\(p)")!
        func answer(_ code: Int, _ body: String) -> (Data, URLResponse) {
            (Data(body.utf8), HTTPURLResponse(url: at, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/html"])!)
        }
        if p.hasSuffix("/") && p.count > 1 { p.removeLast() }
        if p == "/robots.txt" {
            return answer(200, b.blocked ? "User-agent: *\nDisallow: /\n" : "User-agent: *\nAllow: /\nSitemap: https://\(host)/sitemap.xml\n")
        }
        if b.blocked { return answer(403, "Forbidden") }
        if p == "/sitemap.xml" {
            let pages = b.kind == .single ? ["/", "/about"] : b.sites.map { path(b, $0) }
            return answer(200, "<?xml version=\"1.0\"?><urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">"
                          + pages.map { "<url><loc>https://\(host)\($0)</loc></url>" }.joined() + "</urlset>")
        }
        if p == "/" || p == "/about" {
            return answer(200, "<html><head><title>\(b.name)</title></head><body><h1>\(b.name)</h1><p>Train with us.</p></body></html>")
        }
        guard let s = b.sites.first(where: { path(b, $0) == p }) else { return answer(404, "Not found") }
        if mood == .flaky {
            let h = Self.stable(p)
            if h % 31 == 0 { return answer(500, "Error") }
            if h % 9 == 0, failedOnce.insert(p).inserted { return answer(503, "Busy") }
        }
        return answer(200, "<html><head><script type=\"application/ld+json\">\(jsonLD(b, s, host: host))</script></head><body><h1>\(b.name) \(s.city)</h1></body></html>")
    }

    /// SplitMix64: the same businesses for the same seed.
    struct Rng: RandomNumberGenerator {
        var state: UInt64
        init(_ seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
