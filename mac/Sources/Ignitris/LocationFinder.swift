import Foundation
import MapKit
import IgnitrisCore

// Finding all of a gym's locations from its name, for the "Where are your gyms?" question.
//
// 1. Apple Maps is asked for the name, once across the country and once anywhere. The listings that fit the name
//    point to the business's website; when they point to several unrelated businesses, the owner says which is theirs
//    (or types its website), and only then.
// 2. The business's own website is read the way search engines read it: its robots.txt first (a site that says no,
//    or that turns programs away, is left alone), then its sitemap, then each location page's schema.org data.
// 3. Apple Maps is asked again, area by area, around every location found and across the country for a big chain,
//    to find the ones a website leaves out and confirm the rest. It answers about 50 questions a minute, so the
//    finder asks 40.
//
// What goes out: the name typed, the website, and the areas searched. Nothing about members. Nothing is added to the
// gym's list until the owner confirms.

/// Keeps Apple Maps searches under its limit: about 50 a minute, measured on 13 December 2026.
actor MapsPacer {
    static let shared = MapsPacer()
    private var times: [Date] = []
    private var perMinute = 40

    /// How long a minute is: shorter only for the made-up businesses of the click test.
    private var window: TimeInterval = 60

    /// For tests: a different pace.
    func setPace(_ n: Int) { perMinute = max(1, n) }
    func setWindow(_ seconds: TimeInterval) { window = max(1, seconds) }

    func slot() async throws {
        while true {
            try Task.checkCancellation()
            let now = Date()
            times.removeAll { now.timeIntervalSince($0) > window }
            if times.count < perMinute { times.append(now); return }
            try await Task.sleep(for: .seconds(max(0.2, window + 0.5 - now.timeIntervalSince(times[0]))))
        }
    }

    /// Apple Maps said too many: wait a whole minute before the next.
    func throttled() { times = Array(repeating: Date(), count: perMinute) }
}

/// A box on the map: south to north, west to east.
struct MapsArea: Hashable, Sendable {
    var south: Double, north: Double, west: Double, east: Double
    var depth = 0

    var key: String { String(format: "%.3f,%.3f,%.3f,%.3f", south, north, west, east) }
    var region: MKCoordinateRegion {
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (south + north) / 2, longitude: (west + east) / 2),
                           span: MKCoordinateSpan(latitudeDelta: north - south, longitudeDelta: east - west))
    }
    func contains(_ s: FoundSite) -> Bool {
        guard let la = s.latitude, let lo = s.longitude else { return false }
        return la >= south && la < north && lo >= west && lo < east
    }
    var quarters: [MapsArea] {
        let mLat = (south + north) / 2, mLng = (west + east) / 2
        return [MapsArea(south: south, north: mLat, west: west, east: mLng, depth: depth + 1),
                MapsArea(south: south, north: mLat, west: mLng, east: east, depth: depth + 1),
                MapsArea(south: mLat, north: north, west: west, east: mLng, depth: depth + 1),
                MapsArea(south: mLat, north: north, west: mLng, east: east, depth: depth + 1)]
    }

    /// The 2° square a point is in.
    static func square(_ lat: Double, _ lng: Double) -> MapsArea {
        let s = (lat / 2).rounded(.down) * 2, w = (lng / 2).rounded(.down) * 2
        return MapsArea(south: s, north: s + 2, west: w, east: w + 2)
    }

    /// The 2° box with a point in its middle: the neighbours of a gym near the edge of its square.
    static func around(_ lat: Double, _ lng: Double) -> MapsArea {
        MapsArea(south: lat - 1, north: lat + 1, west: lng - 1, east: lng + 1)
    }

    /// A country in areas small enough that one search with room to spare covers a town's gyms of one name.
    static func country(_ code: String) -> [MapsArea] {
        let boxes: [String: [(Double, Double, Double, Double)]] = [
            "US": [(24, 50, -125, -66), (51, 72, -170, -129), (18.5, 22.5, -161, -154)],
            "CA": [(42, 61, -141, -52)], "GB": [(49.8, 59, -8.5, 2)], "AU": [(-44, -10, 112, 154)],
            "IE": [(51.3, 55.5, -10.7, -5.9)], "NZ": [(-47.5, -34, 166, 179)], "MX": [(14.5, 32.8, -118, -86.5)],
        ]
        var out: [MapsArea] = []
        for (s, n, w, e) in boxes[code] ?? boxes["US"]! {
            let rows = max(1, Int(((n - s) / 6).rounded(.up))), cols = max(1, Int(((e - w) / 8).rounded(.up)))
            for r in 0..<rows { for c in 0..<cols {
                let south = s + Double(r) * (n - s) / Double(rows), west = w + Double(c) * (e - w) / Double(cols)
                out.append(MapsArea(south: south, north: south + (n - s) / Double(rows), west: west, east: west + (e - w) / Double(cols)))
            } }
        }
        return out
    }
}

@MainActor @Observable
final class LocationFinder {
    enum Stage: Equatable { case idle, resolving, scouting, choosing, finding, finished, stopped }

    /// How far reading one website got.
    struct WebRead: Equatable {
        enum State: Equatable { case looking, blocked(String), noList, reading, done, stopped }
        var site: String
        var state: State = .looking
        var listed = 0
        var read = 0
        var failed = 0
        /// Pages of its list of locations read so far (its states and towns).
        var directoryRead = 0
        /// The website's own count of its locations in each state or province ("Illinois (113)"), when it gives one.
        var counts: [String: Int] = [:]
    }

    private(set) var stage: Stage = .idle
    private(set) var brand = ""
    /// The businesses that go by the name, when the owner has to say which is theirs.
    private(set) var brands: [FoundSites.Brand] = []
    /// Their listings, to tell them apart by town.
    private(set) var scouted: [FoundSite] = []
    /// The websites of the business chosen; "" stands for its listings with no website.
    private(set) var chosen: Set<String> = []
    /// Every location found, sorted into open, opening soon, closed, other businesses and not sure.
    private(set) var found: [FoundSite] = []
    private(set) var web: [WebRead] = []
    private(set) var areasPlanned = 0
    private(set) var areasSearched = 0
    private(set) var areasLeft = 0
    private(set) var mapsWaiting = false
    private(set) var mapsFailed = 0
    /// Times Apple Maps said too many searches, and the areas left out because the website's own list was whole.
    private(set) var mapsThrottled = 0
    private(set) var areasLeftToWebsite = 0
    /// Something went wrong that the owner should know, in a sentence.
    private(set) var problem: String?

    @ObservationIgnored private var pool = FoundSites.Pool()
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var typedSite: String?
    /// Whether Apple Maps files any of the business's places as something other than a gym. Its areas are then
    /// searched for every kind of place by the name, not gyms only.
    @ObservationIgnored private var anyKind = false
    /// The known website's reading, started while the business is still being made sure of.
    @ObservationIgnored private var early: (site: String, task: Task<Void, Never>)?
    @ObservationIgnored private var hosts: [String: String] = [:]
    @ObservationIgnored private var doneAreas = Set<String>()
    @ObservationIgnored private var donePages = Set<String>()
    @ObservationIgnored private var lastPublish = Date.distantPast
    /// Which search this is. Work from an earlier one (a name changed, or Stop) that finishes late is thrown away.
    @ObservationIgnored private var run = 0
    /// Each website host's robots.txt, once read; a host that turned the app away or couldn't be reached has none.
    @ObservationIgnored private var robotsByHost: [String: Robots] = [:]
    @ObservationIgnored private var closedHosts = Set<String>()
    /// Branch websites of the business's that now open only its home page elsewhere: the branch's host, and where it goes.
    @ObservationIgnored private var droppedSites: [String: String] = [:]
    /// Where the owner is, as far as is known: the states of the locations already in the list, and a point near
    /// them (or, knowing none, the Mac's time zone). The owner's area is read and searched first.
    private(set) var homeStates: Set<String> = []
    @ObservationIgnored private var home: (Double, Double)?
    /// Data read from websites, for the report.
    private(set) var bytesRead = 0
    /// The most pages of a website's location directory read (its states, towns and next pages).
    nonisolated static let mostDirectoryPages = 800
    @ObservationIgnored private var country = "US"
    /// The most Apple Maps searches for one gym: about fifteen minutes at its pace.
    static let mostAreas = 600
    /// The most location pages read from one website.
    static let mostPages = 4000

    var isWorking: Bool { stage == .resolving || stage == .scouting || stage == .finding }

    // MARK: The gym the owner picked

    /// The location the owner picked, in the search or in their list: by its name, website and address, it says
    /// which business is theirs. Its business's other locations are shown beside it as found, never as theirs.
    private(set) var anchor: FoundSite?
    /// What the picture highlights: a found location's id, or `listKey` of a location in the owner's list.
    var focus: String?
    /// The open locations in the order they were first found, so each keeps its place in the picture as more come.
    private(set) var firstSeen: [String] = []
    @ObservationIgnored private var seenIDs = Set<String>()

    /// The click being answered. A lookup that answers after a later click changes nothing.
    @ObservationIgnored fileprivate var ticket = 0
    @ObservationIgnored fileprivate var lookupTask: Task<Void, Never>?
    /// The clicked location's own listing couldn't be had: Apple Maps didn't answer, or has none that fits.
    fileprivate(set) var lookupFailed = false
    /// Websites that now lead to another's (lifetimefitness.com to lifetime.life): where each leads.
    @ObservationIgnored fileprivate var movedTo: [String: String] = [:]
    /// Websites read before they are known to be the business's: where one leads, or the website other places by the
    /// name give when the picked one's listing gives none. Each with the website whose reading decides it.
    @ObservationIgnored fileprivate var pending: [String: String] = [:]
    /// Of those, the ones whose list has the location picked, and so are the business's own…
    @ObservationIgnored fileprivate var trusted = Set<String>()
    /// …and the ones read to the end without it: some other business's, left out.
    fileprivate(set) var distrusted = Set<String>()
    /// Businesses looked for earlier, newest first: a click on one of their locations brings it back at once.
    @ObservationIgnored fileprivate var kept: [Kept] = []

    static func listKey(_ name: String) -> String { "list:" + name.lowercased() }

    /// The owner picked one location. One of the business already being looked for is only highlighted: what was
    /// found stays, and nothing is searched again. One of another business drops what was found and looks for its
    /// business: by its website when it has one, else by its name near it.
    /// `typed` is what was in the search box: a place listed under another name than its business's (Club Fitness's
    /// "Club Elite") goes by the name typed, when the typing spells its website.
    func pick(_ site: FoundSite, near places: [SetupPlace] = [], typed: String = "") {
        if let i = found.firstIndex(where: { $0.status != .unrelated && FoundSites.sameSite($0, site) }) {
            anchor = anchor ?? found[i]
            focus = found[i].id
            return
        }
        if sameBusiness(site) {
            anchor = anchor ?? site
            pool.add(site)
            if stage == .choosing, let w = site.website { choose([w]) }
            if stage == .scouting, let w = site.website { typedSite = w }
            publish(force: true)
            focus = found.first { FoundSites.sameSite($0, site) }?.id ?? site.id
            return
        }
        begin(site, near: places, typed: typed)
    }

    /// Looks for the business of a clicked location from the start, by its website when it has one.
    fileprivate func begin(_ site: FoundSite, near places: [SetupPlace], typed: String) {
        let brand = FoundSites.fit(site.name, brand: typed) == .none ? GymSetup.typedSiteName(site: site.website, typed: typed) : nil
        start(brand ?? GymSetup.asTyped(Self.businessName(of: site), typed: typed), website: site.website, near: [Self.place(site)] + places)
        anchor = site
        focus = site.id
        pool.add(site)
        if let w = site.website { chosen = [w] }
        publish(force: true)
    }

    /// A location's own listing on Apple Maps, found by its name and address: for its website.
    static func identify(_ site: FoundSite) async -> FoundSite? {
        if let world = FinderWorld.current { return await world.identify(site) }
        // A name with no street number and no point could be any gym of that name: never guessed.
        guard site.latitude != nil || !FoundSites.houseNumber(site.street).isEmpty else { return nil }
        #if DEBUG
        if offline { return nil }
        if !practice.isEmpty { return practice.values.joined().first { FoundSites.sameSite($0, site) } }
        #endif
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = [site.name, site.address].filter { !$0.isEmpty }.joined(separator: ", ")
        r.resultTypes = .pointOfInterest
        if let la = site.latitude, let lo = site.longitude {
            r.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: la, longitude: lo), latitudinalMeters: 20_000, longitudinalMeters: 20_000)
        }
        guard (try? await MapsPacer.shared.slot()) != nil, let items = try? await MKLocalSearch(request: r).start().mapItems else { return nil }
        let sites = items.map(Self.site)
        if let same = sites.first(where: { FoundSites.sameSite($0, site) }) { return same }
        let brand = brandName(site.name, city: site.city)
        return sites.first { FoundSites.fit($0.name, brand: brand) == .full && FoundSites.houseNumber($0.street) == FoundSites.houseNumber(site.street) }
    }

    /// Whether a picked location is of the business being looked for: the same website, or, with none, one of the
    /// locations found for it.
    private func sameBusiness(_ s: FoundSite) -> Bool {
        guard stage != .idle, !brand.isEmpty, FoundSites.fit(s.name, brand: brand) != .none else { return false }
        guard let w = s.website else { return false }
        if chosen.isEmpty { return stage == .scouting || brands.contains { !$0.website.isEmpty && FoundSites.siteName($0.website) == FoundSites.siteName(w) } }
        return chosen.contains { !$0.isEmpty && FoundSites.siteName($0) == FoundSites.siteName(w) }
    }

    nonisolated static func brandName(_ title: String, city: String) -> String { FoundSites.businessName(title, city: city) }

    /// Without a website to tell them apart, locations by the name count as the picked one's business only near
    /// it: a name like "Iron Gym" belongs to many unrelated gyms across the country.
    nonisolated static let sameNameReach = 160_000.0
    /// How far from the middle of a regional group's places most of them are.
    static let regionalReach = 900_000.0

    /// The middle of a group's places when four in five of them are within `regionalReach` of it; nil for a group
    /// spread across the country, or one with too few places to tell.
    static func regionalMiddle(_ points: [(Double, Double)]) -> (Double, Double)? {
        guard points.count >= 5, points.count < 80 else { return nil }
        let lats = points.map(\.0).sorted(), lngs = points.map(\.1).sorted()
        let middle = (lats[lats.count / 2], lngs[lngs.count / 2])
        let near = points.filter { FoundSites.metres(middle, $0) < regionalReach }.count
        return near * 5 >= points.count * 4 ? middle : nil
    }

    /// The most branch pages read from a home page's links, and branch names asked of Apple Maps.
    static let mostBranchPages = 40
    /// A business with this many open locations or fewer is small enough that one far from all the rest is doubted.
    static let fewLocations = 30
    /// How far from all of a small business's other locations a map listing must be to be doubted.
    static let farFromTheRest = 400_000.0

    // MARK: Asking

    /// Looks for every location of the business with this name. `website` skips the question of which business it is.
    func start(_ name: String, website: String? = nil, near places: [SetupPlace] = []) {
        prepare(name, website: website, near: places)
        guard brand.count >= 2 else { stage = .idle; return }
        stage = .scouting
        let token = run
        #if DEBUG
        // Practice: only the made-up businesses are found, and nothing goes online.
        if !Self.practice.isEmpty {
            if let w = typedSite, let sites = Self.practice[w] { work = Task { await practiceRun(token, website: w, sites: sites) } } else { stage = .idle }
            return
        }
        #endif
        work = Task { await scout(token) }
    }

    /// Everything found forgotten (the business it was kept, to come back to at once), ready for a new search.
    private func prepare(_ name: String, website: String? = nil, near places: [SetupPlace] = []) {
        keep()
        work?.cancel(); early?.task.cancel(); early = nil
        run += 1
        homeStates = Set(places.compactMap { $0.state?.uppercased() }.filter { !$0.isEmpty })
        let points = places.compactMap { p in p.latitude.flatMap { la in p.longitude.map { (la, $0) } } }
        if !points.isEmpty {
            home = (points.map(\.0).reduce(0, +) / Double(points.count), points.map(\.1).reduce(0, +) / Double(points.count))
        } else if let st = homeStates.sorted().first, let pt = Regions.point(st) {
            home = pt
        } else {
            home = Regions.point(timeZone: TimeZone.current.identifier)
        }
        bytesRead = 0
        robotsByHost = [:]; closedHosts = []; droppedSites = [:]
        brand = name.trimmingCharacters(in: .whitespacesAndNewlines)
        typedSite = website.flatMap(Self.domain(typed:))
        pool = FoundSites.Pool(); found = []; web = []; brands = []; scouted = []; chosen = []; problem = nil
        areasPlanned = 0; areasSearched = 0; areasLeft = 0; mapsFailed = 0; doneAreas = []; donePages = []
        mapsThrottled = 0; areasLeftToWebsite = 0
        anchor = nil; focus = nil; firstSeen = []; seenIDs = []
        movedTo = [:]; pending = [:]; trusted = []; distrusted = []; lookupFailed = false
        country = Locale.current.region?.identifier ?? "US"
        stage = .idle
    }

    /// The owner said which business is theirs: its website, or more than one.
    func choose(_ websites: Set<String>) {
        guard !websites.isEmpty else { return }
        chosen = websites
        stage = .finding
        let token = run
        work = Task { await find(token) }
    }

    /// The owner typed their website instead of choosing.
    func choose(typed: String) {
        guard let d = Self.domain(typed: typed) else { problem = "That doesn’t look like a website. Try one like yourgym.com."; return }
        problem = nil
        choose([d])
    }

    /// Forgets what it found: for a gym whose name changed.
    func reset() {
        keep()
        lookupTask?.cancel(); lookupTask = nil; ticket += 1
        work?.cancel(); early?.task.cancel(); early = nil
        run += 1
        brand = ""; stage = .idle; typedSite = nil
        pool = FoundSites.Pool(); found = []; web = []; brands = []; scouted = []; chosen = []; problem = nil
        areasPlanned = 0; areasSearched = 0; areasLeft = 0; mapsFailed = 0; doneAreas = []; donePages = []
        anchor = nil; focus = nil; firstSeen = []; seenIDs = []
        movedTo = [:]; pending = [:]; trusted = []; distrusted = []; lookupFailed = false
    }

    func stop() {
        lookupTask?.cancel(); lookupTask = nil; ticket += 1
        work?.cancel(); early?.task.cancel()
        run += 1
        if isWorking { stage = .stopped }
        mapsWaiting = false
        for i in web.indices where web[i].state == .reading || web[i].state == .looking { web[i].state = .stopped }
        publish(force: true)
    }

    /// Carries on from where it stopped: areas and pages already done aren't asked again.
    func resume() {
        guard stage == .stopped || stage == .finished, !chosen.isEmpty else { if !brand.isEmpty { start(brand) }; return }
        problem = nil
        early = nil
        stage = .finding
        let token = run
        work = Task { await find(token) }
    }

    static func domain(typed: String) -> String? {
        var t = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !t.isEmpty else { return nil }
        if !t.contains("://") { t = "https://" + t }
        guard let host = URL(string: t)?.host, host.contains("."), !host.contains(" ") else { return nil }
        return FoundSites.domain(host)
    }

    // MARK: Which business

    /// Whether work for this search may still change what is shown.
    private func live(_ token: Int) -> Bool { token == run && !Task.isCancelled }

    private func scout(_ token: Int) async {
        // The website already known (typed, or the picked location's): read now, beside the first Apple searches,
        // so its locations show at once even when Apple is slow to answer.
        if let k = typedSite ?? anchor?.website, !k.isEmpty {
            chosen = [k]
            early = (k, Task { await self.readWebsite(k, token) })
        }
        var hits: [FoundSite] = []
        let wide = MapsArea.country(country)
        let whole = MapsArea(south: wide.map(\.south).min()!, north: wide.map(\.north).max()!,
                             west: wide.map(\.west).min()!, east: wide.map(\.east).max()!)
        // Anywhere, then across the country, as gyms; then anywhere as any kind of place, to learn whether Apple
        // Maps files any of this business's places as something else (a climbing wall, a martial arts school).
        for (area, filtered) in [(nil, true), (Optional(whole), true)] as [(MapsArea?, Bool)] {
            let got = try? await mapsSearch(area, filtered: filtered)
            if !live(token) { return }
            // A search Apple Maps never answered: the business may have more than it shows.
            if let got { hits += got.sites } else { mapsFailed += 1 }
        }
        // Around the location the owner picked as well: its business's other places there, under any name that
        // points to the same website ("Club Elite" for clubfitness.us).
        anyKind = false
        let gymsFit = hits.contains { FoundSites.fit($0.name, brand: brand) == .full }
        let known = typedSite ?? anchor?.website
        let around: MapsArea? = anchor.flatMap { a in
            a.latitude.flatMap { la in a.longitude.map { lo in MapsArea(south: la - 1, north: la + 1, west: lo - 1.3, east: lo + 1.3) } }
        }
        var sisters: [FoundSite] = []
        for area in around.map { [nil, $0] } ?? [nil] {
            guard let got = try? await mapsSearch(area, filtered: false) else { if !live(token) { return }; mapsFailed += 1; continue }
            if !live(token) { return }
            let ours = got.sites.filter { FoundSites.fit($0.name, brand: brand) == .full || FoundSites.sameWebsite($0.website, known) }
            if ours.contains(where: { got.notGyms.contains($0.id) }) { anyKind = true }
            if !gymsFit { hits += got.sites } else { hits += ours.filter { FoundSites.fit($0.name, brand: brand) != .none } }
            sisters += ours.filter { FoundSites.fit($0.name, brand: brand) == .none }
        }
        if !live(token) { return }
        for h in hits { if let w = h.website, hosts[w] == nil { hosts[w] = w } }
        scouted = FoundSites.dedupe(hits.filter { FoundSites.fit($0.name, brand: brand) != .none })
        for s in scouted { pool.add(s) }
        for s in FoundSites.dedupe(sisters) { pool.add(s) }
        brands = FoundSites.brands(scouted, brand: brand)
        if let t = typedSite {
            chosen = [t]
        } else if let a = anchor {
            // The location the owner picked says which business: its listing's website, or none.
            let mine = scouted.first { FoundSites.sameSite($0, a) }
            chosen = [(a.website ?? mine?.website) ?? ""]
            // Its listing gave its website: the business's name is the part of the location's that spells it
            // ("Lifetime" of "Lifetime Fitness Cherry Creek" for lifetime.life), so its other places are searched by that.
            if a.website == nil, let w = mine?.website {
                let named = FoundSites.businessName(a.name, city: a.city, website: w)
                if named.count >= 2, named.count < brand.count { brand = named }
                var known = a; known.website = w; anchor = known
            } else if a.website == nil, mine?.website == nil, let w = Self.likelySite(of: a, among: scouted, brand: brand) {
                // Its listing gives no website, others by the name do: that website is read, and its list counts only
                // once it has the one picked. Without it, places by the name with no website near it still count.
                chosen = [w, ""]
                pending[w] = w
            }
        } else if FoundSites.isAmbiguous(brands) {
            stage = .choosing
            publish(force: true)
            return
        } else if let top = brands.first {
            chosen = [top.website]
        } else {
            chosen = [""]
        }
        stage = .finding
        await find(token)
    }

    // MARK: Finding

    private func find(_ token: Int) async {
        publish(force: true)
        await withTaskGroup(of: Void.self) { group in
            let started = early
            if let started { group.addTask { await started.task.value } }
            for site in chosen where !site.isEmpty && site != started?.site && !web.contains(where: { $0.site == site && $0.state == .done }) {
                group.addTask { await self.readWebsite(site, token) }
            }
            group.addTask { await self.searchMaps(firstPass: true, token) }
        }
        if !live(token) { return }
        // Gyms the website names without an address, or with one only in a page's text: each asked of Apple Maps.
        await lookUpNamed(token)
        if !live(token) { return }
        // Around what the website listed, now that it has been read.
        await searchMaps(firstPass: false, token)
        if !live(token) { return }
        await checkBranchSites(token)
        if !live(token) { return }
        stage = .finished
        publish(force: true)
    }

    // MARK: Apple Maps

    /// The gyms the website names but gives no address for ("Memphis", "Lincoln Mill"), each looked up on Apple Maps
    /// as the brand and that name. A place is taken only when its listing points to this business's own website; it
    /// then gives the gym its address and point. A gym whose address was read from a page's text, with no map point,
    /// is looked up as the brand in its town, and taken only at that same address.
    private func lookUpNamed(_ token: Int) async {
        let sites = ownWebsites
        guard !sites.isEmpty else { return }
        let bare = pool.sites.filter { $0.sources.contains(.website) && !$0.sources.contains(.appleMaps) && $0.latitude == nil
            && $0.status != .closed && $0.sourceIDs[SiteSource.website.rawValue] != nil }
        guard bare.count <= Self.mostBranchPages else { return }
        for w in bare {
            if !live(token) { return }
            if !w.street.isEmpty, !w.city.isEmpty, !FoundSites.houseNumber(w.street).isEmpty {
                await lookUpAddress(w, token)
                continue
            }
            // What tells this one from the others: the name past the brand ("Memphis"), or, when the page calls it
            // just the brand, the last part of its address ("/location/affton/"). With neither, nothing would.
            let brandWords = Set(FoundSites.words(brand))
            var part = FoundSites.branchPart(w.name, brand: brand)
            if FoundSites.words(part).allSatisfy(brandWords.contains), let page = w.page, let u = URL(string: page) {
                part = u.lastPathComponent.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            }
            let words = FoundSites.words(part).filter { $0.count > 2 && !brandWords.contains($0) && !LocationPages.listWords.contains($0) }
            guard !words.isEmpty else { continue }
            let query = PlaceSearch.withoutThe(brand) + " " + words.joined(separator: " ")
            guard let got = try? await mapsSearch(nil, filtered: false, query: query) else { continue }
            if !live(token) { return }
            // Its own website, and the name or town it goes by: the place sharing most of those words, among those no
            // other page of the website has been given.
            let taken = Set(pool.sites.filter { $0.sources.contains(.website) }.compactMap { $0.sourceIDs[SiteSource.appleMaps.rawValue] })
            func score(_ s: FoundSite) -> Int {
                let have = Set(FoundSites.words(s.name) + FoundSites.words(s.city) + FoundSites.words(s.street))
                return words.filter(have.contains).count
            }
            let match = got.sites
                .filter { s in sites.contains { FoundSites.sameWebsite(s.website, $0) } && score(s) > 0 }
                .filter { s in s.sourceIDs[SiteSource.appleMaps.rawValue].map { !taken.contains($0) } ?? true }
                .max { score($0) < score($1) }
            guard var m = match else { continue }
            m.sourceIDs[SiteSource.website.rawValue] = w.sourceIDs[SiteSource.website.rawValue]
            pool.addJoining(m)
            publish()
        }
    }

    /// One gym read from a page's text, on Apple Maps: the brand in its town, and a place by that name or with the
    /// business's own website at the same street number on the same street.
    private func lookUpAddress(_ w: FoundSite, _ token: Int) async {
        let sites = ownWebsites
        // By its street first ("Las Vegas Athletic Clubs 5200 W Sahara Ave Las Vegas": Apple Maps' answer for the
        // brand in a town can leave it out), then by the town.
        let street = w.street.split(separator: ",").first.map(String.init) ?? w.street
        let place = " " + w.city + (w.region.isEmpty ? "" : " " + w.region)
        var match: FoundSite? = nil
        for query in [PlaceSearch.withoutThe(brand) + " " + street + place, PlaceSearch.withoutThe(brand) + place] {
            guard let got = try? await mapsSearch(nil, filtered: false, query: query), live(token) else { return }
            let taken = Set(pool.sites.filter { $0.sources.contains(.website) }.compactMap { $0.sourceIDs[SiteSource.appleMaps.rawValue] })
            match = got.sites.first { s in
                FoundSites.sameStreet(s.street, w.street)
                    && (sites.contains { FoundSites.sameWebsite(s.website, $0) } || FoundSites.fit(s.name, brand: brand) != .none)
                    && (s.sourceIDs[SiteSource.appleMaps.rawValue].map { !taken.contains($0) } ?? true)
            }
            if match != nil { break }
        }
        guard var m = match else { await placeFromList(w, token); return }
        m.sourceIDs[SiteSource.website.rawValue] = w.sourceIDs[SiteSource.website.rawValue]
        pool.addJoining(m)
        publish()
    }

    /// Map listings with a website of their own under the business's ("redmond.verticalworld.com" beside
    /// seattle.verticalworld.com): one that now only opens the company's home page at another address is a branch
    /// its website has dropped.
    private func checkBranchSites(_ token: Int) async {
        let chosenSites = Set(chosen.filter { !$0.isEmpty }.map(FoundSites.domain))
        guard !chosenSites.isEmpty else { return }
        let hosts = Set(pool.sites.filter { $0.sources == [.appleMaps] }.compactMap(\.website).map(FoundSites.domain))
            .filter { h in !chosenSites.contains(h) && chosenSites.contains { FoundSites.sameWebsite(h, $0) } }
        for host in hosts.sorted().prefix(10) {
            guard let u = URL(string: "https://\(host)/"), await !allowed([u.absoluteString], token).isEmpty, live(token) else { continue }
            if case .page(_, let at) = await get(u, short: true), let to = at.host.map(FoundSites.domain), to != host,
               FoundSites.sameWebsite(to, host), at.path.isEmpty || at.path == "/" {
                droppedSites[host] = to
            }
        }
    }

    /// A gym on the website's list that Apple Maps has no listing for, where Apple Maps has every other gym that list
    /// gives an address for (CORE 704's Huntersville studio beside its three others): put where its address is and
    /// drawn as the website's, saying so.
    private func placeFromList(_ w: FoundSite, _ token: Int) async {
        guard let own = w.sourceIDs[SiteSource.website.rawValue] ?? w.page,
              let page = own.split(separator: "#").first.map(String.init), let host = URL(string: page)?.host else { return }
        let others = pool.sites.filter { s in
            s.id != w.id && s.hasAddress && s.sources.contains(.website) && (s.sourceIDs[SiteSource.website.rawValue] ?? "").hasPrefix(page)
        }
        guard others.count >= 2, others.allSatisfy({ $0.sources.contains(.appleMaps) }) else { return }
        do { try await MapsPacer.shared.slot() } catch { return }
        let line = [w.street, w.city, w.region, w.postalCode].filter { !$0.isEmpty }.joined(separator: ", ")
        let point: (Double, Double)?
        if let world = FinderWorld.current {
            point = await world.geocode(line)
        } else {
            let r = MKLocalSearch.Request()
            r.naturalLanguageQuery = line
            r.resultTypes = .address
            point = try? await MKLocalSearch(request: r).start().mapItems.first.map { ($0.placemark.coordinate.latitude, $0.placemark.coordinate.longitude) }
        }
        guard let point, live(token) else { return }
        var placed = w
        placed.latitude = point.0
        placed.longitude = point.1
        let i = pool.add(placed)
        pool.mark(i, status: .open, note: "On \(FoundSites.domain(host))’s list; Apple Maps has no gym listed at this address")
        publish()
    }

    private func searchMaps(firstPass: Bool, _ token: Int) async {
        var queue: [MapsArea] = []
        func plan(_ a: MapsArea) { if !doneAreas.contains(a.key), !queue.contains(a) { queue.append(a) } }
        // Around the business's places: with a website chosen, those its website lists or whose map listing points to
        // it, not every same-name listing with no website across the country.
        let websites = ownWebsites
        let ownSites = pool.sites.filter { s in
            !isHeld(s) && isOwn(s) && (websites.isEmpty || s.sources.contains(.website) || websites.contains { FoundSites.sameWebsite(s.website, $0) })
        }
        for s in ownSites { if let la = s.latitude, let lo = s.longitude { plan(MapsArea.square(la, lo)) } }
        // Around the one clicked, whatever square it is in: a sister gym ten minutes away over the edge of its square is
        // found by the map whether or not a website lists it.
        if let a = anchor, let la = a.latitude, let lo = a.longitude {
            let box = MapsArea.around(la, lo)
            if !doneAreas.contains(box.key), !queue.contains(box) { queue.insert(box, at: min(1, queue.count)) }
        }
        // A big chain with no readable list: the whole country, area by area. A regional group (most of its places
        // within a day's drive of the middle of them) only its part of the country, and a little beyond.
        if !firstPass, !webListComplete, ownSites.count >= 15 || scoutSaturated {
            let points = ownSites.compactMap { s in s.latitude.flatMap { la in s.longitude.map { (la, $0) } } }
            let areas = MapsArea.country(country)
            if let middle = Self.regionalMiddle(points) {
                areas.filter { FoundSites.metres(middle, (($0.south + $0.north) / 2, ($0.west + $0.east) / 2)) < Self.regionalReach + 300_000 }.forEach(plan)
            } else {
                areas.forEach(plan)
            }
        }
        // A website whose own list is whole (it says how many in each state, and they are all there): Apple Maps
        // only checks the owner's own area; elsewhere the list is the website's.
        if !firstPass, countsMet, home != nil {
            let near = queue.filter { distance(to: $0) < 500 }
            areasLeftToWebsite = queue.count - near.count
            queue = near
        }
        // Nearest the owner first.
        queue.sort { distance(to: $0) < distance(to: $1) }
        areasPlanned += queue.count
        areasLeft = queue.count
        while !queue.isEmpty {
            if !live(token) { return }
            if areasSearched >= Self.mostAreas { areasLeft = queue.count; publish(force: true); return }
            let area = queue.removeFirst()
            do {
                let got = try await mapsSearch(area, filtered: !anyKind)
                // A search can't be called back once asked: one that answers after Stop changes nothing.
                if !live(token) { return }
                doneAreas.insert(area.key)
                areasSearched += 1
                let inside = got.sites.filter { area.contains($0) }
                // By the name, or under another name with the business's own website.
                let sites = ownWebsites
                // The business's own: its website's, or, with none chosen, any by the name not some other business's.
                func mine() -> Int {
                    pool.sites.filter { s in sites.isEmpty ? isOwn(s) : sites.contains { FoundSites.sameWebsite(s.website, $0) } }.count
                }
                let before = mine()
                for s in inside where FoundSites.fit(s.name, brand: brand) != .none || sites.contains(where: { FoundSites.sameWebsite(s.website, $0) }) {
                    pool.add(s)
                }
                // Full: there may be more than one search shows. Look again at each quarter, as long as looking closer
                // still turns up places not seen before (a city's 8 clubs, found whole, aren't looked for again).
                let ours = inside.filter { FoundSites.fit($0.name, brand: brand) == .full }.count
                if got.raw >= 20, ours >= 8, area.depth < 5, area.depth == 0 || mine() > before {
                    for q in area.quarters where !doneAreas.contains(q.key) { queue.append(q); areasPlanned += 1 }
                    queue.sort { distance(to: $0) < distance(to: $1) }
                }
            } catch is CancellationError {
                return
            } catch {
                if !live(token) { return }
                mapsFailed += 1
                areasSearched += 1
            }
            areasLeft = queue.count
            publish()
        }
    }

    /// Whether the website's list looks like every location: read in full, and nearly every map listing that points
    /// to the website is on it. (Planet Fitness's pages show only the gyms near whoever is looking.)
    var webListComplete: Bool {
        // A page or two that didn't load out of thousands doesn't make the list partial.
        guard ownLists.contains(where: { $0.state == .done && $0.listed > 0 && $0.failed * 50 <= $0.listed }) else { return false }
        if countsMet { return true }
        let (fromMaps, offList) = listCoverage
        let onList = fromMaps.count - offList.count
        if fromMaps.count < 3 { return onList == fromMaps.count }
        return Double(onList) >= 0.8 * Double(fromMaps.count)
    }

    /// The map listings that point to the website, and those of them its list leaves out.
    private var listCoverage: (fromMaps: [FoundSite], off: [FoundSite]) {
        // Map listings that point to the website: a same-name gym with none, in another state, says nothing of it.
        let websites = ownWebsites
        // Where the list's own gyms stand: a listing far from all of them (Club Fitness's "Dover, DE") is another gym
        // Apple gives the website, and says nothing of the list; one a short walk from one (1230 beside 1234 Central
        // Park Drive) is that gym.
        let placed = pool.sites.filter { $0.sources.contains(.website) }.compactMap { s in s.latitude.flatMap { la in s.longitude.map { (la, $0) } } }
        func nearest(_ s: FoundSite) -> Double? {
            guard let la = s.latitude, let lo = s.longitude, !placed.isEmpty else { return nil }
            return placed.map { FoundSites.metres((la, lo), $0) }.min()
        }
        let fromMaps = pool.sites.filter { s in
            s.sources.contains(.appleMaps) && isOwn(s) && (s.sources.contains(.website) || websites.contains { FoundSites.sameWebsite(s.website, $0) })
                && (s.sources.contains(.website) || placed.count < 3 || (nearest(s) ?? 0) <= Self.farFromTheRest)
        }
        // On the list, or in a town where the list has a gym no listing was matched to: a gym that moved down the road
        // is still the list's, and a page with no address names its town ("/location/creve-coeur/"). Each gym on the
        // list answers for one listing, not a whole town (City Fitness's one Philadelphia address doesn't make its 9
        // Philadelphia clubs on the list).
        var spare: [String: Int] = [:]
        for s in pool.sites where s.sources.contains(.website) && !s.sources.contains(.appleMaps) {
            if !s.city.isEmpty { spare[Self.townKey(s.city), default: 0] += 1 }
            else if let w = Self.pageWords(s) { spare[Self.townKey(w.joined(separator: " ")), default: 0] += 1 }
        }
        var off: [FoundSite] = []
        for s in fromMaps where !s.sources.contains(.website) {
            if let d = nearest(s), d < 400 { continue }
            let town = Self.townKey(s.city)
            if let n = spare[town], n > 0 { spare[town] = n - 1 } else { off.append(s) }
        }
        return (fromMaps, off)
    }

    /// A town as a key: "O'Fallon" and "ofallon" alike.
    static func townKey(_ t: String) -> String { t.lowercased().filter(\.isLetter) }

    /// A gym the website has a page for, with no address and no map point.
    static func isBarePage(_ s: FoundSite) -> Bool {
        s.sources == [.website] && s.street.isEmpty && s.latitude == nil
    }

    /// The words of the last part of a page's web address: "creve coeur" for /location/creve-coeur/.
    static func pageWords(_ s: FoundSite) -> [String]? {
        guard let page = s.page, let u = URL(string: page), !u.lastPathComponent.isEmpty, u.lastPathComponent != "/" else { return nil }
        let w = FoundSites.words(u.lastPathComponent.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " "))
        return w.isEmpty ? nil : w
    }

    #if DEBUG
    /// For the command line: the map listings pointing to the website that its list leaves out.
    var offList: [String] {
        let (fromMaps, off) = listCoverage
        return off.map { "\($0.name) · \($0.street), \($0.city) · \($0.website ?? "")" } + ["of \(fromMaps.count)"]
    }
    #endif

    /// The website's own count of its locations (summed over the states it lists), and how many of them were found
    /// on it, when it gives counts.
    var siteCount: (listed: Int, got: Int)? {
        guard let w = ownLists.first(where: { !$0.counts.isEmpty }) else { return nil }
        let got = websiteByRegion
        return (w.counts.values.reduce(0, +), w.counts.keys.map { min(got[$0] ?? 0, w.counts[$0]!) }.reduce(0, +))
    }

    /// The states where the website gave a count and fewer were found on it: most missing first.
    var shortStates: [(region: String, listed: Int, got: Int)] {
        guard let w = ownLists.first(where: { !$0.counts.isEmpty }) else { return [] }
        let got = websiteByRegion
        return w.counts.compactMap { r, n in (got[r] ?? 0) < n ? (r, n, got[r] ?? 0) : nil }
            .sorted { ($0.listed - $0.got, $0.region) > ($1.listed - $1.got, $1.region) }
    }

    private var websiteByRegion: [String: Int] {
        Dictionary(grouping: found.filter { $0.sources.contains(.website) && $0.status != .unrelated }, by: { $0.region.uppercased() })
            .mapValues(\.count)
    }

    /// Whether the website said how many it has in each state, and nearly all of them were found on it.
    var countsMet: Bool {
        guard let c = siteCount, c.listed > 0 else { return false }
        return Double(c.got) >= 0.98 * Double(c.listed)
    }

    /// Whether the search across the country came back full of the name: a chain too big for a few searches.
    /// Whether the first searches found so many of the business's places that it is likely a big chain. Gyms of
    /// the same name with another website ("City Fitness" in other towns) don't count.
    var scoutSaturated: Bool {
        let sites = chosen.filter { !$0.isEmpty }
        return scouted.filter { s in
            FoundSites.fit(s.name, brand: brand) == .full && (sites.isEmpty || sites.contains { FoundSites.sameWebsite(s.website, $0) })
        }.count >= 15
    }

    private func mapsSearch(_ area: MapsArea?, filtered: Bool, query: String? = nil) async throws -> (sites: [FoundSite], raw: Int, notGyms: Set<String>) {
        #if DEBUG
        if Self.offline { return ([], 0, []) }
        #endif
        for attempt in 0..<3 {
            try await MapsPacer.shared.slot()
            mapsWaiting = false
            #if DEBUG
            // Tests: answer as Apple does when asked too often, every so many searches.
            Self.debugSearches += 1
            if Self.debugThrottleEvery > 0, Self.debugSearches % Self.debugThrottleEvery == 0 {
                mapsThrottled += 1
                mapsWaiting = true
                await MapsPacer.shared.throttled()
                if attempt == 2 { throw MKError(.loadingThrottled) }
                continue
            }
            #endif
            let r = MKLocalSearch.Request()
            r.naturalLanguageQuery = query ?? PlaceSearch.withoutThe(brand)
            r.resultTypes = .pointOfInterest
            if filtered { r.pointOfInterestFilter = MKPointOfInterestFilter(including: [.fitnessCenter]) }
            if let area {
                r.region = area.region
                if #available(macOS 15.0, *) { r.regionPriority = .required }
            }
            do {
                if let world = FinderWorld.current { return try await world.search(area: area, filtered: filtered, query: r.naturalLanguageQuery ?? "") }
                let answer = try await MKLocalSearch(request: r).start()
                let sites = answer.mapItems.map(Self.site)
                // Places Apple Maps files as something other than a gym: a climbing wall, a martial arts school.
                let other = zip(sites, answer.mapItems).filter { $0.1.pointOfInterestCategory != .fitnessCenter }.map(\.0.id)
                return (sites, answer.mapItems.count, Set(other))
            } catch let e as MKError where e.code == .loadingThrottled {
                mapsThrottled += 1
                mapsWaiting = true
                await MapsPacer.shared.throttled()
                if attempt == 2 { throw e }
            } catch let e as MKError where e.code == .placemarkNotFound {
                return ([], 0, [])
            }
        }
        return ([], 0, [])
    }

    nonisolated static func site(_ item: MKMapItem) -> FoundSite {
        let p = item.placemark
        let street = [p.subThoroughfare, p.thoroughfare].compactMap { $0 }.joined(separator: " ")
        var ids: [String: String] = [:]
        if #available(macOS 15.0, *), let id = item.identifier?.rawValue { ids[SiteSource.appleMaps.rawValue] = id }
        return FoundSite(name: item.name ?? "", street: street, city: p.locality ?? "", region: p.administrativeArea ?? "",
                         postalCode: p.postalCode ?? "", country: p.isoCountryCode ?? "", latitude: p.coordinate.latitude,
                         longitude: p.coordinate.longitude, website: FoundSites.ownSite(item.url?.host),
                         phone: item.phoneNumber, status: .open, sources: [.appleMaps], sourceIDs: ids)
    }

    // MARK: The website

    nonisolated private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 60
        c.httpMaximumConnectionsPerHost = 6
        c.httpAdditionalHeaders = ["User-Agent": "Ignitris/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1") (Mac; reads a gym's own location pages)",
                                   "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"]
        return URLSession(configuration: c)
    }()

    private enum Fetch { case page(String, URL), turnedAway, missing, failed }

    /// Fetches a page. `short`: a gym's own page, read only as far as its details go (its head, when that holds
    /// its schema.org address, and 64 KB after, where "coming soon" banners are), not the rest.
    private func get(_ url: URL, short: Bool = false) async -> Fetch {
        for attempt in 0..<2 {
            if Task.isCancelled { return .failed }
            do {
                let (data, response) = if let world = FinderWorld.current { try await world.fetch(url) }
                    else if short { try await Self.fetchShort(url) } else { try await Self.session.data(from: url) }
                bytesRead += data.count
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                let body = await Task.detached(priority: .userInitiated) {
                    Sitemap.gunzip(data).map { String(decoding: $0, as: UTF8.self) } ?? String(decoding: data, as: UTF8.self)
                }.value
                if code == 200 { return .page(body, response.url ?? url) }
                if code == 404 || code == 410 { return .missing }
                if code == 403 || code == 401 || body.contains("Just a moment") || body.lowercased().contains("captcha") { return .turnedAway }
                if code == 429 || code >= 500, attempt == 0 { try? await Task.sleep(for: .seconds(3)); continue }
                return .failed
            } catch {
                if attempt == 0 { continue }
                return .failed
            }
        }
        return .failed
    }

    nonisolated private static func fetchShort(_ url: URL) async throws -> (Data, URLResponse) {
        try await Task.detached(priority: .userInitiated) {
            let (bytes, response) = try await session.bytes(from: url)
            var data = Data(), chunk: [UInt8] = []
            data.reserveCapacity(131_072); chunk.reserveCapacity(16_384)
            var stopAt = Int.max, looked = false
            for try await b in bytes {
                chunk.append(b)
                guard chunk.count == 16_384 else { continue }
                data.append(contentsOf: chunk)
                chunk.removeAll(keepingCapacity: true)
                if !looked, let r = data.range(of: Data("</head>".utf8)) {
                    looked = true
                    let head = data[..<r.lowerBound]
                    if head.range(of: Data("application/ld+json".utf8)) != nil, head.range(of: Data("streetAddress".utf8)) != nil {
                        stopAt = r.upperBound + 65_536
                    }
                }
                if data.count >= stopAt { return (data, response) }
            }
            data.append(contentsOf: chunk)
            return (data, response)
        }.value
    }

    private func setWeb(_ site: String, _ change: (inout WebRead) -> Void) {
        if let i = web.firstIndex(where: { $0.site == site }) { change(&web[i]) } else { var w = WebRead(site: site); change(&w); web.append(w) }
    }

    private func readWebsite(_ site: String, _ token: Int) async {
        setWeb(site) { $0 = WebRead(site: site) }
        let host = hosts[site] ?? hosts["www." + site] ?? "www." + site
        var base = URL(string: "https://\(host)/")!
        // robots.txt: what may be read, and where the sitemap is.
        var robots = Robots("")
        let first = await get(base.appendingPathComponent("robots.txt"))
        if !live(token) { return }
        switch first {
        case .page(let text, let at):
            base = URL(string: "https://\(at.host ?? host)/")!
            robots = Robots(text)
        case .turnedAway:
            setWeb(site) { $0.state = .blocked("turns automated reading away") }
            return
        case .missing:
            break
        case .failed:
            // Without www, before giving up.
            let bare = await get(URL(string: "https://\(site)/robots.txt")!)
            if !live(token) { return }
            if case .page(let text, let at) = bare {
                base = URL(string: "https://\(at.host ?? site)/")!
                robots = Robots(text)
            } else {
                setWeb(site) { $0.state = .blocked("couldn’t be reached") }
                return
            }
        }
        if let h = base.host { robotsByHost[h.lowercased()] = robots }
        if let h = base.host.map(FoundSites.domain), FoundSites.siteName(h) != FoundSites.siteName(site) {
            movedTo[site] = h
            // Looking by name, with no location picked, there is nothing to check its list against.
            if anchor == nil { trusted.insert(h) } else { pending[h] = site }
        }
        if !robots.allows("/") && !robots.allows("/locations") && !robots.allows("/sitemap.xml") {
            setWeb(site) { $0.state = .blocked("asks programs not to read it") }
            return
        }
        // The sitemap, and the sitemaps it lists, as far as 80 of them.
        var maps = robots.sitemaps.isEmpty ? [base.appendingPathComponent("sitemap.xml").absoluteString,
                                              base.appendingPathComponent("sitemap_index.xml").absoluteString] : robots.sitemaps
        var seenMaps = Set<String>(), pages: [String] = []
        let locationWords = ["location", "club", "gym", "studio", "store", "branch", "site", "center", "centre"]
        let elsewhere = ["post", "blog", "news", "article", "product", "image", "video", "tag", "category", "author", "event", "page-sitemap"]
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        while !maps.isEmpty, seenMaps.count < 80 {
            if !live(token) { return }
            let m = maps.removeFirst()
            guard seenMaps.insert(m).inserted, let u = URL(string: m) else { continue }
            guard case .page(let xml, _) = await get(u) else { continue }
            // A sitemap can list 50,000 pages: read away from the screen.
            let read = await Task.detached(priority: .userInitiated) { Sitemap.read(xml) }.value
            if !live(token) { return }
            pages += read.pages
            var next = Sitemap.pick(read.sitemaps, language: language)
            // Location sitemaps first; blog and product sitemaps only when nothing else names locations.
            let named = next.filter { s in locationWords.contains { s.lowercased().contains($0) } }
            if !named.isEmpty { next = named + next.filter { s in !named.contains(s) && !elsewhere.contains { s.lowercased().contains($0) } } }
            maps += next
        }
        let readable = await allowed(pages, token)
        if !live(token) { return }
        // The website's own list of locations as well, state by state and town by town: a sitemap often leaves
        // some out, or lists only a few.
        let readSite = movedTo[site] ?? site
        let directory = await crawlDirectory(base, robots: robots, site: readSite, token)
        if !live(token) { return }
        setWeb(site) { $0.counts = directory.counts }
        // Pages the list itself was read from (a state's, a town's) are lists, not gyms, wherever else they are named.
        let candidates = LocationPages.oneLanguage(readable + directory.pages, reader: Locale.current.language.languageCode?.identifier ?? "en")
            .filter { !directory.lists.contains(FoundSites.pageKey($0) ?? $0) }
        let groups = await Task.detached(priority: .userInitiated) { LocationPages.groups(candidates, site: readSite) }.value
        // The shallowest group under each start whose sample pages are gyms with addresses.
        var chosenGroups: [LocationPages.Group] = []
        var verifiedPrefixes = Set<String>()
        for g in groups where !verifiedPrefixes.contains(g.prefix) {
            if !live(token) { return }
            let sample = [g.pages.first, g.pages.count > 2 ? g.pages[g.pages.count / 2] : nil, g.pages.count > 1 ? g.pages.last : nil].compactMap { $0 }
            var good = 0
            for p in sample {
                let got = await readPage(p, token)
                if got.contains(where: { $0.hasAddress || $0.status == .upcoming || $0.status == .closed }) { good += 1 }
            }
            if good * 2 >= sample.count, good > 0 { chosenGroups.append(g); verifiedPrefixes.insert(g.prefix) }
        }
        if !live(token) { return }
        // Nearest the owner first, so their own locations are in the list early.
        let regionOf = directory.regionOf
        let ranked = chosenGroups.flatMap(\.pages).enumerated().map { (i, p) in
            (p, distance(to: regionOf[p] ?? Regions.code(inPage: p)), i)
        }.sorted { ($0.1, $0.2) < ($1.1, $1.2) }.map(\.0)
        let all = Array(ranked.prefix(Self.mostPages))
        guard !all.isEmpty else {
            // The gyms may all be on the list page itself, with no pages of their own, or linked from the home page,
            // a page each, often with no address (their names are asked of Apple Maps once the website is read).
            // Both are read: a list written at the foot of every page may leave some out.
            var named = 0
            for p in directory.branches.prefix(Self.mostBranchPages) {
                if !live(token) { return }
                if await !readPage(p, token).isEmpty { named += 1 }
            }
            if directory.onLists > 0 || named >= 2 {
                let listed = max(directory.onLists, named)
                setWeb(site) { $0.state = .done; $0.listed = listed; $0.read = listed }
                publish(force: true)
            } else if !directory.homeSites.isEmpty {
                // Or only written on the home page ("1304 W. Washington St. Bloomington, Illinois 61701" at its
                // foot): each is held as not sure until Apple Maps has a gym at that address.
                for s in directory.homeSites { pool.add(s) }
                setWeb(site) { $0.state = .done; $0.listed = directory.homeSites.count; $0.read = directory.homeSites.count }
                publish(force: true)
            } else {
                setWeb(site) { $0.state = .noList }
            }
            return
        }
        setWeb(site) { $0.state = .reading; $0.listed = all.count; $0.read = all.filter { self.donePages.contains($0) }.count }
        var next = all.filter { !donePages.contains($0) }.makeIterator()
        await withTaskGroup(of: Bool.self) { group in
            func more() -> Bool {
                guard let p = next.next() else { return false }
                group.addTask { await !self.readPage(p, token).isEmpty }
                return true
            }
            for _ in 0..<6 { _ = more() }
            while let ok = await group.next() {
                if !live(token) { group.cancelAll(); return }
                setWeb(site) { $0.read += 1; if !ok { $0.failed += 1 } }
                publish()
                _ = more()
            }
        }
        if !live(token) { return }
        setWeb(site) { $0.state = .done }
        publish(force: true)
    }

    /// The pages robots.txt lets the app read, each judged by its own host's file (a chain's locations are often on
    /// a host of their own, like locations.brand.com). A host that turns the app away, or whose file can't be
    /// reached, is read not at all.
    private func allowed(_ pages: [String], _ token: Int) async -> [String] {
        var out: [String] = []
        for (host, list) in Dictionary(grouping: pages, by: { URL(string: $0)?.host?.lowercased() ?? "" }) where !host.isEmpty {
            guard let robots = await robots(for: host, token) else { continue }
            out += await Task.detached(priority: .userInitiated) {
                list.filter { URL(string: $0).map(robots.allows) ?? false }
            }.value
        }
        // In the order the website gave them.
        let keep = Set(out)
        return pages.filter(keep.contains)
    }

    private func robots(for host: String, _ token: Int) async -> Robots? {
        if let r = robotsByHost[host] { return r }
        if closedHosts.contains(host) { return nil }
        let got = await get(URL(string: "https://\(host)/robots.txt")!)
        guard live(token) else { return nil }
        switch got {
        case .page(let text, _): robotsByHost[host] = Robots(text)
        case .missing: robotsByHost[host] = Robots("")
        case .turnedAway, .failed: closedHosts.insert(host)
        }
        return robotsByHost[host]
    }

    /// Reads one location page into the pool. Empty when it didn't load, describes no gym, or the search it was
    /// read for has since stopped.
    @discardableResult
    private func readPage(_ page: String, _ token: Int) async -> [FoundSite] {
        guard let u = URL(string: page) else { return [] }
        guard case .page(let html, _) = await get(u, short: true) else { return [] }
        let sites = await Task.detached(priority: .userInitiated) { LocationPage.sites(html, page: page) }.value
        guard live(token) else { return [] }
        donePages.insert(page)
        for s in sites { pool.add(s) }
        return sites
    }

    /// How far a state or province is from the owner, in km: 0 when where the owner is isn't known, and far for a
    /// page whose state isn't known.
    private func distance(to region: String?) -> Double {
        guard let home else { return 0 }
        guard let region, let p = Regions.point(region) else { return 1e7 }
        return FoundSites.metres(home, p) / 1000
    }

    private func distance(to area: MapsArea) -> Double {
        guard let home else { return 0 }
        return FoundSites.metres(home, ((area.south + area.north) / 2, (area.west + area.east) / 2)) / 1000
    }

    /// The website's own list of locations: its locations page (linked from the home page), the state and town
    /// pages it leads to, and their next pages, nearest the owner first, as far as `mostDirectoryPages`. Only pages
    /// robots.txt allows. Gives every page they link to (among them the gyms' own), the count the list gives for
    /// each state ("Illinois (113)"), the state each page was found under, and the list pages it read.
    private func crawlDirectory(_ base: URL, robots: Robots, site: String, _ token: Int) async
        -> (pages: [String], counts: [String: Int], regionOf: [String: String], lists: Set<String>, onLists: Int, branches: [String], homeSites: [FoundSite]) {
        guard robots.allows(base), case .page(let homePage, let at) = await get(base), live(token) else { return ([], [:], [:], [], 0, [], []) }
        let words: Set<String> = ["locations", "location", "clubs", "gyms", "studios", "find-a-gym", "find-a-club", "find-a-location",
                                  "find-a-studio", "our-locations", "all-locations", "our-clubs", "our-gyms", "our-studios",
                                  "club-locations", "gym-locations", "studio-locations"]
        func isRoot(_ l: String) -> Bool {
            guard let u = URL(string: l), u.query == nil else { return false }
            let segs = u.path.lowercased().split(separator: "/").map(String.init)
            guard let last = segs.last, segs.count <= 2 else { return false }
            return words.contains(last) || words.contains(last.replacingOccurrences(of: ".html", with: ""))
        }
        let reader = Locale.current.language.languageCode?.identifier ?? "en"
        let homeLinks = LocationPages.links(in: homePage, base: at).pages
        let branches = await allowed(LocationPages.branchLinks(homeLinks), token)
        var roots = await allowed(LocationPages.oneLanguage(homeLinks.filter(isRoot), reader: reader), token)
        if roots.isEmpty {
            // No link from the home page: the two usual places.
            roots = await allowed(["locations", "clubs"].map { at.appendingPathComponent($0).absoluteString }, token)
        }
        // Pages in the language the list is in (or the reader's): not the same gyms again in another.
        let listLanguage = roots.first.flatMap { LocationPages.language(of: $0) }
        func sameLanguage(_ l: String) -> Bool { LocationPages.language(of: l).map { $0 == reader || $0 == listLanguage } ?? true }
        struct Node: Sendable { let url: String; let depth: Int; let priority: Double; let region: String?; var expect: Int? = nil }
        var seen = Set<String>(), gymNodes = Set<String>()
        var queue: [Node] = []
        for r in roots where queue.count < 3 && seen.insert(FoundSites.pageKey(r) ?? r).inserted {
            queue.append(Node(url: r, depth: 0, priority: -1 + Double(queue.count) * 0.001, region: nil))
        }
        var pages: [String] = [], regionOf: [String: String] = [:], counts: [String: Int] = [:]
        var fetched = 0, order = 0.0, onLists = 0
        let name = brand
        await withTaskGroup(of: (Node, String, URL)?.self) { group in
            var running = 0
            func launch() {
                while running < 6, !queue.isEmpty, fetched < Self.mostDirectoryPages {
                    let i = queue.indices.min { queue[$0].priority < queue[$1].priority } ?? 0
                    let n = queue.remove(at: i)
                    fetched += 1; running += 1
                    group.addTask {
                        guard let u = URL(string: n.url), case .page(let html, let at) = await self.get(u) else { return nil }
                        return (n, html, at)
                    }
                }
            }
            launch()
            while let got = await group.next() {
                running -= 1
                if !live(token) { group.cancelAll(); return }
                if let (n, html, at) = got {
                    let read = await Task.detached(priority: .userInitiated) {
                        (LocationPage.sites(html, page: n.url), LocationPages.directory(in: html, base: at),
                         html.range(of: "application/ld+json", options: .caseInsensitive) != nil,
                         n.depth == 0 ? LocationPage.textSites(html, page: n.url, name: name) : [])
                    }.value
                    if !live(token) { group.cancelAll(); return }
                    let withAddress = read.0.filter(\.hasAddress), dir = read.1
                    // A gym's own page describes that one gym in schema.org data; a town's list page whose text
                    // happens to hold one address is still a list.
                    if n.depth > 0, read.2, withAddress.count == 1, FoundSites.pageKey(withAddress[0].page ?? "") == FoundSites.pageKey(n.url) {
                        // A gym's own page, reached through the list.
                        donePages.insert(n.url)
                        pool.add(withAddress[0])
                        pages.append(n.url)
                        gymNodes.insert(FoundSites.pageKey(n.url) ?? n.url)
                        if let r = n.region { regionOf[n.url] = r }
                    } else {
                        // A list may describe its gyms itself, in its data or only in its text.
                        for s in withAddress where withAddress.count > 1 || s.page != n.url { pool.add(s); onLists += 1 }
                        if withAddress.count <= 1 {
                            for s in read.3 { pool.add(s); onLists += 1 }
                        }
                        let kids = Set(await allowed(dir.children.map(\.url).filter(sameLanguage), token))
                        for c in dir.children where n.depth < 3 && kids.contains(c.url) {
                            guard seen.insert(FoundSites.pageKey(c.url) ?? c.url).inserted else { continue }
                            let own = Regions.code(slug: URL(string: c.url)?.lastPathComponent ?? "")
                            if let own, let count = c.count, n.region == nil { counts[own] = max(counts[own] ?? 0, count) }
                            order += 0.0001
                            let priority = own.map { distance(to: $0) } ?? (n.priority + order)
                            queue.append(Node(url: c.url, depth: n.depth + 1, priority: priority, region: own ?? n.region, expect: c.count))
                        }
                        // "Show more" pages. Where the list said how many it has, ask for them all at once.
                        var more = dir.next
                        if let want = n.expect, want > 0 {
                            more = more.map { LocationPages.asking(for: want, in: $0) }
                        }
                        for x in await allowed(Array(NSOrderedSet(array: more)) as? [String] ?? more, token) {
                            guard seen.insert(x.lowercased()).inserted else { continue }
                            queue.append(Node(url: x, depth: n.depth, priority: n.priority, region: n.region, expect: n.expect))
                        }
                        // The same gyms' pages in another language are left out.
                        for p in dir.pages where sameLanguage(p) {
                            pages.append(p)
                            if regionOf[p] == nil, let r = n.region { regionOf[p] = r }
                        }
                    }
                    setWeb(site) { $0.directoryRead = fetched }
                    publish()
                }
                launch()
            }
        }
        // Lower pages left at the limit may be gyms' own pages: they are read with the rest.
        for n in queue {
            pages.append(n.url)
            if let r = n.region { regionOf[n.url] = r }
            seen.remove(FoundSites.pageKey(n.url) ?? n.url)
        }
        let lists = seen.subtracting(gymNodes)
        // The gyms' addresses written on the home page itself, often at its foot, for a website with no list.
        let homeSites = LocationPage.textSites(homePage, page: at.absoluteString, name: brand)
        return (pages.filter { !lists.contains(FoundSites.pageKey($0) ?? $0) }, counts, regionOf, lists, onLists, branches, homeSites)
    }

    // MARK: Sorting and showing

    private func isOwn(_ s: FoundSite) -> Bool {
        let c = FoundSites.classify(s, brand: brand, websites: ownWebsites)
        if chosen.contains(""), s.website == nil, FoundSites.fit(s.name, brand: brand) == .full { return nearAnchor(s) }
        return c.status != .unrelated
    }

    private func publish(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastPublish) > 0.4 else { return }
        lastPublish = Date()
        judgeMoved()
        let sites = (chosen.isEmpty ? scouted : pool.sites).filter { !isHeld($0) }
        let websites = ownWebsites
        let noSite = chosen.contains("")
        // A website whose list looks like all of them: a map listing it leaves out is not sure.
        let listedBy = webListComplete ? ownLists.first { $0.state == .done && $0.listed > 0 }.map(listSite) : nil
        let fromSite = sites.filter { $0.sources.contains(.website) && $0.latitude != nil && $0.longitude != nil }
        // Gyms the website has a page for but gives no address or map point.
        let unplaced = sites.filter(Self.isBarePage)
        func unplacedPage(for c: FoundSite) -> FoundSite? {
            let town = Set(FoundSites.words(c.city))
            guard !town.isEmpty, websites.contains(where: { FoundSites.sameWebsite(c.website, $0) }) else { return nil }
            return unplaced.first { town.isSubset(of: Set(FoundSites.words($0.name) + (Self.pageWords($0) ?? []))) }
        }
        // Where the business's own places are, by whole degree: a same-name listing with no website far from all of
        // them is some other gym, not one to ask the owner about.
        var ownCells = Set<String>()
        if !websites.isEmpty {
            for s in sites where s.sources.contains(.website) || websites.contains(where: { FoundSites.sameWebsite(s.website, $0) }) {
                if let la = s.latitude, let lo = s.longitude { ownCells.insert("\(Int(la.rounded(.down))),\(Int(lo.rounded(.down)))") }
            }
            if let a = anchor, let la = a.latitude, let lo = a.longitude { ownCells.insert("\(Int(la.rounded(.down))),\(Int(lo.rounded(.down)))") }
        }
        func nearOwn(_ s: FoundSite) -> Bool {
            guard let la = s.latitude, let lo = s.longitude else { return true }
            let a = Int(la.rounded(.down)), b = Int(lo.rounded(.down))
            for i in -1...1 { for j in -2...2 where ownCells.contains("\(a + i),\(b + j)") { return true } }
            return false
        }
        found = sites.map { s in
            var c = FoundSites.classify(s, brand: brand, websites: websites)
            if !websites.isEmpty, !ownCells.isEmpty, c.status == .uncertain, s.website == nil, !s.sources.contains(.website), !nearOwn(s) {
                c.status = .unrelated
                c.note = "Far from your locations, with no website to tell"
            }
            // A listing by the full name that points to a website named like the business's own, among its own places
            // ("cityfitnessphilly.com" beside cityfitness.com's clubs): one of its clubs under an older or local website.
            if c.status == .unrelated, !s.sources.contains(.website), FoundSites.fit(s.name, brand: brand) == .full,
               let w = s.website, let mine = websites.first(where: { FoundSites.namedLike(w, $0) }),
               let la = s.latitude, let lo = s.longitude, ownCells.contains("\(Int(la.rounded(.down))),\(Int(lo.rounded(.down)))") {
                c.status = .open
                c.note = "Its listing points to \(FoundSites.domain(w)), named like \(FoundSites.domain(mine))"
            }
            if noSite, s.website == nil, !s.sources.contains(.website), FoundSites.fit(s.name, brand: brand) == .full {
                if nearAnchor(s) { c.status = .open; c.note = "No website listed" } else {
                    c.status = .unrelated; c.note = "Far from the one you picked, with no website to tell"
                }
            }
            if c.status == .open, !c.sources.contains(.website) {
                // A map listing a short walk from a gym the website lists, at another address: the same gym under an
                // old or side-door address, when the website's list is whole or that gym has its own map listing.
                var near: (site: FoundSite, metres: Double)? = nil
                if let la = c.latitude, let lo = c.longitude {
                    for w in fromSite where abs(w.latitude! - la) < 0.004 && abs(w.longitude! - lo) < 0.008 {
                        let m = FoundSites.metres((la, lo), (w.latitude!, w.longitude!))
                        if m < 400, m < near?.metres ?? .infinity { near = (w, m) }
                    }
                }
                // Or on the same street in the same town, where the website gives no map point.
                let street = FoundSites.streetName(c.street)
                let sameStreet = street.isEmpty || c.city.isEmpty ? nil : pool.sites.first { w in
                    w.sources.contains(.website) && !w.sources.contains(.appleMaps) && w.city.lowercased() == c.city.lowercased()
                        && FoundSites.streetName(w.street) == street && FoundSites.streetKey(w.street) != FoundSites.streetKey(c.street)
                }
                if let near, listedBy != nil || near.site.sources.contains(.appleMaps) {
                    let site = listedBy ?? near.site.page.flatMap { URL(string: $0)?.host }.map(FoundSites.domain) ?? "The website"
                    let at = near.site.street.isEmpty ? near.site.address : near.site.street
                    c.status = .uncertain
                    c.note = "\(site) lists one \(Int((near.metres / 10).rounded() * 10)) m away, at \(at): likely the same gym"
                } else if let w = sameStreet {
                    let site = listedBy ?? w.page.flatMap { URL(string: $0)?.host }.map(FoundSites.domain) ?? "The website"
                    c.status = .uncertain
                    c.note = "\(site) lists it at \(w.street): likely the same gym"
                } else if let page = unplacedPage(for: c) {
                    // The website has a page for a gym in this town ("Huntsville Lincoln Mill") that gives no address:
                    // a listing there with the website's own address is one of its gyms, not one off its list.
                    c.note = "\(page.name) has a page on the website with no address"
                } else if let listedBy {
                    c.status = .uncertain
                    c.note = "On Apple Maps but not on \(listedBy)’s list"
                }
            }
            if c.status == .open, !c.sources.contains(.website), let w = c.website.map(FoundSites.domain), let to = droppedSites[w] {
                c.status = .uncertain
                c.note = "Its own website, \(w), now opens \(to)’s home page: it may have closed"
            }
            if !s.hasAddress, c.status == .open { c.status = .uncertain; c.note = "No address given" }
            return c
        }
        // A few locations, and a map listing far from all of them that the website doesn't back: Apple Maps sometimes
        // gives another gym of the same name this business's website.
        let open = found.filter { $0.status == .open }
        if open.count <= Self.fewLocations {
            var points = open.compactMap { s in s.latitude.flatMap { la in s.longitude.map { (id: s.id, la: la, lo: $0) } } }
            if let a = anchor, let la = a.latitude, let lo = a.longitude { points.append((id: "", la: la, lo: lo)) }
            if points.count >= 3 {
                found = found.map { s in
                    guard s.status == .open, !s.sources.contains(.website), !(anchor.map { FoundSites.sameSite($0, s) } ?? false),
                          let la = s.latitude, let lo = s.longitude else { return s }
                    let nearest = points.filter { $0.id != s.id }.map { FoundSites.metres((la, lo), ($0.la, $0.lo)) }.min() ?? 0
                    guard nearest > Self.farFromTheRest else { return s }
                    var c = s
                    c.status = .uncertain
                    c.note = "\(Int(nearest / 1000)) km from its other locations: may be another gym of the same name"
                    return c
                }
            }
        }
        // Pages of the website with no address or map point, all accounted for by places on the picture that no page
        // has been joined to (LVAC's 7 area pages beside its 7 clubs): not listed a second time as "not sure".
        let bare = found.filter { Self.isBarePage($0) && $0.status == .uncertain }
        if !bare.isEmpty {
            let loose = found.filter { $0.status == .open && !$0.sources.contains(.website) && $0.latitude != nil }
            if loose.count >= bare.count {
                let ids = Set(bare.map(\.id))
                found.removeAll { ids.contains($0.id) }
            }
        }
        for f in found where f.status == .open && seenIDs.insert(f.id).inserted { firstSeen.append(f.id) }
    }

    /// Whether a location with no website to tell is near the one the owner picked (any, when none was picked).
    private func nearAnchor(_ s: FoundSite) -> Bool {
        guard let a = anchor, a.website == nil, let la = a.latitude, let lo = a.longitude else { return true }
        guard let sl = s.latitude, let sg = s.longitude else { return !a.region.isEmpty && a.region.uppercased() == s.region.uppercased() }
        return FoundSites.metres((la, lo), (sl, sg)) < Self.sameNameReach
    }

    // MARK: Plain words

    /// What was searched and how far it got, a line for each source.
    var coverage: [String] {
        func n(_ v: Int) -> String { v.formatted(.number) }
        var lines: [String] = []
        for w in web {
            switch w.state {
            case .looking:
                lines.append(w.directoryRead > 0 ? "Reading \(w.site)’s list of locations: \(n(w.directoryRead)) \(w.directoryRead == 1 ? "page" : "pages") so far…" : "Reading \(w.site)…")
            case .blocked(let why): lines.append("\(w.site) \(why), so it wasn’t read.")
            case .noList: lines.append("\(w.site) has no list of locations Ignitris could read.")
            case .reading: lines.append("Reading \(w.site): \(n(w.read)) of \(n(w.listed)) location pages.")
            case .done where !w.counts.isEmpty:
                // The website says how many it has in each state: say whether they were all found.
                let listed = w.counts.values.reduce(0, +), short = shortStates
                let got = siteCount?.got ?? 0
                var line = "\(w.site)’s own list: \(n(listed)) in \(w.counts.count) \(w.counts.count == 1 ? "state" : "states"); "
                line += got >= listed ? "all found." : "\(n(got)) found."
                if !short.isEmpty {
                    let named = short.prefix(3).map { "\(Regions.name($0.region) ?? $0.region) (\(n($0.got)) of \(n($0.listed)))" }
                    line += " Fewer than it says in " + named.joined(separator: ", ") + (short.count > 3 ? " and \(short.count - 3) more." : ".")
                }
                if w.failed > 0 { line += " \(n(w.failed)) \(w.failed == 1 ? "page" : "pages") didn’t load." }
                lines.append(line)
            case .done where w.failed == 0 && !webListComplete && stage == .finished:
                lines.append("\(w.site) shows only some of its locations (\(n(w.listed)) \(w.listed == 1 ? "page" : "pages")); the rest are from Apple Maps.")
            case .done: lines.append("\(w.site) lists \(n(w.listed)) location \(w.listed == 1 ? "page" : "pages")" + (w.failed > 0 ? "; \(n(w.failed)) didn’t load." : ". All read."))
            case .stopped: lines.append("Stopped reading \(w.site) at \(n(w.read)) of \(n(w.listed)) pages.")
            }
        }
        if chosen.isEmpty == false || stage == .scouting {
            var m = "Apple Maps: \(n(areasSearched)) of \(n(areasPlanned)) areas searched"
            if mapsWaiting { m += " (waiting a minute: Apple limits searches)" }
            if mapsFailed > 0 { m += "; \(n(mapsFailed)) didn’t answer" }
            if stage == .finished, areasLeft > 0 { m += "; stopped at the limit of \(Self.mostAreas)" }
            if areasLeftToWebsite > 0 { m += ", near you. Elsewhere the list is the website’s own" }
            lines.append(m + ".")
        }
        return lines
    }

    /// Whether the list is likely to be missing some: a website not read in full, map areas left, or no website.
    var incomplete: Bool {
        if stage != .finished { return true }
        if areasLeft > 0 || mapsFailed > 0 { return true }
        if web.isEmpty || !webListComplete { return true }
        return web.contains { w in
            if case .done = w.state { return w.failed > 0 }
            return true
        }
    }

    #if DEBUG
    /// Pictures drawn by `--snapshot` never go online: a finder filled with made-up locations instead.
    static let offline = AppModel.isSnapshot && !CommandLine.arguments.contains("--live-places")
    /// Tests: act as if Apple Maps said too many on every this-many-th search (0: never).
    static var debugThrottleEvery = 0
    static var debugSearches = 0

    /// Tests: where the owner is, instead of the locations in the list or the time zone.
    func debugHome(states: Set<String>, point: (Double, Double)?) {
        homeStates = states
        home = point ?? states.sorted().first.flatMap { Regions.point($0) }
    }

    func fill(brand: String, sites: [FoundSite], web: [WebRead], areas: Int, stage: Stage, brands: [FoundSites.Brand] = []) {
        self.brand = brand
        pool = FoundSites.Pool()
        for s in sites { pool.add(s) }
        chosen = web.isEmpty ? Set(sites.compactMap(\.website)) : Set(web.map(\.site))
        if chosen.isEmpty { chosen = [""] }
        self.web = web
        areasPlanned = areas; areasSearched = stage == .finished ? areas : areas / 2; areasLeft = areasPlanned - areasSearched
        self.brands = brands
        if !brands.isEmpty { scouted = sites; chosen = [] }
        self.stage = stage
        firstSeen = []; seenIDs = []
        publish(force: true)
    }

    /// Pictures: the owner picked `site`, and `focus` is lit; with `reveal`, only the first so many found are in yet.
    /// The click test's made-up businesses, by website: what a search finds for each, in place of Apple Maps and
    /// the website.
    static var practice: [String: [FoundSite]] = [:]

    /// Finds a made-up business's locations a few at a time, as a real search brings them in.
    private func practiceRun(_ token: Int, website: String, sites: [FoundSite]) async {
        stage = .finding
        chosen = [website]
        web = [WebRead(site: website, state: .reading, listed: sites.count, read: 0)]
        areasPlanned = 1
        let batch = max(1, sites.count / 6)
        for (k, s) in sites.enumerated() {
            guard token == run else { return }
            pool.add(s)
            if (k + 1) % batch == 0 || k == sites.count - 1 {
                web[0].read = k + 1
                publish(force: true)
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        guard token == run else { return }
        web[0].state = .done
        areasSearched = 1; areasLeft = 0
        stage = .finished
        publish(force: true)
    }

    func debugAnchor(_ site: FoundSite, focus: String?, reveal: Int? = nil) {
        anchor = site
        self.focus = focus
        if let reveal { firstSeen = Array(firstSeen.prefix(reveal)) }
    }

    /// See `--find-locations` in main.swift.
    static func check(_ name: String, website: String?, choose: String?, json: String?, stopAfter: Double?, near: String?) async {
        let f = LocationFinder()
        let start = Date()
        func secs() -> String { String(format: "%4.0fs", Date().timeIntervalSince(start)) }
        f.start(name, website: website)
        if let near {
            let nums = near.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if nums.count == 2 { f.debugHome(states: [], point: (nums[0], nums[1])) } else { f.debugHome(states: [near.uppercased()], point: nil) }
        }
        var firstOpen: String?, firstHome: String?, webDone: String?
        var last = ""
        var stopped = false
        while true {
            try? await Task.sleep(for: .seconds(1))
            if f.stage == .choosing {
                print(secs(), "Which business? ", f.brands.map { "\($0.website.isEmpty ? "(no website)" : $0.website) ×\($0.count) \($0.towns.joined(separator: "; "))" }.joined(separator: " | "))
                guard let c = choose else { break }
                print(secs(), "Choosing", c)
                if c.contains(".") { f.choose(typed: c) } else { f.choose([""]) }
            }
            if let s = stopAfter, !stopped, Date().timeIntervalSince(start) > s {
                f.stop(); stopped = true
                let n = f.found.count
                print(secs(), "STOPPED with \(n) found:", f.coverage.joined(separator: " / "))
                try? await Task.sleep(for: .seconds(2))
                print(secs(), "Still \(f.found.count) after stopping (kept). Resuming.")
                f.resume()
            }
            let openNow = f.found.filter { $0.status == .open }
            if firstOpen == nil, !openNow.isEmpty { firstOpen = secs() }
            if firstHome == nil, !f.homeStates.isEmpty, openNow.contains(where: { f.homeStates.contains($0.region.uppercased()) }) {
                firstHome = secs() + " (\(openNow.filter { f.homeStates.contains($0.region.uppercased()) }.count) there)"
            }
            if webDone == nil, !f.web.isEmpty, f.web.allSatisfy({ $0.state != .looking && $0.state != .reading }) { webDone = secs() }
            let line = f.coverage.joined(separator: " / ") + " · found \(f.found.count)"
            if line != last, Int(Date().timeIntervalSince(start)) % 10 == 0 || f.stage == .finished { print(secs(), line); last = line }
            if f.stage == .finished || f.stage == .idle { break }
        }
        let by = Dictionary(grouping: f.found, by: \.status)
        print("\n== \(name): \(f.found.count) listings in \(secs())")
        for st in SiteStatus.allCases { print("  \(st.title): \(by[st]?.count ?? 0)") }
        let open = by[.open] ?? []
        print("  Open, by source: website+maps \(open.filter { $0.sources.contains(.website) && $0.sources.contains(.appleMaps) }.count), website only \(open.filter { $0.sources == [.website] }.count), maps only \(open.filter { $0.sources == [.appleMaps] }.count)")
        print("  Areas: \(Dictionary(grouping: open, by: \.area).count) · incomplete: \(f.incomplete)")
        for w in f.web { print("  Website \(w.site): \(w.state) · listed \(w.listed), read \(w.read), failed \(w.failed) · whole list: \(f.webListComplete)") }
        for l in f.offList { print("   [off the list] \(l)") }
        print("  Scout: \(f.scouted.count) by the name; \(f.scoutSaturated ? "many" : "few") of them the business's own")
        for s in f.scouted where f.chosen.contains(where: { FoundSites.sameWebsite(s.website, $0) }) {
            print("   [scouted] \(s.name) · \(s.street), \(s.city), \(s.region) \(s.country) · \(s.website ?? "")")
        }
        print("  Times: first open \(firstOpen ?? "-"), first near the owner \(firstHome ?? "-"), website read \(webDone ?? "-"), all \(secs())")
        print("  Apple Maps: \(f.areasSearched) searches, said too many \(f.mapsThrottled) times, \(f.mapsFailed) failed; data read from websites \(String(format: "%.1f", Double(f.bytesRead) / 1_000_000)) MB")
        let countries = Dictionary(grouping: open, by: { $0.country.isEmpty ? "?" : $0.country }).mapValues(\.count).sorted { $0.value > $1.value }
        print("  Open by country: " + countries.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        if let w = f.web.first(where: { !$0.counts.isEmpty }) {
            let openBy = Dictionary(grouping: open, by: { $0.region.uppercased() }).mapValues(\.count)
            var diffs: [(String, Int, Int)] = []
            for (r, n) in w.counts { let g = openBy[r] ?? 0; if g != n { diffs.append((r, n, g)) } }
            diffs.sort { abs($0.1 - $0.2) > abs($1.1 - $1.2) }
            let listed = w.counts.values.reduce(0, +)
            var inThem = 0
            for r in w.counts.keys { inThem += openBy[r] ?? 0 }
            print("  Website's own counts: \(listed) in \(w.counts.count) states; open found in those states: \(inThem)")
            let shown: [String] = diffs.prefix(15).map { d in "\(d.0) \(d.2)/\(d.1)" }
            print("  States where open found ≠ its count: " + (diffs.isEmpty ? "none" : shown.joined(separator: ", ")))
        }
        for st in SiteStatus.allCases where st != .open { for s in (by[st] ?? []).prefix(8) { print("   [\(st.rawValue)] \(s.name) · \(s.address) · \(s.sources.map(\.label).joined(separator: "+")) · \(s.note ?? "") · \(s.id) \(s.postalCode)") } }
        for s in open.prefix(5) { print("   [open] \(s.name) · \(s.address) · \(s.sources.map(\.label).joined(separator: "+")) · \(s.id)") }
        // As an owner would: choose every open one and add them, save and reopen, then search again and add again.
        var gym = GymSetup()
        gym.business = name
        let t0 = Date()
        let first = gym.addFound(open, brand: f.brand)
        let took = Date().timeIntervalSince(t0)
        let reopened = (try? JSONDecoder().decode(GymSetup.self, from: JSONEncoder().encode(gym))) ?? GymSetup()
        var again = reopened
        let second = again.addFound(f.found.filter { $0.status == .open }, brand: f.brand)
        let names = Set(gym.locations.map { $0.lowercased() })
        print("  Added \(first.added.count) (\(String(format: "%.2f", took))s), \(names.count) different names; after reopening, adding again: \(second.added.count) added, \(second.already) already there; ids kept: \(reopened.foundSites.allSatisfy { !$0.id.isEmpty }); other names for member files: \(reopened.clubNames.count)")
        if let json {
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? e.encode(f.found).write(to: URL(fileURLWithPath: json))
            if let counts = f.web.first(where: { !$0.counts.isEmpty })?.counts {
                try? e.encode(counts).write(to: URL(fileURLWithPath: json + ".counts.json"))
            }
            print("Wrote", json)
        }
    }
    #endif
}

// MARK: - One click, wherever it was

extension LocationFinder {
    /// A location the owner clicked: in Apple Maps' answers as they type, in their list, or in the drawing.
    struct Click: Sendable {
        enum From: String, Sendable { case search, saved, drawing }
        var from: From
        /// What the drawing lights: `listKey` of its name in the list.
        var key: String
        /// What is known of it at the click: its name and address at least.
        var site: FoundSite
        /// What was in the search box.
        var typed = ""
        /// Its own listing on Apple Maps, for its website and where it stands, when that isn't known yet.
        var lookup: (@MainActor @Sendable () async -> FoundSite?)?
        /// Told of the listing when it comes, however late: kept with the location in the list.
        var learned: (@MainActor @Sendable (FoundSite) -> Void)?
    }

    /// How long a click waits for its listing before searching with what it knows. The listing still counts when
    /// it comes later.
    static let lookupWait: Duration = .milliseconds(2500)
    /// How many businesses looked for are kept to come back to.
    static let mostKept = 12

    /// Every click on a location comes here. It is lit at once and its business's other locations come into the
    /// drawing as they are found, with nothing more to do:
    /// - one of the business shown is only lit;
    /// - one of a business looked for earlier brings that back at once, and carries on where it stopped;
    /// - any other is looked for by its website, its listing's website when Apple Maps gives it, else its name near it.
    func select(_ c: Click, near places: [SetupPlace]) {
        ticket += 1
        let t = ticket
        lookupTask?.cancel(); lookupTask = nil
        focus = c.key
        if stage != .idle, let shown = onPicture(c.site) {
            if anchor == nil { anchor = shown }
            learn(c, from: shown)
            return
        }
        if let back = recall(c.site, near: places) { focus = c.key; learn(c, from: back); return }
        var site = c.site
        if site.website == nil { site.website = Self.pageDomain(site) }
        // Nothing to tell which business by: no website, no address, no point. The name alone is asked, and with
        // more than one business by it, the owner says which.
        if site.website == nil, site.latitude == nil, site.street.isEmpty, site.city.isEmpty, c.lookup == nil {
            start(Self.businessName(of: site), near: places)
            focus = c.key
            return
        }
        if site.website != nil || c.lookup == nil {
            go(site, c, places)
            if c.lookup != nil, site.latitude == nil { listen(c, t, places, searching: true) }
            return
        }
        // Lit and shown at once as the one picked, while Apple Maps is asked for its listing.
        prepare(Self.businessName(of: site), near: [Self.place(site)] + places)
        stage = .resolving
        anchor = site
        focus = c.key
        pool.add(site)
        publish(force: true)
        listen(c, t, places, searching: false)
    }

    /// Waits for the clicked one's listing: a moment before searching with what is known, and on after that, to
    /// search again by its website if the listing brings one.
    private func listen(_ c: Click, _ t: Int, _ places: [SetupPlace], searching: Bool) {
        guard let lookup = c.lookup else { return }
        let look = Task { @MainActor in await lookup() }
        lookupTask = Task { @MainActor [weak self] in
            enum Heard: Sendable { case listing(FoundSite?), late }
            var started = searching
            if !started {
                let heard: Heard = await withTaskGroup(of: Heard.self) { g in
                    g.addTask { .listing(await look.value) }
                    g.addTask { try? await Task.sleep(for: Self.lookupWait); return .late }
                    let first = await g.next() ?? .late
                    g.cancelAll()
                    return first
                }
                guard let self, self.ticket == t, !Task.isCancelled else { return }
                if case .listing(let got) = heard {
                    var site = c.site
                    if let got { c.learned?(got); site = FoundSites.combine(site, got) } else { self.lookupFailed = true }
                    if site.website == nil { site.website = Self.pageDomain(site) }
                    self.go(site, c, places)
                    if got == nil { self.lookupFailed = true }
                    return
                }
                // Apple Maps is slow: on with what is known.
                self.go(c.site, c, places)
                started = true
            }
            let got = await look.value
            guard let self, self.ticket == t, !Task.isCancelled else { return }
            guard let got else { self.lookupFailed = true; return }
            c.learned?(got)
            let site = FoundSites.combine(c.site, got)
            if let w = site.website, !self.ownWebsites.contains(where: { FoundSites.sameWebsite($0, w) }) {
                // Its website, late: looked for again by it.
                self.go(site, c, places, fresh: true)
            } else if self.anchor.map({ FoundSites.sameSite($0, c.site) }) == true, self.anchor?.latitude == nil {
                self.anchor = site
                self.publish(force: true)
            }
        }
    }

    /// A location clicked where it is already shown: what was found for it is kept with it in the list, or, with
    /// nothing found where it stands, its listing is asked for, for that only.
    private func learn(_ c: Click, from shown: FoundSite) {
        guard c.site.latitude == nil, let learned = c.learned else { return }
        if shown.latitude != nil { learned(FoundSites.combine(c.site, shown)); return }
        guard let lookup = c.lookup else { return }
        Task { @MainActor in if let got = await lookup() { learned(got) } }
    }

    private func go(_ site: FoundSite, _ c: Click, _ places: [SetupPlace], fresh: Bool = false) {
        let failed = lookupFailed
        if fresh || stage == .resolving { begin(site, near: places, typed: c.typed) } else { pick(site, near: places, typed: c.typed) }
        lookupFailed = failed
        focus = c.key
    }

    /// A location shown for the business being looked for: the same gym however its address is written.
    private func onPicture(_ s: FoundSite) -> FoundSite? {
        found.first { f in
            f.status != .unrelated && (FoundSites.sameSite(f, s) || (FoundSites.fit(s.name, brand: brand) != .none && FoundSites.isAmong(s, [f])))
        }
    }

    // MARK: Businesses looked for earlier

    struct Kept {
        var stage: Stage, brand: String, brands: [FoundSites.Brand], scouted: [FoundSite], chosen: Set<String>
        var found: [FoundSite], web: [WebRead], areasPlanned: Int, areasSearched: Int, areasLeft: Int, mapsFailed: Int
        var mapsThrottled: Int, areasLeftToWebsite: Int, problem: String?, pool: FoundSites.Pool, typedSite: String?
        var anyKind: Bool, hosts: [String: String], doneAreas: Set<String>, donePages: Set<String>, robotsByHost: [String: Robots]
        var closedHosts: Set<String>, droppedSites: [String: String], homeStates: Set<String>, home: (Double, Double)?
        var bytesRead: Int, country: String, anchor: FoundSite?, firstSeen: [String], seenIDs: Set<String>
        var movedTo: [String: String], pending: [String: String], trusted: Set<String>, distrusted: Set<String>, lookupFailed: Bool
    }

    /// The website most places by the full name give, nearest the picked one first; nil when none gives one.
    nonisolated static func likelySite(of a: FoundSite, among sites: [FoundSite], brand: String) -> String? {
        var votes: [String: (n: Int, near: Double)] = [:]
        for s in sites where FoundSites.fit(s.name, brand: brand) == .full {
            guard let w = s.website else { continue }
            let d = a.latitude.flatMap { la in a.longitude.flatMap { lo in s.latitude.flatMap { sl in s.longitude.map { FoundSites.metres((la, lo), (sl, $0)) } } } } ?? .infinity
            let v = votes[w] ?? (0, .infinity)
            votes[w] = (v.n + 1, min(v.near, d))
        }
        return votes.max { ($0.value.n, -$0.value.near) < ($1.value.n, -$1.value.near) }?.key
    }

    /// Keeps the business shown, to come back to.
    fileprivate func keep() {
        guard !brand.isEmpty, stage != .idle, stage != .resolving, !found.isEmpty else { return }
        kept.removeAll { $0.brand == brand && $0.chosen == chosen }
        kept.insert(Kept(stage: stage, brand: brand, brands: brands, scouted: scouted, chosen: chosen, found: found, web: web,
                         areasPlanned: areasPlanned, areasSearched: areasSearched, areasLeft: areasLeft, mapsFailed: mapsFailed,
                         mapsThrottled: mapsThrottled, areasLeftToWebsite: areasLeftToWebsite, problem: problem, pool: pool,
                         typedSite: typedSite, anyKind: anyKind, hosts: hosts, doneAreas: doneAreas, donePages: donePages,
                         robotsByHost: robotsByHost, closedHosts: closedHosts, droppedSites: droppedSites, homeStates: homeStates,
                         home: home, bytesRead: bytesRead, country: country, anchor: anchor, firstSeen: firstSeen, seenIDs: seenIDs,
                         movedTo: movedTo, pending: pending, trusted: trusted, distrusted: distrusted, lookupFailed: lookupFailed), at: 0)
        if kept.count > Self.mostKept { kept.removeLast(kept.count - Self.mostKept) }
    }

    /// Brings back a business looked for earlier that has this location, at once; a search that was cut short by
    /// another click carries on from where it was.
    private func recall(_ site: FoundSite, near places: [SetupPlace]) -> FoundSite? {
        guard let i = kept.firstIndex(where: { k in
            k.anchor.map { FoundSites.sameSite($0, site) } == true || k.found.contains { f in
                f.status == .open && (FoundSites.sameSite(f, site) || (FoundSites.fit(site.name, brand: k.brand) != .none && FoundSites.isAmong(site, [f])))
            }
        }) else { return nil }
        let k = kept.remove(at: i)
        keep()
        work?.cancel(); early?.task.cancel(); early = nil
        run += 1
        stage = k.stage; brand = k.brand; brands = k.brands; scouted = k.scouted; chosen = k.chosen; found = k.found; web = k.web
        areasPlanned = k.areasPlanned; areasSearched = k.areasSearched; areasLeft = k.areasLeft; mapsFailed = k.mapsFailed
        mapsThrottled = k.mapsThrottled; areasLeftToWebsite = k.areasLeftToWebsite; problem = k.problem; pool = k.pool
        typedSite = k.typedSite; anyKind = k.anyKind; hosts = k.hosts; doneAreas = k.doneAreas; donePages = k.donePages
        robotsByHost = k.robotsByHost; closedHosts = k.closedHosts; droppedSites = k.droppedSites; homeStates = k.homeStates
        home = k.home; bytesRead = k.bytesRead; country = k.country; firstSeen = k.firstSeen; seenIDs = k.seenIDs
        movedTo = k.movedTo; pending = k.pending; trusted = k.trusted; distrusted = k.distrusted; lookupFailed = k.lookupFailed
        anchor = found.first { $0.status == .open && FoundSites.sameSite($0, site) } ?? k.anchor ?? site
        mapsWaiting = false
        switch k.stage {
        case .finding, .stopped:
            // Cut short by the other click: on from where it was.
            stage = .stopped
            resume()
        case .scouting, .choosing, .resolving, .idle:
            if let a = anchor { stage = .idle; begin(a, near: places, typed: "") }
        case .finished:
            break
        }
        return found.first { $0.status == .open && (FoundSites.sameSite($0, site) || FoundSites.isAmong(site, [$0])) } ?? anchor
    }

    // MARK: What it can say

    /// The clicked one's business: whether more are still being looked for, and whether every source answered.
    var reach: Reach {
        let others = found.filter { f in f.status == .open && !(anchor.map { FoundSites.isAmong(f, [$0]) } ?? false) }.count
        return Reach.of(working: isWorking, others: others, failed: partial)
    }

    /// Whether something asked didn't answer in full: the clicked one's listing, Apple Maps, a website, or the
    /// search was stopped. A website with no list of locations has answered.
    var partial: Bool {
        if lookupFailed || stage == .stopped || mapsFailed > 0 || areasLeft > 0 || !distrusted.isEmpty { return true }
        return web.contains { w in
            switch w.state {
            case .blocked, .stopped, .looking, .reading: return true
            case .done: return w.failed > 0
            case .noList: return false
            }
        }
    }

    /// The website a read's list came from: where the one read now leads, when it moved.
    func listSite(_ w: WebRead) -> String { movedTo[w.site] ?? w.site }

    /// The reads whose list is the business's own: not one from a website it leads to (or that other places by the
    /// name give) until that list has been seen to have the one picked.
    var ownLists: [WebRead] {
        web.filter { w in
            let t = listSite(w)
            return !distrusted.contains(t) && (pending[t] == nil || trusted.contains(t))
        }
    }

    /// A gym from a website's list that is held back: a website it leads to, not yet seen to list the one picked.
    func isHeld(_ s: FoundSite) -> Bool {
        guard s.sources.contains(.website), let d = Self.pageDomain(s), pending[d] != nil else { return false }
        return !trusted.contains(d)
    }

    /// The business's own websites: the one chosen, and where it now leads, once its list has the one picked.
    var ownWebsites: Set<String> {
        Set(chosen.filter { !$0.isEmpty && (pending[$0] == nil || trusted.contains($0)) }).union(trusted)
    }

    /// A website that leads to another's is trusted once the one picked is on that one's list, and left out when
    /// its list is read to the end without it.
    fileprivate func judgeMoved() {
        for (to, from) in pending where !trusted.contains(to) && !distrusted.contains(to) {
            let theirs = pool.sites.filter { $0.sources.contains(.website) && Self.pageDomain($0) == to }
            if let a = anchor, FoundSites.isAmong(a, theirs) {
                trusted.insert(to)
                continue
            }
            guard let read = web.first(where: { $0.site == from })?.state else { continue }
            let over: Bool
            switch read { case .done, .noList, .blocked, .stopped: over = true; default: over = false }
            guard over else { continue }
            distrusted.insert(to)
            problem = from == to
                ? "Its map listing gives no website. Others by the name give \(to), which doesn’t list this one, so they aren’t shown."
                : "\(from) now leads to \(to), whose list doesn’t have the one you picked, so its locations aren’t shown."
        }
    }

    /// The website a location's own page is on.
    nonisolated static func pageDomain(_ s: FoundSite) -> String? {
        guard let page = s.page ?? s.sourceIDs[SiteSource.website.rawValue], let host = URL(string: page)?.host else { return nil }
        return FoundSites.domain(host)
    }

    /// The business of a clicked location, by its name, town and website.
    nonisolated static func businessName(of s: FoundSite) -> String {
        FoundSites.businessName(s.name, city: s.city, website: s.website)
    }

    nonisolated static func place(_ s: FoundSite) -> SetupPlace {
        var here = SetupPlace(address: s.address, latitude: s.latitude, longitude: s.longitude)
        here.state = s.region.isEmpty ? nil : s.region.uppercased()
        return here
    }
}

extension LocationFinder {
    /// What didn't answer in full, in a few words; nil when everything did.
    var missing: String? {
        var parts: [String] = []
        if lookupFailed { parts.append("Apple Maps didn’t give its listing") }
        if mapsFailed > 0 { parts.append("Apple Maps didn’t answer \(mapsFailed) \(mapsFailed == 1 ? "search" : "searches")") }
        if areasLeft > 0 { parts.append("\(areasLeft) map areas weren’t searched") }
        for w in web {
            switch w.state {
            case .blocked(let why): parts.append("\(w.site) \(why)")
            case .stopped, .looking, .reading: parts.append("\(w.site) wasn’t read to the end")
            case .done where w.failed > 0: parts.append("\(w.failed) of \(w.site)’s pages didn’t load")
            default: break
            }
        }
        for d in distrusted.sorted() {
            if let from = pending[d], from != d { parts.append("\(from) now leads to \(d), which doesn’t list it") } else { parts.append("\(d)’s list doesn’t have it") }
        }
        if stage == .stopped { parts.append("it was stopped") }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }

    /// Looks for the picked one's business again from the start: after Apple Maps or a website didn't answer.
    func searchAgain() {
        guard let a = anchor else { resume(); return }
        let lit = focus
        kept.removeAll { k in k.anchor.map { FoundSites.sameSite($0, a) } == true }
        stage = .idle
        begin(a, near: [], typed: "")
        focus = lit
    }
}
