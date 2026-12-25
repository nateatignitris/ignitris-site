import SwiftUI
import IgnitrisCore

// Find locations: look up every location of any gym from one click on one of them. It opens from the first page, the
// top of the three pages and the File menu, and Back goes to exactly where it was opened from.
//
// It is the same finder, search and drawing as in the setup of an earlier Ignitris, on a list of its own. Looking
// something up changes nothing else: not the member list, not today's outreach, not who gets a message. And nothing
// the finder finds is added to its list until someone presses Add.

/// The locations saved on the page, in a file of their own.
@MainActor
enum FoundList {
    static var url: URL { AppModel.dataDirectory.appendingPathComponent("Found locations.json") }

    static func load() -> GymSetup? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        if let s = try? JSONDecoder().decode(GymSetup.self, from: d) { return s }
        // It can't be read: put aside rather than written over.
        try? FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent("Found locations, unreadable \(Int(Date().timeIntervalSince1970)).json"))
        return nil
    }

    static func save(_ s: GymSetup) throws {
        try FileManager.default.createDirectory(at: AppModel.dataDirectory, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        try enc.encode(s).write(to: url, options: .atomic)
    }
}

extension AppModel {
    /// The list the finder works on: the setup answers while setup is open, otherwise the Find locations page's own.
    var finderSetup: GymSetup? {
        get { setup ?? finding }
        set { if setup != nil { setup = newValue } else if finding != nil { finding = newValue } }
    }

    /// The names saved on the Find locations page, read and never changed from here. They are not the gym's own locations.
    var savedLookups: [String] { findingIsDemo == (practiceDesk != nil) ? (finding ?? (practiceDesk == nil ? FoundList.load() : nil))?.locations ?? [] : practiceDesk == nil ? FoundList.load()?.locations ?? [] : [] }

    /// Not while an email can still be canceled, or is on its way: the page would hide the button that stops it.
    var canOpenFinder: Bool { store != nil && !locked && setup == nil && !finderOpen && intake.step == .start && desk?.ask == nil && (desk?.sendingCount ?? 0) == 0 }

    /// Opens Find locations over the page on screen, which stays as it is underneath.
    func openFinder() {
        guard canOpenFinder else { return }
        if findingIsDemo != (practiceDesk != nil) { switchFinding(toDemo: practiceDesk != nil) }
        if finding == nil {
            findingCarried = 0
            var s = findingIsDemo ? GymSetup() : FoundList.load()
            if s == nil, let earlier = SetupDrafts.load(), !earlier.locations.isEmpty {
                // Locations saved in the setup of an earlier Ignitris. Only read: that file is never written from here.
                var copy = GymSetup()
                copy.locations = earlier.locations
                copy.places = earlier.places
                s = copy
                findingCarried = copy.locations.count
            }
            findingKept = s ?? GymSetup()
            finding = findingKept
        }
        desk?.cover()
        finderOpen = true
    }

    /// Back to the page it was opened from. A search still going carries on, so it is there when the page is opened again.
    func closeFinder() {
        flushFinding()
        finderOpen = false
        findingCleared = nil
        desk?.uncover()
        gymDesk?.newDay()
    }

    /// The demo's found locations and the person's own never meet: the one in use is put away, saved if it is theirs,
    /// and whatever was being searched is dropped.
    func switchFinding(toDemo demo: Bool) {
        flushFinding()
        findingTask?.cancel()
        locationFinder.reset()
        finding = nil
        findingKept = nil
        findingCleared = nil
        findingCarried = 0
        findingIsDemo = demo
    }

    func findingChanged() {
        findingTask?.cancel()
        guard !findingIsDemo, finding != nil, finding != findingKept else { return }
        findingTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.flushFinding()
        }
    }

    func flushFinding() {
        findingTask?.cancel()
        guard !findingIsDemo, let s = finding, s != findingKept else { return }
        do {
            try FoundList.save(s)
            findingKept = s
        } catch {
            problem = Problem(title: "Those locations weren’t saved", message: "Ignitris will try again with your next change. \(error.localizedDescription)")
        }
    }

    /// Takes every saved location off the page.
    func clearFinding() {
        findingCleared = finding
        finding = GymSetup()
        locationFinder.reset()
    }

    func restoreFinding() {
        guard let s = findingCleared else { return }
        finding = s
        findingCleared = nil
    }

    /// Where Back goes, in words.
    var finderBack: String { desk.map { "Back to \($0.page.title)" } ?? "Back" }
}

struct FindPage: View {
    @Environment(AppModel.self) private var model
    /// The place Return would add, outlined in the drawing.
    @State private var draft = ""
    @State private var light = SetupLight()

    private var list: Binding<GymSetup> { Binding(get: { model.finding ?? GymSetup() }, set: { model.finding = $0 }) }

    var body: some View {
        ZStack {
            Paper.ground.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                GeometryReader { g in
                    let wide = min(g.size.width, 1600) - 56, left = min(max(wide * 0.4, 412), 520).rounded()
                    HStack(alignment: .top, spacing: 20) {
                        words.frame(width: left).frame(maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).sheet(radius: 24)
                        GymPicture(setup: list.wrappedValue, draft: draft, alone: true, onLocations: true)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).sheet(radius: 24)
                    }
                    .frame(width: wide).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.bottom, 28)
            }
        }
        // The list of places that drops from the search box is drawn here, over everything under it.
        .floatHost()
        .environment(light)
        .ignoresSafeArea(.container, edges: .top)
    }

    private var header: some View {
        HStack(spacing: 20) {
            HStack(spacing: 14) {
                EyesMark(size: 30, glow: 0, spot: .topBar)
                Button { model.closeFinder() } label: {
                    HStack(spacing: 4) { Chevron(color: Paper.blue).scaleEffect(x: -1); Text(model.finderBack).lineLimit(1) }
                }
                .buttonStyle(PaperLink(size: 16)).keyboardShortcut("[", modifiers: .command).help("Back (⌘[)").uiTarget("find:back")
            }
            // Clear of the window's own three buttons.
            .padding(.leading, 66)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text("Find locations").paper(17, .medium).lineLimit(1).fixedSize().accessibilityAddTraits(.isHeader)
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
        .padding(.horizontal, 28).frame(height: 76)
    }

    private var words: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Find a gym’s locations").paper(26).fixedSize(horizontal: false, vertical: true)
                    Text("Click a location to see the gym’s others. Only the one you click is saved.")
                        .paper(15.5, .regular, Paper.second, leading: 4).fixedSize(horizontal: false, vertical: true)
                    Text(model.practiceDesk == nil ? "Your member list and outreach don’t change." : "In the demo, nothing here is kept.")
                        .paper(15, .regular, Paper.muted, leading: 3).fixedSize(horizontal: false, vertical: true)
                }
                LocationsEditor(setup: list, draft: $draft, alone: true)
            }
            .padding(26).frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// Over the saved locations: how many, where they came from, and a way to clear them.
struct FoundHead: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let n = model.finding?.locations.count ?? 0
        VStack(alignment: .leading, spacing: 0) {
            if n > 0 {
                HStack {
                    Text("\(Format.plural(n, "location", "locations")) saved here").paper(15, .medium)
                    Spacer()
                    Button("Clear") { model.clearFinding() }.buttonStyle(PaperLink()).uiTarget("find:clear")
                }
                if model.findingCarried > 0 {
                    Text("Copied from your earlier setup.").paper(14, .regular, Paper.muted).fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
                }
            } else if let c = model.findingCleared {
                HStack {
                    Text("Cleared \(Format.plural(c.locations.count, "location", "locations")).").paper(15, .regular, Paper.muted)
                    Spacer()
                    Button("Undo") { model.restoreFinding() }.buttonStyle(PaperLink()).uiTarget("find:undo")
                }
            }
        }
        .padding(.top, 8)
    }
}
