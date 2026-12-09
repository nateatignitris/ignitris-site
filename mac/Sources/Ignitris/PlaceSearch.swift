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
    /// Pictures drawn by `--snapshot` never go online: they show made-up places. `--live-places` beside it draws
    /// with the real search instead, to check the list against what Apple Maps really sends.
    private static let offline = AppModel.isSnapshot && !CommandLine.arguments.contains("--live-places")

    /// Gets the search ready before the first letter, so the first letter doesn't wait for it. With `near`, it
    /// looks around there first: a group's gyms are mostly in one part of the country.
    func warm(near: (latitude: Double, longitude: Double)? = nil) {
        if completer == nil, !Self.offline { completer = asker() }
        if let near { look(around: near) }
    }

    /// Looks the gym's own name up ahead of any typing. Its places are then in the list from the first letter that
    /// matches them.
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
        // One of its own, so its answer is never taken for an answer to what is being typed.
        let c = asker()
        ownCompleter = c
        c.queryFragment = ownName
    }

    /// Asks for the places that match `text`. Until the answer is back the list stays as it was, so it never
    /// blinks between letters.
    func look(for typed: String) {
        let q = Self.key(typed)
        guard q != text else { return }
        text = q
        // One letter is too little to ask Apple Maps with. The gym's own places can still match it.
        guard q.count >= 2 else {
            fresh = []
            completer?.cancel()
            compose()
            return
        }
        #if DEBUG
        if Self.offline { fresh = Self.canned; compose(); return }
        #endif
        // Typed before (a letter deleted, say): the earlier list shows at once, and is still asked for afresh.
        if let known = answers[q] { fresh = known }
        compose()
        warm()
        guard let completer else { return }
        // A number in it reads as a street address, for a gym Apple Maps doesn't list.
        completer.resultTypes = q.contains(where: \.isNumber) ? [.pointOfInterest, .address] : [.pointOfInterest]
        completer.queryFragment = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Where a picked place stands, asked of Apple Maps once.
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
        // Earlier answers were for somewhere else. The gym's own places are asked for again from here.
        answers.removeAll()
        if !ownName.isEmpty { lookAhead(for: ownName) }
    }

    private func asker() -> MKLocalSearchCompleter {
        let c = MKLocalSearchCompleter()
        c.delegate = self
        c.resultTypes = [.pointOfInterest]
        // Gyms, studios and clubs only. Without this the list fills with towns and shops of the same name.
        c.pointOfInterestFilter = MKPointOfInterestFilter(including: [.fitnessCenter])
        if let around { c.region = around }
        return c
    }

    /// The list for what is typed: the gym's own places that match it stay on top from letter to letter, and what
    /// Apple Maps answers for those letters comes under them.
    private func compose() {
        guard !text.isEmpty else { hits = []; return }
        var seen = Set<String>()
        let mine = own.filter { GymSetup.placeFits(title: $0.title, address: $0.address, typed: text) }
        let all = (mine + fresh).filter { seen.insert($0.id).inserted }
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
        } else if completer === self.completer {
            let q = Self.key(completer.queryFragment)
            answers[q] = found
            guard q == text else { return }
            fresh = found
        } else {
            // An earlier look ahead, asked from somewhere else.
            return
        }
        compose()
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        // No connection, or no answer. The name can still be typed and added by hand.
        guard completer === self.completer, Self.key(completer.queryFragment) == text else { return }
        fresh = []
        compose()
    }

    // MARK: Tidying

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

/// The list that drops from the location box: the name as typed, then the places that match it.
struct PlaceList: View {
    /// What is in the box, without the spaces round it.
    let typed: String
    /// That name is already one of the gym's locations.
    let taken: Bool
    let hits: [PlaceHit]
    /// The place Return adds. nil is the name as typed.
    let picked: String?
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
                    .onChange(of: picked) { _, id in proxy.scrollTo(id ?? "", anchor: nil) }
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

    /// Between a row's mark and its words. With it the words start exactly under the words typed in the box above.
    private static let gap: CGFloat = 11

    /// The Return key, on the row it would add.
    private var returnKey: some View {
        Glyph("return", size: 11 * scale).foregroundStyle(Theme.faint)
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
