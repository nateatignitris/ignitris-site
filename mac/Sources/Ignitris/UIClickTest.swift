import SwiftUI
import AppKit
import IgnitrisCore

// The click test of "Where are your gyms?" in the real window. It runs in the release build too, so the app as
// packaged can be checked, but only on practice data (`--preview-data`): it never opens real data.
//
//     Ignitris --preview-data clicktest --ui-click-test "Momentum Indoor Climbing|Millcreek" \
//              --then "Club Fitness|Fenton" --pictures <folder> --json <file>
//
// opens the app on practice data (its own throwaway folder, no sign-in), with a made-up gym set up as far as the
// locations question, and works the screen as a person does: it clicks the search box, types the name, clicks the
// place in the list whose name or address has the word after "|", waits as the drawing fills with that business's
// other locations, clicks two of them in the drawing, clicks the one in the list again, and then does the same for
// the business after --then. Every click is a mouse press and release sent through the app's own event queue to the
// point where the thing is drawn, so the same click handlers run as for a mouse. The window stays behind every other
// window, off every screen, and the app never comes to the front. A picture of the window is saved after each step,
// and what each step should have done is checked.
//
//     Ignitris --preview-data clicktest --ui-click-test "Lifetime fit|South Jordan" --gym "Liftime" \
//              --near 40.7608,-111.8910 [--press-return] --found <file> --pictures <folder> --json <file>
//
// `--gym` is the gym's name from the question before, as the owner typed it. `--near` is where Apple Maps answers
// from, as it does for an owner who has picked a gym there. `--press-return` types the name and presses Return,
// first after the list has come and then at once, instead of clicking: with several places that fit, Return must add
// none and say so (`--expect add:<word>` when one fits), and the place after "|" is then clicked. `--found` writes
// everything the finder found, and which of it the drawing shows.
//
//     Ignitris --preview-data returncases --ui-click-test returns --return-cases --gym "Liftime" [--repeat 3] \
//              --pictures <folder> --json <file>
//
// never goes online (Outside.swift is shut, and the test fails if anything tries): a stand-in answers instead with the
// places Apple Maps listed for Nate's "Lifetime fit" in Salt Lake
// City, now answering, now slow, now refusing the websites or the list itself as Apple Maps does when asked too often.
// Each case types, presses Return, and checks that Return added the one place it should or nothing, with a line
// saying why; then clicks the club, arrows down to it, or adds the words as typed, as the owner would.
//
//     Ignitris --preview-data clicktest --ui-layout-test 200 --pictures <folder> --json <file>
//
// (development builds only) does the same with made-up businesses only, never going online: a single gym first, then a group of 200 (or 10,
// 18, 24…) spread over states. It clicks one of the group's places in the search, checks the drawing as its other
// locations come in, clicks some of them, opens other states when they are grouped, and switches to the single gym
// in the list and back. With `50states` the group is in all 50 states; with `100in1`, 100 of its 120 are in Texas,
// 34 of them in Houston. Those two runs also open every group there is, one after another, and back, and check
// that every location turned up in a drawing on the way.

extension View {
    /// Under the click test: tells the test where this is drawn, so it can click it there.
    @ViewBuilder func uiTarget(_ name: String) -> some View {
        if UIClickTest.on { modifier(UITargetMark(name: name)) } else { self }
    }
}

private struct UITargetMark: ViewModifier {
    let name: String
    /// Which view this is: one that goes away while another of the same name has taken its place leaves that place.
    @State private var me = UUID()
    private struct Mark: Equatable { let name: String; let at: CGRect }
    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { g in
                    // Under a new name (a view reused for another thing) it is recorded again, even where it stands still.
                    Color.clear.onChange(of: Mark(name: name, at: g.frame(in: .global)), initial: true) { old, new in
                        if old.name != new.name { UIClickTest.mark(old.name, me, at: nil) }
                        UIClickTest.mark(new.name, me, at: new.at)
                    }
                }
            }
            .onDisappear { UIClickTest.mark(name, me, at: nil) }
    }
}

/// The test's window takes clicks as the window in front does, while it stays behind the others and the app never
/// takes the front: a window that isn't in front takes a click on most things only to come to the front.
private final class TestWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
    /// It stays where it is put, off every screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// A press is taken by what is under it, as in the window in front. (A window behind passes a press on only
    /// to what says it takes a first click; the rest it keeps, to come to the front.)
    override func sendEvent(_ event: NSEvent) {
        // Letters someone at the Mac is typing, when the system hands the test the front for a moment, are not the
        // test's: they would end up in its boxes.
        if [.keyDown, .keyUp].contains(event.type), !UIClickTest.pressing { UIClickTest.strayKeys += 1; return }
        if event.type == .leftMouseDown, let frame = contentView?.superview,
           let view = frame.hitTest(frame.convert(event.locationInWindow, from: nil)) {
            Self.takesFirstClick(type(of: view))
        }
        super.sendEvent(event)
    }

    private static var patched = Set<ObjectIdentifier>()

    /// Every view of this kind, in this test only, takes a first click.
    private static func takesFirstClick(_ kind: AnyClass) {
        guard patched.insert(ObjectIdentifier(kind)).inserted else { return }
        let sel = #selector(NSView.acceptsFirstMouse(for:))
        guard let method = class_getInstanceMethod(kind, sel) else { return }
        let yes: @convention(block) (AnyObject, NSEvent?) -> Bool = { _, _ in true }
        class_replaceMethod(kind, sel, imp_implementationWithBlock(yes), method_getTypeEncoding(method))
    }
}

private final class TestHost: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor enum UIClickTest {
    /// Only ever on practice data, in its own throwaway folder.
    static let on = (CommandLine.arguments.contains("--ui-click-test") || CommandLine.arguments.contains("--ui-layout-test"))
        && CommandLine.arguments.contains("--preview-data")

    static func argument(_ name: String) -> String? {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
    /// Where each thing the test can click is drawn, in the window, measured from its top left as SwiftUI does.
    static var frames: [String: CGRect] = [:]
    /// Every view on screen under each name, the one that came last at the end: while one view takes another's place
    /// both are there for a moment, and the one that stays is the one clicked.
    private static var live: [String: [(id: UUID, at: CGRect)]] = [:]

    /// Where the view `id` under `name` is now, or nil once it has gone.
    static func mark(_ name: String, _ id: UUID, at: CGRect?) {
        var views = live[name] ?? []
        if let at {
            if let k = views.firstIndex(where: { $0.id == id }) { views[k].at = at } else { views.append((id, at)) }
        } else {
            views.removeAll { $0.id == id }
        }
        live[name] = views.isEmpty ? nil : views
        frames[name] = views.last?.at
    }
    private static var started = false
    /// Times the system gave the test the front and it handed it back.
    static var frontTaken = 0
    /// The test itself is pressing a key now; any other key press is someone's at the Mac, and is dropped.
    static var pressing = false
    static var strayKeys = 0
    private static var sent = 0
    static var began = Date()

    struct Step: Encodable {
        var step: String
        var seconds: Double
        var ok: Bool
        var detail: String
        var picture: String?
    }
    private static var steps: [Step] = []
    private static var folder = URL(fileURLWithPath: NSTemporaryDirectory())
    private static var shots = 0

    /// The app's own screens, as its window shows them, in a window of the test's: behind every other window, and
    /// the app never comes to the front.
    static func start() {
        guard on, !started else { return }
        started = true
        setvbuf(stdout, nil, _IOLBF, 0)
        let model = AppModel()
        // `--window 1080x700`: as small as the app's window goes.
        let size = (argument("--window") ?? "").split(separator: "x").compactMap { Double($0) }
        let window = TestWindow(contentRect: CGRect(x: 0, y: 0, width: size.count == 2 ? size[0] : 1360, height: size.count == 2 ? size[1] : 880),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        show(model, in: window)
        NSApp.appearance = model.appearance.nsAppearance
        // Off every screen, so nobody using the Mac sees it, and behind every other window.
        let screens = NSScreen.screens.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        window.setFrameOrigin(CGPoint(x: (screens.isNull ? 0 : screens.minX) - 4000, y: screens.isNull ? 0 : screens.minY))
        window.orderBack(nil)
        // The app never takes the front from the person at the Mac; if the system gives it the front, it hands it back.
        let keepBack = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                NSApp.deactivate(); frontTaken += 1
                print("     (given the front after “\(steps.last?.step ?? "start")”; handed back)")
            }
        }
        _ = keepBack
        if NSApp.isActive { NSApp.deactivate(); frontTaken += 1 }
        model.load()
        Task { @MainActor in
            // Kept at full speed while behind other windows.
            let busy = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Click test")
            await run(model, window: window)
            ProcessInfo.processInfo.endActivity(busy)
            let failed = steps.filter { !$0.ok }
            print("\(steps.count - failed.count) of \(steps.count) steps did what they should")
            print("The app was given the front \(frontTaken) time(s), and handed it back each time")
            if strayKeys > 0 { print("\(strayKeys) key press(es) that weren’t the test’s were left out") }
            if let path = argument("--json") {
                let enc = JSONEncoder()
                enc.outputFormatting = [.prettyPrinted, .sortedKeys]
                try? enc.encode(steps).write(to: URL(fileURLWithPath: path))
            }
            try? FileManager.default.removeItem(at: AppModel.dataDirectory)
            exit(failed.isEmpty ? 0 : 1)
        }
    }

    /// The app's own window contents for this model, as main.swift puts them together.
    static func show(_ model: AppModel, in window: NSWindow) {
        window.contentView = TestHost(rootView: AnyView(RootView()
            .environment(model)
            .environment(\.textScale, model.textSize.scale)
            .frame(minWidth: 1080, minHeight: 700)
            .tint(Theme.signal)
            .buttonStyle(.secondaryAction)
            .preferredColorScheme(model.onPaper ? .light : model.appearance.scheme)
            .background(Paper.ground)))
    }

    private static func run(_ model: AppModel, window: NSWindow) async {
        if let p = argument("--pictures") { folder = URL(fileURLWithPath: p) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // `--ui-click-test desk`: the three screens and the way in to them (see DeskClickTest.swift).
        if argument("--ui-click-test") == "desk" { await deskCases(model, window: window); return }
        #if DEBUG
        let layout = argument("--ui-layout-test")
        if let layout { Practice.install(layout) }
        #endif
        let first = parts(argument("--ui-click-test") ?? "")
        let second = argument("--then").map(parts)
        let wait = argument("--timeout").flatMap(Double.init) ?? 300
        if let near = argument("--near")?.split(separator: ",").compactMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), near.count == 2 {
            PlaceSearch.testNear = (near[0], near[1])
        }
        // The stand-in answers in place of Apple Maps from the first look ahead, before the question opens.
        let standIn = CommandLine.arguments.contains("--return-cases")
        if standIn {
            PlaceSearch.standIn = .answer
            // And in place of everything a click goes on to ask: the place's listing, its business's other places, and
            // their website. Without this the click asked the real ones (see Outside.swift).
            FinderWorld.current = FinderWorld(returnTest: PlaceSearch.standInPlaces)
            await MapsPacer.shared.setWindow(3)
            await MapsPacer.shared.setPace(400)
        }
        // Made-up businesses in place of Apple Maps and the web: every click checked against what is really there.
        let networks = CommandLine.arguments.contains("--network-cases")
        if networks {
            let world = FinderWorld(seed: argument("--seed").flatMap(UInt64.init) ?? 1, mood: argument("--mood").flatMap(FinderWorld.Mood.init) ?? .calm)
            if let near = PlaceSearch.testNear { world.user = (near.latitude, near.longitude) }
            FinderWorld.current = world
            PlaceSearch.standIn = .answer
            await MapsPacer.shared.setWindow(3)
            await MapsPacer.shared.setPace(400)
        }

        // Practice data: the made-up gym ("Riverside Strength"), set up as far as "Where are your gyms?", with no
        // locations yet. Its name is not the business clicked, so everything the drawing shows comes from the click.
        _ = await until(30) { () -> Bool? in if case .loading = model.phase { return nil }; return true }
        // `--from start`, `demo` or `gym`: through Find locations as anyone would, with none of the earlier setup.
        if let from = argument("--from") {
            guard await openFind(model, window, from: from) else { return }
            if networks { await networkCases(window: window, model: model, wait: argument("--timeout").flatMap(Double.init) ?? 240) } else {
                guard let one = await business(first, window: window, model: model, wait: wait, number: 1) else { return }
                if !CommandLine.arguments.contains("--no-club-clicks") { await siblings(one, window: window, model: model) }
                if let second { _ = await business(second, window: window, model: model, wait: wait, number: 2, before: one) }
            }
            await leaveFind(model, window, from: from)
            return
        }
        model.signedIn = true
        var s = practiceGym(owner: model.actor)
        // `--gym "Liftime"`: the gym's name as the owner typed it on the question before, typo and all. Its look
        // ahead and its own search start as the question opens, as they do for the owner.
        if let g = argument("--gym") { s.business = g }
        s.step = .gym
        s.reached = .review
        SetupScene.page = 1
        model.setup = s

        guard await until(40, { frames["search"] }) != nil else {
            note("Open “Where are your gyms?”", ok: false, "the search box never appeared", picture: await picture("0 no search box", window)); return
        }
        began = Date()
        note("Open “Where are your gyms?” on practice data", ok: !NSApp.isActive,
             "window \(Int(window.frame.width))×\(Int(window.frame.height)), key \(window.isKeyWindow), app in front \(NSApp.isActive)"
             + (frontTaken > 0 ? ", given the front \(frontTaken) time(s) and handed it back" : "")
             + ", data folder \(AppModel.dataDirectory.path)",
             picture: await picture("1 where are your gyms", window))

        #if DEBUG
        if let layout {
            if let n = Int(layout) { await layoutRun(n, window: window, model: model) } else { await clusterRun(layout, window: window, model: model) }
            return
        }
        #endif
        if networks {
            await networkCases(window: window, model: model, wait: argument("--timeout").flatMap(Double.init) ?? 240)
            return
        }
        if standIn {
            let times = argument("--repeat").flatMap(Int.init) ?? 1
            for round in 1...max(1, times) { await returnCases(Self.standInCases, window: window, model: model, round: times > 1 ? round : nil) }
            _ = await until(30) { model.locationFinder.isWorking ? nil : true }
            seenInReturns += model.locationFinder.found
            neverOnline()
            await guardHolds()
            return
        }
        if CommandLine.arguments.contains("--press-return") {
            let expect = argument("--expect") ?? "ask:several"
            let then: [ReturnNext] = expect.hasPrefix("ask:") && !first.row.isEmpty ? [.click(first.row)] : []
            await returnCases([ReturnCase(name: "Apple Maps, live", mode: nil, text: first.brand, quick: CommandLine.arguments.contains("--quick-first"), expect: expect, then: then),
                               ReturnCase(name: "Apple Maps, live", mode: nil, text: first.brand, quick: !CommandLine.arguments.contains("--quick-first"), expect: expect, then: then)],
                              window: window, model: model, round: nil)
            return
        }
        guard let one = await business(first, window: window, model: model, wait: wait, number: 1) else { return }
        // Clicking a club in the drawing can bring a test app forward for a moment (it hands the front straight back);
        // with someone at work on the Mac, leave those clicks out.
        if !CommandLine.arguments.contains("--no-club-clicks") { await siblings(one, window: window, model: model) }
        if let second {
            _ = await business(second, window: window, model: model, wait: wait, number: 2, before: one)
        }
    }

    /// What one business's click left in the drawing.
    struct Shown { let brand: String; let saved: String; let previews: [String] }

    /// Types a business's name in the search box, clicks one of its places, and waits for its other locations.
    private static func business(_ b: (brand: String, row: String, town: String), window: NSWindow, model: AppModel, wait: Double,
                                 number: Int, before: Shown? = nil) async -> Shown? {
        let f = model.locationFinder
        let savedBefore = model.finderSetup?.locations.count ?? 0
        let tag = number == 1 ? "" : " (second business)"
        // Click the box and type, a letter at a time, into its text editor, as the keyboard does.
        guard await click("search", window) else { note("Click the search box\(tag)", ok: false, "not on screen"); return nil }
        guard await until(3, { window.firstResponder as? NSTextView }) != nil else {
            note("Click the search box\(tag)", ok: false, "the box did not take the cursor"); return nil
        }
        for ch in b.brand {
            (window.firstResponder as? NSTextView)?.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0))
            await pause(0.06)
        }
        let typedAt = Date()
        // The place asked for. Not in the list (Apple Maps looks near the gyms already picked first): its town is
        // typed after the name, as a person would.
        let want = b.row.lowercased()
        let townWords = b.town.isEmpty ? b.row : b.town
        let wanted = { frames.keys.sorted().first { $0.hasPrefix("place:") && $0.lowercased().contains(want) } }
        var row = await until(6, wanted)
        var town = false
        if row == nil, !want.isEmpty {
            town = true
            for ch in " " + townWords {
                (window.firstResponder as? NSTextView)?.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0))
                await pause(0.06)
            }
            row = await until(15, wanted)
        }
        let named = row != nil
        if row == nil {
            row = frames.keys.sorted().first { $0.hasPrefix("place:") && FoundSites.fit(String($0.dropFirst(6)).components(separatedBy: "|")[0], brand: b.brand) != .none }
        }
        guard let row else {
            note("Type “\(b.brand)”\(tag)", ok: false, "no place in the list after \(secs(typedAt))s", picture: await picture("\(number)a typed \(b.brand)", window))
            return nil
        }
        let place = String(row.dropFirst(6)).replacingOccurrences(of: "|", with: ", ")
        note("Type “\(b.brand)”\(tag)", ok: true, "the list shows \(place) after \(secs(typedAt))s" + (town ? " (with “\(townWords)” typed after the name)" : "")
             + (named ? "" : " (none had “\(b.row)”)"),
             picture: await picture("\(number)a typed \(b.brand)", window))

        // One click on it.
        guard await click(row, window) else { note("Click \(place)", ok: false, "gone before the click"); return nil }
        let clicked = Date()
        guard let saved = await until(5, { () -> String? in
            guard let s = model.finderSetup, s.locations.count > savedBefore else { return nil }
            return s.locations.last
        }) else { note("Click \(place)", ok: false, "not added to the list"); return nil }
        let lit = f.focus == LocationFinder.listKey(saved)
        note("Click \(place)", ok: lit, "in the list as “\(saved)” and lit at once (\(secs(clicked))s); nothing else added")

        // A business picked before: its locations leave the drawing as soon as this one's business is known.
        if let before {
            let gone = await until(20) { () -> Bool? in
                let b = Branches(setup: model.finderSetup ?? GymSetup(), finder: f)
                return b.anchored && f.anchor.map { FoundSites.fit($0.name, brand: before.brand) == .none } == true
                    && Set(b.previews.map(\.id)).isDisjoint(with: before.previews) ? true : nil
            } ?? false
            note("\(before.brand)’s other locations leave", ok: gone, gone ? "none of its \(before.previews.count) left in the drawing after \(secs(clicked))s"
                 : "some still drawn", picture: await picture("\(number)b \(b.brand) clicked", window))
        }

        // Its other locations come in as they are found.
        let firstIn = await until(wait) { () -> Int? in
            let n = Branches(setup: model.finderSetup ?? GymSetup(), finder: f).previews.count
            return n > 0 ? n : (f.anchor != nil && !f.isWorking ? 0 : nil)
        }
        let firstAt = secs(clicked)
        note("Its other locations start to show", ok: firstIn != nil,
             firstIn.map { "\($0) by \(firstAt)s, with no second search or sheet" } ?? "none after \(Int(wait))s",
             picture: await picture("\(number)c \(b.brand) first found", window))
        _ = await until(wait) { f.anchor != nil && !f.isWorking ? true : nil }
        let done = !f.isWorking
        await pause(1.2)
        let branches = Branches(setup: model.finderSetup ?? GymSetup(), finder: f)
        let open = f.found.filter { $0.status == .open }
        let inList = model.finderSetup?.listedNames(open).count ?? 0
        let mine = model.finderSetup?.locations.count ?? 0
        let grouped = frames["back"] != nil || frames.keys.contains { $0.hasPrefix("group:") }
        if !grouped {
            let drawn = branches.previews.filter { frames["pick:\($0.id)"] != nil }.count
            note("All its locations drawn", ok: done && drawn == branches.previews.count && branches.previews.count + inList == open.count && mine == savedBefore + 1,
                 "\(done ? "finished" : "still looking") at \(secs(clicked))s: \(open.count) open found, \(inList) in the list, \(branches.previews.count) shown as not added, "
                 + "\(drawn) of them on screen; \(mine) saved (only the one clicked)",
                 picture: await picture("\(number)d \(b.brand) all found", window))
        } else {
            // Too many for one drawing: groups with counts. What opened by itself first, then the top.
            let way = frames.keys.filter { $0.hasPrefix("crumb:") }.count
            let first = await picture("\(number)d \(b.brand) all found, as it opened", window)
            if frames["crumb:0"] != nil { _ = await click("crumb:0", window); await pause(0.6) }
            let top = frames.keys.filter { $0.hasPrefix("group:") }.sorted()
            let counted = groups((branches.listed.values.map { $0 }) + branches.previews)
            note("All its locations drawn, in groups", ok: done && branches.previews.count + inList == open.count && mine == savedBefore + 1 && !top.isEmpty,
                 "\(done ? "finished" : "still looking") at \(secs(clicked))s: \(open.count) open found, \(inList) in the list, \(branches.previews.count) shown as not added; "
                 + (way > 0 ? "it opened \(way) level(s) in by itself" : "it stayed at the top, the clicked one's group too small to open") + "; at the top \(top.count) groups: "
                 + counted.map { "\($0.title) \($0.items.count)" }.joined(separator: ", ") + "; \(mine) saved (only the one clicked)",
                 picture: first)
            _ = await picture("\(number)e \(b.brand) all found, the top", window)
            let walk = await walkGroups(window)
            let want = Set(branches.previews.map(\.id))
            let missing = want.subtracting(walk.seen)
            note("Every group opened, and every location reached", ok: missing.isEmpty && walk.lost.isEmpty && walk.outside == 0 && walk.groups <= 24 && walk.slabs <= 30,
                 "\(walk.opened) groups opened and closed again with Back; \(walk.seen.intersection(want).count) of \(want.count) found locations seen in a drawing"
                 + (missing.isEmpty ? "" : ", \(missing.count) never seen") + (walk.lost.isEmpty ? "" : ", \(walk.lost.count) clicks with nothing there")
                 + "; at most \(walk.groups) group slabs and \(walk.slabs) location slabs at once" + (walk.outside == 0 ? "" : "; \(walk.outside) drawings with some outside"))
        }
        if number == 1, let path = argument("--found") {
            struct Row: Encodable { let site: FoundSite; let drawn: Bool; let inList: Bool }
            let shown = Set(branches.previews.map(\.id))
            let listed = model.finderSetup?.listedNames(f.found) ?? [:]
            let rows = f.found.map { Row(site: $0, drawn: shown.contains($0.id), inList: listed[$0.id] != nil) }
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? enc.encode(rows).write(to: URL(fileURLWithPath: path))
        }
        return Shown(brand: b.brand, saved: saved, previews: branches.previews.map(\.id))
    }

    /// Clicks two of the business's other locations in the drawing, then the clicked one in the list: each is lit
    /// and none of the others leaves.
    private static func siblings(_ one: Shown, window: NSWindow, model: AppModel) async {
        let f = model.locationFinder
        let ids = one.previews
        var picks = ids.count > 2 ? [ids[ids.count / 2], ids[ids.count - 1]] : ids
        // In groups: open the first group, and the first inside it, down to a drawing of locations, and click two there.
        if picks.contains(where: { frames["pick:\($0)"] == nil }) {
            var depth = 0
            while frames.keys.contains(where: { $0.hasPrefix("pick:") }) == false || frames.keys.contains(where: { $0.hasPrefix("group:") }),
                  let g = frames.keys.filter({ $0.hasPrefix("group:") }).sorted().first, depth < 6 {
                guard await click(g, window) else { break }
                await pause(0.5)
                depth += 1
            }
            let here = frames.keys.filter { $0.hasPrefix("pick:") }.map { String($0.dropFirst(5)) }.sorted()
            picks = here.count > 2 ? [here[here.count / 2], here[here.count - 1]] : here
        }
        for (k, id) in picks.enumerated() {
            let name = f.found.first { $0.id == id }.map { "\($0.name), \($0.street), \($0.city)" } ?? id
            guard await click("pick:\(id)", window) else { note("Click \(name) in the drawing", ok: false, "not on screen"); continue }
            await pause(0.5)
            let now = Branches(setup: model.finderSetup ?? GymSetup(), finder: f).previews.map(\.id)
            let kept = Set(now) == Set(ids)
            note("Click \(name) in the drawing", ok: f.focus == id && kept,
                 "\(f.focus == id ? "lit" : "not lit"); \(now.count) of \(ids.count) others still drawn",
                 picture: await picture("1e sibling \(k + 1)", window))
        }
        guard await click("saved:\(one.saved)", window) else { note("Click \(one.saved) in the list", ok: false, "not on screen"); return }
        await pause(0.5)
        let now = Branches(setup: model.finderSetup ?? GymSetup(), finder: f).previews.map(\.id)
        let lit = f.focus == LocationFinder.listKey(one.saved)
        note("Click \(one.saved) in the list", ok: lit && Set(now) == Set(ids),
             "\(lit ? "lit again" : "not lit"); \(now.count) of \(ids.count) others still drawn, with no new search",
             picture: await picture("1f back to the one clicked", window))
    }

    /// One go at Return in the gym search.
    struct ReturnCase {
        let name: String
        /// How the stand-in answers in place of Apple Maps; nil for Apple Maps itself.
        let mode: PlaceSearch.StandIn?
        let text: String
        /// Return straight after the last letter, before anything can have come back.
        let quick: Bool
        /// "ask:several" (nothing added, and the line over the list says why), or "add:South Jordan" (the place
        /// whose address has that, added).
        let expect: String
        /// What the owner does next.
        let then: [ReturnNext]
    }

    enum ReturnNext {
        /// Clicks the place whose address has this.
        case click(String)
        /// Down this many times, which must land on the place whose address has the word, then Return.
        case arrows(Int, String)
        /// Clicks "Add as typed".
        case typed
        /// Return again, with the stand-in answering this way now.
        case again(PlaceSearch.StandIn, String)
        /// Waits, and the line over the list must then say this.
        case wait(Double, String)
    }

    private static let standInCases: [ReturnCase] = [
        ReturnCase(name: "Nate’s case: Apple Maps refuses the websites, as when asked too often", mode: .refuseSites, text: "Lifetime fit",
                   quick: false, expect: "ask:several", then: [.click("South Jordan")]),
        ReturnCase(name: "Nate’s case, Return straight after typing", mode: .refuseSites, text: "Lifetime fit",
                   quick: true, expect: "ask:several", then: [.arrows(2, "South Jordan")]),
        ReturnCase(name: "Apple Maps refuses the list too: only Richfield is listed, from the gym’s own name", mode: .refuse, text: "Lifetime fit",
                   quick: false, expect: "ask:noAnswer", then: [.again(.refuse, "ask:noAnswer"), .again(.answer, "ask:several"), .click("South Jordan")]),
        ReturnCase(name: "Apple Maps refuses the list, Return straight after typing", mode: .refuse, text: "Lifetime fit",
                   quick: true, expect: "ask:noAnswer", then: []),
        ReturnCase(name: "Apple Maps answers the list with nothing: only Richfield is listed, from the gym’s own name", mode: .empty, text: "Lifetime fit",
                   quick: false, expect: "ask:noAnswer", then: [.again(.answer, "ask:several"), .click("South Jordan")]),
        ReturnCase(name: "Apple Maps answers with nothing, Return straight after typing", mode: .empty, text: "Lifetime fit",
                   quick: true, expect: "ask:noAnswer", then: []),
        ReturnCase(name: "Apple Maps takes 4 seconds over the list", mode: .slow, text: "Lifetime fit",
                   quick: true, expect: "ask:noAnswer", then: [.wait(2.5, "ask:several"), .click("South Jordan")]),
        ReturnCase(name: "Apple Maps answers everything, websites too", mode: .answer, text: "Lifetime fit",
                   quick: false, expect: "ask:several", then: [.arrows(2, "South Jordan")]),
        ReturnCase(name: "The town typed too: one place fits", mode: .answer, text: "Lifetime fit South Jordan",
                   quick: false, expect: "add:South Jordan", then: []),
        ReturnCase(name: "The town typed too, Return straight after typing", mode: .answer, text: "Lifetime fit South Jordan",
                   quick: true, expect: "add:South Jordan", then: []),
        ReturnCase(name: "The town typed too, websites refused", mode: .refuseSites, text: "Lifetime fit South Jordan",
                   quick: true, expect: "add:South Jordan", then: []),
        ReturnCase(name: "The town typed too, the list refused", mode: .refuse, text: "Lifetime fit South Jordan",
                   quick: true, expect: "ask:noAnswer", then: []),
        ReturnCase(name: "A gym Apple Maps doesn’t have", mode: .answer, text: "Zumba Barn",
                   quick: false, expect: "ask:noneFits", then: [.typed]),
        ReturnCase(name: "One letter", mode: .answer, text: "L", quick: false, expect: "ask:tooShort", then: []),
    ]

    /// Each case: types, presses Return, checks what was added or what the line says, does what the owner would
    /// next, and takes out whatever was added.
    private static func returnCases(_ cases: [ReturnCase], window: NSWindow, model: AppModel, round: Int?) async {
        for (k, c) in cases.enumerated() {
            let tag = "\(round.map { "\($0)." } ?? "")\(k + 1) \(c.name)" + (c.quick ? " [Return at once]" : "")
            if let mode = c.mode { PlaceSearch.standIn = mode }
            guard await click("search", window), let box = await until(3, { window.firstResponder as? NSTextView }) else {
                note(tag, ok: false, "the search box did not take the cursor"); return
            }
            box.selectAll(nil)
            box.insertText("", replacementRange: box.selectedRange())
            _ = await until(2) { frames["typed"] == nil ? true : nil }
            if c.mode != nil { PlaceSearch.onScreen?.forget() }
            let before = model.finderSetup?.locations ?? []
            let typedAt = Date()
            for ch in c.text {
                (window.firstResponder as? NSTextView)?.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0))
                await pause(c.quick ? 0.03 : 0.06)
            }
            var listed = ""
            var marked: String? = nil
            if !c.quick {
                await pause(c.mode == nil ? 3 : 1.5)
                (listed, marked) = list()
                let markOK = c.expect.hasPrefix("add:") ? marked.map { $0.localizedCaseInsensitiveContains(String(c.expect.dropFirst(4))) } ?? false : marked == nil
                note("\(tag): type “\(c.text)”", ok: markOK,
                     "after \(secs(typedAt))s: \(listed). Return key on: \(marked.map(readable) ?? "no row")",
                     picture: await picture("\(round.map { "\($0)-" } ?? "")\(k + 1)a \(c.text), list", window))
            }
            pressReturn(window)
            let pressed = Date()
            let got = await outcome(before: before, model: model, wait: 5)
            if got.hasPrefix("ask:") { await pause(0.6) }
            let still = model.finderSetup?.locations ?? []
            let fine = matches(got, c.expect) && (got.hasPrefix("add:") || still == before)
            if c.quick { (listed, _) = list() }
            note("\(tag): Return", ok: fine,
                 (got.hasPrefix("add:") ? "added " + String(got.dropFirst(4)) : got.hasPrefix("ask:") ? "added nothing; the line says: “\(askLine())”" : "nothing happened")
                 + " after \(secs(pressed))s" + (c.quick ? ". The list: \(listed)" : ""),
                 picture: await picture("\(round.map { "\($0)-" } ?? "")\(k + 1)b \(c.text), return", window))
            for next in c.then { await follow(next, tag: tag, text: c.text, window: window, model: model) }
            if Outside.isShut { await itsBusinessOnly(tag, before: before, model: model) }
            // Whatever was added comes out again.
            for name in (model.finderSetup?.locations ?? []) where !before.contains(name) {
                guard await click("remove:\(name)", window) else { note("\(tag): take “\(name)” out", ok: false, "its × is not on screen"); return }
                _ = await until(3) { model.finderSetup?.locations.contains(name) == false ? true : nil }
            }
        }
    }

    /// Every place the finder came up with in the Return cases, for `neverOnline`.
    private static var seenInReturns: [FoundSite] = []

    /// A place added from the list brings in its own business's other clubs by itself: all of them, and nobody else's.
    /// Richfield's "Life Time Fitness", first in the list and not the one clicked, is never the one lit or among them.
    private static func itsBusinessOnly(_ tag: String, before: [String], model: AppModel) async {
        guard let world = FinderWorld.current, let name = (model.finderSetup?.locations ?? []).first(where: { !before.contains($0) }),
              let address = model.finderSetup?.places?[name]?.address, !address.isEmpty else { return }
        guard let b = world.businesses.first(where: { b in b.sites.contains { address.contains($0.street) && address.contains($0.city) } }) else {
            note("\(tag): its business", ok: false, "“\(name)”, \(address), is none of the made-up places"); return
        }
        let f = model.locationFinder
        _ = await until(30) { f.focus == LocationFinder.listKey(name) && !f.isWorking ? true : nil }
        await pause(0.3)
        let j = judge(b, f, model.finderSetup)
        seenInReturns += f.found
        note("\(tag): its business’s other clubs", ok: b.name == "Life Time" && f.focus == LocationFinder.listKey(name) && fair(j, b, mood: world.mood),
             "“\(name)” lit; \(j.line)")
    }

    /// Nothing in the Return cases went online, or tried to, by the calls themselves (`Outside`): the lists and searches
    /// of Apple Maps and every web page. And they were really answered: by the made-up places, and by nothing else.
    private static func neverOnline() {
        let world = FinderWorld.current, out = Outside.attempts
        let real = seenInReturns.filter { s in !(world?.listings ?? []).contains { FoundSites.sameSite($0, s) } }
        let searches = world?.searches ?? 0, listings = world?.listingsAsked ?? 0, pages = world?.fetches ?? 0
        note("Never online", ok: Outside.isShut && out.isEmpty && PlaceSearch.asked == 0 && real.isEmpty && !seenInReturns.isEmpty
                && searches > 0 && listings > 0 && pages > 0,
             "\(out.count) questions tried to leave" + (out.isEmpty ? "" : " (" + out.prefix(8).map(\.description).joined(separator: "; ") + ")")
             + "; Apple Maps lists opened: \(PlaceSearch.asked); answered by the made-up places: \(searches) searches, \(listings) listings (\(world?.refused ?? 0) refused, as the case says), \(pages) pages; "
             + "\(Set(seenInReturns.map { $0.street + $0.city }).count) different places came in, \(real.count) of them not made up"
             + (real.isEmpty ? "" : " (" + real.prefix(4).map { "\($0.name), \($0.address)" }.joined(separator: "; ") + ")"))
    }

    /// The check above can fail: with the made-up answers taken away, as they were missing before, the same click asks
    /// Apple Maps for the place, for its business and for its website, and typing asks for the list. Each is written
    /// down and stopped where it would leave, and nothing comes back.
    private static func guardHolds() async {
        guard Outside.isShut, let world = FinderWorld.current, let club = world.listings.first(where: { $0.city == "South Jordan" }) else { return }
        FinderWorld.current = nil
        PlaceSearch.standIn = nil
        var before = Outside.attempts.count
        func since() -> [Outside.Attempt] { defer { before = Outside.attempts.count }; return Array(Outside.attempts.dropFirst(before)) }
        func say(_ a: [Outside.Attempt]) -> String {
            let kinds = Dictionary(grouping: a) { "\($0.kind.rawValue) from \($0.from.prefix { $0 != "(" })" }
            return kinds.map { "\($0.value.count) × \($0.key)" }.sorted().joined(separator: ", ")
        }
        var asTyped = club
        asTyped.website = nil
        let listing = await LocationFinder.identify(asTyped)
        let one = since()
        note("The guard stops a clicked place’s listing", ok: listing == nil && one.count == 1 && one[0].kind == .search, say(one))
        let finder = LocationFinder()
        finder.pick(club)
        _ = await until(40) { finder.isWorking ? nil : true }
        finder.stop()
        let two = since(), others = finder.found.filter { !FoundSites.sameSite($0, club) }
        note("The guard stops its business’s search and website", ok: others.isEmpty && two.contains { $0.kind == .search } && two.contains { $0.kind == .page },
             say(two) + "; other places found: \(others.count)")
        let search = PlaceSearch()
        search.lookAhead(for: "Liftime")
        search.look(for: "Lifetime fit")
        await pause(1)
        let three = since()
        note("The guard stops the list as someone types", ok: search.hits.isEmpty && three.filter { $0.kind == .list }.count == 3, say(three) + "; places listed: \(search.hits.count)")
        FinderWorld.current = world
        PlaceSearch.standIn = .answer
    }

    /// What the owner does after Return.
    private static func follow(_ next: ReturnNext, tag: String, text: String, window: NSWindow, model: AppModel) async {
        let before = model.finderSetup?.locations ?? []
        switch next {
        case .click(let word):
            guard let row = await until(4, { frames.keys.sorted().first { $0.hasPrefix("place:") && $0.localizedCaseInsensitiveContains(word) } }),
                  await click(row, window) else { note("\(tag): click \(word)", ok: false, "no place with “\(word)” in the list"); return }
            let got = await outcome(before: before, model: model, wait: 4, asks: false)
            note("\(tag): click \(word)", ok: matches(got, "add:" + word), got.hasPrefix("add:") ? "added " + String(got.dropFirst(4)) : "nothing added",
                 picture: await picture("click \(word), added", window))
        case .arrows(let n, let word):
            for _ in 0..<n { pressKey(window, code: 125, char: NSDownArrowFunctionKey); await pause(0.25) }
            let marked = list().on
            pressReturn(window)
            let got = await outcome(before: before, model: model, wait: 4, asks: false)
            note("\(tag): Down \(n) time\(n == 1 ? "" : "s"), then Return", ok: (marked?.localizedCaseInsensitiveContains(word) ?? false) && matches(got, "add:" + word),
                 "the Return key went to \(marked.map(readable) ?? "no row"); " + (got.hasPrefix("add:") ? "added " + String(got.dropFirst(4)) : "nothing added"),
                 picture: await picture("down \(n), return, added", window))
        case .typed:
            guard await click("typed", window) else { note("\(tag): click “Add as typed”", ok: false, "not on screen"); return }
            let added = await until(4) { () -> String? in (model.finderSetup?.locations ?? []).first { !before.contains($0) } }
            let place = added.flatMap { model.finderSetup?.places?[$0] }
            note("\(tag): click “Add “\(text)” as typed”", ok: added == text && (place?.address ?? "").isEmpty,
                 added.map { "added “\($0)” with no address" } ?? "nothing added", picture: await picture("add as typed", window))
        case .again(let mode, let want):
            PlaceSearch.standIn = mode
            pressReturn(window)
            let pressed = Date()
            let got = await outcome(before: before, model: model, wait: 5, since: askLine())
            note("\(tag): Return again, Apple Maps \(mode == .answer ? "answering now" : "still refusing")", ok: matches(got, want) && (model.finderSetup?.locations ?? []) == before,
                 (got.hasPrefix("ask:") ? "added nothing; the line says: “\(askLine())”" : got) + " after \(secs(pressed))s",
                 picture: await picture("return again", window))
        case .wait(let seconds, let want):
            await pause(seconds)
            let now = frames.keys.first { $0.hasPrefix("ask:") } ?? "no line"
            note("\(tag): wait \(seconds)s for the list", ok: now == want && (model.finderSetup?.locations ?? []) == before,
                 "nothing added; the line now says: “\(askLine())”. The list: \(list().text)", picture: await picture("answer in", window))
        }
    }

    /// What happened after Return or a click: "add:<name>, <address>" for a place added, "ask:<why>" for the line
    /// over the list, "" for neither yet.
    private static func outcome(before: [String], model: AppModel, wait: Double, asks: Bool = true, since: String? = nil) async -> String {
        // A line already showing from before is not the answer to this Return: it goes as Return is pressed.
        if since != nil { _ = await until(1) { frames.keys.contains { $0.hasPrefix("ask:") } ? nil : true } }
        return await until(wait) { () -> String? in
            if let name = (model.finderSetup?.locations ?? []).first(where: { !before.contains($0) }) {
                let p = model.finderSetup?.places?[name]
                return "add:\(name)" + (p.map { ", \($0.address)" } ?? "")
            }
            return asks ? frames.keys.first { $0.hasPrefix("ask:") } : nil
        } ?? ""
    }

    private static func matches(_ got: String, _ want: String) -> Bool {
        if want.hasPrefix("add:") { return got.hasPrefix("add:") && got.localizedCaseInsensitiveContains(String(want.dropFirst(4))) }
        return got == want
    }

    /// The list as shown, and the row the Return key is on.
    private static func list() -> (text: String, on: String?) {
        let rows = frames.keys.filter { $0.hasPrefix("place:") }.sorted { (frames[$0]?.minY ?? 0) < (frames[$1]?.minY ?? 0) }
        let on = frames["returnKey"].flatMap { key in (rows + ["typed"]).first { frames[$0].map { $0.minY <= key.midY && key.midY <= $0.maxY } ?? false } }
        let sites = frames.keys.filter { $0.hasPrefix("site:") }
        let shown = rows.enumerated().map { r -> String in
            let row = String(r.element.dropFirst(6))
            let site = sites.first { $0.hasPrefix("site:" + row + "|") }.map { " [" + ($0.split(separator: "|").last.map(String.init) ?? "") + "]" } ?? ""
            return "\(r.offset + 1). " + row.replacingOccurrences(of: "|", with: " · ") + site
        }
        return ((shown.isEmpty ? "no places" : shown.joined(separator: "; ")) + "; then “Add as typed”", on)
    }

    private static func readable(_ row: String) -> String {
        row == "typed" ? "“Add as typed”" : String(row.dropFirst(6)).replacingOccurrences(of: "|", with: " · ")
    }

    /// The words of the line over the list, as the app shows them.
    private static func askLine() -> String {
        guard let key = frames.keys.first(where: { $0.hasPrefix("ask:") }) else { return "" }
        return lines[key] ?? String(key.dropFirst(4))
    }
    /// The line's words by its name, set by the list as it draws it.
    static var lines: [String: String] = [:]

    /// A key with no letter (an arrow), to the field with the cursor.
    private static func pressKey(_ window: NSWindow, code: UInt16, char: Int) {
        let c = String(Character(UnicodeScalar(UInt32(char))!))
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [.numericPad, .function], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c,
                                           isARepeat: false, keyCode: code) else { continue }
            pressing = true
            window.sendEvent(e)
            pressing = false
        }
    }

    /// The Return key, to the field with the cursor, as the keyboard sends it.
    private static func pressReturn(_ window: NSWindow) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                           isARepeat: false, keyCode: 36) else { continue }
            pressing = true
            window.sendEvent(e)
            pressing = false
        }
    }

    /// What the drawing shows now: the locations found drawn as slabs, and whether all of them sit inside it.
    private static func drawn(_ ids: [String]) -> (count: Int, inside: Bool) {
        guard let area = frames["graph"] else { return (0, false) }
        let here = ids.compactMap { frames["pick:\($0)"] }
        return (here.count, here.allSatisfy { area.insetBy(dx: -2, dy: -2).contains(CGPoint(x: $0.midX, y: $0.midY)) })
    }

    /// The groups the test expects for these, as the drawing makes them: each group's id and what it holds.
    private static func groups(_ items: [FieldItem]) -> [(id: String, title: String, items: [FieldItem])] {
        let places = items.map { Clusters.Place(region: $0.region, town: $0.town, postal: $0.postal) }
        let limit = items.contains { !$0.saved } ? Clusters.mostShown : 24
        return Clusters.split(places, limit: limit).map { c in (c.id, c.title, c.members.map { items[$0] }) }
    }

    /// Every group in the drawing opened, one after another, and closed again with Back, from the level shown now:
    /// which locations turned up in a drawing on the way, and the most slabs seen at once.
    private static func walkGroups(_ window: NSWindow) async -> (seen: Set<String>, opened: Int, lost: [String], groups: Int, slabs: Int, outside: Int) {
        var seen = Set<String>(), opened = 0, lost: [String] = [], most = (groups: 0, slabs: 0), outside = 0
        func visit(_ depth: Int) async {
            let here = frames.keys.filter { $0.hasPrefix("group:") }.sorted()
            let picks = frames.keys.filter { $0.hasPrefix("pick:") }.map { String($0.dropFirst(5)) }
            seen.formUnion(picks)
            most.slabs = max(most.slabs, picks.count)
            if !drawn(picks).inside { outside += 1 }
            guard !here.isEmpty, depth < 8 else { return }
            most.groups = max(most.groups, here.count)
            for g in here {
                guard await click(g, window) else { lost.append(g); continue }
                await pause(0.4)
                opened += 1
                await visit(depth + 1)
                guard await click("back", window) else { lost.append("back from " + g); return }
                await pause(0.4)
            }
        }
        await visit(1)
        return (seen, opened, lost, most.groups, most.slabs, outside)
    }

    /// The made-up gym, set up as far as "Where are your gyms?", with no locations yet.
    private static func practiceGym(owner: String) -> GymSetup {
        var s = GymSetup.blank(owner: owner)
        s.business = "Riverside Strength"
        s.members = 184
        s.dues = 59
        s.joiningFee = 49
        s.system = .mindbody
        s.locations = []
        s.places = nil
        return s
    }

    #if DEBUG
    // MARK: Practice businesses

    /// Made-up businesses for the layout test: a single climbing gym, and a strength gym with `n` locations over a
    /// few states (200 over twenty).
    enum Practice {
        static let single = FinderSamples.site("Harbor Climbing Co", "12 Commercial St", "Portland", "ME", "04101", 43.656, -70.254,
                                              site: "harborclimbing.com")
        static let site = "northsidestrength.com"
        private static let towns: [(String, [String])] = [
            ("MN", ["Minneapolis", "St. Paul", "Bloomington", "Eagan", "Plymouth", "Duluth", "Rochester", "Maple Grove", "Woodbury", "St. Cloud", "Burnsville", "Edina"]),
            ("WI", ["Madison", "Milwaukee", "Eau Claire", "La Crosse", "Green Bay", "Appleton", "Waukesha", "Kenosha"]),
            ("IA", ["Des Moines", "Cedar Rapids", "Iowa City", "Ames", "Davenport", "Sioux City"]),
            ("ND", ["Fargo", "Bismarck", "Grand Forks"]),
            ("SD", ["Sioux Falls", "Rapid City"]),
            ("IL", ["Chicago", "Naperville", "Rockford", "Peoria", "Springfield", "Aurora", "Joliet", "Evanston", "Schaumburg", "Champaign"]),
            ("MI", ["Detroit", "Grand Rapids", "Lansing", "Ann Arbor", "Kalamazoo", "Flint", "Troy", "Novi"]),
            ("OH", ["Columbus", "Cleveland", "Cincinnati", "Toledo", "Akron", "Dayton", "Dublin", "Mason"]),
            ("IN", ["Indianapolis", "Fort Wayne", "Carmel", "Bloomington", "Fishers"]),
            ("MO", ["St. Louis", "Kansas City", "Springfield", "Columbia", "O'Fallon"]),
            ("NE", ["Omaha", "Lincoln"]),
            ("KS", ["Wichita", "Overland Park", "Topeka"]),
            ("CO", ["Denver", "Boulder", "Aurora", "Fort Collins", "Lakewood", "Colorado Springs"]),
            ("TX", ["Austin", "Dallas", "Houston", "San Antonio", "Plano", "Frisco", "Round Rock", "Katy", "El Paso", "Fort Worth"]),
            ("AZ", ["Phoenix", "Tempe", "Mesa", "Scottsdale", "Tucson", "Chandler"]),
            ("TN", ["Nashville", "Memphis", "Knoxville", "Franklin"]),
            ("GA", ["Atlanta", "Marietta", "Alpharetta", "Savannah"]),
            ("NC", ["Charlotte", "Raleigh", "Durham", "Cary", "Greensboro"]),
            ("FL", ["Tampa", "Orlando", "Miami", "Jacksonville", "Sarasota", "Naples"]),
            ("PA", ["Pittsburgh", "Philadelphia", "Erie", "Harrisburg"]),
        ]
        private static let streets = ["Main St", "Oak Ave", "Lake St", "River Rd", "Park Blvd", "Grand Ave", "Elm St", "Market St", "Cedar Ln", "Hill Rd"]

        /// How many in each state, for a group of `n`.
        static func split(_ n: Int) -> [Int] {
            switch n {
            case 10: return [6, 3, 1]
            case 18: return [8, 5, 3, 2]
            case 24: return [9, 6, 4, 3, 2]
            case 200: return [24, 14, 10, 4, 3, 18, 14, 14, 10, 10, 5, 6, 10, 16, 8, 6, 6, 8, 8, 6]
            default:
                let states = min(towns.count, max(1, n / 10))
                return (0..<states).map { n / states + ($0 < n % states ? 1 : 0) }
            }
        }

        static func group(_ n: Int) -> [FoundSite] {
            var out: [FoundSite] = []
            for (k, count) in split(n).enumerated() {
                let (st, names) = towns[k]
                let (la, lo) = Regions.point(st) ?? (40, -95)
                for t in 0..<count {
                    let i = out.count
                    let town = names[t % names.count]
                    let street = "\(100 + (i * 137) % 8900) \(streets[i % streets.count])"
                    out.append(FinderSamples.site("Northside Strength \(town)", street, town, st, String(format: "5%04d", i),
                                                  la + Double(t % 5) * 0.12 - 0.24, lo + Double(t / 5) * 0.15 - 0.3, site: site))
                }
            }
            return out
        }

        /// Every state, with towns in it: a group in all 50.
        private static let everywhere: [(String, [String], Int)] = [
            ("MN", ["Minneapolis", "St. Paul", "Duluth", "Rochester", "Edina", "Bloomington"], 6),
            ("AL", ["Birmingham", "Montgomery", "Huntsville"], 2), ("AK", ["Anchorage"], 1), ("AZ", ["Phoenix", "Tucson"], 2),
            ("AR", ["Little Rock", "Fayetteville"], 2), ("CA", ["Los Angeles", "San Diego", "Sacramento", "San Jose"], 7),
            ("CO", ["Denver", "Boulder"], 2), ("CT", ["Hartford", "Stamford"], 2), ("DE", ["Wilmington"], 1),
            ("FL", ["Tampa", "Orlando", "Miami"], 5), ("GA", ["Atlanta", "Savannah"], 2), ("HI", ["Honolulu"], 1),
            ("ID", ["Boise", "Meridian"], 2), ("IL", ["Chicago", "Naperville", "Peoria"], 4), ("IN", ["Indianapolis", "Carmel"], 2),
            ("IA", ["Des Moines", "Ames"], 2), ("KS", ["Wichita", "Topeka"], 2), ("KY", ["Louisville", "Lexington"], 2),
            ("LA", ["New Orleans", "Baton Rouge"], 2), ("ME", ["Bangor"], 1), ("MD", ["Baltimore", "Annapolis"], 2),
            ("MA", ["Boston", "Worcester"], 2), ("MI", ["Detroit", "Grand Rapids", "Ann Arbor"], 3), ("MS", ["Jackson", "Oxford"], 2),
            ("MO", ["St. Louis", "Kansas City"], 2), ("MT", ["Bozeman"], 1), ("NE", ["Omaha", "Lincoln"], 2),
            ("NV", ["Las Vegas", "Reno"], 2), ("NH", ["Manchester", "Nashua"], 2), ("NJ", ["Hoboken", "Princeton"], 2),
            ("NM", ["Albuquerque", "Santa Fe"], 2), ("NY", ["New York", "Buffalo", "Albany"], 5), ("NC", ["Charlotte", "Raleigh"], 2),
            ("ND", ["Fargo"], 1), ("OH", ["Columbus", "Cleveland", "Cincinnati"], 4), ("OK", ["Tulsa", "Norman"], 2),
            ("OR", ["Eugene", "Bend"], 2), ("PA", ["Philadelphia", "Pittsburgh", "Erie"], 3), ("RI", ["Providence"], 1),
            ("SC", ["Charleston", "Greenville"], 2), ("SD", ["Sioux Falls"], 1), ("TN", ["Nashville", "Knoxville"], 2),
            ("TX", ["Austin", "Dallas", "Houston", "San Antonio"], 8), ("UT", ["Provo", "Ogden"], 2), ("VT", ["Burlington"], 1),
            ("VA", ["Richmond", "Arlington"], 2), ("WA", ["Seattle", "Spokane"], 2), ("WV", ["Morgantown", "Huntington"], 2),
            ("WI", ["Madison", "Green Bay"], 2), ("WY", ["Cheyenne"], 1),
        ]

        /// 100 in Texas, by town, with their ZIP codes, then 20 in the states beside it.
        private static let texas: [(String, [String], Int)] = [
            ("Houston", ["77002", "77003", "77004", "77005", "77006", "77007", "77008", "77019", "77024", "77027", "77030", "77036",
                         "77040", "77042", "77056", "77057", "77098"], 34),
            ("Dallas", ["75201", "75204", "75206", "75214", "75219", "75225", "75230", "75243", "75248"], 18),
            ("Austin", ["78701", "78702", "78703", "78704", "78731", "78745", "78750"], 14),
            ("San Antonio", ["78204", "78209", "78212", "78216", "78230", "78249"], 12),
            ("Fort Worth", ["76102", "76107", "76109"], 6), ("El Paso", ["79901", "79912"], 4), ("Plano", ["75024"], 3),
            ("Frisco", ["75034"], 2), ("Round Rock", ["78664"], 2), ("Katy", ["77494"], 2), ("Corpus Christi", ["78401"], 1),
            ("Lubbock", ["79401"], 1), ("Waco", ["76701"], 1),
        ]
        private static let nearTexas: [(String, String, String, Int)] = [
            ("OK", "Oklahoma City", "73102", 5), ("LA", "Shreveport", "71101", 5), ("NM", "Albuquerque", "87102", 4),
            ("AR", "Little Rock", "72201", 3), ("CO", "Denver", "80202", 3),
        ]

        static func fiftyStates() -> [FoundSite] {
            var out: [FoundSite] = []
            for (k, (st, names, count)) in everywhere.enumerated() {
                let (la, lo) = Regions.point(st) ?? (40, -95)
                for t in 0..<count {
                    let i = out.count
                    let town = names[t % names.count]
                    let street = "\(100 + (i * 137) % 8900) \(streets[i % streets.count])"
                    out.append(FinderSamples.site("Northside Strength \(town)", street, town, st, String(format: "%05d", 10000 + k * 1700 + t * 11),
                                                  la + Double(t % 3) * 0.1, lo + Double(t / 3) * 0.1, site: site))
                }
            }
            return out
        }

        static func hundredInOne() -> [FoundSite] {
            var out: [FoundSite] = []
            let (la, lo) = Regions.point("TX") ?? (31, -97)
            for (town, zips, count) in texas {
                for t in 0..<count {
                    let i = out.count
                    // The first, the one clicked, on a street no other has.
                    let street = i == 0 ? "1000 Westheimer Rd" : "\(200 + (i * 137) % 8800) \(streets[i % streets.count])"
                    out.append(FinderSamples.site("Northside Strength \(town)", street, town, "TX", zips[t % zips.count],
                                                  la + Double(i % 7) * 0.05, lo + Double(i / 7) * 0.05, site: site))
                }
            }
            for (st, town, zip, count) in nearTexas {
                let (a, b) = Regions.point(st) ?? (35, -95)
                for t in 0..<count {
                    let i = out.count
                    out.append(FinderSamples.site("Northside Strength \(town)", "\(300 + (i * 137) % 8700) \(streets[i % streets.count])", town, st,
                                                  zip, a + Double(t) * 0.05, b, site: site))
                }
            }
            return out
        }

        /// The group for a test: "10", "200", "50states", "100in1".
        static func sites(_ fixture: String) -> [FoundSite] {
            switch fixture {
            case "50states": return fiftyStates()
            case "100in1": return hundredInOne()
            default: return group(Int(fixture) ?? 10)
            }
        }

        /// A word of the address of the place clicked in the search.
        static func row(_ fixture: String) -> String { fixture == "100in1" ? "Westheimer" : "Minneapolis" }

        /// The search list answers from these, and a search for either business finds these, never going online.
        @MainActor static func install(_ fixture: String) {
            let all = sites(fixture)
            var hits = [PlaceHit(id: "single", title: single.name, address: "\(single.street), \(single.city), \(single.region)")]
            var sites = ["single": single]
            for (i, s) in all.enumerated() {
                hits.append(PlaceHit(id: "g\(i)", title: "Northside Strength", address: "\(s.street), \(s.city), \(s.region)"))
                sites["g\(i)"] = s
            }
            PlaceSearch.practice = hits
            PlaceSearch.practiceSites = sites
            LocationFinder.practice = ["harborclimbing.com": [single], site: all]
        }
    }

    /// The layout test: a single gym, then a group of `n`, on made-up businesses only.
    private static func layoutRun(_ n: Int, window: NSWindow, model: AppModel) async {
        let f = model.locationFinder
        let grouped = n > 30
        let tag = "\(n)"
        let branches = { Branches(setup: model.finderSetup ?? GymSetup(), finder: f) }

        // A single gym: one click, one slab, nothing else.
        guard let single = await searchClick("Harbor Climbing", row: "Commercial", window: window, model: model, picture: "\(tag) single gym") else { return }
        _ = await until(10) { f.anchor != nil && !f.isWorking ? true : nil }
        await pause(0.8)
        let one = branches()
        note("A single gym stays simple", ok: one.previews.isEmpty && frames["graph"] != nil && frames["other:\(single)"] == nil,
             "\(model.finderSetup?.locations.count ?? 0) in the list, \(one.previews.count) found beside it, drawn as one slab",
             picture: await picture("\(tag) single gym drawn", window))

        // The group: one click on one of its places.
        guard let saved = await searchClick("Northside Strength", row: "Minneapolis", window: window, model: model, picture: "\(tag) group") else { return }
        let clicked = Date()
        let firstIn = await until(20) { () -> Int? in let k = branches().previews.count; return k > 0 ? k : nil }
        note("Its other locations start to show", ok: firstIn != nil && frames["other:\(single)"] != nil,
             "\(firstIn ?? 0) by \(secs(clicked))s; \(single) moved to its own row above the drawing",
             picture: await picture("\(tag) first found", window))
        _ = await until(60) { f.anchor != nil && !f.isWorking ? true : nil }
        await pause(1.2)
        var b = branches()
        let ids = b.previews.map(\.id)
        let mn = b.previews.filter { $0.region == "MN" }.map(\.id)
        let d = drawn(grouped ? mn : ids)
        let states = Set(b.previews.map(\.region)).count
        if grouped {
            note("All \(n) found, by state", ok: ids.count == n - 1 && frames["back"] != nil && d.count == mn.count && d.inside && frames["chips"] == nil,
                 "finished at \(secs(clicked))s: \(ids.count) found besides the one clicked, in \(states) states; Minnesota, the clicked one’s state, "
                 + "open as a drawing with all \(d.count) of its \(mn.count) others joined to the middle" + (d.inside ? "" : " (some outside the drawing)"),
                 picture: await picture("\(tag) all found", window))
        } else {
            note("All \(n) drawn as one connected drawing", ok: ids.count == n - 1 && d.count == ids.count && d.inside && frames["chips"] == nil && frames["back"] == nil,
                 "finished at \(secs(clicked))s: \(ids.count) found besides the one clicked; \(d.count) of them drawn as slabs joined to the middle, "
                 + (d.inside ? "all inside the drawing" : "some outside the drawing") + "; no text chips",
                 picture: await picture("\(tag) all found", window))
        }

        // Its other locations, clicked in the drawing: each is lit, and none leaves.
        let local = grouped ? mn : ids
        for (k, id) in [local[local.count / 2], local[local.count - 1]].enumerated() {
            let name = f.found.first { $0.id == id }.map { "\($0.name), \($0.street)" } ?? id
            guard await click("pick:\(id)", window) else { note("Click \(name) in the drawing", ok: false, "not on screen"); continue }
            await pause(0.5)
            let now = branches().previews.map(\.id)
            note("Click \(name) in the drawing", ok: f.focus == id && Set(now) == Set(ids) && drawn(local).count == local.count,
                 "\(f.focus == id ? "lit, named with its address" : "not lit"); \(now.count) of \(ids.count) others still there",
                 picture: await picture("\(tag) sibling \(k + 1)", window))
        }

        if grouped {
            // Back to all the states, then another state opened, and one of its locations clicked.
            guard await click("crumb:0", window) else { note("Show all the states", ok: false, "no way back on screen"); return }
            await pause(0.6)
            let groups = frames.keys.filter { $0.hasPrefix("group:") }
            note("Show all the states", ok: groups.count == states && frames["graph"] != nil,
                 "\(groups.count) states drawn as slabs as tall as their counts, each joined to the middle; Minnesota solid (one in the list), the rest outlined",
                 picture: await picture("\(tag) all states", window))
            guard await click("group:state:TX", window) else { note("Open Texas", ok: false, "not on screen"); return }
            await pause(0.6)
            let tx = branches().previews.filter { $0.region == "TX" }.map(\.id)
            let dt = drawn(tx)
            note("Open Texas", ok: dt.count == tx.count && dt.inside, "its \(tx.count) drawn, joined to the middle", picture: await picture("\(tag) Texas", window))
            if let id = tx.first, await click("pick:\(id)", window) {
                await pause(0.5)
                let now = branches().previews.map(\.id)
                note("Click a Texas location", ok: f.focus == id && Set(now) == Set(ids), "lit; \(now.count) of \(ids.count) still found, nothing added",
                     picture: await picture("\(tag) Texas clicked", window))
            }
        }

        // The single gym in the list, clicked: its business is shown, and the group's one moves to the row above.
        guard await click("other:\(single)", window) else { note("Click \(single) above the drawing", ok: false, "not on screen"); return }
        let switched = Date()
        let alone = await until(20) { () -> Bool? in
            let b = branches()
            return f.anchor?.website == "harborclimbing.com" && !f.isWorking && b.previews.isEmpty ? true : nil
        } ?? false
        await pause(0.8)
        note("Click \(single) above the drawing", ok: alone && frames["other:\(saved)"] != nil && f.focus == LocationFinder.listKey(single),
             alone ? "its business shown alone after \(secs(switched))s; none of the group’s \(ids.count) left; \(saved) now in the row above" : "the group still drawn",
             picture: await picture("\(tag) back to the single gym", window))

        // And the group's one, clicked in that row: its locations come back.
        guard await click("other:\(saved)", window) else { note("Click \(saved) above the drawing", ok: false, "not on screen"); return }
        let back = Date()
        _ = await until(60) { f.anchor?.website == site && !f.isWorking && branches().previews.count == n - 1 ? true : nil }
        await pause(1.2)
        b = branches()
        note("Click \(saved) above the drawing", ok: b.previews.count == n - 1 && frames["other:\(single)"] != nil,
             "\(b.previews.count) found again after \(secs(back))s, with \(single) back in the row above",
             picture: await picture("\(tag) group again", window))
    }
    private static var site: String { Practice.site }

    /// The grouping runs: a group in all 50 states, or with 100 in one state. One click in the search, then every
    /// group opened one after another, and back, until every location has been seen in a drawing.
    private static func clusterRun(_ fixture: String, window: NSWindow, model: AppModel) async {
        let f = model.locationFinder
        let n = Practice.sites(fixture).count
        let tag = fixture
        let branches = { Branches(setup: model.finderSetup ?? GymSetup(), finder: f) }

        guard let single = await searchClick("Harbor Climbing", row: "Commercial", window: window, model: model, picture: "\(tag) single gym") else { return }
        _ = await until(10) { f.anchor != nil && !f.isWorking ? true : nil }
        await pause(0.8)
        note("A single gym stays simple", ok: branches().previews.isEmpty && frames["graph"] != nil && frames["back"] == nil,
             "\(model.finderSetup?.locations.count ?? 0) in the list, nothing found beside it, drawn as one slab with no groups",
             picture: await picture("\(tag) single gym drawn", window))

        guard let saved = await searchClick("Northside Strength", row: Practice.row(fixture), window: window, model: model, picture: "\(tag) group") else { return }
        let clicked = Date()
        let firstIn = await until(20) { () -> Int? in let k = branches().previews.count; return k > 0 ? k : nil }
        note("Its other locations start to show", ok: firstIn != nil && frames["other:\(single)"] != nil,
             "\(firstIn ?? 0) by \(secs(clicked))s; \(single) moved to its own row above the drawing", picture: await picture("\(tag) first found", window))
        _ = await until(60) { f.anchor != nil && !f.isWorking ? true : nil }
        await pause(1.5)

        // The clicked one's groups open by themselves, down to a drawing of its own few.
        let b = branches()
        let ids = b.previews.map(\.id)
        let mine = b.listed[saved.lowercased()].map { [$0] } ?? []
        let everyone = mine + b.previews
        let lit = LocationFinder.listKey(saved)
        var items = everyone, chain: [String] = []
        while let g = groups(items).first(where: { $0.items.contains { $0.id == lit } }) { chain.append(g.title); items = g.items }
        let leaf = items.filter { !$0.saved }.map(\.id)
        let d = drawn(leaf)
        let crumbs = frames.keys.filter { $0.hasPrefix("crumb:") }.count
        let states = Set(b.previews.map(\.region)).count
        // Made up but not among the open ones found: held back by the finder's own rules, before any drawing.
        let made = Practice.sites(fixture)
        let held = made.filter { m in !f.found.contains { $0.status == .open && FoundSites.sameSite($0, m) } }
        // Two made up that the finder takes for one gym.
        var twins: [String] = []
        for (a, x) in made.enumerated() { for y in made[(a + 1)...] where FoundSites.sameSite(x, y) { twins.append("\(x.street), \(x.city) and \(y.street), \(y.city)") } }
        let counted = made.map { m in f.found.filter { $0.status == .open && FoundSites.sameSite($0, m) }.map(\.id) }
        let shared = Dictionary(grouping: made.indices.filter { counted[$0].count == 1 }, by: { counted[$0][0] }).filter { $0.value.count > 1 }
        if !twins.isEmpty || !shared.isEmpty {
            note("Made up, found as one", ok: true, "\(made.count) made up, \(f.found.filter { $0.status == .open }.count) found open; "
                 + (twins.isEmpty ? "" : "taken as one gym: " + twins.joined(separator: "; ") + ". ")
                 + shared.values.map { $0.map { "\(made[$0].street), \(made[$0].city) \(made[$0].region)" }.joined(separator: " = ") }.joined(separator: "; "))
        }
        // Found open, but not drawn as found: in the list already, or never seen arriving.
        let shown = Set(b.previews.map(\.id))
        let inList = model.finderSetup?.listedNames(f.found.filter { $0.status == .open }) ?? [:]
        let unshown = f.found.filter { $0.status == .open && !shown.contains($0.id) }
        if unshown.count > 1 {
            note("Found open, not drawn as found", ok: true, unshown.map { u in
                "\(u.name), \(u.street), \(u.city) \(u.region): " + (inList[u.id].map { "taken for “\($0)” in the list" } ?? (f.firstSeen.contains(u.id) ? "?" : "never arrived"))
            }.joined(separator: "; "))
        }
        if !held.isEmpty {
            note("Made up, not found as open", ok: true, "\(made.count) made up, \(made.count - held.count) found open; held back: "
                 + held.map { m in "\(m.name), \(m.street), \(m.city) \(m.region) (" + (f.found.first { FoundSites.sameSite($0, m) }.map { "\($0.status)" + ($0.note.map { ": " + $0 } ?? "") } ?? "not found") + ")" }.joined(separator: "; "))
        }
        note("All \(n) found; the clicked one’s groups open by themselves",
             ok: ids.count == n - 1 && frames["back"] != nil && crumbs == chain.count && d.count == leaf.count && d.inside && frames["graph"] != nil,
             "finished at \(secs(clicked))s: \(ids.count) found besides the one clicked, in \(states) states; open at "
             + (["All \(everyone.count)"] + chain).joined(separator: " › ") + ", with all \(d.count) of the \(leaf.count) others there drawn and joined to the middle",
             picture: await picture("\(tag) all found, opened to the one clicked", window))

        // Two others there, clicked in the drawing: each lit, nothing lost.
        for (k, id) in [leaf[leaf.count / 2], leaf[leaf.count - 1]].enumerated() {
            let name = f.found.first { $0.id == id }.map { "\($0.name), \($0.street)" } ?? id
            guard await click("pick:\(id)", window) else { note("Click \(name) in the drawing", ok: false, "not on screen"); continue }
            await pause(0.5)
            note("Click \(name) in the drawing", ok: f.focus == id && branches().previews.count == ids.count && drawn(leaf).count == leaf.count,
                 "\(f.focus == id ? "lit, named with its address" : "not lit"); \(drawn(leaf).count) of \(leaf.count) beside it still drawn",
                 picture: k == 0 ? await picture("\(tag) sibling", window) : nil)
        }

        // All the way out, with the way back.
        guard await click("crumb:0", window) else { note("Back to all of them", ok: false, "no way back on screen"); return }
        await pause(0.7)
        let top = groups(everyone).sorted { ($0.items.count, $1.title) > ($1.items.count, $0.title) }
        let topShown = frames.keys.filter { $0.hasPrefix("group:") }
        note("Back to all of them", ok: Set(topShown) == Set(top.map { "group:" + $0.id }) && frames["back"] == nil && frames["graph"] != nil,
             "\(topShown.count) slabs with their counts, joined to the middle: " + top.map { "\($0.title) \($0.items.count)" }.joined(separator: ", "),
             picture: await picture("\(tag) all, in groups", window))

        // Every group opened, and back, until every location has been in a drawing.
        var seen = Set<String>(), opened = 0, most = (groups: topShown.count, slabs: 0), outside = 0, lost: [String] = []
        var pictured = Set<Int>()
        func visit(_ depth: Int, _ trail: [String]) async {
            let here = frames.keys.filter { $0.hasPrefix("group:") }.sorted()
            if here.isEmpty {
                let picks = frames.keys.filter { $0.hasPrefix("pick:") }.map { String($0.dropFirst(5)) }
                seen.formUnion(picks)
                most.slabs = max(most.slabs, picks.count)
                if !drawn(picks).inside { outside += 1 }
                return
            }
            most.groups = max(most.groups, here.count)
            for g in here {
                guard await click(g, window) else { lost.append(g); continue }
                await pause(0.5)
                opened += 1
                if !pictured.contains(depth) {
                    pictured.insert(depth)
                    _ = await picture("\(tag) opened " + (trail + [String(g.dropFirst(6))]).joined(separator: " › ").replacingOccurrences(of: ":", with: " "), window)
                }
                await visit(depth + 1, trail + [String(g.dropFirst(6))])
                guard await click("back", window) else { lost.append("back from " + g); return }
                await pause(0.5)
            }
        }
        await visit(1, [])
        let want = Set(ids + [lit])
        let missing = want.subtracting(seen)
        note("Every group opened, and every location reached", ok: missing.isEmpty && lost.isEmpty && outside == 0 && most.groups <= 24 && most.slabs <= 30,
             "\(opened) groups opened and closed again with Back; \(seen.intersection(want).count) of \(want.count) locations seen in a drawing"
             + (missing.isEmpty ? "" : ", \(missing.count) never seen") + (lost.isEmpty ? "" : ", \(lost.count) clicks with nothing there")
             + "; at most \(most.groups) slabs at once among the groups and \(most.slabs) among the locations" + (outside == 0 ? "" : "; \(outside) drawings with some outside"))

        // The single gym and back again: the groups go and come back.
        guard await click("other:\(single)", window) else { note("Click \(single) above the drawing", ok: false, "not on screen"); return }
        let switched = Date()
        let alone = await until(20) { () -> Bool? in
            f.anchor?.website == "harborclimbing.com" && !f.isWorking && branches().previews.isEmpty ? true : nil
        } ?? false
        await pause(0.8)
        note("Click \(single) above the drawing", ok: alone && frames["back"] == nil && frames["other:\(saved)"] != nil,
             alone ? "its business shown alone after \(secs(switched))s, with no groups; \(saved) now in the row above" : "the group still drawn",
             picture: await picture("\(tag) back to the single gym", window))
        guard await click("other:\(saved)", window) else { note("Click \(saved) above the drawing", ok: false, "not on screen"); return }
        let again = Date()
        _ = await until(60) { f.anchor?.website == site && !f.isWorking && branches().previews.count == n - 1 ? true : nil }
        await pause(1.5)
        note("Click \(saved) above the drawing", ok: branches().previews.count == n - 1 && frames["back"] != nil && drawn(leaf).count == leaf.count,
             "\(branches().previews.count) found again after \(secs(again))s, opened again to the one clicked with its \(drawn(leaf).count) beside it",
             picture: await picture("\(tag) group again", window))
    }

    #endif

    // MARK: Clicking and pictures

    /// A press and release where the thing is drawn, through the app's own event queue.
    /// Types a name in the search box and clicks the place whose address has `want`. Returns its name in the list.
    private static func searchClick(_ text: String, row want: String, window: NSWindow, model: AppModel, picture name: String) async -> String? {
        let before = model.finderSetup?.locations.count ?? 0
        var typing = false
        for _ in 0..<3 where !typing {
            guard await click("search", window) else { break }
            typing = await until(2, { window.firstResponder as? NSTextView }) != nil
        }
        guard typing else { note("Click the search box", ok: false, "it did not take the cursor", picture: await picture(name + " no cursor", window)); return nil }
        // Whatever an earlier step left in the box goes first, as an owner would clear it.
        func clear() {
            guard let tv = window.firstResponder as? NSTextView, !tv.string.isEmpty else { return }
            tv.selectAll(nil)
            tv.deleteBackward(nil)
        }
        clear()
        await pause(0.2)
        for ch in text {
            (window.firstResponder as? NSTextView)?.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0))
            await pause(0.03)
        }
        let typedAt = Date()
        guard let row = await until(6, { frames.keys.sorted().first { $0.hasPrefix("place:") && $0.lowercased().contains(want.lowercased()) } }) else {
            note("Type “\(text)”", ok: false, "no place with “\(want)” in the list", picture: await picture(name + " typed", window))
            clear()
            return nil
        }
        let place = String(row.dropFirst(6)).replacingOccurrences(of: "|", with: ", ")
        note("Type “\(text)”", ok: true, "the list shows \(place) after \(secs(typedAt))s", picture: await picture(name + " typed", window))
        guard await click(row, window) else { note("Click \(place)", ok: false, "gone before the click"); return nil }
        let clicked = Date()
        guard let saved = await until(5, { () -> String? in
            guard let s = model.finderSetup, s.locations.count > before else { return nil }
            return s.locations.last
        }) else { note("Click \(place)", ok: false, "not added to the list"); return nil }
        note("Click \(place)", ok: model.locationFinder.focus == LocationFinder.listKey(saved),
             "in the list as “\(saved)” and lit at once (\(secs(clicked))s); nothing else added")
        return saved
    }

    static func click(_ name: String, _ window: NSWindow) async -> Bool {
        let tall = window.contentView?.bounds.height ?? window.frame.height
        // The pointer comes to it first, as a mouse does, and rests a moment: what shows under the pointer shows.
        // If that moved it, the pointer follows.
        var at = NSPoint.zero
        for _ in 0..<3 {
            guard let r = frames[name] else { return false }
            let now = NSPoint(x: r.midX, y: tall - r.midY)
            if abs(now.x - at.x) < 2, abs(now.y - at.y) < 2 { break }
            at = now
            if let e = NSEvent.mouseEvent(with: .mouseMoved, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) {
                NSApp.postEvent(e, atStart: false)
                await pause(0.3)
            }
        }
        // A press and its release carry the same number, as the mouse's do.
        sent += 1
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let e = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: sent, clickCount: 1,
                                             pressure: type == .leftMouseDown ? 1 : 0) else { return false }
            NSApp.postEvent(e, atStart: false)
            await pause(0.08)
        }
        await pause(0.25)
        return true
    }

    static func picture(_ name: String, _ window: NSWindow) async -> String? {
        await pause(0.5)
        window.contentView?.displayIfNeeded()
        CATransaction.flush()
        await pause(0.1)
        guard let png = window.contentView.flatMap(fromView) else { return nil }
        shots += 1
        let file = String(format: "%02d ", shots) + name.replacingOccurrences(of: "/", with: "-") + ".png"
        try? png.write(to: folder.appendingPathComponent(file))
        return file
    }

    /// The window as drawn, from its own views: it is off every screen.
    private static func fromView(_ view: NSView) -> Data? {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    static func note(_ step: String, ok: Bool, _ detail: String = "", picture: String? = nil) {
        let s = Step(step: step, seconds: (Date().timeIntervalSince(began) * 10).rounded() / 10, ok: ok, detail: detail, picture: picture)
        steps.append(s)
        print("\(ok ? "ok  " : "FAIL") \(step): \(detail)\(picture.map { "  [\($0)]" } ?? "")")
    }

    /// "Club Fitness|Gravois|Fenton MO": the name typed, a word of the place to click, and the town typed after the
    /// name if the place isn't in the list.
    private static func parts(_ s: String) -> (brand: String, row: String, town: String) {
        let p = s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        return (p[0], p.count > 1 ? p[1] : "", p.count > 2 ? p[2] : "")
    }

    static func secs(_ since: Date) -> Double { (Date().timeIntervalSince(since) * 10).rounded() / 10 }

    static func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    /// Asks every tenth of a second until there is an answer, or the time is up.
    static func until<T>(_ seconds: Double, _ ask: () -> T?) async -> T? {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let v = ask() { return v }
            await pause(0.1)
        }
        return ask()
    }
}

// MARK: - Clicks on made-up businesses

extension UIClickTest {
    /// What the drawing and the finder show for a business, against what it really has.
    struct Judged {
        var right = 0, of = 0
        var wrong: [String] = []
        /// In the owner's list and offered again as found, not added: one gym drawn twice.
        var twice: [String] = []
        var reach = Reach.looking
        var slabs = 0, groups = 0, previews = 0
        var top = true
        var line: String {
            let r: String
            switch reach {
            case .looking: r = "still looking"
            case .single(let c): r = c ? "only this one, confirmed" : "only this one so far, partial"
            case .group(let n, let c): r = "\(n) in all, \(c ? "confirmed" : "partial")"
            }
            return "\(right) of its \(of) shown, \(wrong.count) not its own\(wrong.isEmpty ? "" : " (" + wrong.prefix(3).joined(separator: "; ") + ")")"
                + (twice.isEmpty ? "" : ", \(twice.count) drawn twice (" + twice.prefix(3).joined(separator: "; ") + ")") + "; \(r); "
                + "drawing: \(slabs) slabs, \(groups) groups, \(previews) not in the list" + (top ? "" : ", opened into a group")
        }
    }

    private static func judge(_ b: FinderWorld.Business, _ f: LocationFinder, _ setup: GymSetup?) -> Judged {
        var j = Judged()
        let shown = f.found.filter { $0.status == .open } + (f.anchor.map { [$0] } ?? [])
        j.of = b.sites.count
        j.right = b.sites.filter { FoundSites.isAmong($0, shown) }.count
        j.wrong = shown.filter { !FoundSites.isAmong($0, b.sites) }.map { "\($0.name), \($0.city) \($0.region)" }
        j.reach = f.reach
        j.slabs = frames.keys.filter { $0.hasPrefix("pick:") }.count
        j.groups = frames.keys.filter { $0.hasPrefix("group:") }.count
        // What the drawing offers to add, beside the owner's list, by the same rules as the drawing.
        let offered = setup.map { Branches(setup: $0, finder: f).previewSites } ?? []
        j.previews = offered.count
        let saved = (setup?.locations ?? []).compactMap { setup?.places?[$0]?.address }
        j.twice = b.sites.filter { t in
            saved.contains { $0.contains(t.street) && $0.contains(t.city) } && offered.contains { FoundSites.isAmong($0, [t]) }
        }.map { "\($0.street), \($0.city)" }
        j.top = frames["back"] == nil
        return j
    }

    /// Whether what is shown is right: nothing of another business, every one of its own when it says it's sure,
    /// one alone said only for a gym that is alone.
    private static func fair(_ j: Judged, _ b: FinderWorld.Business, mood: FinderWorld.Mood) -> Bool {
        guard j.wrong.isEmpty, j.twice.isEmpty else { return false }
        switch j.reach {
        case .looking: return false
        // With everything answering (calm), a gym alone is said to be sure, and a group is never shown as one.
        case .single(let confirmed):
            if b.sites.count == 1 { return confirmed || mood != .calm }
            return !confirmed && mood != .calm
        case .group(_, let confirmed):
            if b.sites.count == 1 { return false }
            if confirmed || mood == .calm { return j.right == j.of }
            return j.right >= 2
        }
    }

    /// Types for one branch, clicks it in Apple Maps' list, and watches its business come in.
    static func clickBranch(_ b: FinderWorld.Business, _ target: FoundSite, label: String, window: NSWindow, model: AppModel,
                                    wait: Double, settle: Bool = true) async -> String? {
        let f = model.locationFinder
        let world = FinderWorld.current!
        guard let saved = await searchClick(world.typing(for: target), row: target.street, window: window, model: model, picture: label) else { return nil }
        let clicked = Date()
        let lit = f.focus == LocationFinder.listKey(saved)
        let working = f.isWorking || f.stage == .finished
        note("\(label): lit with its search under way", ok: lit && working,
             "“\(saved)” lit \(lit ? "at once" : "late"); the finder \(f.stage == .resolving ? "is looking it up" : f.isWorking ? "is searching" : "has its business already")")
        guard settle else { return saved }
        var firstOther: Double? = nil
        let end = Date().addingTimeInterval(wait)
        while Date() < end {
            if firstOther == nil, f.found.contains(where: { s in s.status == .open && !(f.anchor.map { a in FoundSites.isAmong(s, [a]) } ?? false) }) {
                firstOther = secs(clicked)
            }
            if !f.isWorking { break }
            await pause(0.1)
        }
        let done = secs(clicked)
        let j = judge(b, f, model.finderSetup)
        note("\(label): \(b.kind.rawValue) “\(b.name)”, \(target.name) in \(target.city) \(target.region)", ok: fair(j, b, mood: world.mood) && !f.isWorking,
             j.line + "; first other after \(firstOther.map { "\($0)s" } ?? "—"), done after \(done)s" + (f.missing.map { "; missing: " + $0 } ?? ""),
             picture: await picture(label + " done", window))
        return saved
    }

    static func networkCases(window: NSWindow, model: AppModel, wait: Double) async {
        let f = model.locationFinder
        guard let world = FinderWorld.current else { return }
        note("Made-up businesses, seed \(world.seed), \(world.mood.rawValue)", ok: true, world.summary)
        // Whatever the gym's own name started, finished first.
        _ = await until(30) { f.isWorking ? nil : true }
        var shown: [(b: FinderWorld.Business, saved: String, target: FoundSite)] = []
        // 1. A branch of each, clicked in Apple Maps' list as the owner types: any branch, by the seed.
        for kind in [FinderWorld.Kind.chain, .single, .regional, .bare, .lookalike, .moved, .small, .blocked] {
            guard let b = world.business(kind) else { continue }
            let t = world.target(b)
            if let saved = await clickBranch(b, t, label: "\(shown.count + 1) \(kind.rawValue)", window: window, model: model, wait: wait) {
                shown.append((b, saved, t))
            }
        }
        // A name two saved places share is given each one's street: the list's name now, by its address.
        func savedName(_ t: FoundSite) -> String? {
            model.finderSetup?.locations.first { model.finderSetup?.places?[$0]?.address.contains(t.street) == true }
        }
        shown = shown.map { ($0.b, savedName($0.target) ?? $0.saved, $0.target) }
        // 2. The chain again, from the list: back at once, nothing searched again.
        if let first = shown.first {
            let before = f.found.count
            let on = await click("saved:\(first.saved)", window)
            if !on { note("Click “\(first.saved)” in the list", ok: false, "not on screen") }
            let t0 = Date()
            let back = await until(3) { f.anchor.map { FoundSites.isAmong($0, first.b.sites) } == true && f.focus == LocationFinder.listKey(first.saved) ? true : nil }
            let at = secs(t0)
            _ = await until(wait) { f.isWorking ? nil : true }
            let j = judge(first.b, f, model.finderSetup)
            if on { note("Click “\(first.saved)” in the list (seen before)", ok: back != nil && at <= 0.5 && fair(j, first.b, mood: world.mood),
                 "its business back after \(at)s, from \(before) shown before; " + j.line, picture: await picture("back from the list", window)) }
        }
        // 3. Another from the drawing's own row of the list's other locations.
        if shown.count > 2 {
            let other = shown[2]
            let key = "other:\(other.saved)"
            if frames[key] != nil, await click(key, window) {
                let t0 = Date()
                let back = await until(3) { f.anchor.map { FoundSites.isAmong($0, other.b.sites) } == true ? true : nil }
                let at = secs(t0)
                _ = await until(wait) { f.isWorking ? nil : true }
                let j = judge(other.b, f, model.finderSetup)
                note("Click “\(other.saved)” in the drawing", ok: back != nil && fair(j, other.b, mood: world.mood),
                     "its business shown after \(at)s; " + j.line, picture: await picture("from the drawing", window))
            } else {
                note("Click “\(other.saved)” in the drawing", ok: false, "not in the drawing’s row of other locations")
            }
        }
        // 4. Another branch of the business shown, from Apple Maps' list: lit, nothing searched again.
        if let b = world.business(.regional), let cur = f.anchor, FoundSites.isAmong(cur, b.sites) || shown.contains(where: { $0.b.kind == .regional }) {
            _ = await clickBranch(b, world.target(b, avoiding: shown.map(\.target)), label: "\(shown.count + 1) regional, another branch", window: window, model: model, wait: wait)
        }
        // 5. Two quick clicks: the second business only, nothing of the first left.
        if let a = world.business(.rapidA), let b = world.business(.rapidB) {
            _ = await clickBranch(a, world.target(a), label: "quick A", window: window, model: model, wait: wait, settle: false)
            if let saved = await clickBranch(b, world.target(b), label: "quick B", window: window, model: model, wait: wait) {
                let leftovers = f.found.filter { s in a.sites.contains { FoundSites.sameSite($0, s) } }.count
                note("Two quick clicks", ok: leftovers == 0 && f.focus == LocationFinder.listKey(saved),
                     "\(leftovers) of the first business’s left in the drawing; “\(saved)” lit")
            }
        }
        let out = Outside.attempts
        note("Never online", ok: Outside.isShut && out.isEmpty && PlaceSearch.asked == 0,
             "\(out.count) questions tried to leave" + (out.isEmpty ? "" : " (" + out.prefix(8).map(\.description).joined(separator: "; ") + ")")
             + "; Apple Maps lists opened: \(PlaceSearch.asked); made-up searches \(world.searches) (\(world.refused) refused), pages \(world.fetches), listings \(world.listingsAsked)")
    }
}
