import SwiftUI
import MapKit
import IgnitrisCore

// Looking a gym up while its name is typed. The places Apple Maps knows that match drop from the box in a list,
// like quick search: the name as typed first, then the places.
//
// Two things go to Apple Maps, as they would from the Maps app: the gym's own name, once, when the question opens,
// and the letters typed into that one box. Nothing about the gym's members does.

/// One place the search found.
struct PlaceHit: Identifiable, Equatable {
    let id: String
    let title: String
    /// One line, without the country or the postcode: "12 River Rd, Portland, OR".
    let address: String
    /// What Apple Maps gave, kept to ask it where the place stands.
    var completion: MKLocalSearchCompletion? = nil
    /// Or the place itself, when a full search found it.
    var item: MKMapItem? = nil
    /// Apple Maps files it as a gym. A place filed as something else (a garage door firm called "Liftime") can
    /// still be in the list by its name, but Return never adds it unasked.
    var gym = true

    static func == (a: PlaceHit, b: PlaceHit) -> Bool { a.id == b.id }
}

// Apple Maps answers on the main thread, which is where this lives; the conformance says so to the compiler.
@MainActor @Observable
final class PlaceSearch: NSObject, @preconcurrency MKLocalSearchCompleterDelegate {
    /// The most places shown at once: a short list is read at a glance.
    static let most = 5
    /// How many are kept behind those, to fill the list again as places are added to the gym.
    private static let kept = 14

    /// The places for what is typed, best first: the gym's own that match, then what Apple Maps answers.
    private(set) var hits: [PlaceHit] = []

    @ObservationIgnored private var completer: MKLocalSearchCompleter?
    /// Answers already had, by what was typed: deleting a letter shows the earlier list at once.
    @ObservationIgnored private var answers: [String: [PlaceHit]] = [:]
    /// What is in the box now, and what Apple Maps last answered for it.
    @ObservationIgnored private var text = ""
    @ObservationIgnored private var fresh: [PlaceHit] = []
    /// The places that go by the gym's own name, asked for when the question opens. They are what its owner most
    /// likely looks for, so they show from the first letter, before Apple Maps has answered for that letter.
    @ObservationIgnored private var own: [PlaceHit] = []
    @ObservationIgnored private var ownName = ""
    @ObservationIgnored private var ownCompleter: MKLocalSearchCompleter?
    @ObservationIgnored private var around: MKCoordinateRegion?
    /// Apple Maps files many gyms as something else: a martial arts school, a climbing wall, a weightlifting club, a
    /// pilates studio. When the gyms-only answer has none by the name typed, the same is asked of every kind of
    /// place, and those whose names fit what was typed are shown under the gyms.
    @ObservationIgnored private var wide: MKLocalSearchCompleter?
    @ObservationIgnored private var wideAnswers: [String: [PlaceHit]] = [:]
    @ObservationIgnored private var wideFresh: [PlaceHit] = []
    /// What each wide question was asked for: Apple Maps finds nothing for "The Village Health Clubs" and all of
    /// them for "Village Health Clubs", so it is asked without a leading "The".
    @ObservationIgnored private var wideFor: [String: String] = [:]
    /// The last try, when neither list has a place by the name: Apple Maps' full search, which knows "Afterglow
    /// Milwaukee" where its quick list doesn't. Asked once per thing typed, after a pause in the typing.
    @ObservationIgnored private var fullAnswers: [String: [PlaceHit]] = [:]
    @ObservationIgnored private var fullFresh: [PlaceHit] = []
    @ObservationIgnored private var ownWide: MKLocalSearchCompleter?
    @ObservationIgnored private var ownOther: [PlaceHit] = []
    /// Full searches asked for and not answered yet, by what was typed.
    @ObservationIgnored private var fullAsked = Set<String>()
    /// The answer for exactly what is in the box is still to come: Apple Maps' quick list, the list of every kind
    /// of place asked when it has none by the name, or the full search after them.
    /// Each listed gym's website by its id, once Apple Maps has been asked: "lifetime.life", "" for none, or nil
    /// while not known.
    private(set) var sites: [String: String] = [:]
    /// Asked and not answered yet.
    private var sitesAsked = Set<String>()
    /// Asked, and Apple Maps gave no answer: not asked again.
    private var sitesUnknown = Set<String>()
    private var sitesTask: Task<Void, Never>?

    /// Once the list for what is typed has stood a moment, Apple Maps is asked for the websites of the places in it
    /// that fit, so the owner can tell one business's places from a lone listing by a like name ("lifetime.life"
    /// beside Life Time's clubs, "lifetimefitness.com" beside Richfield's). Asked once per place, a few at most, and
    /// only when two or more fit. Return never goes by them: with two that fit, the owner says which.
    func askSites(_ fitting: [PlaceHit]) {
        sitesTask?.cancel()
        for h in fitting where sites[h.id] == nil {
            if let m = h.item { sites[h.id] = FoundSites.ownSite(m.url?.host) ?? "" }
        }
        guard fitting.count >= 2, !Self.offline else { return }
        let ask = Array(fitting.filter(needsSite).prefix(Self.most))
        guard !ask.isEmpty else { return }
        if let mode = Self.standIn {
            for h in ask where sitesAsked.insert(h.id).inserted {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(200))
                    self.sitesAsked.remove(h.id)
                    if mode == .refuseSites || mode == .refuse { self.sitesUnknown.insert(h.id); return }
                    self.sites[h.id] = FinderWorld.current?.website(forHit: h.id) ?? Self.standInPlaces.first { $0.hit.id == h.id }?.site ?? ""
                }
            }
            return
        }
        let q = text
        sitesTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, self.text == q else { return }
            for h in ask {
                guard let c = h.completion, self.needsSite(h), self.sitesAsked.insert(h.id).inserted else { continue }
                Task { @MainActor in
                    defer { self.sitesAsked.remove(h.id) }
                    // No answer leaves it not known, and Return keeps to Apple Maps' order.
                    let answer: MKLocalSearch.Response
                    Self.asked += 1
                    do { answer = try await Outside.search(MKLocalSearch.Request(completion: c)) } catch {
                        #if DEBUG
                        print("     (no website for \(h.title), \(h.address): \((error as NSError).domain) \((error as NSError).code))")
                        #endif
                        self.sitesUnknown.insert(h.id); return
                    }
                    guard let m = answer.mapItems.first else { self.sitesUnknown.insert(h.id); return }
                    self.sites[h.id] = FoundSites.ownSite(m.url?.host) ?? ""
                }
            }
        }
    }

    private func needsSite(_ h: PlaceHit) -> Bool {
        sites[h.id] == nil && !sitesUnknown.contains(h.id) && (h.completion != nil || Self.standIn != nil)
    }

    /// What was typed (as `key` gives it) that Apple Maps refused or failed to answer, with no earlier answer for it
    /// to fall back on. The list then holds only places from before: the gym's own name, looked up ahead.
    private(set) var failed = Set<String>()
    /// What was typed whose list has stood still a moment since Apple Maps last answered for it.
    private(set) var quiet = ""
    @ObservationIgnored private var quietTask: Task<Void, Never>?

    /// Apple Maps' list for exactly what is in the box is in, and has stood still a moment: Apple Maps answers a few
    /// times as letters come, sometimes with the places for what was typed a moment before. Until then the list can
    /// hold places from before (the gym's own name looked up ahead), and Return never takes one of those.
    var answered: Bool {
        guard text.count >= 2, !Self.offline else { return true }
        #if DEBUG
        if Self.practice != nil { return true }
        #endif
        return answers[text] != nil && quiet == text && !failed.contains(text)
    }

    /// Apple Maps refused what is in the box (asked too often, or no connection).
    var refused: Bool { text.count >= 2 && failed.contains(text) }

    /// Another list for what is in the box is still to come: every kind of place, asked when no gym fits, or the
    /// full search after it.
    var more: Bool {
        guard text.count >= 2, !Self.offline else { return false }
        #if DEBUG
        if Self.practice != nil { return false }
        #endif
        return (text.count >= 3 && answers[text] != nil && wideAnswers[text] == nil) || fullAsked.contains(text)
    }

    /// The place is in Apple Maps' answers for exactly what is in the box, not only from the gym's own name looked up
    /// ahead.
    func confirms(_ id: String) -> Bool {
        guard text.count >= 2, !Self.offline else { return true }
        #if DEBUG
        if Self.practice != nil { return true }
        #endif
        return [answers[text], wideAnswers[text], fullAnswers[text]].contains { $0?.contains { $0.id == id } ?? false }
    }

    /// Asks Apple Maps again for what is in the box, after it refused or answered with nothing to go by.
    func retry() {
        guard text.count >= 2, !Self.offline else { return }
        failed.remove(text)
        answers[text] = nil
        wideAnswers[text] = nil
        fullAnswers[text] = nil
        if let mode = Self.standIn { standInLook(text, mode); return }
        warm()
        guard let completer else { return }
        let typed = completer.queryFragment
        completer.cancel()
        completer.queryFragment = ""
        Outside.list(typed, completer)
    }

    /// Apple Maps has answered for `q`: once its list has stood still a moment, Return may go by it.
    private func stood(_ q: String) {
        quietTask?.cancel()
        if quiet == q { quiet = "" }
        quietTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, self.text == q else { return }
            self.quiet = q
        }
    }

    /// Apple Maps refused `q`. An answer had for it before still stands.
    private func refuse(_ q: String) {
        guard answers[q] == nil || wideAnswers[q] == nil else { return }
        failed.insert(q)
        wideAnswers[q] = nil
    }
    /// Where the click test says the owner is, for a search with no gyms picked yet: Apple Maps then answers as it
    /// does for an owner there.
    static var testNear: (latitude: Double, longitude: Double)?

    /// Pictures drawn by `--snapshot` never go online: they show made-up places. `--live-places` beside it draws
    /// with the real search instead, to check the list against what Apple Maps really sends.
    private static let offline = AppModel.isSnapshot && !CommandLine.arguments.contains("--live-places")

    /// Gets the search ready before the first letter, so the first letter doesn't wait for it. With `near`, it
    /// looks around there first: a group's gyms are mostly in one part of the country.
    func warm(near: (latitude: Double, longitude: Double)? = nil) {
        Self.onScreen = self
        if completer == nil, !Self.offline, Self.standIn == nil { completer = asker() }
        if let near = near ?? (around == nil ? Self.testNear : nil) { look(around: near) }
    }

    /// Looks the gym's own name up ahead of any typing. Its places are then in the list from the first letter that
    /// matches them.
    func lookAhead(for name: String) {
        let q = Self.key(name)
        guard q.count >= 2 else { return }
        ownName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Apple Maps' answer for "Liftime" in Salt Lake City, asked as the question opened: Richfield's lone listing.
        if Self.standIn != nil {
            own = FinderWorld.current?.answersTyping == true ? [] : Self.standInPlaces.prefix(1).map(\.hit)
            compose()
            return
        }
        #if DEBUG
        if Self.offline || Self.practice != nil {
            own = (Self.practice ?? Self.canned).filter { Self.key($0.title) == q }
            compose()
            return
        }
        #endif
        // One of its own, so its answer is never taken for an answer to what is being typed.
        let c = asker()
        ownCompleter = c
        Outside.list(ownName, c)
        let w = asker(anyKind: true)
        ownWide = w
        ownOther = []
        Outside.list(ownName, w)
    }

    /// Asks for the places that match `text`. Until the answer is back the list stays as it was, so it never
    /// blinks between letters.
    func look(for typed: String) {
        let q = Self.key(typed)
        guard q != text else { return }
        text = q
        // Asked afresh: a refusal before says nothing of this time.
        failed.remove(q)
        // One letter is too little to ask Apple Maps with. The gym's own places can still match it.
        guard q.count >= 2 else {
            fresh = []
            wideFresh = []
            completer?.cancel()
            compose()
            return
        }
        #if DEBUG
        if Self.offline { fresh = Self.canned; compose(); return }
        if let practice = Self.practice {
            // Every word typed starts a word of the place.
            let words = q.split(separator: " ")
            fresh = practice.filter { h in
                let hay = Self.key(h.title + " " + h.address).split { $0 == " " || $0 == "," }
                return words.allSatisfy { w in hay.contains { $0.hasPrefix(w) } }
            }
            compose()
            return
        }
        #endif
        // Typed before (a letter deleted, say): the earlier list shows at once, and is still asked for afresh.
        if let known = answers[q] { fresh = known; stood(q) }
        if let known = wideAnswers[q] { wideFresh = known }
        fullFresh = fullAnswers[q] ?? []
        compose()
        if let mode = Self.standIn { standInLook(q, mode); return }
        warm()
        guard let completer else { return }
        // A number in it reads as a street address, for a gym Apple Maps doesn't list.
        completer.resultTypes = q.contains(where: \.isNumber) ? [.pointOfInterest, .address] : [.pointOfInterest]
        Outside.list(typed.trimmingCharacters(in: .whitespacesAndNewlines), completer)
    }

    /// Where a picked place stands, asked of Apple Maps once.
    func locate(_ hit: PlaceHit) async -> (latitude: Double, longitude: Double)? {
        guard let site = await resolve(hit), let la = site.latitude, let lo = site.longitude else { return nil }
        return (la, lo)
    }

    /// What Apple Maps knows of a picked place: its name, address in parts, where it stands, its website and its id.
    /// The website says which business it is.
    func resolve(_ hit: PlaceHit) async -> FoundSite? {
        // The stand-in never goes online: the made-up businesses' listing when the test has them, else none. While it
        // refuses the places' websites, or the list, it refuses a place's listing too, as Apple Maps does.
        if let mode = Self.standIn { return await FinderWorld.current?.resolve(hit, refusing: mode == .refuseSites || mode == .refuse) }
        #if DEBUG
        if Self.practice != nil { return Self.practiceSites[hit.id] }
        #endif
        if let item = hit.item {
            let site = LocationFinder.site(item)
            if let la = site.latitude, let lo = site.longitude { look(around: (la, lo)) }
            return site
        }
        guard let completion = hit.completion else { return nil }
        let found = await Self.place(for: completion)
        guard let site = found else { return nil }
        if let la = site.latitude, let lo = site.longitude { look(around: (la, lo)) }
        return site
    }

    /// What Apple Maps knows of a place picked from its list. When Apple Maps says it has been asked too often, the
    /// place is asked for again once it allows, twice at most: a click is never quietly lost.
    static func place(for completion: MKLocalSearchCompletion) async -> FoundSite? {
        for _ in 0..<3 {
            asked += 1
            do {
                let r = try await Outside.search(MKLocalSearch.Request(completion: completion))
                return r.mapItems.first.map(LocationFinder.site)
            } catch let e as MKError where e.code == .loadingThrottled {
                await MapsPacer.shared.throttled()
                try? await MapsPacer.shared.slot()
            } catch {
                return nil
            }
        }
        return nil
    }

    private func look(around spot: (latitude: Double, longitude: Double)) {
        let region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude),
                                        latitudinalMeters: 160_000, longitudinalMeters: 160_000)
        around = region
        completer?.region = region
        wide?.region = region
        // Earlier answers were for somewhere else. The gym's own places are asked for again from here.
        answers.removeAll()
        wideAnswers.removeAll()
        if !ownName.isEmpty { lookAhead(for: ownName) }
    }

    private func asker(anyKind: Bool = false) -> MKLocalSearchCompleter {
        Self.asked += 1
        let c = MKLocalSearchCompleter()
        c.delegate = self
        c.resultTypes = [.pointOfInterest]
        // Gyms, studios and clubs only. Without this the list fills with towns and shops of the same name.
        if !anyKind { c.pointOfInterestFilter = MKPointOfInterestFilter(including: [.fitnessCenter]) }
        if let around { c.region = around }
        return c
    }

    /// The list for what is typed: the gym's own places that match it stay on top from letter to letter, and what
    /// Apple Maps answers for those letters comes under them.
    private func compose() {
        guard !text.isEmpty else { hits = []; return }
        var seen = Set<String>()
        let mine = (own + ownOther).filter { GymSetup.placeFits(title: $0.title, address: $0.address, typed: text) }
        let all = (mine + fresh + wideFresh + fullFresh).filter { seen.insert($0.id).inserted }
        hits = Array(all.prefix(Self.kept))
    }

    // MARK: Answers from Apple Maps

    /// Apple Maps answers about four times a second while someone types, each time with the places for what had
    /// been typed a moment before. Every answer is shown as it comes, so the list follows the typing; the last one
    /// is for exactly what is in the box.
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        var seen = Set<String>(), found: [PlaceHit] = []
        for r in completer.results {
            let title = r.title.trimmingCharacters(in: .whitespacesAndNewlines), address = Self.tidy(r.subtitle)
            // Apple Maps sometimes lists one place twice, a space apart.
            let id = Self.key(title + " | " + address)
            guard !title.isEmpty, seen.insert(id).inserted else { continue }
            found.append(PlaceHit(id: id, title: title, address: address, completion: r))
            if found.count == Self.kept { break }
        }
        if completer === ownCompleter {
            own = found
        } else if completer === ownWide {
            // Places by the gym's own name filed as something other than a gym.
            ownOther = found.filter { GymSetup.placeFits(title: $0.title, address: $0.address, typed: ownName) }.map { var h = $0; h.gym = false; return h }
        } else if completer === self.completer {
            take(found, for: completer.queryFragment)
            return
        } else if completer === wide {
            let asked = Self.key(completer.queryFragment)
            let q = wideFor[asked] ?? asked
            let named = found.filter { GymSetup.placeFits(title: $0.title, address: $0.address, typed: asked) }.map { var h = $0; h.gym = false; return h }
            wideAnswers[q] = named
            if named.isEmpty { searchFully(q, typed: completer.queryFragment) }
            guard q == text else { return }
            wideFresh = named
            stood(q)
        } else {
            // An earlier look ahead, asked from somewhere else.
            return
        }
        compose()
    }

    /// Apple Maps' quick list of gyms for `typed`.
    private func take(_ found: [PlaceHit], for typed: String) {
        let q = Self.key(typed)
        answers[q] = found
        failed.remove(q)
        // None by the name typed among the gyms: ask every kind of place too.
        if q.count >= 3, !found.contains(where: { GymSetup.placeFits(title: $0.title, address: $0.address, typed: q) }) {
            if wideAnswers[q] == nil {
                if Self.standIn != nil {
                    // The stand-in knows no other kind of place, and no more by the name.
                    wideAnswers[q] = []
                    fullAnswers[q] = []
                } else {
                    if wide == nil { wide = asker(anyKind: true) }
                    let bare = Self.withoutThe(typed)
                    wideFor[Self.key(bare)] = q
                    wide?.resultTypes = completer?.resultTypes ?? [.pointOfInterest]
                    if let wide { Outside.list(bare, wide) }
                }
            }
        } else {
            wideAnswers[q] = []
        }
        guard q == text else { return }
        fresh = found
        wideFresh = wideAnswers[q] ?? []
        stood(q)
        compose()
    }

    /// Apple Maps' full search for what was typed, when nothing in either quick list fits it: a name and its town
    /// ("Afterglow Milwaukee", "Club Fitness Fenton MO"), two words or more, the last a whole word or a state. Only
    /// once the typing has paused, so it isn't asked for every letter.
    private func searchFully(_ q: String, typed: String) {
        let last = q.split(separator: " ").last.map(String.init) ?? ""
        guard fullAnswers[q] == nil, q.split(separator: " ").count >= 2,
              last.count >= 3 || (last.count == 2 && Regions.name(last.uppercased()) != nil) else { return }
        fullAsked.insert(q)
        Task { @MainActor in
            defer { self.fullAsked.remove(q) }
            try? await Task.sleep(for: .milliseconds(600))
            guard self.text == q, self.fullAnswers[q] == nil else { return }
            self.fullAnswers[q] = []
            @MainActor func ask(near: Bool) async -> [PlaceHit]? {
                let r = MKLocalSearch.Request()
                r.naturalLanguageQuery = typed
                r.resultTypes = .pointOfInterest
                if near, let around = self.around { r.region = around }
                Self.asked += 1
                guard let items = try? await Outside.search(r).mapItems else { return nil }
                return items.compactMap { m -> PlaceHit? in
                    let title = (m.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let address = Self.tidy(m.placemark.title ?? "")
                    // Its name, or its website ("Club Elite" of clubfitness.us, for "Club Fitness Fenton MO").
                    guard !title.isEmpty, GymSetup.placeFits(title: title, address: address, typed: q)
                            || GymSetup.siteFits(site: m.url?.host, address: address, typed: q) else { return nil }
                    return PlaceHit(id: Self.key(title + " | " + address), title: title, address: address, item: m,
                                    gym: m.pointOfInterestCategory == .fitnessCenter)
                }
            }
            // Near the gyms already picked first; a gym far from them (a second business, another state) from
            // anywhere.
            guard var hits = await ask(near: true) else {
                // Refused: not known, so asked again next time.
                self.fullAnswers[q] = nil
                self.failed.insert(q)
                return
            }
            if hits.isEmpty, self.around != nil, self.text == q { hits = await ask(near: false) ?? [] }
            self.fullAnswers[q] = hits
            guard self.text == q else { return }
            self.fullFresh = hits
            self.stood(q)
            self.compose()
        }
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        // No connection, or Apple Maps asked too often (MKError 3). Return then adds nothing by itself: the owner
        // clicks their gym if it is in the list, or presses Return again to ask once more.
        guard completer === self.completer, Self.key(completer.queryFragment) == text else {
            // The list of every kind of place failed: what it would have found is not known.
            if completer === wide { refuse(wideFor[Self.key(completer.queryFragment)] ?? Self.key(completer.queryFragment)) }
            return
        }
        refuse(text)
        if answers[text] == nil { fresh = [] }
        compose()
    }

    // MARK: Tidying

    /// A name without a leading "The": "The Village Health Clubs" is "Village Health Clubs".
    static func withoutThe(_ text: String) -> String { FoundSites.withoutThe(text) }

    /// What was typed, for comparing: lower case, single spaces.
    static func key(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// "4265 Howard Ave, Kensington, MD  20895, United States" → "4265 Howard Ave, Kensington, MD".
    static func tidy(_ subtitle: String) -> String {
        var parts = subtitle.split(separator: ",").map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }
        if parts.count > 1, let last = parts.last, countries.contains(last.lowercased()) { parts.removeLast() }
        if let last = parts.last, parts.count > 1 {
            // An American ZIP code after the state.
            parts[parts.count - 1] = last.replacingOccurrences(of: #"\s+\d{5}(-\d{4})?$"#, with: "", options: .regularExpression)
        }
        return parts.joined(separator: ", ")
    }

    /// Every country's name as this Mac writes it, lower case.
    private static let countries: Set<String> = Set(Locale.Region.isoRegions.compactMap {
        Locale.current.localizedString(forRegionCode: $0.identifier)?.lowercased()
    })

    // MARK: The click test's stand-in for Apple Maps

    /// Under the click test only (`--return-cases`), in place of Apple Maps, which it never asks: the places Apple
    /// Maps listed for Nate's "Lifetime fit" in Salt Lake City, Richfield's lone "Life Time Fitness" first. `answer`
    /// answers each question in 0.3 s; `slow` takes 4 s over the list; `refuseSites` answers the list and refuses each
    /// website asked for, as Apple Maps does when asked too often (MKError 3, loading throttled); `refuse` refuses the
    /// list too, leaving only Richfield, from the gym's own name looked up as the question opened; `empty` answers the
    /// list with nothing at all, as Apple Maps may when asked too often, leaving Richfield too.
    enum StandIn: String, CaseIterable { case answer, slow, refuseSites = "refuse-sites", refuse, empty }
    static var standIn: StandIn?
    /// The search on screen, for the test to clear between its cases.
    static weak var onScreen: PlaceSearch?
    /// Questions put to Apple Maps from here, while the app runs: none under the stand-in.
    static private(set) var asked = 0

    static let standInPlaces: [(hit: PlaceHit, site: String)] = ([
        ("Life Time Fitness", "80 E 1000 N, Richfield, UT", "lifetimefitness.com"),
        ("Life Time", "10996 S River Front Pkwy, South Jordan, UT", "lifetime.life"),
        ("Lifetime Fitness", "121 Carnegie St, Henderson, NV", "lifetime.life"),
        ("Lifetime Fitness Cherry Creek", "500 S Cherry St, Denver, CO", "lifetime.life"),
        ("Lifetime Fitness", "24700 N 67th Ave, Peoria, AZ", "lifetime.life"),
        ("VASA Fitness", "7984 S 1300 E, Sandy, UT", "vasafitness.com"),
    ] as [(String, String, String)]).map { (hit: PlaceHit(id: PlaceSearch.key($0.0 + " | " + $0.1), title: $0.0, address: $0.1), site: $0.2) }

    private func standInLook(_ q: String, _ mode: StandIn) {
        if let world = FinderWorld.current, world.answersTyping {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(world.completeWait))
                guard self.text == q else { return }
                self.take(world.complete(q), for: q)
            }
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(mode == .slow ? 4000 : 300))
            guard self.text == q, Self.standIn != nil else { return }
            if mode == .refuse { self.refuse(q); self.compose(); return }
            if mode == .empty { self.take([], for: q); return }
            // The places whose names fit, and, for a word of a gym's name, another gym nearby, as Apple Maps adds.
            let found = Self.standInPlaces.map(\.hit).filter {
                GymSetup.placeFits(title: $0.title, address: $0.address, typed: q) || (q.contains("fit") && $0.title == "VASA Fitness")
            }
            self.take(found, for: q)
        }
    }

    /// The click test, between its cases: everything said for what was typed is forgotten, as if never asked. The
    /// gym's own name, looked up as the question opened, stays.
    func forget() {
        answers.removeAll(); wideAnswers.removeAll(); fullAnswers.removeAll(); fullAsked.removeAll()
        fresh = []; wideFresh = []; fullFresh = []
        sites.removeAll(); sitesUnknown.removeAll(); sitesAsked.removeAll()
        failed.removeAll(); quiet = ""; text = ""
        compose()
    }

    #if DEBUG
    /// `Ignitris --places-check "planet fitness"`: types that into the real search a letter at a time, as fast as a
    /// person would, and prints when each list of places arrives and where the first one stands. With
    /// `--gym "Planet Fitness"` that name is looked up first, as it is when the question opens.
    static func check(_ text: String, gym: String? = nil) async {
        let search = PlaceSearch()
        search.warm()
        if let gym {
            let asked = Date()
            search.lookAhead(for: gym)
            while search.own.isEmpty, Date().timeIntervalSince(asked) < 3 { try? await Task.sleep(for: .milliseconds(8)) }
            print(String(format: "“%@” looked up ahead: %d places after %.0f ms", gym, search.own.count, Date().timeIntervalSince(asked) * 1000))
            // The moment someone needs to reach the box and start typing.
            try? await Task.sleep(for: .milliseconds(400))
        }
        let start = Date()
        func ms() -> String { String(format: "%5.0f ms", Date().timeIntervalSince(start) * 1000) }
        var typed = "", shown: [String] = []
        func watch(for seconds: Double) async {
            let until = Date().addingTimeInterval(seconds)
            while Date() < until {
                try? await Task.sleep(for: .milliseconds(8))
                let now = search.hits.map(\.id)
                if now != shown {
                    shown = now
                    print("\(ms())  “\(typed)” shows \(search.hits.count):", search.hits.map { "\($0.title) · \($0.address)" }.joined(separator: "  |  "))
                }
            }
        }
        for ch in text {
            typed.append(ch)
            search.look(for: typed)
            await watch(for: 0.11)
        }
        await watch(for: 1.0)
        guard let first = search.hits.first else { print("Nothing found for “\(text)”."); return }
        let asked = Date()
        let spot = await search.locate(first)
        print(String(format: "Where “%@” stands, %.0f ms after asking: %@", first.title, Date().timeIntervalSince(asked) * 1000,
                     spot.map { String(format: "%.4f, %.4f", $0.latitude, $0.longitude) } ?? "not found"))
        // Deleting a letter: the list from before shows at once.
        typed = String(text.dropLast())
        let back = Date()
        search.look(for: typed)
        print(String(format: "One letter deleted: %d places shown after %.1f ms", search.hits.count, Date().timeIntervalSince(back) * 1000))
        await watch(for: 0.8)
    }

    /// Made-up places for the pictures drawn by `--snapshot`, which never go online.
    /// The click test's made-up places, in place of Apple Maps: what the list shows for each, and what clicking
    /// one finds.
    static var practice: [PlaceHit]?
    static var practiceSites: [String: FoundSite] = [:]

    static let canned = [
        PlaceHit(id: "c1", title: "Riverside Strength", address: "410 SE Water Ave, Portland, OR"),
        PlaceHit(id: "c2", title: "Riverside Strength", address: "2218 NW Mill Pond Rd, Portland, OR"),
        PlaceHit(id: "c3", title: "Riverside Strength", address: "955 Harbor Way, Vancouver, WA"),
        PlaceHit(id: "c4", title: "River City Yoga", address: "1820 NE Alberta St, Portland, OR"),
        PlaceHit(id: "c5", title: "Riverfront CrossFit", address: "77 SW Naito Pkwy, Portland, OR"),
        PlaceHit(id: "c6", title: "Rivermark Pilates", address: "3301 SE Hawthorne Blvd, Portland, OR"),
    ]
    #endif
}

// MARK: The list

/// The list that drops from the location box: the places that match what is typed, the one Return would add marked
/// with the Return key, then the name as typed, for a gym Apple Maps doesn't know.
struct PlaceList: View {
    /// What is in the box, without the spaces round it.
    let typed: String
    /// That name is already one of the gym's locations.
    let taken: Bool
    let hits: [PlaceHit]
    /// The row Return adds: a place's id, or "" for the name as typed. nil when Return would add nothing.
    let picked: String?
    /// Return was pressed before Apple Maps answered, and waits a moment for it.
    var waiting = false
    /// Each place's website, by its id, when they are not all the same: which listing is which business.
    var websites: [String: String] = [:]
    /// Why Return added nothing, over the list.
    var ask: String? = nil
    var askWhy = ""
    let choose: (PlaceHit?) -> Void
    @Environment(\.textScale) private var scale
    /// The row under the pointer: "" is the name as typed. It only tints the row. Return keeps to `picked`, so a
    /// pointer that happens to rest where the list opens never changes what Return adds.
    @State private var hover: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        // As tall as its rows when they fit the room under the box. In a short window it keeps to that room and
        // scrolls inside it, the last row fading out to say there is more.
        ViewThatFits(in: .vertical) {
            rows
            ScrollViewReader { proxy in
                ScrollView { rows }
                    .scrollBounceBehavior(.basedOnSize)
                    .footFade(28)
                    .onChange(of: picked) { _, id in if let id { proxy.scrollTo(id, anchor: nil) } }
            }
        }
        .background(StepLook.raised, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(StepLook.raisedEdge, lineWidth: 1))
        // One shape casts the shadow, not each row and word.
        .compositingGroup()
        .shadow(color: Color.shade.opacity(0.10), radius: 2, y: 1)
        .shadow(color: Color.shade.opacity(0.30), radius: 22, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Suggestions")
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let ask {
                Text(ask).textStyle(.label).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.top, 7).padding(.bottom, 5)
                    .uiTarget("ask:\(askWhy)")
                    .onAppear { if UIClickTest.on { UIClickTest.lines["ask:\(askWhy)"] = ask } }
                    .onChange(of: ask) { _, now in if UIClickTest.on { UIClickTest.lines["ask:\(askWhy)"] = now } }
            }
            if !hits.isEmpty {
                Text("Places on Apple Maps").textStyle(.small).foregroundStyle(Theme.faint)
                    .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(hits) { placeRow($0).id($0.id) }
                Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 4)
                    .accessibilityHidden(true)
            }
            typedRow.id("")
        }
        .padding(5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var typedRow: some View {
        let on = picked == "" && !taken
        return Button { choose(nil) } label: {
            HStack(spacing: Self.gap) {
                Glyph(taken ? "checkmark" : "plus", size: 13 * scale).foregroundStyle(taken ? Theme.faint : Theme.muted)
                    .frame(width: 14)
                if taken {
                    Text("“\(typed)” is already in your list").textStyle(.body).foregroundStyle(Theme.muted)
                        .lineLimit(1).truncationMode(.middle)
                } else {
                    HStack(spacing: 4) {
                        Text(waiting ? "Looking for" : "Add").textStyle(.body).foregroundStyle(Theme.muted).fixedSize()
                        Text("“\(typed)”").textStyle(.body).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
                        // With places above, this row is for a gym Apple Maps doesn't have.
                        if !hits.isEmpty, !waiting { Text("as typed").textStyle(.body).foregroundStyle(Theme.muted).fixedSize() }
                    }
                }
                Spacer(minLength: 8)
                if waiting { ProgressView().controlSize(.small) } else if on { returnKey }
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(fill(on: on, hover: hover == "" && !taken))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(taken)
        .onHover { inside in hover = inside ? "" : (hover == "" ? nil : hover) }
        .uiTarget("typed")
        .accessibilityLabel(taken ? "\(typed) is already in your list" : hits.isEmpty ? "Add \(typed)" : "Add \(typed) as typed")
    }

    private func placeRow(_ hit: PlaceHit) -> some View {
        let on = picked == hit.id
        return Button { choose(hit) } label: {
            HStack(spacing: Self.gap) {
                SlabMark().frame(width: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.title).textStyle(.body).foregroundStyle(Theme.text).lineLimit(1)
                    if !hit.address.isEmpty || websites[hit.id] != nil {
                        HStack(spacing: 0) {
                            Text(hit.address).textStyle(.label).foregroundStyle(Theme.muted).lineLimit(1)
                            if let site = websites[hit.id] {
                                Text((hit.address.isEmpty ? "" : " · ") + site).textStyle(.label).foregroundStyle(Theme.faint)
                                    .lineLimit(1).fixedSize().uiTarget("site:\(hit.title)|\(hit.address)|\(site)")
                            }
                        }
                    }
                }
                Spacer(minLength: 8)
                if on { returnKey }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(fill(on: on, hover: hover == hit.id))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { inside in hover = inside ? hit.id : (hover == hit.id ? nil : hover) }
        .uiTarget("place:\(hit.title)|\(hit.address)")
        .accessibilityLabel(([hit.title, hit.address] + (websites[hit.id].map { [$0] } ?? [])).filter { !$0.isEmpty }.joined(separator: ", "))
    }

    /// Between a row's mark and its words. With it the words start exactly under the words typed in the box above.
    private static let gap: CGFloat = 11

    /// The Return key, on the row it would add.
    private var returnKey: some View {
        Glyph("return", size: 11 * scale).foregroundStyle(Theme.faint).uiTarget("returnKey")
    }

    /// 9-point corners inside the list's 14 with its 5 of padding, so the two curves run together.
    private func fill(on: Bool, hover: Bool) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.fg.opacity(on ? 0.08 : hover ? 0.045 : 0))
    }
}

// MARK: Hanging a view under a control

/// A view to draw over the page, and the frame of the control it hangs from.
struct FloatItem {
    let anchor: Anchor<CGRect>
    let view: AnyView
}

struct FloatKey: PreferenceKey {
    static var defaultValue: [FloatItem] { [] }
    static func reduce(value: inout [FloatItem], nextValue: () -> [FloatItem]) { value += nextValue() }
}

extension View {
    /// Hangs `content` just under this view while `shown`, as wide as this view. It is drawn by the `floatHost()`
    /// above, over everything there, so no scrolling area or card in between can cut it off.
    func floating<V: View>(_ shown: Bool, @ViewBuilder content: () -> V) -> some View {
        let view = shown ? AnyView(content()) : nil
        return anchorPreference(key: FloatKey.self, value: .bounds) { anchor in
            view.map { [FloatItem(anchor: anchor, view: $0)] } ?? []
        }
    }

    /// Draws what the views inside hang out with `floating`.
    func floatHost() -> some View {
        overlayPreferenceValue(FloatKey.self) { items in
            GeometryReader { geo in
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    Floated(view: item.view, frame: geo[item.anchor], room: geo.size)
                }
            }
            // With nothing hanging, this layer is not there at all for the pointer.
            .allowsHitTesting(!items.isEmpty)
        }
    }
}

/// One hanging view, under its control. It is given the room there is between the control and the foot of the
/// window, and no more, so it can never run off the window. Only when there is next to nothing under the control
/// does it stand over it instead.
private struct Floated: View {
    let view: AnyView
    let frame: CGRect
    let room: CGSize

    var body: some View {
        let gap: CGFloat = 6, margin: CGFloat = 12
        let below = room.height - frame.maxY - gap - margin, above = frame.minY - gap - margin
        let under = below >= 190 || below >= above
        let limit = max(120, under ? below : above)
        view
            .frame(width: frame.width)
            .frame(height: limit, alignment: under ? .top : .bottom)
            .offset(x: frame.minX, y: under ? frame.maxY + gap : frame.minY - gap - limit)
    }
}

// MARK: A click anywhere

extension View {
    /// While `on`, calls `action` each time the mouse button comes up anywhere in the app, with where the pointer
    /// was in the window, measured from its top left. The click itself still goes to whatever was clicked.
    func onClickAnywhere(while on: Bool, _ action: @escaping (CGPoint) -> Void) -> some View {
        modifier(ClickAnywhere(on: on, action: action))
    }
}

private struct ClickAnywhere: ViewModifier {
    let on: Bool
    let action: (CGPoint) -> Void
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onChange(of: on, initial: true) { _, now in
                if now { start() } else { stop() }
            }
            .onDisappear(perform: stop)
    }

    private func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { event in
            let at = event.locationInWindow, window = event.windowNumber
            MainActor.assumeIsolated {
                // AppKit measures from the bottom of the window, SwiftUI from the top.
                let tall = NSApp.window(withWindowNumber: window)?.contentView?.bounds.height ?? 0
                action(CGPoint(x: at.x, y: tall - at.y))
            }
            return event
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
