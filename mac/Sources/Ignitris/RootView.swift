import SwiftUI
import IgnitrisCore
import IgnitrisStore

/// Opening → (welcome, or sign-in) → the workspace.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Namespace private var brand
    @State private var introDone = false

    var body: some View {
        @Bindable var model = model
        ZStack {
            if introDone {
                content
            } else {
                IntroView {
                    withAnimation(.spring(response: 0.95, dampingFraction: 0.88)) { introDone = true }
                }
                .transition(.opacity)
            }
        }
        .environment(\.brandSpace, brand)
        .background(Theme.page)
        .alert(item: $model.problem) { p in
            Alert(title: Text(p.title), message: Text(p.message), dismissButton: .default(Text("OK")))
        }
    }

    @ViewBuilder private var content: some View {
        if model.setup != nil {
            SetupView()
                .transition(.opacity)
        } else {
            switch model.phase {
            case .loading:
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ConsoleGround())
            case .failed(let message):
                FailureView(message: message)
            case .welcome:
                // The page's own parts fade in; its eyes are solid from the start, so the opening's eyes land on them.
                WelcomeView()
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            case .ready:
                if !model.signedIn {
                    SignInView()
                        .transition(.asymmetric(insertion: .identity, removal: .opacity.combined(with: .scale(scale: 1.06))))
                } else if let ws = model.workspace {
                    Group {
                        if model.showsResults { MainView(ws: ws) } else { LiveMainView(ws: ws) }
                    }
                    .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.97)), removal: .opacity))
                }
            }
        }
    }
}

/// Shown when the data can't be opened. Nothing is deleted; backups are one click away.
struct FailureView: View {
    @Environment(AppModel.self) private var model
    let message: String
    var body: some View {
        ZStack {
            ConsoleGround()
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    StatusDot(color: Theme.caution)
                    Text("Data not opened").eyebrow(Theme.caution)
                }
                Text("Ignitris couldn’t open your data").textStyle(.pageTitle).foregroundStyle(Theme.text)
                Text("Nothing has been changed or deleted. Your data is kept in one file, and Ignitris keeps a backup copy every day.")
                    .textStyle(.body).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                Text(message).textStyle(.data).foregroundStyle(Theme.muted).textSelection(.enabled)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))
                HStack(spacing: 10) {
                    Button("Try Again") { model.load() }.keyboardShortcut(.defaultAction).buttonStyle(.primaryAction)
                    Button("Show Backups in Finder") {
                        try? FileManager.default.createDirectory(at: AppModel.backupsDirectory, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(AppModel.backupsDirectory)
                    }
                    Button("Show Data in Finder") { NSWorkspace.shared.open(AppModel.dataDirectory) }
                }
                .controlSize(.large)
                .padding(.top, 4)
            }
            .padding(36).frame(maxWidth: 620)
            .panel(radius: 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: The frame around a workspace

/// One place in the sidebar.
struct NavItem: Identifiable {
    let id: String
    let title: String
    let icon: String
    /// Things waiting there, such as approvals. Shown as a blue badge.
    var count: Int = 0
    var shortcut: String? = nil
}

/// The frame of a workspace: a glass sidebar on the left, a status line across the top, the screen below, all
/// over one atmosphere.
struct ConsoleShell<Detail: View, Footer: View>: View {
    @Environment(AppModel.self) private var model
    let workspace: String
    let summary: String
    let items: [NavItem]
    let selected: String
    let select: (String) -> Void
    @ViewBuilder var footer: Footer
    @ViewBuilder var detail: Detail

    var body: some View {
        ZStack {
            ConsoleGround()
            HStack(spacing: 0) {
                sidebar.frame(width: 244)
                    .glassColumn()
                    .overlay(alignment: .trailing) { Rectangle().fill(Theme.line).frame(width: 1) }
                VStack(spacing: 0) {
                    StatusBar(path: [workspace, items.first { $0.id == selected }?.title ?? ""])
                    detail
                        // minWidth/minHeight 0: a screen's wrapped text must never set the window's minimum size. If it
                        // does, the minimum changes with the width, the window re-lays out, and macOS 26 draws it blank.
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        .overlay(alignment: .bottom) { ToastView(text: model.toast) }
                }
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The window's close, minimise and zoom buttons sit in this strip.
            Color.clear.frame(height: 40)
            BrandMark(size: 24)
                .padding(.horizontal, 18).padding(.bottom, 22)
            Text("Views").eyebrow(Theme.faint).padding(.horizontal, 20).padding(.bottom, 8)
            VStack(spacing: 3) {
                ForEach(items) { item in
                    NavRow(item: item, on: item.id == selected) { select(item.id) }
                }
            }
            .padding(.horizontal, 10)
            Spacer(minLength: 16)
            footer
                .padding(.horizontal, 12).padding(.bottom, 12)
            WorkspaceSwitcher(name: workspace, summary: summary)
                .padding(.horizontal, 10).padding(.bottom, 12)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct NavRow: View {
    let item: NavItem
    let on: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: item.icon).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(on ? Theme.brandLight : Theme.muted).frame(width: 18)
                Text(item.title).textStyle(on ? .bodyStrong : .body).foregroundStyle(on ? Theme.text : Theme.muted)
                Spacer(minLength: 4)
                if item.count > 0 {
                    Text("\(item.count)").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Theme.brand, in: Capsule())
                        .shadow(color: Theme.brand.opacity(0.6), radius: 5)
                } else if let k = item.shortcut {
                    Text(k).textStyle(.eyebrow).foregroundStyle(Theme.faint).opacity(hover ? 1 : 0)
                }
            }
            .padding(.horizontal, 11).frame(height: 36)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.085))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.14), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom)))
                } else if hover {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.04))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The open gym, at the foot of the sidebar. Click it to switch gym, set one up, or lock Ignitris.
struct WorkspaceSwitcher: View {
    @Environment(AppModel.self) private var model
    let name: String
    let summary: String
    @State private var hover = false

    private var choices: [WorkspaceRecord] {
        let all = model.allWorkspaces
        return all.filter { !$0.isSample } + (all.last(where: \.isSample).map { [$0] } ?? [])
    }

    var body: some View {
        Menu {
            ForEach(choices) { r in
                Button { model.switchTo(r) } label: {
                    if r.id == model.record?.id { Label(r.isSample ? "Sample gym" : r.name, systemImage: "checkmark") }
                    else { Text(r.isSample ? "Sample gym" : r.name) }
                }
            }
            Divider()
            Button(model.draftExists ? "Continue Setting Up Your Gym…" : "Set Up a Gym…") { model.startSetup() }
            Divider()
            Button("Lock Ignitris") { model.lock() }
        } label: {
            HStack(spacing: 10) {
                Initials(name: name, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).textStyle(.bodyStrong).foregroundStyle(Theme.text).lineLimit(1)
                    Text(summary).textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(hover ? 0.07 : 0.045)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onHover { hover = $0 }
        .help("Switch gym or lock Ignitris")
    }
}

/// Across the top of every screen: where you are, the state of the audit trail, and the time.
struct StatusBar: View {
    @Environment(AppModel.self) private var model
    let path: [String]

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(Array(path.enumerated()), id: \.offset) { i, p in
                    if i > 0 { Text("/").eyebrow(Theme.faint) }
                    Text(p).eyebrow(i == path.count - 1 ? Theme.text : Theme.faint).lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            if let l = model.ledger {
                HStack(spacing: 7) {
                    StatusDot(color: l.isIntact ? Theme.positive : Theme.negative, size: 6)
                    Text(l.isIntact ? "Audit trail intact · \(l.entries)" : "Audit trail broken at \(l.brokenAt ?? 0)")
                        .eyebrow(l.isIntact ? Theme.muted : Theme.negative)
                }
                .padding(.horizontal, 11).padding(.vertical, 5)
                .background(.white.opacity(0.045), in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.line))
                .help("Every approval and setting change is recorded in a chain that can’t be edited without it showing.")
            }
            TimelineView(.periodic(from: .now, by: 20)) { t in
                Text(t.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    .eyebrow(Theme.faint)
            }
        }
        .padding(.horizontal, 26)
        .frame(height: 52)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

struct MainView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        ConsoleShell(workspace: ws.meta.workspace,
                     summary: "\(model.isSample ? "Sample" : "Your gym") · \(Format.plural(ws.meta.clubs.count, "location", "locations"))",
                     items: Screen.allCases.enumerated().map { i, s in
                         NavItem(id: s.rawValue, title: s.title, icon: s.icon,
                                 count: s == .approvals ? ws.pendingApprovals : 0, shortcut: "⌘\(i + 1)")
                     },
                     selected: model.screen.rawValue,
                     select: { if let s = Screen(rawValue: $0) { model.go(s) } }) {
            WorkspaceFooter(ws: ws)
        } detail: {
            switch model.screen {
            case .today: TodayView(ws: ws)
            case .programs: ProgramsView(ws: ws)
            case .people: PeopleView(ws: ws)
            case .approvals: ApprovalsView(ws: ws)
            case .data: DataView(ws: ws)
            case .report: ReportView(ws: ws)
            }
        }
    }
}

struct WorkspaceFooter: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.isSample {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        StatusDot(color: Theme.brandLight, size: 6, hollow: true)
                        Text("Sample data").eyebrow(Theme.brandLight)
                    }
                    Text("People and businesses here are fictional.").textStyle(.small).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Group {
                        if let live = model.newestLive {
                            Button("Back to \(live.name)") { model.switchTo(live) }
                        } else {
                            Button(model.draftExists ? "Continue Setting Up" : "Set Up Your Gym") { model.startSetup() }
                                .buttonStyle(.primaryAction)
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [Theme.brand.opacity(0.13), Theme.brand.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.brand.opacity(0.25)))
            }
            HStack(spacing: 7) {
                Image(systemName: "clock").font(.system(size: 10.5)).foregroundStyle(Theme.faint)
                Text("Data as of \(Format.when(ws.asOf, now: .now))").textStyle(.small).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 4)
        }
    }
}

struct ToastView: View {
    let text: String?
    var body: some View {
        ZStack {
            if let text {
                HStack(spacing: 10) {
                    StatusDot(color: Theme.positive, size: 7)
                    Text(text.keepAmountsTogether).textStyle(.body).foregroundStyle(Theme.text)
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
                .panel(radius: 22, fill: Theme.raised.opacity(0.85))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 22)
        .animation(.easeOut(duration: 0.2), value: text)
    }
}
