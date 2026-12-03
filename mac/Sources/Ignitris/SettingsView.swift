import SwiftUI
import IgnitrisCore
import IgnitrisStore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmReset = false
    @AppStorage("signInOnOpen") private var signInOnOpen = true

    /// The person's own gyms, newest last, and the newest sample.
    private var workspaceChoices: [WorkspaceRecord] {
        let all = model.allWorkspaces
        return all.filter { !$0.isSample } + (all.last(where: \.isSample).map { [$0] } ?? [])
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Picker("Text size", selection: $model.textSize) {
                    ForEach(TextSize.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("You can also use ⌘+ and ⌘− anywhere in Ignitris.").textStyle(.small).foregroundStyle(Theme.muted)
            } header: { Text("Display").textStyle(.heading) }

            Section {
                Toggle("Ask for Touch ID or your Mac password when Ignitris opens", isOn: $signInOnOpen)
                Text("So someone else at the front desk can’t open your members’ details. Lock Ignitris any time with ⇧⌘L.")
                    .textStyle(.small).foregroundStyle(Theme.muted)
            } header: { Text("Signing in").textStyle(.heading) }

            Section {
                if workspaceChoices.count > 1 {
                    Picker("Open", selection: Binding(get: { model.record?.id ?? "" },
                                                      set: { id in if let r = workspaceChoices.first(where: { $0.id == id }) { model.switchTo(r) } })) {
                        ForEach(workspaceChoices) { r in Text(r.isSample ? "Sample gym" : r.name).tag(r.id) }
                    }
                }
                LabeledContent("Business") { Text(model.workspace?.meta.workspace ?? "—").textStyle(.body) }
                LabeledContent("Kind of business") { Text(model.vertical.name).textStyle(.body) }
                LabeledContent("Changes recorded as") { Text(model.actor).textStyle(.body) }
                if model.isSample {
                    LabeledContent("Sample workspace") {
                        Button("Start Over…") { confirmReset = true }
                    }
                }
                LabeledContent("Your own gym") {
                    Button(model.draftExists ? "Continue Setup…" : "Set Up a Gym…") { model.startSetup() }
                        .disabled(model.setup != nil)
                }
            } header: { Text("Workspace").textStyle(.heading) }
            .disabled(model.locked)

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
        .confirmationDialog("Start the sample workspace over?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Start Over") { model.resetSample() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Approvals and changes you made to the sample are set aside and it goes back to its first day. Nothing is deleted.")
        }
    }
}
