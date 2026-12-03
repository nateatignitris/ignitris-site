import SwiftUI
import IgnitrisCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("appearance") private var appearance = "system"
    @State private var confirmReset = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Picker("Text size", selection: $model.textSize) {
                    ForEach(TextSize.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("You can also use ⌘+ and ⌘− anywhere in Ignitris.").textStyle(.small).foregroundStyle(Theme.muted)
                Picker("Appearance", selection: $appearance) {
                    Text("Match the Mac").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
            } header: { Text("Display").textStyle(.heading) }

            Section {
                LabeledContent("Business") { Text(model.workspace?.meta.workspace ?? "—").textStyle(.body) }
                LabeledContent("Kind of business") { Text(model.vertical.name).textStyle(.body) }
                LabeledContent("Changes recorded as") { Text(model.actor).textStyle(.body) }
                if model.isSample {
                    LabeledContent("Sample workspace") {
                        Button("Start Over…") { confirmReset = true }
                    }
                }
            } header: { Text("Workspace").textStyle(.heading) }

            Section {
                LabeledContent("Stored on this Mac") {
                    Button("Show in Finder") { NSWorkspace.shared.open(AppModel.dataDirectory) }
                }
                LabeledContent("Daily backups") {
                    Button("Show in Finder") {
                        try? FileManager.default.createDirectory(at: AppModel.backupsDirectory, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(AppModel.backupsDirectory)
                    }
                }
                if let l = model.ledger {
                    LabeledContent("Audit trail") {
                        Text(l.isIntact ? "Intact, \(Format.plural(l.entries, "change", "changes"))" : "Broken at entry \(l.brokenAt ?? 0)")
                            .foregroundStyle(l.isIntact ? Theme.positive : Theme.negative)
                    }
                }
            } header: { Text("Your data").textStyle(.heading) }
        }
        .formStyle(.grouped)
        .controlSize(.large)
        .frame(width: 560)
        .padding(.vertical, 8)
        .onChange(of: appearance, initial: true) { _, v in Appearance.apply(v) }
        .confirmationDialog("Start the sample workspace over?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Start Over") { model.resetSample() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Approvals and changes you made to the sample are set aside and it goes back to its first day. Nothing is deleted.")
        }
    }
}

enum Appearance {
    @MainActor static func apply(_ v: String) {
        switch v {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }
}
