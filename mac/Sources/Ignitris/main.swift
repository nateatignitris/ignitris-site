import SwiftUI
import AppKit
import IgnitrisCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set once the window is up. Files opened before then wait here.
    var model: AppModel? { didSet { takeFiles() } }
    private var opened: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // Starts looking for new versions, when this build has an update feed.
        _ = Updates.shared
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Emails still on their way are not dropped without a word.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let desk = model?.gymDesk, desk.sendingCount > 0 else { return .terminateNow }
        // The app goes on working behind the question, so whatever is on its way waits for the answer.
        desk.pause()
        let n = desk.sendingCount, ask = NSAlert()
        ask.messageText = n == 1 ? "One email hasn’t gone yet." : "\(n) emails haven’t gone yet."
        ask.informativeText = "Send them before Ignitris closes, or leave them for next time."
        ask.addButton(withTitle: n == 1 ? "Send It, Then Quit" : "Send Them, Then Quit")
        ask.addButton(withTitle: "Quit Without Sending")
        guard ask.runModal() == .alertFirstButtonReturn else {
            guard desk.midway else { return .terminateNow }
            // One is with Mail already: closing now would lose the note that it went, and it would go again.
            Task { @MainActor in sender.reply(toApplicationShouldTerminate: await desk.settle()) }
            return .terminateLater
        }
        Task { @MainActor in
            await desk.sendRest()
            // If one didn't go, stay open and say so.
            sender.reply(toApplicationShouldTerminate: desk.stuck == nil)
        }
        return .terminateLater
    }

    /// A member list opened with Ignitris from Finder, or dropped on its Dock icon.
    func application(_ application: NSApplication, open urls: [URL]) {
        opened += urls
        takeFiles()
    }

    private func takeFiles() {
        guard let model, !opened.isEmpty else { return }
        let urls = opened
        opened = []
        model.openFromFinder(urls)
    }
}

struct IgnitrisApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Ignitris", id: "main") {
            RootView()
                .environment(model)
                .environment(\.textScale, model.textSize.scale)
                .frame(minWidth: 1080, minHeight: 700)
                .tint(Theme.signal)
                .buttonStyle(.secondaryAction)
                .preferredColorScheme(model.onPaper ? .light : model.appearance.scheme)
                .background(Paper.ground)
                .task {
                    // Zinc, dark or light: the person's choice, or the Mac's.
                    NSApp.appearance = model.appearance.nsAppearance
                    delegate.model = model
                    if case .loading = model.phase { model.load() }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 880)
        // The window is sized by the person, never by its content: a long table must scroll, not stretch the window.
        .windowResizability(.contentMinSize)
        .commands { IgnitrisCommands(model: model) }

        Settings {
            DeskSettings()
                .environment(model)
                .environment(\.textScale, model.textSize.scale)
                .tint(Paper.blue)
                .preferredColorScheme(.light)
        }
    }
}

struct IgnitrisCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            if Updates.shared.isOn {
                Button("Check for Updates…") { Updates.shared.check() }
            }
        }
        CommandGroup(replacing: .newItem) {
            Button(model.gymDesk == nil ? "Choose Your Member List…" : "Add a New Member List…") { model.chooseLists() }
                .keyboardShortcut("o").disabled(shut || model.intake.step != .start)
            if model.practiceDesk != nil {
                Button("Exit the Demo") { model.leavePractice() }.disabled(shut)
            } else {
                Button("Try the Demo") { model.openPractice() }.disabled(shut || model.intake.step != .start)
            }
            Divider()
            Button("Find Locations…") { model.openFinder() }
                .keyboardShortcut("f", modifiers: [.command, .shift]).disabled(!model.canOpenFinder)
            Divider()
            Button("Lock Ignitris") { model.lock() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(model.store == nil || model.locked || model.setup != nil || model.gymDesk == nil || model.practiceDesk != nil)
        }
        CommandGroup(replacing: .printItem) { }
        CommandGroup(after: .importExport) {
            Button("Export Outreach Log…") { model.exportSent() }
                .keyboardShortcut("e").disabled(desk == nil || desk?.book.touches.isEmpty ?? true)
            Button("Show Backups in Finder") {
                try? FileManager.default.createDirectory(at: AppModel.backupsDirectory, withIntermediateDirectories: true)
                NSWorkspace.shared.open(AppModel.backupsDirectory)
            }
        }
        CommandGroup(after: .toolbar) {
            Divider()
            Button("Bigger Text") { model.biggerText() }.keyboardShortcut("+", modifiers: .command)
            Button("Smaller Text") { model.smallerText() }.keyboardShortcut("-", modifiers: .command)
            Button("Standard Text Size") { model.textSize = .standard }.keyboardShortcut("0", modifiers: .command)
            Divider()
        }
        CommandMenu("Go") {
            ForEach(Array(GymDesk.Page.allCases.enumerated()), id: \.element) { i, p in
                Button(p.title) { desk?.go(p) }
                    .keyboardShortcut(KeyEquivalent(Character(String(i + 1))), modifiers: .command)
                    .disabled(desk == nil || desk?.ask != nil)
            }
            Divider()
            Button("Next Person") { desk?.step(1) }.keyboardShortcut(.downArrow, modifiers: [.command, .option])
                .disabled(desk?.page != .write || desk?.ask != nil)
            Button("Previous Person") { desk?.step(-1) }.keyboardShortcut(.upArrow, modifiers: [.command, .option])
                .disabled(desk?.page != .write || desk?.ask != nil)
            Divider()
            Button("Gym Settings…") { desk?.ask = .details }.keyboardShortcut("d")
                .disabled(desk == nil || desk?.practice == true || desk?.ask != nil)
        }
    }

    /// The gym on screen, once someone is in.
    private var desk: GymDesk? { model.setup != nil || model.finderOpen || model.intake.step != .start || (model.locked && model.practiceDesk == nil) ? nil : model.desk }
    private var shut: Bool { model.store == nil || model.locked || model.setup != nil || model.finderOpen }
}

// Register the bundled fonts before any GUI, PDF export or debug snapshot creates text.
Typeface.register()

// `Ignitris --export-report <file.pdf>` writes the report and quits without opening a window, for scripts and
// checks. Under the sandbox the file has to be inside the app's container (its tmp folder works).
if let i = CommandLine.arguments.firstIndex(of: "--export-report") {
    let args = CommandLine.arguments
    let out = i + 1 < args.count ? URL(fileURLWithPath: args[i + 1])
                                 : FileManager.default.temporaryDirectory.appendingPathComponent("Ignitris report.pdf")
    let model = AppModel()
    model.load(sampleIfEmpty: true)
    guard let pdf = Exporter.reportPDF(model) else {
        FileHandle.standardError.write(Data("Couldn’t open the workspace: \(model.phase)\n".utf8))
        exit(1)
    }
    do { try pdf.write(to: out); print(out.path); exit(0) }
    catch { FileHandle.standardError.write(Data("Couldn’t write \(out.path): \(error)\n".utf8)); exit(1) }
}

#if DEBUG
// `Ignitris --places-check "planet fitness"` runs the place search of setup against Apple Maps and prints how fast
// each answer came (development builds only; see PlaceSearch.swift). It opens no window and no data.
if let text = ScreenShots.argument("--places-check") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
        await PlaceSearch.check(text, gym: ScreenShots.argument("--gym"))
        exit(0)
    }
    app.run()
}
#endif

#if DEBUG
// `Ignitris --find-locations "Life Time"` runs the location finder of setup against the real websites and Apple Maps
// and prints what it found and how far each source got; `--website x.com` names the website, `--choose x.com`
// answers the question of which business it is, `--json <file>` writes every location found, and `--stop-after N`
// stops after N seconds and then resumes, as the Stop and Resume buttons do (development builds only; see
// LocationFinder.swift). It opens no window and no data.
if let text = ScreenShots.argument("--find-locations") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
        // `--near IL` or `--near 41.9,-87.6`: where the owner is. `--maps-pace 90`: Apple Maps searches a minute
        // (above Apple's limit, to meet real throttling). `--maps-throttle-every 3`: act as if Apple said too many
        // on every third search.
        if let n = ScreenShots.argument("--maps-pace").flatMap(Int.init) { await MapsPacer.shared.setPace(n) }
        LocationFinder.debugThrottleEvery = ScreenShots.argument("--maps-throttle-every").flatMap(Int.init) ?? 0
        await LocationFinder.check(text, website: ScreenShots.argument("--website"), choose: ScreenShots.argument("--choose"),
                                   json: ScreenShots.argument("--json"), stopAfter: ScreenShots.argument("--stop-after").flatMap(Double.init),
                                   near: ScreenShots.argument("--near"))
        exit(0)
    }
    app.run()
}
#endif

#if DEBUG
// `Ignitris --click-test "Name" --expect addresses.json --json out.json`: type a gym's name, click one of its real
// locations, and see what the drawing shows (see ClickTest.swift). It opens no window and no data.
if let text = ScreenShots.argument("--click-test") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
        await ClickTest.run(text, expect: ScreenShots.argument("--expect"), json: ScreenShots.argument("--json"),
                            timeout: ScreenShots.argument("--timeout").flatMap(Double.init) ?? 900)
        exit(0)
    }
    app.run()
}
#endif

// `Ignitris --preview-data clicktest --ui-click-test "Name|street"`: the real screens on practice data, clicked as a
// person clicks them (see UIClickTest.swift). In the release build too, so the app as packaged can be checked; never
// without `--preview-data`, so never on real data. Its window is off every screen and the app never takes the front.
if UIClickTest.on {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in UIClickTest.start() }
    app.run()
}

#if DEBUG
// `Ignitris --snapshot <folder>` draws every screen into PNGs and quits (development builds only; see Snapshot.swift).
if let folder = ScreenShots.argument("--snapshot") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
        await ScreenShots.run(into: URL(fileURLWithPath: folder))
        try? FileManager.default.removeItem(at: AppModel.dataDirectory)
        exit(0)
    }
    app.run()
}
#endif

IgnitrisApp.main()
