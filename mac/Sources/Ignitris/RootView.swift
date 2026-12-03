import SwiftUI
import IgnitrisCore
import IgnitrisStore

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.phase {
        case .loading:
            ProgressView("Opening Ignitris…").textStyle(.body).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            FailureView(message: message)
        case .ready:
            if let ws = model.workspace { MainView(ws: ws) }
        }
    }
}

/// Shown when the data can't be opened. Nothing is deleted; backups are one click away.
struct FailureView: View {
    @Environment(AppModel.self) private var model
    let message: String
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 34)).foregroundStyle(Theme.caution)
            Text("Ignitris couldn’t open your data").textStyle(.pageTitle)
            Text("Nothing has been changed or deleted. Your data is kept in one file, and Ignitris keeps a backup copy every day.")
                .textStyle(.body).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            Text(message).textStyle(.label).foregroundStyle(Theme.muted).textSelection(.enabled)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
            HStack(spacing: 12) {
                Button("Try Again") { model.load() }.keyboardShortcut(.defaultAction)
                Button("Show Backups in Finder") {
                    try? FileManager.default.createDirectory(at: AppModel.backupsDirectory, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(AppModel.backupsDirectory)
                }
                Button("Show Data in Finder") { NSWorkspace.shared.open(AppModel.dataDirectory) }
            }
            .controlSize(.large)
        }
        .padding(48).frame(maxWidth: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MainView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            Sidebar(ws: ws)
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } detail: {
            Group {
                switch model.screen {
                case .today: TodayView(ws: ws)
                case .programs: ProgramsView(ws: ws)
                case .people: PeopleView(ws: ws)
                case .approvals: ApprovalsView(ws: ws)
                case .data: DataView(ws: ws)
                case .report: ReportView(ws: ws)
                }
            }
            // minWidth/minHeight 0: a screen's wrapped text must never set the window's minimum size. If it does,
            // the minimum changes with the width, the window re-lays out, and macOS 26 draws the window blank.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay(alignment: .bottom) { ToastView(text: model.toast) }
        }
        .navigationTitle(ws.meta.workspace)
        .alert(item: $model.problem) { p in
            Alert(title: Text(p.title), message: Text(p.message), dismissButton: .default(Text("OK")))
        }
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        let selection = Binding<Screen?>(get: { model.screen }, set: { if let s = $0 { model.screen = s } })
        List(selection: selection) {
            Section {
                ForEach(Screen.allCases) { s in
                    Label { Text(s.title).textStyle(.body) } icon: { Image(systemName: s.icon) }
                        .padding(.vertical, 4)
                        .badge(s == .approvals ? ws.pendingApprovals : 0)
                        .tag(s)
                }
            } header: {
                Text(ws.meta.workspace).textStyle(.label)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { WorkspaceFooter(ws: ws) }
    }
}

struct WorkspaceFooter: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            if model.isSample {
                Label { Text("Sample workspace. People and businesses are fictional.").textStyle(.small) }
                    icon: { Image(systemName: "testtube.2") }
                    .foregroundStyle(Theme.muted)
            }
            Label { Text("Data as of \(Format.when(ws.asOf, now: .now))").textStyle(.small) }
                icon: { Image(systemName: "clock") }
                .foregroundStyle(Theme.muted)
            if let l = model.ledger {
                Label {
                    Text(l.isIntact ? "Audit trail intact · \(Format.plural(l.entries, "change", "changes"))" : "Audit trail broken at entry \(l.brokenAt ?? 0)")
                        .textStyle(.small)
                } icon: { Image(systemName: l.isIntact ? "checkmark.shield" : "exclamationmark.shield") }
                .foregroundStyle(l.isIntact ? Theme.positive : Theme.negative)
                .help("Every approval and setting change is recorded in a chain that can’t be edited without it showing.")
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 14)
    }
}

struct ToastView: View {
    let text: String?
    var body: some View {
        ZStack {
            if let text {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.positive)
                    Text(text.keepAmountsTogether).textStyle(.body)
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.line))
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 24)
        .animation(.easeOut(duration: 0.2), value: text)
    }
}
