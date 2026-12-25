import SwiftUI
import IgnitrisCore
import IgnitrisStore

/// Opening → (welcome, or sign-in) → the workspace.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var introDone = false
    /// Where each screen keeps the character, in this view's space.
    @State private var spots: [BrandSpot: CGRect] = [:]
    /// The screen whose own character is showing.
    @State private var shown: BrandSpot = .intro
    /// The character on its way from one screen to the next.
    @State private var flight: Flight?

    private struct Flight: Equatable {
        var rect: CGRect
        var glow: Double
        var to: BrandSpot
        var launched = false
    }

    var body: some View {
        @Bindable var model = model
        ZStack {
            if introDone {
                content
            } else {
                IntroView {
                    withAnimation(.easeOut(duration: 0.4)) { introDone = true }
                }
                .transition(.opacity)
            }
        }
        // Every change of page fades, however it was asked for, so nothing is ever cut away at once.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: page)
        .environment(\.brandOnly, flight != nil ? .inFlight : shown)
        // The flat page under everything, so a fade between two screens never shows the desktop through.
        .background { Paper.ground.ignoresSafeArea() }
        // One character flies between screens: from where the last screen kept it to where the next one does.
        // (The spots are read in one layer and the flyer drawn in another: what is drawn in the layer that reads
        // them doesn't animate.)
        .backgroundPreferenceValue(BrandSpotKey.self) { anchors in
            GeometryReader { g in
                Color.clear
                    .onChange(of: anchors.mapValues { g[$0] }, initial: true) { _, rects in
                        // Kept after a screen has gone, so the character can leave from where it last was.
                        let before = flight.flatMap { spots[$0.to] }
                        spots.merge(rects) { _, new in new }
                        // If the landing spot moves while the character is on its way, it follows.
                        if let f = flight, f.launched, let to = spots[f.to], to != before {
                            withAnimation(.spring(response: 0.5, dampingFraction: 0.9)) { flight?.rect = to }
                        }
                        launch()
                    }
            }
        }
        .overlay(alignment: .topLeading) {
            if let f = flight {
                FlyingOrb(rect: f.rect, glow: f.glow).allowsHitTesting(false)
            }
        }
        .onChange(of: place) { old, new in takeOff(from: old, to: new) }
        .alert(item: $model.problem) { p in
            Alert(title: Text(p.title), message: Text(p.message), dismissButton: .default(Text("OK")))
        }
    }

    /// The screen showing now, as far as the character is concerned.
    private var place: BrandSpot? {
        if !introDone { return .intro }
        if model.setup != nil { return .setup }
        if model.finderOpen { return .topBar }
        if model.practiceDesk != nil { return .topBar }
        switch model.phase {
        case .welcome: return .welcome
        case .ready: return model.signedIn ? .topBar : .signIn
        default: return nil
        }
    }

    /// Which page is up, for fading between them.
    private var page: String {
        if !introDone { return "intro" }
        if model.setup != nil { return "setup" }
        if model.finderOpen { return "find" }
        if model.practiceDesk != nil { return "practice" }
        switch model.phase {
        case .loading: return "loading"
        case .failed: return "failed"
        case .welcome: return "welcome"
        case .ready: return model.signedIn ? "work" : "signIn"
        }
    }

    /// How much blue light the character gives off in each place.
    private func glow(_ s: BrandSpot) -> Double {
        switch s {
        case .intro: 0.9
        case .welcome, .signIn: 0
        case .setup: 0.35
        case .topBar, .inFlight: 0
        }
    }

    private func takeOff(from old: BrandSpot?, to new: BrandSpot?) {
        guard let new else { return }
        let from = flight?.rect ?? old.flatMap { spots[$0] }
        guard !reduceMotion, let from, from.width > 1, let old else {
            flight = nil
            shown = new
            return
        }
        flight = Flight(rect: from, glow: flight?.glow ?? glow(old), to: new)
        launch()
    }

    /// Sets off once the next screen has said where its character goes.
    private func launch() {
        guard let f = flight, !f.launched, let to = spots[f.to], to.width > 1 else { return }
        flight?.launched = true
        // A frame later, so it is seen leaving from where it was.
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.85, dampingFraction: 0.86)) {
                flight?.rect = to
                flight?.glow = glow(f.to)
            } completion: {
                guard flight?.to == f.to else { return }
                shown = f.to
                flight = nil
            }
        }
    }

    @ViewBuilder private var content: some View {
        if model.setup != nil {
            SetupView()
                .transition(.opacity)
        } else if model.finderOpen {
            FindPage().transition(.opacity).zIndex(2)
        } else if let desk = model.practiceDesk {
            DeskView(desk: desk).transition(.opacity)
        } else {
            switch model.phase {
            case .loading:
                VStack(spacing: 18) {
                    EyesMark(size: 64, glow: 0.5)
                    ProgressView().controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Paper.ground.ignoresSafeArea())
            case .failed(let message):
                FailureView(message: message)
            case .welcome:
                // Fades in like every page; its eyes stay hidden until the flying character lands on them.
                StartFlow()
                    .transition(.opacity)
            case .ready:
                if !model.signedIn {
                    LockPage()
                        .transition(.opacity)
                } else if let desk = model.gymDesk {
                    DeskView(desk: desk).transition(.opacity).zIndex(1)
                } else if model.record?.isSample == false {
                    // A gym set up by hand, before it ever had a member list.
                    StartFlow().transition(.opacity)
                } else if let ws = model.workspace {
                    Group {
                        if model.showsResults { MainView(ws: ws) } else { LiveMainView(ws: ws) }
                    }
                    // Fades in without growing: the top bar must already be where the character lands.
                    .transition(.opacity)
                    // Always above the page it replaces or is replaced by: the pages under it are solid, so
                    // were it below, locking would cover it at once instead of letting it fade away.
                    .zIndex(1)
                }
            }
        }
    }
}

/// The character between screens. Drawn afresh at every step of the flight, so it shrinks or grows as it goes
/// rather than taking its new size at once.
private struct FlyingOrb: View, Animatable {
    var rect: CGRect
    var glow: Double

    nonisolated var animatableData: AnimatablePair<CGRect.AnimatableData, Double> {
        get { AnimatablePair(rect.animatableData, glow) }
        set { rect.animatableData = newValue.first; glow = newValue.second }
    }

    var body: some View {
        OrbView(size: rect.width, glow: glow)
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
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
                    // The character, worried with you.
                    WorriedMark(size: 64)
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
                    // The last four words stay together, so "file to support." is never left on a line of its own.
                    Text("Try again first. If it still won’t open, open the backups folder and send the newest\u{00A0}file\u{00A0}to\u{00A0}support.")
                        .textStyle(.bodyStrong).foregroundStyle(Theme.text)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    // The buttons sit side by side when there is room and stack when there isn't. Nothing is cut.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { buttons }
                        VStack(spacing: 10) { buttons }
                    }
                    .padding(.top, 8)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Details for support").eyebrow(Theme.muted)
                        Text(message).textStyle(.data).foregroundStyle(Theme.muted).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(StepLook.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(StepLook.fieldEdge, lineWidth: 1))
                    .padding(.top, 10)
                }
                .padding(40).frame(maxWidth: 600)
                // The sign-in card: its corners and its soft shadow.
                .background {
                    RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous).fill(Theme.card)
                        .shadow(color: Color.shade.opacity(0.22), radius: 28, y: 14)
                }
                .overlay(RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous).strokeBorder(Theme.edge, lineWidth: 1))
                .padding(28)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    @ViewBuilder private var buttons: some View {
        // The stepper's buttons, as on every screen on the way in.
        Button("Try Again") { model.load() }.keyboardShortcut(.defaultAction).buttonStyle(StepGoStyle()).fixedSize()
        Button("Open Backups") {
            try? FileManager.default.createDirectory(at: AppModel.backupsDirectory, withIntermediateDirectories: true)
            NSWorkspace.shared.open(AppModel.backupsDirectory)
        }
        .buttonStyle(StepBackStyle()).fixedSize()
        Button("Open Data Folder") { NSWorkspace.shared.open(AppModel.dataDirectory) }
            .buttonStyle(StepBackStyle()).fixedSize()
    }
}

// MARK: The frame around a workspace

/// One place in the rail.
struct NavItem: Identifiable {
    let id: String
    let title: String
    let icon: String
    /// Things waiting there, such as approvals. Shown as a badge.
    var count: Int = 0
    var shortcut: String? = nil
}

/// A gym that has just set up gets the same frame as every other workspace. `footer` is a short reading of how
/// far along it is, shown in the top bar.
struct ConsoleShell<Detail: View, Footer: View>: View {
    let workspace: String
    let items: [NavItem]
    let selected: String
    let select: (String) -> Void
    @ViewBuilder var footer: Footer
    @ViewBuilder var detail: Detail

    var body: some View {
        AppFrame(workspace: workspace, items: items, selected: selected, select: select) { footer } detail: { detail }
    }
}

struct MainView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        OverviewShell(ws: ws) {
            switch model.screen {
            case .overview: OverviewView(ws: ws)
            case .programs: ProgramsView(ws: ws)
            case .people: PeopleView(ws: ws)
            case .approvals: ApprovalsView(ws: ws)
            case .data: DataView(ws: ws)
            case .report: ReportView(ws: ws)
            }
        }
    }
}

/// A short word that something happened: a tick traces itself in, and a hairline along the foot runs down while the
/// word is up, so it is plain when it will go.
struct ToastView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String?
    var undo: (() -> Void)? = nil
    var body: some View {
        ZStack {
            if let text {
                ToastPill(text: text, undo: undo).id(text)
                    .transition(reduceMotion ? .opacity
                                // The old word leaves fast and low before the new one rises,
                                // so two glass pills never sit on top of each other.
                                : .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.94, anchor: .bottom))
                                                .animation(.spring(response: 0.36, dampingFraction: 0.82).delay(0.06)),
                                              removal: .opacity.combined(with: .offset(y: 6)).combined(with: .scale(scale: 0.97))
                                                .animation(.easeOut(duration: 0.12))))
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
    var undo: (() -> Void)? = nil
    /// How long a word stays up. The same as in `AppModel.say`.
    private var stay: Double { undo == nil ? 4 : 7 }
    @State private var left: CGFloat = 1

    var body: some View {
        HStack(spacing: 11) {
            CheckRing(mark: .done, size: 20 * min(scale, 1.2), delay: 0.05)
            Text(text.keepAmountsTogether).textStyle(.body).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if let undo {
                Rectangle().fill(Color.fg.opacity(0.14)).frame(width: 1, height: 18).accessibilityHidden(true)
                Button("Undo", action: undo)
                    .buttonStyle(.plain)
                    .textStyle(.bodyStrong).foregroundStyle(Color(hex: 0x8CC2FF))
                    .keyboardShortcut("z", modifiers: .command)
                    .help("Take this back (⌘Z)")
            }
        }
        .padding(.leading, 14).padding(.trailing, 20).padding(.vertical, 12)
        .frame(maxWidth: 620)
        .fixedSize(horizontal: true, vertical: false)
        .overlay(alignment: .bottom) {
            if !reduceMotion && !AppModel.isSnapshot {
                Capsule().fill(Color.fg.opacity(0.34)).frame(height: 1.5)
                    .scaleEffect(x: left, y: 1, anchor: .leading)
                    .padding(.horizontal, 24).padding(.bottom, 3)
                    .accessibilityHidden(true)
            }
        }
        .glass(radius: 24, tint: Theme.raised.opacity(0.6))
        .shadow(color: Color.shade.opacity(0.35), radius: 18, y: 10)
        .onAppear {
            guard !reduceMotion, !AppModel.isSnapshot else { return }
            withAnimation(.linear(duration: stay)) { left = 0 }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityAction(named: "Undo") { undo?() }
    }
}
