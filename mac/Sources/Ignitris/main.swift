import SwiftUI
import AppKit
import IgnitrisCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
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
                .tint(Theme.accent)
                .task {
                    Appearance.apply(UserDefaults.standard.string(forKey: "appearance") ?? "system")
                    if case .loading = model.phase { model.load() }
                }
        }
        .defaultSize(width: 1360, height: 880)
        // The window is sized by the person, never by its content: a long table must scroll, not stretch the window.
        .windowResizability(.contentMinSize)
        .commands { IgnitrisCommands(model: model) }

        Settings {
            SettingsView()
                .environment(model)
                .environment(\.textScale, model.textSize.scale)
                .tint(Theme.accent)
        }
    }
}

struct IgnitrisCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .printItem) {
            Button("Print Report…") { Exporter.printReport(model) }
                .keyboardShortcut("p")
                .disabled(model.workspace == nil)
        }
        CommandGroup(after: .importExport) {
            Button("Export Report as PDF…") { Exporter.saveReportPDF(model) }
                .keyboardShortcut("e")
                .disabled(model.workspace == nil)
            Button("Export Approvals as CSV…") { Exporter.saveActionsCSV(model, filter: nil) }
                .disabled(model.workspace == nil)
            Button("Export Audit Trail…") { Exporter.saveLedger(model) }
                .disabled(model.workspace == nil)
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
        }
        CommandMenu("Go") {
            ForEach(Screen.allCases) { s in
                Button(s.title) { model.go(s) }.keyboardShortcut(s.key, modifiers: .command)
            }
        }
    }
}

// `Ignitris --export-report <file.pdf>` writes the report and quits without opening a window, for scripts and
// checks. Under the sandbox the file has to be inside the app's container (its tmp folder works).
if let i = CommandLine.arguments.firstIndex(of: "--export-report") {
    let args = CommandLine.arguments
    let out = i + 1 < args.count ? URL(fileURLWithPath: args[i + 1])
                                 : FileManager.default.temporaryDirectory.appendingPathComponent("Ignitris report.pdf")
    let model = AppModel()
    model.load()
    guard let pdf = Exporter.reportPDF(model) else {
        FileHandle.standardError.write(Data("Couldn’t open the workspace: \(model.phase)\n".utf8))
        exit(1)
    }
    do { try pdf.write(to: out); print(out.path); exit(0) }
    catch { FileHandle.standardError.write(Data("Couldn’t write \(out.path): \(error)\n".utf8)); exit(1) }
}

IgnitrisApp.main()
