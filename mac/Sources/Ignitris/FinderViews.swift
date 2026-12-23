import SwiftUI
import MapKit
import IgnitrisCore

// The location finder on "Where are your gyms?": a line that says what it is finding, and a sheet to choose from
// what it found. Nothing found is added until the owner chooses it and presses Add.

/// The line above the location box: what the finder is doing, and the button that opens what it found.
struct FinderLine: View {
    @Binding var setup: GymSetup
    var finder: LocationFinder
    @Binding var showing: Bool
    @Environment(\.textScale) private var scale

    private var open: [FoundSite] { finder.found.filter { $0.status == .open } }
    private var waiting: [FoundSite] { finder.found.filter { $0.status == .upcoming } }

    var body: some View {
        let name = setup.business.trimmingCharacters(in: .whitespacesAndNewlines)
        HStack(alignment: .center, spacing: 10) {
            if finder.isWorking { ProgressView().controlSize(.small) }
            VStack(alignment: .leading, spacing: 2) {
                Text(headline(name)).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let sub = subline { Text(sub).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            switch finder.stage {
            case .idle:
                Button("Find them") { finder.start(name, near: Array((setup.places ?? [:]).values)) }.disabled(name.count < 2)
            case .choosing:
                Button("Choose yours…") { showing = true }.buttonStyle(.borderedProminent)
            case .scouting, .resolving:
                EmptyView()
            default:
                Button(finder.found.isEmpty ? "Details…" : "Choose locations…") { showing = true }
                    .buttonStyle(.borderedProminent).disabled(finder.found.isEmpty && finder.stage == .finding)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color.fg.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))
        .accessibilityElement(children: .combine)
    }

    private func headline(_ name: String) -> String {
        switch finder.stage {
        case .idle: return "Find every \(name.isEmpty ? "location" : name + " location") at once"
        case .resolving: return "Looking up \(finder.anchor?.name ?? finder.brand)…"
        case .scouting: return "Looking up \(finder.brand)…"
        case .choosing: return "More than one business is called \(finder.brand)"
        case .finding: return open.isEmpty ? "Finding \(finder.brand) locations…" : "\(Format.int(Double(open.count))) \(finder.brand) \(open.count == 1 ? "location" : "locations") found so far"
        case .finished, .stopped:
            if open.isEmpty && waiting.isEmpty { return "No \(finder.brand) locations found" }
            return "\(Format.int(Double(open.count))) \(finder.brand) \(open.count == 1 ? "location" : "locations") found"
        }
    }

    private var subline: String? {
        switch finder.stage {
        case .idle: return "From your website and Apple Maps. You choose which are yours."
        case .resolving: return "Asking Apple Maps for its website, to find its other locations."
        case .scouting: return nil
        case .choosing: return "Say which is yours, or type its website."
        case .finding:
            // The owner's own state first: say how many are already there, so they can choose before the end.
            let mine = open.filter { finder.homeStates.contains($0.region.uppercased()) }.count
            if mine > 0, let st = finder.homeStates.sorted().first.flatMap({ Regions.name($0) }) {
                return "\(mine) in \(finder.homeStates.count == 1 ? st : "your states") so far: you can choose now · " + (finder.coverage.last ?? "")
            }
            return finder.coverage.last
        case .finished, .stopped:
            var parts: [String] = []
            let areas = Set(open.map(\.area)).count
            let abroad = Set(open.map(\.country).filter { !$0.isEmpty && $0 != "US" })
            if areas > 1 { parts.append("in \(areas) " + (abroad.isEmpty ? "states" : abroad == ["CA"] ? "states and provinces" : "areas")) }
            if !waiting.isEmpty { parts.append("\(waiting.count) opening soon") }
            let have = setup.listedNames(open).count
            if have > 0 { parts.append(have == open.count ? "all in your list" : "\(have) in your list") }
            if finder.stage == .stopped { parts.append("stopped before the end") } else if finder.incomplete && finder.partial { parts.append("may be missing some") }
            if open.isEmpty && waiting.isEmpty { return "Search for one of them below and its other locations come with it, or bring in a list." }
            return parts.joined(separator: " · ").capitalizedFirst
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// What the finder found, to choose from: grouped by state, sorted into open, opening soon, closed, other businesses
/// and not sure. Choose any, filter by area, and add them all at once.
struct FinderSheet: View {
    @Binding var setup: GymSetup
    var finder: LocationFinder
    @Environment(\.dismiss) private var dismiss
    @State private var status: SiteStatus = .open
    @State private var area = ""
    @State private var filter = ""
    @State private var selected = Set<String>()
    @State private var websites = Set<String>()
    @State private var typedSite = ""
    @State private var town = ""
    @State private var done: String?
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if finder.stage == .choosing { chooser } else { chooserOfSites }
        }
        .padding(22)
        .frame(width: 760, height: 760)
    }

    // MARK: Which business

    private var chooser: some View {
        let shown = finder.brands.filter { b in
            let t = town.trimmingCharacters(in: .whitespaces).lowercased()
            guard !t.isEmpty else { return true }
            return finder.scouted.contains { s in
                (s.website.map(FoundSites.siteName) ?? "") == (b.website.isEmpty ? "" : FoundSites.siteName(b.website))
                    && ([s.city, s.region, StateRules.names[s.region.uppercased()] ?? ""].contains { $0.lowercased().hasPrefix(t) })
            }
        }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Which \(finder.brand) is yours?").font(.title2.bold())
            Text("Apple Maps knows more than one business by this name. Tick yours. Only its locations are looked for.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("Type a town or state where one of your gyms is", text: $town).textFieldStyle(.roundedBorder)
            List(shown) { b in
                Toggle(isOn: Binding(get: { websites.contains(b.website) }, set: { on in
                    if on { websites.insert(b.website) } else { websites.remove(b.website) }
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.website.isEmpty ? "\(b.name) (no website listed)" : b.website).font(.body.weight(.medium))
                        Text("\(b.count) on Apple Maps · " + b.towns.joined(separator: "; ")).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
            }
            HStack {
                TextField("Or type your website, like yourgym.com", text: $typedSite).textFieldStyle(.roundedBorder)
                    .onSubmit { useTyped() }
                Button("Use this website") { useTyped() }.disabled(typedSite.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let p = finder.problem { Text(p).foregroundStyle(.red) }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Find \(websites.count == 1 ? "its" : "their") locations") { finder.choose(websites) }
                    .buttonStyle(.borderedProminent).disabled(websites.isEmpty).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func useTyped() {
        finder.choose(typed: typedSite)
    }

    // MARK: Choosing locations

    private var counts: [SiteStatus: Int] { Dictionary(grouping: finder.found, by: \.status).mapValues(\.count) }

    private var inStatus: [FoundSite] { finder.found.filter { $0.status == status } }

    private var areas: [(name: String, count: Int)] {
        Dictionary(grouping: inStatus, by: \.area).map { ($0.key, $0.value.count) }.sorted { before($0.name, $1.name) }
    }

    /// The states of the owner's own locations first, then the rest of their country (A to Z), then other
    /// countries, then locations with no area.
    private static let home = Locale.current.region?.identifier ?? "US"
    private func rank(_ area: String) -> Int {
        if area == "Somewhere not given" { return 3 }
        if finder.homeStates.contains(where: { StateRules.names[$0] == area || Regions.name($0) == area }) { return -1 }
        let land = Locale(identifier: "en_US").localizedString(forRegionCode: Self.home) ?? ""
        if Self.home == "US", StateRules.names.values.contains(area) { return 0 }
        return !land.isEmpty && area.hasSuffix(", " + land) ? 0 : 1
    }
    private func before(_ a: String, _ b: String) -> Bool {
        let (ra, rb) = (rank(a), rank(b))
        if ra != rb { return ra < rb }
        // Other countries together: by country, then region.
        if ra == 1 {
            let ca = a.components(separatedBy: ", ").last ?? a, cb = b.components(separatedBy: ", ").last ?? b
            if ca != cb { return ca < cb }
        }
        return a < b
    }

    private var shown: [FoundSite] {
        let t = filter.trimmingCharacters(in: .whitespaces)
        return inStatus.filter { s in
            (area.isEmpty || s.area == area)
                && (t.isEmpty || [s.name, s.address, s.area, s.postalCode].contains { $0.localizedCaseInsensitiveContains(t) })
        }
        .sorted { $0.area != $1.area ? before($0.area, $1.area) : ($0.city, $0.name) < ($1.city, $1.name) }
    }

    private var chooserOfSites: some View {
        let list = shown
        let inList = setup.listedNames(finder.found)
        let addable = list.filter { inList[$0.id] == nil }
        let byArea = Dictionary(grouping: list, by: \.area).sorted { before($0.key, $1.key) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(finder.brand) locations").font(.title2.bold())
                Spacer()
                if finder.isWorking {
                    ProgressView().controlSize(.small)
                    Button("Stop") { finder.stop() }
                } else if finder.stage == .stopped || finder.incomplete {
                    Button(finder.stage == .stopped ? "Resume" : "Search again") { finder.resume() }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                ForEach(finder.coverage, id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary) }
                if finder.incomplete, !finder.isWorking {
                    Text("This list may be missing some locations. Add any others below the list, one at a time or from a spreadsheet.")
                        .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
            Picker("Show", selection: $status) {
                ForEach(SiteStatus.allCases, id: \.self) { s in Text("\(Self.short(s)) \(counts[s] ?? 0)").tag(s) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
            HStack {
                TextField("Filter by name, town, state or ZIP", text: $filter).textFieldStyle(.roundedBorder)
                Picker("Area", selection: $area) {
                    Text("All areas").tag("")
                    ForEach(areas, id: \.name) { a in Text("\(a.name) (\(a.count))").tag(a.name) }
                }
                .frame(width: 220).labelsHidden()
            }
            // Apple's results are shown on Apple's map, as Apple asks; the website's are on it too.
            Map(position: $camera) {
                ForEach(list.prefix(400)) { site in
                    if let la = site.latitude, let lo = site.longitude {
                        Marker(site.name, coordinate: CLLocationCoordinate2D(latitude: la, longitude: lo))
                            .tint(selected.contains(site.id) || inList[site.id] != nil ? Color.accentColor : Color.gray)
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(height: 170)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .onChange(of: area) { camera = .automatic }
            .onChange(of: status) {
                camera = .automatic
                if !area.isEmpty, !areas.contains(where: { $0.name == area }) { area = "" }
            }
            HStack {
                Text("\(list.count) shown · \(selected.count) chosen").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button(filter.isEmpty && area.isEmpty ? "Choose all shown" : "Choose these \(addable.count)") { selected.formUnion(addable.map(\.id)) }
                    .disabled(addable.isEmpty)
                Button("Clear shown") { selected.subtract(list.map(\.id)) }
            }
            if status == .unrelated || status == .uncertain {
                Text(status == .unrelated ? "These go by a similar name but point to another business. Choose one only if it is yours."
                                          : "These couldn’t be checked against your website. Choose only the ones that are yours.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            List {
                ForEach(byArea, id: \.key) { group in
                    Section {
                        ForEach(group.value) { site in row(site, listed: inList[site.id]) }
                    } header: {
                        HStack {
                            Text("\(group.key) · \(group.value.count)")
                            Spacer()
                            let free = group.value.filter { inList[$0.id] == nil }.map(\.id)
                            if !free.isEmpty {
                                Button(free.allSatisfy(selected.contains) ? "Clear" : "Choose all") {
                                    if free.allSatisfy(selected.contains) { selected.subtract(free) } else { selected.formUnion(free) }
                                }
                                .buttonStyle(.link).font(.caption)
                            }
                        }
                    }
                }
            }
            .overlay {
                if list.isEmpty {
                    Text(finder.isWorking ? "Still looking…" : "None here.").foregroundStyle(.secondary)
                }
            }
            if let done { Text(done).foregroundStyle(.secondary) }
            HStack {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Add \(selected.count) \(selected.count == 1 ? "location" : "locations")") { add() }
                    .buttonStyle(.borderedProminent).disabled(selected.isEmpty).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            if counts[.open] == nil, let first = SiteStatus.allCases.first(where: { counts[$0] != nil }) { status = first }
        }
    }

    /// The status as a tab: short enough for five side by side.
    static func short(_ s: SiteStatus) -> String {
        switch s {
        case .open: "Open"
        case .upcoming: "Opening soon"
        case .closed: "Closed"
        case .unrelated: "Other businesses"
        case .uncertain: "Not sure"
        }
    }

    private func row(_ site: FoundSite, listed: String?) -> some View {
        Toggle(isOn: Binding(get: { listed != nil || selected.contains(site.id) }, set: { on in
            if on { selected.insert(site.id) } else { selected.remove(site.id) }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(site.name).font(.body.weight(.medium))
                    ForEach(site.sources, id: \.self) { src in
                        Text(src.label).font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                    }
                }
                Text(site.address.isEmpty ? "No address given" : site.address + (site.postalCode.isEmpty ? "" : " " + site.postalCode))
                    .font(.callout).foregroundStyle(.secondary)
                if let listed { Text("In your list as \(listed)").font(.caption).foregroundStyle(.secondary) }
                else if let note = site.note { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .toggleStyle(.checkbox)
        .disabled(listed != nil)
    }

    private func add() {
        let chosen = finder.found.filter { selected.contains($0.id) }
        var copy = setup
        let result = copy.addFound(chosen, brand: finder.brand)
        setup = copy
        selected = []
        let added = result.added.count
        done = "Added \(added) \(added == 1 ? "location" : "locations")" + (result.already > 0 ? ". \(result.already) were already in your list." : ".")
        if result.already == 0 { dismiss() }
    }
}
