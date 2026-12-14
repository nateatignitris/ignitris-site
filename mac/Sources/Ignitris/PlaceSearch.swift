import SwiftUI
import MapKit
import IgnitrisCore

// Gym lookup as the name is typed, backed by MKLocalSearchCompleter. Rows: the typed name, then matching places.
//
// Privacy: only the gym's name (once, on open) and the typed query go to Apple Maps. No member data.

struct PlaceHit: Identifiable, Equatable {
    let id: String
    let title: String
    /// Single line, country and postcode stripped: "12 River Rd, Portland, OR".
    let address: String
    /// Retained to resolve the coordinate later.
    var completion: MKLocalSearchCompletion? = nil

    static func == (a: PlaceHit, b: PlaceHit) -> Bool { a.id == b.id }
}

// MKLocalSearchCompleter delivers on the main thread; @MainActor states that to the compiler.
@MainActor @Observable
final class PlaceSearch: NSObject, @preconcurrency MKLocalSearchCompleterDelegate {
    /// Visible row cap.
    static let most = 5
    /// Extra results retained to refill the list as places get added.
    private static let kept = 14

    /// Best first: own-name matches, then completer results.
    private(set) var hits: [PlaceHit] = []

    @ObservationIgnored private var completer: MKLocalSearchCompleter?
    /// Results keyed by normalized query, so backspacing redraws instantly.
    @ObservationIgnored private var answers: [String: [PlaceHit]] = [:]
    @ObservationIgnored private var text = ""
    @ObservationIgnored private var fresh: [PlaceHit] = []
    /// Results for the gym's own name, fetched on open. Shown from the first matching letter, ahead of the completer.
    @ObservationIgnored private var own: [PlaceHit] = []
    @ObservationIgnored private var ownName = ""
    @ObservationIgnored private var ownCompleter: MKLocalSearchCompleter?
    @ObservationIgnored private var around: MKCoordinateRegion?
    /// `--snapshot` stays offline with canned places; `--live-places` forces the real search for comparison.
    private static let offline = AppModel.isSnapshot && !CommandLine.arguments.contains("--live-places")

    /// Pre-warms the completer so the first keystroke doesn't pay its setup cost. `near` biases the region, since a
    /// group's locations are usually clustered.
    func warm(near: (latitude: Double, longitude: Double)? = nil) {
        if completer == nil, !Self.offline { completer = asker() }
        if let near { look(around: near) }
    }

    /// Prefetches results for the gym's name so they're available from the first matching keystroke.
    func lookAhead(for name: String) {
        let q = Self.key(name)
        guard q.count >= 2 else { return }
        ownName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        #if DEBUG
        if Self.offline {
            own = Self.canned.filter { Self.key($0.title) == q }
            compose()
            return
        }
        #endif
        // Separate completer so its results are never mistaken for the live query's.
        let c = asker()
        ownCompleter = c
        c.queryFragment = ownName
    }

    /// Queries for `typed`. Keeps the previous list until results arrive, so it doesn't flicker between keystrokes.
    func look(for typed: String) {
        let q = Self.key(typed)
        guard q != text else { return }
        text = q
        // Single characters are too short for the completer; own-name results can still match.
        guard q.count >= 2 else {
            fresh = []
            completer?.cancel()
            compose()
            return
        }
        #if DEBUG
        if Self.offline { fresh = Self.canned; compose(); return }
        #endif
        // Cached result shows immediately; still re-queried.
        if let known = answers[q] { fresh = known }
        compose()
        warm()
        guard let completer else { return }
        // Digits suggest a street address, for gyms Maps doesn't list as a POI.
        completer.resultTypes = q.contains(where: \.isNumber) ? [.pointOfInterest, .address] : [.pointOfInterest]
        completer.queryFragment = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Resolves a hit's coordinate with one MKLocalSearch.
    func locate(_ hit: PlaceHit) async -> (latitude: Double, longitude: Double)? {
        guard let completion = hit.completion else { return nil }
        let search = MKLocalSearch(request: MKLocalSearch.Request(completion: completion))
        let spot: (latitude: Double, longitude: Double)? = await withCheckedContinuation { done in
            search.start { response, _ in
                let c = response?.mapItems.first?.placemark.coordinate
                done.resume(returning: c.map { ($0.latitude, $0.longitude) })
            }
        }
        if let spot { look(around: spot) }
        return spot
    }

    private func look(around spot: (latitude: Double, longitude: Double)) {
        let region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude),
                                        latitudinalMeters: 160_000, longitudinalMeters: 160_000)
        around = region
        completer?.region = region
        // Cache was for the previous region; refetch own-name results.
        answers.removeAll()
        if !ownName.isEmpty { lookAhead(for: ownName) }
    }

    private func asker() -> MKLocalSearchCompleter {
        let c = MKLocalSearchCompleter()
        c.delegate = self
        c.resultTypes = [.pointOfInterest]
        // Without this filter, towns and shops with the same name crowd out the gyms.
        c.pointOfInterestFilter = MKPointOfInterestFilter(including: [.fitnessCenter])
        if let around { c.region = around }
        return c
    }

    /// Own-name matches stay pinned on top across keystrokes; completer results follow.
    private func compose() {
        guard !text.isEmpty else { hits = []; return }
        var seen = Set<String>()
        let mine = own.filter { GymSetup.placeFits(title: $0.title, address: $0.address, typed: text) }
        let all = (mine + fresh).filter { seen.insert($0.id).inserted }
        hits = Array(all.prefix(Self.kept))
    }

    // MARK: Answers from Apple Maps

    /// The completer fires ~4x/sec while typing, often for a slightly stale fragment. Every update is applied so the
    /// list tracks typing; the last one matches the current text.
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        var seen = Set<String>(), found: [PlaceHit] = []
        for r in completer.results {
            let title = r.title.trimmingCharacters(in: .whitespacesAndNewlines), address = Self.tidy(r.subtitle)
            // Maps occasionally returns the same place twice with whitespace differences.
            let id = Self.key(title + " | " + address)
            guard !title.isEmpty, seen.insert(id).inserted else { continue }
            found.append(PlaceHit(id: id, title: title, address: address, completion: r))
            if found.count == Self.kept { break }
        }
        if completer === ownCompleter {
            own = found
        } else if completer === self.completer {
            let q = Self.key(completer.queryFragment)
            answers[q] = found
            guard q == text else { return }
            fresh = found
        } else {
            // Stale prefetch from a previous region.
            return
        }
        compose()
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        // Offline or no results; manual entry still works.
        guard completer === self.completer, Self.key(completer.queryFragment) == text else { return }
        fresh = []
        compose()
    }

    // MARK: Tidying

    /// Normalized for comparison: lowercased, whitespace collapsed.
    static func key(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func tidy(_ subtitle: String) -> String {
        var parts = subtitle.split(separator: ",").map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }
        if parts.count > 1, let last = parts.last, countries.contains(last.lowercased()) { parts.removeLast() }
        if let last = parts.last, parts.count > 1 {
            // Trailing US ZIP or ZIP+4.
            parts[parts.count - 1] = last.replacingOccurrences(of: #"\s+\d{5}(-\d{4})?$"#, with: "", options: .regularExpression)
        }
        return parts.joined(separator: ", ")
    }

    /// Localized country names, lowercased.
    private static let countries: Set<String> = Set(Locale.Region.isoRegions.compactMap {
        Locale.current.localizedString(forRegionCode: $0.identifier)?.lowercased()
    })

    #if DEBUG
    /// `Ignitris --places-check "planet fitness"`: types the query at human speed against the live completer and logs
    /// each result's arrival time and first hit. `--gym` prefetches that name first, as the sheet does on open.
    static func check(_ text: String, gym: String? = nil) async {
        let search = PlaceSearch()
        search.warm()
        if let gym {
            let asked = Date()
            search.lookAhead(for: gym)
            while search.own.isEmpty, Date().timeIntervalSince(asked) < 3 { try? await Task.sleep(for: .milliseconds(8)) }
            print(String(format: "“%@” looked up ahead: %d places after %.0f ms", gym, search.own.count, Date().timeIntervalSince(asked) * 1000))
            // Roughly the time to focus the field.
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
        typed = String(text.dropLast())
        let back = Date()
        search.look(for: typed)
        print(String(format: "One letter deleted: %d places shown after %.1f ms", search.hits.count, Date().timeIntervalSince(back) * 1000))
        await watch(for: 0.8)
    }

    /// Fixed places for `--snapshot`, which never goes online.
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

/// Dropdown under the location field: the typed name, then matching places.
struct PlaceList: View {
    /// Trimmed field text.
    let typed: String
    /// The typed name is already a location.
    let taken: Bool
    let hits: [PlaceHit]
    /// Row Return adds; nil is the typed name.
    let picked: String?
    let choose: (PlaceHit?) -> Void
    @Environment(\.textScale) private var scale
    /// Hovered row ("" is the typed name). Tint only: Return follows `picked`, so a pointer resting where the list
    /// opens never changes what Return adds.
    @State private var hover: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        // Sizes to its rows when they fit below the field; otherwise scrolls with a bottom fade.
        ViewThatFits(in: .vertical) {
            rows
            ScrollViewReader { proxy in
                ScrollView { rows }
                    .scrollBounceBehavior(.basedOnSize)
                    .footFade(28)
                    .onChange(of: picked) { _, id in proxy.scrollTo(id ?? "", anchor: nil) }
            }
        }
        .background(StepLook.raised, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(StepLook.raisedEdge, lineWidth: 1))
        // One shadow for the whole list rather than per subview.
        .compositingGroup()
        .shadow(color: Color.shade.opacity(0.10), radius: 2, y: 1)
        .shadow(color: Color.shade.opacity(0.30), radius: 22, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Suggestions")
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 1) {
            typedRow.id("")
            if !hits.isEmpty {
                Text("Places on Apple Maps").textStyle(.small).foregroundStyle(Theme.faint)
                    .padding(.horizontal, 10).padding(.top, 9).padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(hits) { placeRow($0).id($0.id) }
            }
        }
        .padding(5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var typedRow: some View {
        let on = picked == nil && !taken
        return Button { choose(nil) } label: {
            HStack(spacing: Self.gap) {
                Glyph(taken ? "checkmark" : "plus", size: 13 * scale).foregroundStyle(taken ? Theme.faint : Theme.muted)
                    .frame(width: 14)
                if taken {
                    Text("“\(typed)” is already in your list").textStyle(.body).foregroundStyle(Theme.muted)
                        .lineLimit(1).truncationMode(.middle)
                } else {
                    HStack(spacing: 4) {
                        Text("Add").textStyle(.body).foregroundStyle(Theme.muted).fixedSize()
                        Text("“\(typed)”").textStyle(.body).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength: 8)
                if on { returnKey }
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(fill(on: on, hover: hover == "" && !taken))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(taken)
        .onHover { inside in hover = inside ? "" : (hover == "" ? nil : hover) }
        .accessibilityLabel(taken ? "\(typed) is already in your list" : "Add \(typed)")
    }

    private func placeRow(_ hit: PlaceHit) -> some View {
        let on = picked == hit.id
        return Button { choose(hit) } label: {
            HStack(spacing: Self.gap) {
                SlabMark().frame(width: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.title).textStyle(.body).foregroundStyle(Theme.text).lineLimit(1)
                    if !hit.address.isEmpty {
                        Text(hit.address).textStyle(.label).foregroundStyle(Theme.muted).lineLimit(1)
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
        .accessibilityLabel(hit.address.isEmpty ? hit.title : "\(hit.title), \(hit.address)")
    }

    /// Aligns row text with the field's text above.
    private static let gap: CGFloat = 11

    private var returnKey: some View {
        Glyph("return", size: 11 * scale).foregroundStyle(Theme.faint)
    }

    /// 9pt inner radius = list's 14pt radius minus 5pt padding, so the curves stay concentric.
    private func fill(on: Bool, hover: Bool) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.fg.opacity(on ? 0.08 : hover ? 0.045 : 0))
    }
}

// MARK: Floating overlays

/// An overlay and the frame of the control it's anchored to.
struct FloatItem {
    let anchor: Anchor<CGRect>
    let view: AnyView
}

struct FloatKey: PreferenceKey {
    static var defaultValue: [FloatItem] { [] }
    static func reduce(value: inout [FloatItem], nextValue: () -> [FloatItem]) { value += nextValue() }
}

extension View {
    /// Shows `content` under this view, matching its width, while `shown`. Rendered by an ancestor `floatHost()` so
    /// scroll views and cards can't clip it.
    func floating<V: View>(_ shown: Bool, @ViewBuilder content: () -> V) -> some View {
        let view = shown ? AnyView(content()) : nil
        return anchorPreference(key: FloatKey.self, value: .bounds) { anchor in
            view.map { [FloatItem(anchor: anchor, view: $0)] } ?? []
        }
    }

    /// Renders overlays registered by descendant `floating` calls.
    func floatHost() -> some View {
        overlayPreferenceValue(FloatKey.self) { items in
            GeometryReader { geo in
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    Floated(view: item.view, frame: geo[item.anchor], room: geo.size)
                }
            }
            // No hit-testing layer when empty.
            .allowsHitTesting(!items.isEmpty)
        }
    }
}

/// Sized to the space between the control and the window's bottom edge so it never overflows; flips above the
/// control only when there's almost no room below.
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

// MARK: Global click monitor

extension View {
    /// While `on`, calls `action` on every mouse-up in the app with the location in window coordinates (top-left
    /// origin). The click still reaches its target.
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
                // AppKit's origin is bottom-left; SwiftUI's is top-left.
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
