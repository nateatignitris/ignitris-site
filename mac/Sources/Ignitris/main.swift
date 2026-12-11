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
                .preferredColorScheme(model.appearance.scheme)
                .background(Theme.page)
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
            SettingsView()
                .environment(model)
                .environment(\.textScale, model.textSize.scale)
                .tint(Theme.signal)
                .preferredColorScheme(model.appearance.scheme)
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
            Button(model.draftExists ? "Continue Setting Up Your Gym…" : "Set Up a Gym…") { model.startSetup() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(model.setup != nil || model.store == nil || model.locked)
            if model.workspace != nil && !model.isSample {
                Button("Open the Sample Gym") { model.openSample() }.disabled(model.setup != nil || model.locked)
            } else if let live = model.newestLive {
                Button("Back to \(live.name)") { model.switchTo(live) }.disabled(model.setup != nil || model.locked)
            }
            Divider()
            Button("Lock Ignitris") { model.lock() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(model.setup != nil || model.locked || model.workspace == nil)
        }
        CommandGroup(replacing: .printItem) {
            Button("Print Report…") { Exporter.printReport(model) }
                .keyboardShortcut("p")
                .disabled(!model.canReport || model.setup != nil || model.locked)
        }
        CommandGroup(after: .importExport) {
            Button("Export Report as PDF…") { Exporter.saveReportPDF(model) }
                .keyboardShortcut("e")
                .disabled(!model.canReport || model.setup != nil || model.locked)
            Button("Export Approvals as CSV…") { Exporter.saveActionsCSV(model, filter: nil) }
                .disabled(model.workspace == nil || !model.showsResults || model.setup != nil || model.locked)
            Button("Export Audit Trail…") { Exporter.saveLedger(model) }
                .disabled(model.workspace == nil || model.locked)
            Divider()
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
            Picker("Appearance", selection: Binding(get: { model.appearance }, set: { model.appearance = $0 })) {
                ForEach(Appearance.allCases) { Text($0.label).tag($0) }
            }
            Divider()
        }
        CommandMenu("Go") {
            Button("Search…") { withAnimation(model.searching ? SpotlightOverlay.close : SpotlightOverlay.open) { model.searching.toggle() } }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(!model.showsResults || model.workspace == nil || model.setup != nil || model.locked)
            Divider()
            if model.showsResults || model.workspace == nil {
                ForEach(Screen.allCases) { s in
                    Button(s.title) { model.go(s) }.keyboardShortcut(s.key, modifiers: .command)
                        .disabled(!model.showsResults || model.workspace == nil || model.setup != nil || model.locked)
                }
            } else {
                // A gym's own pages, in the order of its sidebar.
                ForEach(Array(LiveScreen.allCases.enumerated()), id: \.element) { i, s in
                    Button(s.title) { model.liveScreen = s }
                        .keyboardShortcut(KeyEquivalent(Character(String(i + 1))), modifiers: .command)
                        .disabled(model.setup != nil || model.locked)
                }
            }
        }
    }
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
