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
                VStack(spacing: 18) {
                    EyesMark(size: 64, glow: 0.5)
                    ProgressView().controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ConsoleGround(kind: .glass, grid: 0))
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

/// Shown when the data can't be opened. Nothing is deleted; backups are one click away. It is laid out like the
/// sign-in pane: the eyes, one plain sentence about what happened, one about what to do, then the buttons.
struct FailureView: View {
    @Environment(AppModel.self) private var model
    let message: String
    var body: some View {
        ZStack {
            ConsoleGround(kind: .glass, grid: 88)
            ScrollView {
                VStack(spacing: 14) {
                    // The character looks down: something is wrong, and it knows.
                    EyesMark(size: 64, gaze: CGSize(width: 0, height: 1), glow: 0.4)
                        .background { ScopeRing(size: 64) }
                        .padding(.top, 14).padding(.bottom, 26)
                    HStack(spacing: 8) {
                        StatusDot(color: Theme.caution)
                        Text("Data not opened").eyebrow(Theme.caution)
                    }
                    Text("Ignitris couldn’t open your data").textStyle(.pageTitle).foregroundStyle(Theme.text)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    Text("Nothing has been changed or deleted. Your data is kept in one file on this Mac, and Ignitris saves a backup copy of it every day.")
                        .textStyle(.body).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    Text("Try again first. If it still won’t open, open the backups folder and send the newest file to support.")
                        .textStyle(.bodyStrong).foregroundStyle(Theme.text)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    // The buttons sit side by side when there is room and stack when there isn't. Nothing is cut.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { buttons }
                        VStack(spacing: 10) { buttons }
                    }
                    .controlSize(.large)
                    .padding(.top, 8)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Details for support").eyebrow(Theme.muted)
                        Text(message).textStyle(.data).foregroundStyle(Theme.muted).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.well.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
                    .padding(.top, 10)
                }
                .padding(40).frame(maxWidth: 600)
                .panel(radius: 30)
                .padding(28)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    @ViewBuilder private var buttons: some View {
        Button("Try Again") { model.load() }.keyboardShortcut(.defaultAction).buttonStyle(.primaryAction)
        Button("Open Backups") {
            try? FileManager.default.createDirectory(at: AppModel.backupsDirectory, withIntermediateDirectories: true)
            NSWorkspace.shared.open(AppModel.backupsDirectory)
        }
        .buttonStyle(.secondaryAction)
        Button("Open Data Folder") { NSWorkspace.shared.open(AppModel.dataDirectory) }
            .buttonStyle(.secondaryAction)
    }
}

// MARK: The frame around a workspace

/// One place in the sidebar.
struct NavItem: Identifiable {
    let id: String
    let title: String
    let icon: String
    /// Things waiting there, such as approvals. Shown as a badge.
    var count: Int = 0
    var shortcut: String? = nil
}

/// A shortcut under the views in the sidebar, such as a program: a coloured dot, a name and a short reading.
struct SideLink: Identifiable {
    let id: String
    let title: String
    let tone: Color
    var reading: String = ""
    var on = false
    let go: () -> Void
}

/// The frame of a workspace. The window is a pane of dark glass with the desktop glowing through it: the sidebar
/// sits straight on the glass, and the work surface is a matte graphite screen set into it.
struct ConsoleShell<Detail: View, Footer: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let workspace: String
    let summary: String
    let items: [NavItem]
    let selected: String
    let select: (String) -> Void
    var linksTitle: String = ""
    var links: [SideLink] = []
    @ViewBuilder var footer: Footer
    @ViewBuilder var detail: Detail

    var body: some View {
        HStack(spacing: 0) {
            // Wider at larger text, so names in the sidebar are never cut.
            sidebar.frame(width: 240 + (scale - 1) * 130)
            ZStack {
                ConsoleGround()
                VStack(spacing: 0) {
                    StatusBar(path: [workspace, items.first { $0.id == selected }?.title ?? ""])
                    detail
                        // minWidth/minHeight 0: a screen's wrapped text must never set the window's minimum size. If it
                        // does, the minimum changes with the width, the window re-lays out, and macOS 26 draws it blank.
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        .overlay(alignment: .bottom) { ToastView(text: model.toast) }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.07)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 18, x: -4, y: 6)
            .padding(.top, 8).padding(.trailing, 8).padding(.bottom, 8)
        }
        .background { WindowGlass(tint: 0.44).ignoresSafeArea() }
    }

    /// The roomy sidebar when it fits. In a short window at large text it tightens: less air, a shorter sample note,
    /// and the lists scroll, so the gym switcher at the bottom is never cut by the window edge.
    private var sidebar: some View {
        ViewThatFits(in: .vertical) {
            column(tight: false)
            column(tight: true)
        }
    }

    private func column(tight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // The window's close, minimise and zoom buttons sit in this strip.
            Color.clear.frame(height: tight ? 40 : 46)
            BrandMark(size: 26)
                .padding(.horizontal, 18).padding(.bottom, tight ? 12 : 24)
            if tight {
                ScrollView { lists(tight: true) }
                    .scrollBounceBehavior(.basedOnSize)
            } else {
                lists(tight: false)
            }
            Spacer(minLength: tight ? 8 : 16)
            footer
                .environment(\.sidebarTight, tight)
                .padding(.horizontal, 12).padding(.bottom, tight ? 8 : 12)
            WorkspaceSwitcher(name: workspace, summary: summary)
                .padding(.horizontal, 10).padding(.bottom, tight ? 10 : 12)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func lists(tight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Views").eyebrow(Theme.muted.opacity(0.8)).padding(.horizontal, 20).padding(.bottom, tight ? 5 : 8)
            VStack(spacing: tight ? 0 : 2) {
                ForEach(items) { item in
                    NavRow(item: item, on: item.id == selected) { select(item.id) }
                }
            }
            .padding(.horizontal, 10)
            if !links.isEmpty {
                Text(linksTitle).eyebrow(Theme.muted.opacity(0.8)).padding(.horizontal, 20)
                    .padding(.top, tight ? 14 : 26).padding(.bottom, tight ? 5 : 8)
                VStack(spacing: tight ? 0 : 2) {
                    ForEach(links) { SideLinkRow(link: $0) }
                }
                .padding(.horizontal, 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SidebarTightKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True when the sidebar has run out of height, so what sits in it should take its shortest form.
    var sidebarTight: Bool {
        get { self[SidebarTightKey.self] }
        set { self[SidebarTightKey.self] = newValue }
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
                Image(systemName: item.icon).font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(on ? Theme.text : Theme.muted).frame(width: 20)
                Text(item.title).textStyle(on ? .bodyStrong : .body).foregroundStyle(on ? Theme.text : Theme.text.opacity(0.78))
                Spacer(minLength: 4)
                if item.count > 0 {
                    Text("\(item.count)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Theme.tangerine, in: Capsule())
                } else if let k = item.shortcut {
                    Text(k).textStyle(.small).foregroundStyle(Theme.muted).opacity(hover ? 0.9 : 0)
                }
            }
            .padding(.horizontal, 11).frame(height: 36)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(0.13))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)))
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                } else if hover {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(0.06))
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

private struct SideLinkRow: View {
    let link: SideLink
    @State private var hover = false

    var body: some View {
        Button(action: link.go) {
            HStack(spacing: 11) {
                StatusDot(color: link.tone, size: 7).frame(width: 20)
                // The name comes first: at large text sizes the reading gives way rather than the name being cut.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        title
                        Spacer(minLength: 4)
                        Text(link.reading).textStyle(.small).foregroundStyle(Theme.muted).monospacedDigit().lineLimit(1).fixedSize()
                    }
                    HStack(spacing: 0) { title; Spacer(minLength: 0) }
                }
            }
            .padding(.horizontal, 11).frame(minHeight: 32)
            .background {
                if hover || link.on { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(link.on ? 0.08 : 0.06)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .help(link.reading.isEmpty ? link.title : "\(link.title): \(link.reading)")
    }

    private var title: some View {
        Text(link.title).textStyle(.body).foregroundStyle(Theme.text.opacity(link.on ? 1 : 0.78)).lineLimit(1).fixedSize()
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
                    Text(name).textStyle(.bodyStrong).foregroundStyle(Theme.text).lineLimit(2)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Text(summary).textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(hover ? 0.13 : 0.085)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onHover { hover = $0 }
        .help("Switch gym or lock Ignitris")
    }
}

/// Across the top of every screen: where you are, the state of the audit trail, and the time. For the sample gym the
/// time is the moment its data stops, so the clock never disagrees with the numbers under it.
struct StatusBar: View {
    @Environment(AppModel.self) private var model
    let path: [String]

    var body: some View {
        // As the window narrows the clock goes first, then the audit pill's count, then the gym's name from the path.
        // Nothing is ever cut to "…".
        ViewThatFits(in: .horizontal) {
            row(clock: true, count: true, gym: true)
            row(clock: false, count: true, gym: true)
            row(clock: false, count: false, gym: true)
            row(clock: false, count: false, gym: false)
        }
        .padding(.horizontal, 28)
        .frame(height: 46)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private func row(clock: Bool, count: Bool, gym: Bool) -> some View {
        let shown = gym ? path : Array(path.suffix(1))
        return HStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(Array(shown.enumerated()), id: \.offset) { i, p in
                    if i > 0 { Text("/").eyebrow(Theme.faint) }
                    Text(p).eyebrow(i == shown.count - 1 ? Theme.text : Theme.muted).lineLimit(1)
                        .fixedSize(horizontal: gym, vertical: false)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(path.joined(separator: ", "))
            Spacer(minLength: 12)
            if let l = model.ledger {
                HStack(spacing: 7) {
                    StatusDot(color: l.isIntact ? Theme.positive : Theme.negative, size: 6)
                    Text(auditWords(l, count: count)).eyebrow(l.isIntact ? Theme.muted : Theme.negative).lineLimit(1).fixedSize()
                }
                .padding(.horizontal, 11).padding(.vertical, 5)
                .background(.white.opacity(0.045), in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.line))
                .help("Every approval and setting change is written down in order. If anyone edits the record afterwards, it shows here.")
                .accessibilityElement(children: .combine)
            }
            if clock {
                if model.isSample, let ws = model.workspace {
                    Text("Sample day · \(Format.weekdayTime(ws.asOf))").eyebrow(Theme.muted).lineLimit(1).fixedSize()
                } else {
                    TimelineView(.periodic(from: .now, by: 20)) { t in
                        Text(Format.weekdayTime(t.date)).eyebrow(Theme.muted).lineLimit(1).fixedSize()
                    }
                }
            }
        }
    }

    private func auditWords(_ l: LedgerCheck, count: Bool) -> String {
        guard l.isIntact else { return "Audit trail broken at change \(l.brokenAt ?? 0)" }
        return l.entries > 0 && count ? "Audit trail intact · \(Format.plural(l.entries, "change", "changes"))" : "Audit trail intact"
    }
}

struct MainView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        ConsoleShell(workspace: ws.meta.workspace,
                     summary: Format.plural(ws.meta.clubs.count, "location", "locations"),
                     items: Screen.allCases.enumerated().map { i, s in
                         NavItem(id: s.rawValue, title: s.title, icon: s.icon,
                                 count: s == .approvals ? ws.pendingApprovals : 0, shortcut: "⌘\(i + 1)")
                     },
                     selected: model.screen.rawValue,
                     select: { if let s = Screen(rawValue: $0) { model.go(s) } },
                     linksTitle: "Programs",
                     links: ws.snapshot.programs.map { prog in
                         let stage = ws.stage(prog)
                         let gain = ws.estimate(prog)?.diff ?? ws.simulate(prog).gain
                         return SideLink(id: prog.id, title: prog.name, tone: Theme.stageColor(stage), reading: Format.usdSigned(gain, 2),
                                         on: model.screen == .programs && model.programID == prog.id) { model.go(.programs, program: prog.id) }
                     }) {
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
    @Environment(\.sidebarTight) private var tight
    let ws: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.isSample {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        EyebrowTick(height: 10)
                        Text("Sample data").eyebrow(Theme.text)
                    }
                    if !tight {
                        Text("People and businesses here are fictional.").textStyle(.small).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Group {
                        if let live = model.newestLive {
                            ViewThatFits(in: .horizontal) {
                                Button("Back to \(live.name)") { model.switchTo(live) }
                                Button("Back to Your Gym") { model.switchTo(live) }
                            }
                            .buttonStyle(.secondaryAction)
                        } else {
                            Button(model.draftExists ? "Continue Setting Up" : "Set Up Your Gym") { model.startSetup() }
                                .buttonStyle(.secondaryAction)
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(tight ? 10 : 13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help("People and businesses in the sample gym are fictional.")
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)))
            }
            HStack(spacing: 7) {
                Image(systemName: "clock").font(.system(size: 10.5)).foregroundStyle(Theme.muted)
                Text("Data as of \(Format.when(ws.asOf, now: .now))").textStyle(.small).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 4)
        }
    }
}

/// A short word that something happened: a tick traces itself in, and a hairline along the foot runs down while the
/// word is up, so it is plain when it will go.
struct ToastView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String?
    var body: some View {
        ZStack {
            if let text {
                ToastPill(text: text).id(text)
                    .transition(reduceMotion ? .opacity
                                : .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.94, anchor: .bottom)),
                                              removal: .opacity.combined(with: .scale(scale: 0.97))))
            }
        }
        .padding(.bottom, 22)
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82), value: text)
    }
}

private struct ToastPill: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.textScale) private var scale
    let text: String
    /// How long a word stays up. The same as in `AppModel.say`.
    static let stay: Double = 4
    @State private var left: CGFloat = 1

    var body: some View {
        HStack(spacing: 11) {
            CheckRing(mark: .done, size: 20 * min(scale, 1.2), delay: 0.05)
            Text(text.keepAmountsTogether).textStyle(.body).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 14).padding(.trailing, 20).padding(.vertical, 12)
        .frame(maxWidth: 620)
        .fixedSize(horizontal: true, vertical: false)
        .overlay(alignment: .bottom) {
            if !reduceMotion && !AppModel.isSnapshot {
                Capsule().fill(.white.opacity(0.34)).frame(height: 1.5)
                    .scaleEffect(x: left, y: 1, anchor: .leading)
                    .padding(.horizontal, 24).padding(.bottom, 3)
                    .accessibilityHidden(true)
            }
        }
        .glass(radius: 24, tint: Theme.raised.opacity(0.6))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        .onAppear {
            guard !reduceMotion, !AppModel.isSnapshot else { return }
            withAnimation(.linear(duration: Self.stay)) { left = 0 }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}
