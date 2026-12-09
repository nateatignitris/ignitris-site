import SwiftUI
import IgnitrisCore

// Search everything from one place: ⌘K, or the search pill in the top bar. Type a name, a location, a program or
// something to do; the arrows move through what matches and Return goes there.

/// One thing search can find.
struct SpotItem: Identifiable, Equatable {
    enum Kind: String { case screen = "Go to", program = "Programs", location = "Locations", person = "People", action = "Actions" }
    let id: String
    let kind: Kind
    let title: String
    let detail: String
    let icon: String
    var hint: String? = nil
    var tint: Color? = nil
    let run: @MainActor (AppModel) -> Void

    static func == (a: SpotItem, b: SpotItem) -> Bool { a.id == b.id }
}

@MainActor
enum SpotIndex {
    /// Everything that matches `query`, best first, grouped in the order the sections show.
    static func results(_ q: String, model: AppModel) -> [SpotItem] {
        guard let ws = model.workspace else { return [] }
        let query = q.trimmingCharacters(in: .whitespaces).lowercased()

        var screens: [SpotItem] = Screen.allCases.map { s in
            SpotItem(id: "screen.\(s.rawValue)", kind: .screen, title: s.title, detail: blurb(s, ws), icon: s.icon,
                     hint: "⌘\(s.key.character)") { $0.go(s) }
        }
        var programs: [SpotItem] = ws.snapshot.programs.map { p in
            SpotItem(id: "program.\(p.id)", kind: .program, title: p.name, detail: ws.stage(p).label + " · " + p.who, icon: "square.3.layers.3d") {
                $0.go(.programs, program: p.id)
            }
        }
        var actions: [SpotItem] = []
        if ws.pendingApprovals > 0 {
            actions.append(SpotItem(id: "act.review", kind: .action, title: "Review \(ws.pendingApprovals) offers waiting for a yes",
                                    detail: "Approvals", icon: "checkmark.rectangle", tint: ChartInk.color(0)) { $0.go(.approvals, approvals: .approval) })
        }
        actions += [
            SpotItem(id: "act.pdf", kind: .action, title: "Export report as PDF", detail: "Two pages for owners", icon: "doc.richtext", hint: "⌘E") { Exporter.saveReportPDF($0) },
            SpotItem(id: "act.print", kind: .action, title: "Print report", detail: "US Letter", icon: "printer", hint: "⌘P") { Exporter.printReport($0) },
            SpotItem(id: "act.csv", kind: .action, title: "Export approvals as a spreadsheet", detail: "CSV", icon: "tablecells") { Exporter.saveActionsCSV($0, filter: nil) },
            SpotItem(id: "act.bigger", kind: .action, title: "Bigger text", detail: "View", icon: "textformat.size.larger", hint: "⌘+") { $0.biggerText() },
            SpotItem(id: "act.smaller", kind: .action, title: "Smaller text", detail: "View", icon: "textformat.size.smaller", hint: "⌘−") { $0.smallerText() },
            SpotItem(id: "act.setup", kind: .action, title: model.draftExists ? "Continue setting up your gym" : "Set up a gym", detail: "Setup", icon: "plus.square", hint: "⇧⌘N") { $0.startSetup() },
            SpotItem(id: "act.lock", kind: .action, title: "Lock Ignitris", detail: "Needs Touch ID or your password to open", icon: "lock", hint: "⇧⌘L") { $0.lock() },
        ]

        guard !query.isEmpty else {
            return screens + programs + Array(actions.prefix(3)) + recent(ws)
        }
        func score(_ text: String) -> Int? {
            let t = text.lowercased()
            if t.hasPrefix(query) { return 0 }
            if t.split(separator: " ").contains(where: { $0.hasPrefix(query) }) { return 1 }
            if t.contains(query) { return 2 }
            return nil
        }
        screens = screens.filter { score($0.title) != nil }
        programs = programs.filter { score($0.title) != nil || score($0.detail) != nil }
        actions = actions.filter { score($0.title) != nil || score($0.detail) != nil }
        let byClub = Dictionary(grouping: ws.snapshot.people, by: \.club)
        let locations: [SpotItem] = byClub.keys.sorted().filter { score($0) != nil }.prefix(4).map { club in
            let waiting = byClub[club]?.filter { $0.approval != nil }.count ?? 0
            return SpotItem(id: "club.\(club)", kind: .location, title: club,
                            detail: "\(byClub[club]?.count ?? 0) people" + (waiting > 0 ? " · \(waiting) waiting for a yes" : ""),
                            icon: "mappin.and.ellipse") {
                $0.peopleFilter = PeopleFilter(club: club)
                $0.personID = nil
                $0.go(.people)
            }
        }
        let people = ws.snapshot.people.compactMap { p -> (Int, Person)? in
            let s = [score(p.name), score(p.club).map { $0 + 1 }, p.contact.lowercased().contains(query) ? 3 : nil].compactMap { $0 }.min()
            return s.map { ($0, p) }
        }
        .sorted { $0.0 < $1.0 || $0.0 == $1.0 && $0.1.name < $1.1.name }
        .prefix(7)
        .map { person(ws, $0.1) }
        return screens + programs + locations + people + actions
    }

    private static func person(_ ws: Workspace, _ p: Person) -> SpotItem {
        let prog = ws.programs[p.program]?.name ?? p.program
        return SpotItem(id: "person.\(p.id)", kind: .person, title: p.name, detail: "\(p.club) · \(prog)", icon: "person") {
            $0.go(.people)
            $0.personID = p.id
        }
    }

    private static func recent(_ ws: Workspace) -> [SpotItem] {
        ws.snapshot.people.filter { $0.approval != nil }.prefix(3).map { person(ws, $0) }
    }

    private static func blurb(_ s: Screen, _ ws: Workspace) -> String {
        switch s {
        case .overview: "Impact and today's decisions"
        case .programs: "\(ws.snapshot.programs.count) programs"
        case .people: "\(Format.int(Double(ws.snapshot.people.count))) people"
        case .approvals: ws.pendingApprovals > 0 ? "\(ws.pendingApprovals) waiting for a yes" : "Nothing waiting"
        case .data: "Sources and checks"
        case .report: "Two pages for owners"
        }
    }
}

/// The pill in the top bar that opens search.
struct SpotPill: View {
    @Environment(AppModel.self) private var model
    @State private var hover = false

    var body: some View {
        Button { withAnimation(SpotlightOverlay.open) { model.searching = true } } label: {
            HStack(spacing: 9) {
                Glyph("magnifyingglass", size: 12.5).foregroundStyle(Ov.text3)
                Text("Search").ov(13.5).foregroundStyle(hover ? Ov.text2 : Ov.text3)
                Spacer(minLength: 18)
                Text("⌘K").ov(11.5, mono: true).foregroundStyle(Ov.text3)
                    .padding(.horizontal, 6).frame(height: 20)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.fg.opacity(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.fg.opacity(0.08)))
            }
            .padding(.leading, 13).padding(.trailing, 7)
            .frame(width: 236, height: 34)
            .background(Capsule().fill(Color.fg.opacity(hover ? 0.075 : 0.045)))
            .overlay(Capsule().strokeBorder(Color.fg.opacity(hover ? 0.13 : 0.08)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .help("Search people, programs and actions (⌘K)")
        .accessibilityLabel("Search")
        .opacity(model.searching ? 0 : 1)
    }
}

/// The search panel, over the whole window.
struct SpotlightOverlay: View {
    static let open = Animation.spring(response: 0.34, dampingFraction: 0.86)
    static let close = Animation.easeOut(duration: 0.16)

    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var picked = 0
    @State private var hoverID: String?
    @FocusState private var focused: Bool

    var body: some View {
        let items = SpotIndex.results(query, model: model)
        ZStack(alignment: .top) {
            Color.shade.opacity(0.42)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { dismiss() }
                .transition(.opacity)
            panel(items)
                .padding(.top, 96)
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.96, anchor: .top).combined(with: .opacity).combined(with: .offset(y: -8)),
                    removal: .scale(scale: 0.985, anchor: .top).combined(with: .opacity)))
        }
        .onChange(of: query) { _, _ in picked = 0 }
    }

    private func panel(_ items: [SpotItem]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Glyph("magnifyingglass", size: 17).foregroundStyle(Ov.text2)
                TextField("", text: $query, prompt: Text("Search people, locations, programs or actions").foregroundStyle(Ov.text3))
                    .textFieldStyle(.plain)
                    .font(.ig(18))
                    .foregroundStyle(Ov.text)
                    .focused($focused)
                    .onSubmit { activate(items) }
                    .onKeyPress(.downArrow) { move(1, items); return .handled }
                    .onKeyPress(.upArrow) { move(-1, items); return .handled }
                    .onKeyPress(.escape) { dismiss(); return .handled }
                Text("esc").ov(11, mono: true).foregroundStyle(Ov.text3)
                    .padding(.horizontal, 6).frame(height: 20)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.fg.opacity(0.06)))
            }
            .padding(.horizontal, 20).frame(height: 60)

            Rectangle().fill(Color.fg.opacity(0.07)).frame(height: 1)

            if items.isEmpty {
                VStack(spacing: 6) {
                    Text("Nothing matches “\(query)”").ov(14.5).foregroundStyle(Ov.text2)
                    Text("Try a first name, a location or a program.").ov(13).foregroundStyle(Ov.text3)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 34)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                                if i == 0 || items[i - 1].kind != item.kind {
                                    Text(item.kind.rawValue).ov(11.5, .medium).foregroundStyle(Ov.text3)
                                        .padding(.horizontal, 12).padding(.top, i == 0 ? 6 : 14).padding(.bottom, 5)
                                }
                                row(item, on: i == picked).id(item.id)
                                    .onTapGesture { picked = i; activate(items) }
                                    .onHover { if $0 { hoverID = item.id; picked = i } }
                                    .accessibilityAction { picked = i; activate(items) }
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxHeight: 420)
                    .onChange(of: picked) { _, k in
                        guard items.indices.contains(k) else { return }
                        if hoverID != items[k].id { withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(items[k].id, anchor: nil) } }
                    }
                }
            }

            HStack(spacing: 16) {
                key("↑↓", "to move")
                key("↩", "to open")
                Spacer()
                Text("\(items.count) \(items.count == 1 ? "result" : "results")").ov(11.5, mono: true).foregroundStyle(Ov.text3)
            }
            .padding(.horizontal, 18).frame(height: 38)
            .background(Color.fg.opacity(0.025))
            .overlay(alignment: .top) { Rectangle().fill(Color.fg.opacity(0.06)).frame(height: 1) }
        }
        .frame(width: 640)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(hex: 0x17181C, opacity: 0.86))
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.fg.opacity(0.1)))
        .overlay(alignment: .top) {
            LinearGradient(colors: [.clear, Color.fg.opacity(0.22), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1).padding(.horizontal, 40)
        }
        .shadow(color: Color.shade.opacity(0.55), radius: 40, y: 24)
        // Focus once the panel is in the window, and again on the next turn:
        // set mid-transition, macOS can drop it and leave the keys with the page behind.
        .onAppear { focused = true; DispatchQueue.main.async { focused = true } }
        .defaultFocus($focused, true)
        .onExitCommand { dismiss() }
        .accessibilityAddTraits(.isModal)
    }

    private func row(_ item: SpotItem, on: Bool) -> some View {
        HStack(spacing: 12) {
            Group {
                if item.kind == .person {
                    Text(initials(item.title)).ov(11.5, .medium).foregroundStyle(Ov.text)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(avatarTint(item.title)))
                } else {
                    Glyph(item.icon, size: 13.5)
                        .foregroundStyle(item.tint ?? Ov.text2)
                        .frame(width: 30, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Ov.tile))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Ov.tileEdge.opacity(0.7)))
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).ov(14.5).foregroundStyle(Ov.text).lineLimit(1)
                Text(item.detail).ov(12.5).foregroundStyle(Ov.text3).lineLimit(1)
            }
            Spacer(minLength: 10)
            if on {
                Glyph("return", size: 11).foregroundStyle(Ov.text3)
                    .transition(.opacity)
            } else if let hint = item.hint {
                Text(hint).ov(11.5, mono: true).foregroundStyle(Ov.text3)
            }
        }
        .padding(.horizontal, 10).frame(height: 50)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.fg.opacity(on ? 0.07 : 0)))
        .overlay(alignment: .leading) {
            Capsule().fill(Ov.accent).frame(width: 2.5, height: 18).opacity(on ? 1 : 0).offset(x: -4)
        }
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.1), value: on)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func key(_ k: String, _ what: String) -> some View {
        HStack(spacing: 6) {
            Text(k).ov(11.5, mono: true).foregroundStyle(Ov.text2)
                .padding(.horizontal, 5).frame(minWidth: 20).frame(height: 19)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.fg.opacity(0.06)))
            Text(what).ov(12).foregroundStyle(Ov.text3)
        }
    }

    private func move(_ by: Int, _ items: [SpotItem]) {
        guard !items.isEmpty else { return }
        hoverID = nil
        picked = (picked + by + items.count) % items.count
    }

    private func activate(_ items: [SpotItem]) {
        guard items.indices.contains(picked) else { return }
        let item = items[picked]
        withAnimation(Self.close) { model.searching = false }
        item.run(model)
    }

    private func dismiss() { withAnimation(Self.close) { model.searching = false } }
}

/// Two letters for a name: "Rosa Brennan" → "RB".
func initials(_ name: String) -> String {
    name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
}

/// A calm colour of its own for each name, the same every time.
func avatarTint(_ name: String) -> Color {
    // Each has its own pale partner for the light look. Left to the automatic pairing, the mid-dark ones stayed
    // dark there and their near-black initials could not be read.
    let tints: [(UInt32, UInt32)] = [
        (0x3A4C6B, 0xDCE5F4), (0x4B3F66, 0xE6E0F4), (0x2F5A50, 0xD8ECE6), (0x6A4B35, 0xF1E4D8),
        (0x4A5160, 0xE4E7ED), (0x5B3946, 0xF3DFE6), (0x35566A, 0xD9E8F1),
    ]
    let h = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
    let t = tints[h % tints.count]
    return Color(dark: t.0, light: t.1)
}
