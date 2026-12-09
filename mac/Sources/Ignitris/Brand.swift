import SwiftUI
import IgnitrisCore

// The Ignitris character: a blue circle with two white eyes. Far away it reads as one eye; close up it is a face.
// It opens the app, looks around, and then follows the pointer on the sign-in page.

/// Where a screen keeps the character. When the screen changes, one character flies from the old spot to the new
/// one (RootView draws it), and each screen's own character shows only once it has landed.
enum BrandSpot: Hashable {
    case intro, welcome, signIn, topBar, setup
    /// Not a place: while the character is flying, no screen shows its own.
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
    /// The one spot whose character may show; nil shows them all (screens drawn on their own, as in snapshots).
    var brandOnly: BrandSpot? {
        get { self[BrandOnlyKey.self] }
        set { self[BrandOnlyKey.self] = newValue }
    }
}

extension View {
    /// Marks this as a screen's place for the character, so it can fly here and from here.
    @ViewBuilder func brandSpot(_ spot: BrandSpot?) -> some View {
        if let spot { modifier(BrandSpotMark(spot: spot)) } else { self }
    }
}

private struct BrandSpotMark: ViewModifier {
    let spot: BrandSpot
    @Environment(\.brandOnly) private var only
    func body(content: Content) -> some View {
        content
            // Shown and hidden at once, never faded: the flying character is standing in for it.
            .opacity(only == nil || only == spot ? 1 : 0)
            .animation(nil, value: only)
            .anchorPreference(key: BrandSpotKey.self, value: .bounds) { [spot: $0] }
    }
}

/// The logo, see-through eyes and all. `gaze` is where the eyes look, each axis −1…1. `act` plays one of the
/// approved animations; `blinkAt` starts a blink. `spot` marks it as a screen's place for the character, so it flies
/// between screens.
struct EyesMark: View {
    var size: CGFloat
    var gaze: CGSize = .zero
    /// How much blue light the mark gives off, 0…1.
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

/// The mark's shape, measured from the logo file: a flat blue disc with two tall oval eyes, all as fractions of
/// the disc's width. Every drawing of the character uses these, so the opening, sign in and the top bar match.
/// The approved artwork of the mark (Resources/Brand/ignitris-mark.png): a blue disc with the eyes left clear.
/// Wherever the mark is still it is this picture over a white circle; the drawing is only for frames that move.
enum MarkArt {
    static let image: NSImage? = {
        if let u = Bundle.main.url(forResource: "ignitris-mark", withExtension: "png", subdirectory: "Brand"),
           let i = NSImage(contentsOf: u) { return i }
        #if DEBUG
        // A development build runs from .build, beside the sources.
        let mac = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return NSImage(contentsOf: mac.appendingPathComponent("Resources/Brand/ignitris-mark.png"))
        #else
        return nil
        #endif
    }()
}

/// The approved artwork at `size`. Its eyes are clear: whatever it sits on shows through them, so on white paper
/// they read white and on a toned page they take the page's tone. Falls back to the drawing if the picture is missing.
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
    /// From one eye's centre to the other's is twice this.
    static let eyeCentre: CGFloat = 0.23
    static var eyeGap: CGFloat { eyeCentre * 2 - eyeWidth }
}

/// The mark, alive: it blinks and glances now and then, looks about once in a while, and follows the pointer
/// when one is given. `pointer` is in the coordinate space named `space`. A new `cue` plays that animation once.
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
            // While another character is flying in to take its place it looks straight ahead, as that one does;
            // once it is showing, its eyes turn to the pointer.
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
                    // Now and then, when no one is pointing, it has a proper look round.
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

/// Plays the app's cues (an offer approved, setup finished…) on this character, once it is the one showing: a cue
/// sent while the character is still flying in waits for it to land.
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
            // A cue sent as this page came in (locking, setup finished) is this character's to play.
            .onAppear {
                if let c = model.orbCue, Date.now.timeIntervalSince(c.at) < 1 { take(c) }
            }
            .onChange(of: showing) { _, now in
                guard now, let c = waiting else { return }
                waiting = nil
                guard Date.now.timeIntervalSince(c.at) < 4 else { return }
                Task { @MainActor in
                    // A breath after landing, so the character arrives before it reacts.
                    try? await Task.sleep(for: .seconds(0.15))
                    player.play(c)
                }
            }
    }
}

/// Click the character and it laughs. The drawing itself lets clicks through, so a round target sits over it.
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

/// The small character beside the setup steps. It reads the member file when one is chosen.
struct SetupMark: View {
    var size: CGFloat
    @State private var player = OrbPlayer()

    var body: some View {
        EyesMark(size: size, glow: 0.35, act: player.act, spot: .setup)
            .playsCues(player, spot: .setup)
    }
}

/// Plays the character's animations and blinks, one at a time, and says when each is over.
@MainActor @Observable
final class OrbPlayer {
    private(set) var act: OrbAct?
    private(set) var blinkAt: Date?
    /// The eyes are gliding back to the middle before an animation starts.
    private(set) var settling = false
    /// The live eyes are looking somewhere other than straight ahead. Every animation starts looking ahead, so the
    /// eyes glide there first instead of jumping.
    var looking = false
    private var token = 0

    /// Plays `clip`, from `from` seconds in, then `then` round and round if given. Calls `done` when it ends.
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

    /// Plays a cue: from where it says, then its next clip once, if it has one.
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

/// The mark in the top bar. It stays the still logo while someone is working; after a few minutes with no one at
/// the Mac it falls asleep, and wakes when they come back.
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

/// The character worried, once, a moment after it appears; then the still logo.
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

// MARK: Opening

/// Plays once when Ignitris opens, while the app gets ready: a ring fills round the character, its eyes riding round
/// with it; it stalls, it pushes, the ring closes and it hops. Then it flies to the page that follows. It can't be
/// skipped.
struct IntroView: View {
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var player = OrbPlayer()
    @State private var finished = false

    var body: some View {
        ZStack {
            ConsoleGround(kind: .glass, glow: false, grid: 0)
            // Light, not colour: the only blue on the screen is the character itself.
            RadialGradient(colors: [.white.opacity(0.085), .white.opacity(0.025), .clear], center: .center, startRadius: 0, endRadius: 360)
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
        // The frames are read off the main thread first (a fraction of a second), so nothing stutters.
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

/// A faint ring round the character on the way in (sign in, welcome, a problem with the data), so those screens
/// read as one piece with the opening.
struct ScopeRing: View {
    /// The size of the eyes it goes round.
    var size: CGFloat
    var body: some View {
        // A single faint hairline round the mark. The approved look has no ticks or moving arcs.
        Circle().stroke(.white.opacity(0.09), lineWidth: 1)
            .frame(width: size * 1.5, height: size * 1.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: Sign in

/// How the person proves it is them when Ignitris opens.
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

/// The door into a gym's data: a pane of frosted glass with the eyes, the gym and one button. Ignitris asks for the
/// Mac's Touch ID or password, so someone else at the front desk can't open it. The eyes follow the pointer.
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
                        .padding(.top, 54)
                    VStack(spacing: 8) {
                        Text(greeting).eyebrow(Theme.muted)
                        Text(model.firstName.map { "Welcome back, \($0)" } ?? "Welcome back")
                            .textStyle(.display).foregroundStyle(Theme.text)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text("Sign in to open \(model.workspace?.meta.workspace ?? "your gym").")
                            .textStyle(.body).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.top, 40).padding(.horizontal, 28)
                    .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 8)
                    VStack(spacing: 10) {
                        workspaceCard
                        Button { model.signIn() } label: {
                            HStack(spacing: 10) {
                                Glyph(method.icon, size: 15)
                                Text(method.label)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.primaryAction).controlSize(.extraLarge)
                        .buttonIcon(.leading)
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
                    .padding(.horizontal, 22).padding(.top, 30).padding(.bottom, 22)
                    .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 14)
                }
                .frame(width: 460)
                .background {
                    // The pane: lighter than the glass behind it, with an edge that catches the light.
                    // Frosted, so the light behind the window softens as it passes through the pane.
                    ZStack {
                        RoundedRectangle(cornerRadius: 30, style: .continuous).fill(.ultraThinMaterial)
                        RoundedRectangle(cornerRadius: 30, style: .continuous).fill(.white.opacity(0.06))
                        RoundedRectangle(cornerRadius: 30, style: .continuous)
                            .fill(LinearGradient(colors: [.white.opacity(0.11), .white.opacity(0)], startPoint: .top, endPoint: .center))
                    }
                    .shadow(color: Color.shade.opacity(0.45), radius: 44, y: 22)
                    .opacity(shown ? 1 : 0)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.4), .white.opacity(0.1), .white.opacity(0.06)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1)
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
        // It didn't work: the character is worried with you.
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
        // 8, as the Sign In button below it: the card is 30 with 22 of padding, so what sits in it is 30 − 22 = 8.
        // Sunk into the pane in the dark look; in the light one a paler inset, as a field is. Black on the light
        // pane read as a grey slab.
        .background(Zinc.pair(dark: (0, 0, 0), light: (1, 1, 1), opacity: 0.28, lightOpacity: 0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.fg.opacity(0.1)))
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
