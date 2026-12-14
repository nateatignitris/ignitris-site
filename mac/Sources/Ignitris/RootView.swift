import SwiftUI
import IgnitrisCore
import IgnitrisStore

/// Launch → welcome or sign-in → workspace.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var introDone = false
    /// Character anchor frames per screen, in this view's coordinate space.
    @State private var spots: [BrandSpot: CGRect] = [:]
    /// Screen whose own character instance is visible.
    @State private var shown: BrandSpot = .intro
    /// In-flight transition between anchors.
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
        // All page changes cross-fade; nothing cuts.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: page)
        .environment(\.brandOnly, flight != nil ? .inFlight : shown)
        // Opaque base so cross-fades never reveal the desktop.
        .background { Theme.page.ignoresSafeArea() }
        // Single flying character between anchors. Anchors are read in one layer and the flyer drawn in another, because
        // content drawn in the reading layer doesn't animate.
        .backgroundPreferenceValue(BrandSpotKey.self) { anchors in
            GeometryReader { g in
                Color.clear
                    .onChange(of: anchors.mapValues { g[$0] }, initial: true) { _, rects in
                        // Retained after the source screen is gone, so the flight starts from its last frame.
                        let before = flight.flatMap { spots[$0.to] }
                        spots.merge(rects) { _, new in new }
                        // Retarget if the destination anchor moves mid-flight.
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

    /// Current screen from the character's point of view.
    private var place: BrandSpot? {
        if !introDone { return .intro }
        if model.setup != nil { return .setup }
        switch model.phase {
        case .welcome: return .welcome
        case .ready: return model.signedIn ? .topBar : .signIn
        default: return nil
        }
    }

    /// Page identity for cross-fades.
    private var page: String {
        if !introDone { return "intro" }
        if model.setup != nil { return "setup" }
        switch model.phase {
        case .loading: return "loading"
        case .failed: return "failed"
        case .welcome: return "welcome"
        case .ready: return model.signedIn ? "work" : "signIn"
        }
    }

    /// Glow intensity per anchor.
    private func glow(_ s: BrandSpot) -> Double {
        switch s {
        case .intro: 0.9
        case .welcome, .signIn: 0.7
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

    /// Starts the flight once the destination has reported its anchor.
    private func launch() {
        guard let f = flight, !f.launched, let to = spots[f.to], to.width > 1 else { return }
        flight?.launched = true
        // Defer a frame so the departure is visible.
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
                // Fades in like any page; its own eyes stay hidden until the flyer lands.
                WelcomeView()
                    .transition(.opacity)
            case .ready:
                if !model.signedIn {
                    SignInView()
                        .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 1.06))))
                } else if let ws = model.workspace {
                    Group {
                        if model.showsResults { MainView(ws: ws) } else { LiveMainView(ws: ws) }
                    }
                    // Opacity only, no scale: the top bar must already be at the landing position.
                    .transition(.opacity)
                    // Keep above the adjacent page: pages are opaque, so below it the lock screen would cover it instantly instead of
                    // fading out.
                    .zIndex(1)
                }
            }
        }
    }
}

/// Flying character, redrawn every animation step so its size interpolates instead of snapping.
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

/// Data-failure screen. Nothing is deleted; backups are one click away. Laid out like the sign-in card.
struct FailureView: View {
    @Environment(AppModel.self) private var model
    let message: String
    var body: some View {
        ZStack {
            ConsoleGround(kind: .glass, grid: 88)
            ScrollView {
                VStack(spacing: 14) {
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
                    // Keep the last words together to avoid an orphaned "file to support."
                    Text("Try again first. If it still won’t open, open the backups folder and send the newest\u{00A0}file\u{00A0}to\u{00A0}support.")
                        .textStyle(.bodyStrong).foregroundStyle(Theme.text)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    // Side by side when they fit, stacked otherwise.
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
                // Sign-in card shape and shadow.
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
        // Stepper buttons, consistent with the other entry screens.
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

// MARK: Workspace chrome

/// Sidebar destination.
struct NavItem: Identifiable {
    let id: String
    let title: String
    let icon: String
    /// Pending item count (e.g. approvals), shown as a badge.
    var count: Int = 0
    var shortcut: String? = nil
}

/// Chrome for a newly set-up gym, same as other workspaces. `footer` is a short top-bar progress readout.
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

/// Toast: the tick traces in and a hairline along the foot counts down the time remaining.
struct ToastView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String?
    var undo: (() -> Void)? = nil
    var body: some View {
        ZStack {
            if let text {
                ToastPill(text: text, undo: undo).id(text)
                    .transition(reduceMotion ? .opacity
                                // Outgoing toast leaves quickly before the next rises, so two never overlap.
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
    /// Display duration; must match `AppModel.say`.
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
