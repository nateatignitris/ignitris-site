import SwiftUI
import IgnitrisCore

// The Ignitris character: a blue disc with two eyes. Plays the launch sequence, then tracks the pointer on sign-in.

/// Per-screen anchor for the character. On screen change RootView flies one instance between anchors; each screen's
/// own instance appears only after it lands.
enum BrandSpot: Hashable {
    case intro, welcome, signIn, topBar, setup
    /// Mid-flight: no screen shows its own instance.
    case inFlight
}

struct BrandSpotKey: PreferenceKey {
    static let defaultValue: [BrandSpot: Anchor<CGRect>] = [:]
    static func reduce(value: inout [BrandSpot: Anchor<CGRect>], nextValue: () -> [BrandSpot: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct BrandOnlyKey: EnvironmentKey {
    static let defaultValue: BrandSpot? = nil
}

extension EnvironmentValues {
    /// The only anchor allowed to show; nil shows all (standalone renders such as snapshots).
    var brandOnly: BrandSpot? {
        get { self[BrandOnlyKey.self] }
        set { self[BrandOnlyKey.self] = newValue }
    }
}

extension View {
    /// Registers this view as a character anchor for flight transitions.
    @ViewBuilder func brandSpot(_ spot: BrandSpot?) -> some View {
        if let spot { modifier(BrandSpotMark(spot: spot)) } else { self }
    }
}

private struct BrandSpotMark: ViewModifier {
    let spot: BrandSpot
    @Environment(\.brandOnly) private var only
    func body(content: Content) -> some View {
        content
            // Toggled instantly, not faded: the flying instance stands in for it.
            .opacity(only == nil || only == spot ? 1 : 0)
            .animation(nil, value: only)
            .anchorPreference(key: BrandSpotKey.self, value: .bounds) { [spot: $0] }
    }
}

/// The logo with cut-out eyes. `gaze` is −1…1 per axis; `act` plays a clip; `blinkAt` starts a blink; `spot`
/// registers it as an anchor for flight transitions.
struct EyesMark: View {
    var size: CGFloat
    var gaze: CGSize = .zero
    /// Glow intensity, 0…1.
    var glow: Double = 0.5
    var act: OrbAct? = nil
    var blinkAt: Date? = nil
    var spot: BrandSpot? = nil

    var body: some View {
        OrbView(size: size, gaze: act == nil ? gaze : .zero, glow: glow, act: act, blinkAt: blinkAt)
            .frame(width: size, height: size)
            .brandSpot(spot)
            .accessibilityHidden(true)
    }
}

/// Approved mark artwork (Resources/Brand/ignitris-mark.png), eyes transparent. Used for every static frame over a
/// white circle; the vector drawing is only used while animating.
enum MarkArt {
    static let image: NSImage? = {
        if let u = Bundle.main.url(forResource: "ignitris-mark", withExtension: "png", subdirectory: "Brand"),
           let i = NSImage(contentsOf: u) { return i }
        #if DEBUG
        // Development builds run from .build next to the sources.
        let mac = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return NSImage(contentsOf: mac.appendingPathComponent("Resources/Brand/ignitris-mark.png"))
        #else
        return nil
        #endif
    }()
}

/// Approved artwork at `size`. Eyes are transparent so they take the background's tone. Falls back to the vector
/// drawing if the PNG is missing.
struct MarkArtwork: View {
    let size: CGFloat
    var body: some View {
        Group {
            if let art = MarkArt.image {
                Image(nsImage: art).resizable().interpolation(.high).antialiased(true)
            } else {
                Canvas { ctx, canvas in
                    let d = min(canvas.width, canvas.height)
                    var mark = Path(ellipseIn: CGRect(x: 0, y: 0, width: d, height: d))
                    let ew = d * MarkShape.eyeWidth, eh = d * MarkShape.eyeHeight, gap = d * MarkShape.eyeGap
                    for x in [d / 2 - gap / 2 - ew, d / 2 + gap / 2] {
                        mark.addEllipse(in: CGRect(x: x, y: (d - eh) / 2, width: ew, height: eh))
                    }
                    ctx.fill(mark, with: .color(MarkShape.blue), style: FillStyle(eoFill: true))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

enum MarkShape {
    static let blue = Color(fixed: 0x007BFF)
    static let eyeWidth: CGFloat = 0.335
    static let eyeHeight: CGFloat = 0.586
    /// Half the centre-to-centre eye distance, as a fraction of disc width.
    static let eyeCentre: CGFloat = 0.23
    static var eyeGap: CGFloat { eyeCentre * 2 - eyeWidth }
}

/// Idle mark: periodic blinks, glances and look-arounds; tracks `pointer` (in coordinate space `space`) when given.
/// A new `cue` plays once.
struct LivingEyes: View {
    var size: CGFloat
    var pointer: CGPoint? = nil
    var space = "entrance"
    var spot: BrandSpot? = nil
    var cue: OrbCue? = nil
    @State private var idle: CGSize = .zero
    @State private var player = OrbPlayer()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.brandOnly) private var only

    var body: some View {
        GeometryReader { geo in
            let f = geo.frame(in: .named(space))
            let look = pointer.map { p in
                CGSize(width: max(-1, min(1, (p.x - f.midX) / 340)), height: max(-1, min(1, (p.y - f.midY) / 280)))
            } ?? idle
            // Looks straight ahead while another instance is flying in, matching it; tracks the pointer once visible.
            let showing = spot == nil || only == nil || only == spot
            OrbView(size: size, gaze: player.act == nil && !player.settling && showing ? look : .zero, glow: 0.7, act: player.act, blinkAt: player.blinkAt)
                .onChange(of: abs(look.width) + abs(look.height) > 0.06, initial: true) { _, away in player.looking = away && showing }
        }
        .frame(width: size, height: size)
        .brandSpot(spot)
        .accessibilityHidden(true)
        .onChange(of: cue) { _, c in
            if let c, !reduceMotion { player.play(c) }
        }
        .playsCues(player, spot: spot)
        .giggles(player)
        .task {
            var quiet = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 2.4...4.8)))
                if Task.isCancelled { break }
                guard player.act == nil else { continue }
                quiet += 1
                if reduceMotion || Double.random(in: 0...1) < 0.6 {
                    player.blink()
                } else if pointer == nil && quiet > 6 && Bool.random() {
                    // Occasional full look-around when there's no pointer.
                    quiet = 0
                    player.play(.lookAround)
                } else {
                    idle = CGSize(width: Double.random(in: -1...1), height: Double.random(in: -0.6...0.5))
                    try? await Task.sleep(for: .seconds(0.9))
                    idle = .zero
                }
            }
        }
    }
}

/// Plays app cues (approval, setup finished…) once this instance is visible; cues sent mid-flight wait for landing.
private struct PlaysCues: ViewModifier {
    let player: OrbPlayer
    let spot: BrandSpot?
    @Environment(AppModel.self) private var model
    @Environment(\.brandOnly) private var only
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var waiting: OrbCue?

    private var showing: Bool { spot == nil || only == nil || only == spot }

    private func take(_ c: OrbCue?) {
        guard let c, !reduceMotion, c.spot == nil || c.spot == spot else { return }
        if showing { player.play(c) } else { waiting = c }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: model.orbCue) { _, c in take(c) }
            // A cue sent as the page appeared (lock, setup finished) belongs to this instance.
            .onAppear {
                if let c = model.orbCue, Date.now.timeIntervalSince(c.at) < 1 { take(c) }
            }
            .onChange(of: showing) { _, now in
                guard now, let c = waiting else { return }
                waiting = nil
                guard Date.now.timeIntervalSince(c.at) < 4 else { return }
                Task { @MainActor in
                    // Short delay so the character lands before reacting.
                    try? await Task.sleep(for: .seconds(0.15))
                    player.play(c)
                }
            }
    }
}

/// Click plays `laugh`. The drawing passes hits through, so a circular hit target sits on top.
private struct Giggles: ViewModifier {
    let player: OrbPlayer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            Button {
                if !reduceMotion && player.act == nil { player.play(.laugh) }
            } label: {
                Circle().fill(.clear).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .accessibilityHidden(true)
        }
    }
}

extension View {
    fileprivate func playsCues(_ player: OrbPlayer, spot: BrandSpot?) -> some View {
        modifier(PlaysCues(player: player, spot: spot))
    }

    fileprivate func giggles(_ player: OrbPlayer) -> some View {
        modifier(Giggles(player: player))
    }
}

/// Setup-step mark; plays `reading` when a member file is chosen.
struct SetupMark: View {
    var size: CGFloat
    @State private var player = OrbPlayer()

    var body: some View {
        EyesMark(size: size, glow: 0.35, act: player.act, spot: .setup)
            .playsCues(player, spot: .setup)
    }
}

/// Serializes clips and blinks and reports when each ends.
@MainActor @Observable
final class OrbPlayer {
    private(set) var act: OrbAct?
    private(set) var blinkAt: Date?
    /// Eyes are recentering before a clip starts.
    private(set) var settling = false
    /// Live gaze is off-centre. Clips start centred, so the eyes glide back first instead of jumping.
    var looking = false
    private var token = 0

    /// Plays `clip` from `from`, then loops `then` if given. `done` fires at the end.
    func play(_ clip: OrbClip, from: Double = 0, then: OrbClip? = nil, done: (() -> Void)? = nil) {
        if looking && act == nil && from == 0 {
            token += 1
            let mine = token
            settling = true
            blinkAt = nil
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(0.22))
                guard let self, self.token == mine else { return }
                self.settling = false
                self.looking = false
                self.play(clip, from: from, then: then, done: done)
            }
            return
        }
        settling = false
        token += 1
        let mine = token
        blinkAt = nil
        act = OrbAct(clip: clip, start: .now, from: from, then: then)
        guard then == nil else { return }
        let length = max(0, OrbLibrary.duration(clip) - from)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(length))
            guard let self, self.token == mine else { return }
            self.act = nil
            done?()
        }
    }

    /// Plays a cue from its offset, then its follow-up clip once.
    func play(_ cue: OrbCue) {
        play(cue.clip, from: cue.from) { [weak self] in
            if let n = cue.next { self?.play(n) }
        }
    }

    func stop() { token += 1; act = nil; settling = false }

    func blink() {
        guard act == nil else { return }
        let at = Date.now
        blinkAt = at
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.3))
            if self?.blinkAt == at { self?.blinkAt = nil }
        }
    }
}

/// Top-bar mark: static while the user is active, sleeps after a few idle minutes, wakes on return.
struct TopBarMark: View {
    var size: CGFloat
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var player = OrbPlayer()
    @State private var asleep = false

    var body: some View {
        EyesMark(size: size, glow: 0, act: player.act, spot: .topBar)
            .playsCues(player, spot: .topBar)
            .giggles(player)
            .task {
                guard !reduceMotion else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    let away = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
                    if !asleep && away > 180 && player.act == nil {
                        asleep = true
                        player.play(.fallsAsleep, then: .asleep)
                    } else if asleep && away < 2 {
                        asleep = false
                        player.play(.wake)
                    }
                }
            }
    }
}

/// Plays `worried` once shortly after appearing, then rests.
struct WorriedMark: View {
    var size: CGFloat
    @State private var player = OrbPlayer()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        EyesMark(size: size, glow: 0.4, act: player.act)
            .task {
                guard !reduceMotion else { return }
                try? await Task.sleep(for: .seconds(0.5))
                player.play(.worried)
            }
    }
}

// MARK: Launch

/// Launch sequence while the app loads: a ring fills around the character, stalls, closes, and it hops, then flies
/// to the next page. Not skippable.
struct IntroView: View {
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var player = OrbPlayer()
    @State private var finished = false

    var body: some View {
        ZStack {
            ConsoleGround(kind: .glass, glow: false, grid: 0)
            // Neutral light only; the character is the sole blue on screen.
            RadialGradient(colors: [Color.fg.opacity(0.06), Color.fg.opacity(0.018), .clear], center: .center, startRadius: 0, endRadius: 360)
                .frame(width: 720, height: 720)
                .opacity(shown ? 1 : 0)
            EyesMark(size: 148, glow: 0.9, act: player.act, spot: .intro)
                .scaleEffect(shown ? 1 : 0.6)
                .opacity(shown ? 1 : 0)
        }
        .task { await play() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ignitris is opening")
    }

    private func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    private func play() async {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.3)) { shown = true }
            await pause(1.2)
            finish()
            return
        }
        // Decode frames off the main thread first so playback doesn't stutter.
        _ = await Task.detached(priority: .userInitiated) { OrbLibrary.clips.count }.value
        let length = OrbLibrary.duration(.charges)
        player.play(.charges)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) { shown = true }
        await pause(max(1, length))
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        done()
    }
}

/// Faint ring around the character on entry screens (sign-in, welcome, data failure), tying them to the launch.
struct ScopeRing: View {
    /// Diameter of the enclosed mark.
    var size: CGFloat
    var body: some View {
        Circle().stroke(Color.fg.opacity(0.1), lineWidth: 1)
            .frame(width: size * 1.5, height: size * 1.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: Sign in

/// Local authentication method offered on open.
enum SignInMethod {
    case touchID, password, open

    var label: String {
        switch self {
        case .touchID: "Sign In with Touch ID"
        case .password: "Sign In with Your Mac Password"
        case .open: "Sign In"
        }
    }
    var icon: String {
        switch self {
        case .touchID: "touchid"
        case .password: "lock.fill"
        case .open: "arrow.right"
        }
    }
}

/// Sign-in card: mark, gym name, one button. Requires Touch ID or the Mac password so others at the front desk
/// can't open the data. Eyes track the pointer.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var pointer: CGPoint?
    @State private var shown = false
    @State private var cue: OrbCue?

    var body: some View {
        let method = model.signInMethod
        ZStack {
            ConsoleGround(kind: .glass, grid: 88)
            VStack(spacing: 0) {
                Spacer(minLength: 40)
                VStack(spacing: 0) {
                    LivingEyes(size: 88, pointer: pointer, spot: .signIn, cue: cue)
                        .background { ScopeRing(size: 88).opacity(shown ? 1 : 0) }
                        // Ring sits 22pt outside the eyes, giving a 24pt inset to match the sides and foot.
                        .padding(.top, 46)
                    VStack(spacing: 8) {
                        Text(greeting).eyebrow(Theme.muted)
                        // Same title size as the data-failure screen; the two are a pair.
                        Text(model.firstName.map { "Welcome back, \($0)" } ?? "Welcome back")
                            .textStyle(.pageTitle).foregroundStyle(Theme.text)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text("Sign in to open \(model.workspace?.meta.workspace ?? "your gym").")
                            .textStyle(.body).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.top, 40).padding(.horizontal, 24)
                    .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 8)
                    VStack(spacing: 12) {
                        workspaceCard
                        // Stepper primary button, matching the gym name's width. Touch ID/lock icons lead; plain Sign In takes a trailing
                        // chevron like Continue.
                        Button { model.signIn() } label: {
                            HStack(spacing: 8) {
                                if method != .open { Glyph(method.icon, size: 15) }
                                Text(method.label)
                                if method == .open { Glyph("chevron.right", size: 10.5) }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(StepGoStyle())
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.signingIn)
                        if let m = model.signInMessage {
                            HStack(spacing: 8) {
                                StatusDot(color: Theme.caution, size: 6)
                                Text(m).textStyle(.label).foregroundStyle(Theme.caution)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(.horizontal, 24).padding(.top, 32).padding(.bottom, 24)
                    .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 14)
                }
                .frame(width: 460)
                .background {
                    // Same card treatment as Gym setup and the data-failure screen.
                    RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous).fill(Theme.card)
                        .shadow(color: Color.shade.opacity(0.22), radius: 28, y: 14)
                        .opacity(shown ? 1 : 0)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous)
                        .strokeBorder(Theme.edge, lineWidth: 1)
                        .opacity(shown ? 1 : 0)
                }
                Spacer(minLength: 40)
                footer.padding(.bottom, 26).opacity(shown ? 1 : 0)
            }
            .frame(maxWidth: .infinity)
        }
        .coordinateSpace(name: "entrance")
        .onContinuousHover(coordinateSpace: .named("entrance")) { phase in
            switch phase {
            case .active(let p): pointer = p
            case .ended: pointer = nil
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.55).delay(0.3)) { shown = true } }
        .onChange(of: model.signInMessage) { _, m in if m != nil { cue = OrbCue(clip: .worried) } }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: .now)
        return h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening"
    }

    private var workspaceCard: some View {
        HStack(spacing: 13) {
            Initials(name: model.workspace?.meta.workspace ?? "Ignitris", size: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.workspace?.meta.workspace ?? "Your gym").textStyle(.title).foregroundStyle(Theme.text).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(summary).textStyle(.label).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        // Stepper choice-card fill under the button's corners.
        .background(StepLook.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(StepLook.fieldEdge, lineWidth: 1))
    }

    private var summary: String {
        guard let ws = model.workspace else { return "" }
        let places = Format.plural(ws.meta.clubs.count, "location", "locations")
        return model.isSample ? "Sample data · \(places)" : places
    }

    private var footer: some View {
        HStack(spacing: 14) {
            if let l = model.ledger {
                HStack(spacing: 7) {
                    StatusDot(color: l.isIntact ? Theme.positive : Theme.negative, size: 5)
                    Text(l.isIntact ? "Audit trail intact" : "Audit trail broken").eyebrow(Theme.muted)
                }
            }
            Text("·").eyebrow(Theme.muted)
            Text("Your data stays on this Mac").eyebrow(Theme.muted)
        }
    }
}
