#if DEBUG
import Foundation
import MapKit
import IgnitrisCore

// `Ignitris --click-test "Chuze Fitness" --expect chuze.json --json out.json [--timeout 600]` does what an owner does
// on "Where are your gyms?": types the gym's name, clicks one of its real locations in the list that drops down, and
// waits while the drawing fills with that business's other locations. It writes what the drawing shows, with how
// long it took. `--expect` is the business's own list of addresses ({"addresses": [{"street", "city", "state",
// "zip"}]}); the click goes to the first place in the list at one of them, as the owner's own would. Development
// builds only. It opens no window and no data.
@MainActor
enum ClickTest {
    struct Hits: @unchecked Sendable { let list: [MKLocalSearchCompletion] }

    /// Asks Apple Maps for places as letters are typed, as the location box does.
    @MainActor private final class Typing: NSObject, @preconcurrency MKLocalSearchCompleterDelegate {
        var done: CheckedContinuation<Hits, Never>?
        let completer = MKLocalSearchCompleter()
        init(anyKind: Bool = false) {
            super.init()
            completer.delegate = self
            completer.resultTypes = [.pointOfInterest]
            if !anyKind { completer.pointOfInterestFilter = MKPointOfInterestFilter(including: [.fitnessCenter]) }
        }
        func completerDidUpdateResults(_ c: MKLocalSearchCompleter) { finish() }
        func completer(_ c: MKLocalSearchCompleter, didFailWithError error: Error) { finish() }
        private func finish() {
            guard let d = done else { return }
            done = nil
            d.resume(returning: Hits(list: completer.results))
        }
        func ask(_ text: String) async -> [MKLocalSearchCompletion] {
            let hits = await withCheckedContinuation { (k: CheckedContinuation<Hits, Never>) in
                done = k
                completer.queryFragment = text
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(8))
                    self?.finish()
                }
            }
            return hits.list
        }
    }

    struct Expected: Decodable { var street: String; var city: String?; var state: String?; var zip: String? }
    struct Expect: Decodable { var addresses: [Expected] }

    /// Whether an address line is at one of the expected addresses: the same house number and street word.
    static func at(_ line: String, _ e: Expected) -> Bool {
        let a = FoundSites.streetKey(line.components(separatedBy: ",").first ?? line), b = FoundSites.streetKey(e.street)
        let na = FoundSites.houseNumber(line.components(separatedBy: ",").first ?? line), nb = FoundSites.houseNumber(e.street)
        guard !na.isEmpty, na == nb else { return false }
        let wa = Set(a.split(separator: " ").dropFirst().map(String.init)), wb = Set(b.split(separator: " ").dropFirst().map(String.init))
        return !wa.intersection(wb).subtracting(["n", "s", "e", "w", "st", "rd", "ave", "blvd", "dr", "hwy", "suite", "ste"]).isEmpty
    }

    static func run(_ name: String, expect: String?, json: String?, timeout: Double) async {
        let start = Date()
        func t() -> Double { (Date().timeIntervalSince(start) * 10).rounded() / 10 }
        let expected = expect.flatMap { FileManager.default.contents(atPath: $0) }.flatMap { try? JSONDecoder().decode(Expect.self, from: $0) }?.addresses ?? []
        var log: [String] = []
        func say(_ s: String) { print(String(format: "%6.1fs ", t()) + s); log.append(String(format: "%.1fs ", t()) + s) }

        // 1. The name, typed into the box. As in the box, places of any kind by the name come under the gyms when no
        // gym has it.
        // Then, with nothing by the name in either, Apple Maps' full search for a name and town, as the box does.
        struct Row { let title: String; let subtitle: String; var completion: MKLocalSearchCompletion? = nil; var item: MKMapItem? = nil }
        let typing = Typing(), wide = Typing(anyKind: true)
        func list(_ text: String) async -> [Row] {
            func rows(_ c: [MKLocalSearchCompletion]) -> [Row] { c.map { Row(title: $0.title, subtitle: $0.subtitle, completion: $0) } }
            func fits(_ h: Row, _ typed: String) -> Bool { GymSetup.placeFits(title: h.title, address: h.subtitle, typed: typed) }
            let gyms = rows(await typing.ask(text))
            if gyms.contains(where: { fits($0, text) }) { return gyms }
            let bare = PlaceSearch.withoutThe(text)
            let other = rows(await wide.ask(bare)).filter { fits($0, bare) }
            if !other.isEmpty || text.split(separator: " ").count < 2 { return gyms + other }
            let r = MKLocalSearch.Request()
            r.naturalLanguageQuery = text
            r.resultTypes = .pointOfInterest
            let items = (try? await MKLocalSearch(request: r).start().mapItems) ?? []
            return gyms + items.map { Row(title: $0.name ?? "", subtitle: $0.placemark.title ?? "", item: $0) }.filter { fits($0, text) }
        }
        var query = name
        var hits = await list(name)
        say("Typed \"\(name)\": \(hits.count) places in the list")
        func real(_ h: Row) -> Bool { expected.contains { at(PlaceSearch.tidy(h.subtitle), $0) } }
        var pickAt = hits.prefix(14).firstIndex(where: real)
        // Not among them: the owner types their town after the name, as they would.
        if pickAt == nil, let town = expected.first?.city, !town.isEmpty {
            query = name + " " + town
            hits = await list(query)
            say("Typed \"\(query)\": \(hits.count) places")
            pickAt = hits.prefix(14).firstIndex(where: real)
        }
        var out: [String: Any] = ["name": name, "query": query, "expected": expected.count]
        guard let i = pickAt ?? (hits.isEmpty ? nil : 0) else {
            say("Nothing to click")
            out["failure"] = "no place in the list"
            write(out, log, json)
            return
        }
        let hit = hits[i]
        out["clicked"] = ["title": hit.title, "address": PlaceSearch.tidy(hit.subtitle), "row": i + 1, "isBranch": pickAt != nil]
        say("Clicked row \(i + 1): \(hit.title) · \(PlaceSearch.tidy(hit.subtitle))" + (pickAt == nil ? " (not one of its listed addresses)" : ""))

        // 2. The click: the place is added, Apple Maps says what it is, and the finder looks for its business.
        var setup = GymSetup()
        setup.business = name
        let title = hit.title, address = PlaceSearch.tidy(hit.subtitle)
        let saved = setup.addPlace(title: title, address: address) ?? title
        let site: FoundSite? = if let item = hit.item { LocationFinder.site(item) } else if let c = hit.completion {
            await PlaceSearch.place(for: c)
        } else { nil }
        guard let site else {
            say("Apple Maps gave nothing for the place clicked")
            out["failure"] = "the click resolved to nothing"
            write(out, log, json)
            return
        }
        if let name = setup.placeName(title: title, address: address), var p = setup.places?[name] {
            p.latitude = site.latitude; p.longitude = site.longitude; p.street = site.street.isEmpty ? nil : site.street
            p.city = site.city.isEmpty ? nil : site.city; p.state = site.region.isEmpty ? nil : site.region.uppercased()
            p.postalCode = site.postalCode.isEmpty ? nil : site.postalCode; p.sourceIDs = site.sourceIDs; p.sources = site.sources.map(\.rawValue)
            setup.places?[name] = p
        }
        out["website"] = site.website ?? ""
        let finder = LocationFinder()
        finder.pick(site, near: Array((setup.places ?? [:]).values), typed: query)
        finder.focus = LocationFinder.listKey(saved)
        say("Picked: website \(site.website ?? "none"); looking for \"\(finder.brand)\"")
        let clickedAt = t()

        // 3. The drawing fills.
        var firstBranch: Double?, lastCount = -1, timedOut = false
        while true {
            try? await Task.sleep(for: .seconds(1))
            let b = Branches(setup: setup, finder: finder)
            if firstBranch == nil, !b.previews.isEmpty { firstBranch = t(); say("First other location in the drawing") }
            if b.previews.count != lastCount, Int(t()) % 5 == 0 { say("Drawing: 1 in the list, \(b.previews.count) found · " + finder.coverage.joined(separator: " / ")); lastCount = b.previews.count }
            if finder.stage == .finished || finder.stage == .idle || finder.stage == .stopped { break }
            if finder.stage == .choosing { say("Asked which business (should not happen after a click)"); break }
            if t() > timeout { finder.stop(); timedOut = true; say("Timed out; stopped"); break }
        }
        let b = Branches(setup: setup, finder: finder)
        func row(_ s: FoundSite, saved: Bool) -> [String: Any] {
            ["name": s.name, "street": s.street, "city": s.city, "region": s.region, "postal": s.postalCode,
             "lat": s.latitude ?? 0, "lng": s.longitude ?? 0, "saved": saved, "sources": s.sources.map(\.rawValue), "id": s.id, "status": s.status.rawValue,
             "website": s.website ?? "", "note": s.note ?? ""]
        }
        var graph: [[String: Any]] = setup.foundSites.map { row($0, saved: true) }
        graph += b.previewSites.map { row($0, saved: false) }
        out["graph"] = graph
        out["uncertain"] = finder.found.filter { $0.status == .uncertain }.map { row($0, saved: false).merging(["note": $0.note ?? ""]) { a, _ in a } }
        out["upcoming"] = finder.found.filter { $0.status == .upcoming }.map { row($0, saved: false) }
        out["unrelated"] = finder.found.filter { $0.status == .unrelated }.count
        out["coverage"] = finder.coverage
        out["stage"] = "\(finder.stage)"
        out["timedOut"] = timedOut
        out["times"] = ["click": clickedAt, "firstBranch": firstBranch ?? -1, "end": t()]
        out["brand"] = finder.brand
        out["chosen"] = Array(finder.chosen)
        say("Done: \(graph.count) in the drawing (\(b.previews.count) found, not added), \(finder.found.filter { $0.status == .uncertain }.count) not sure")
        write(out, log, json)
    }

    private static func write(_ out: [String: Any], _ log: [String], _ json: String?) {
        var o = out
        o["log"] = log
        guard let json, let data = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: URL(fileURLWithPath: json))
    }
}
#endif
