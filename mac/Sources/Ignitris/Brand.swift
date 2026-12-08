import SwiftUI
import IgnitrisCore

// The Ignitris character: a blue circle with two white eyes. Far away it reads as one eye; close up it is a face.
// It opens the app, looks around, and then follows the pointer on the sign-in page.

private struct BrandSpaceKey: EnvironmentKey {
    nonisolated(unsafe) static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    /// Shared by the opening animation and the page it lands on, so the eyes fly from one to the other.
    var brandSpace: Namespace.ID? {
        get { self[BrandSpaceKey.self] }
        set { self[BrandSpaceKey.self] = newValue }
    }
}

extension View {
    /// Ties this view to the eyes of the opening animation, when there is one.
    @ViewBuilder func brandMatched(_ ns: Namespace.ID?) -> some View {
        if let ns { matchedGeometryEffect(id: "ignitris.eyes", in: ns) } else { self }
    }
}

/// The logo, see-through eyes and all. `gaze` is where the eyes look, each axis −1…1. `act` plays one of the
/// approved animations; `blinkAt` starts a blink. `match` ties it to the eyes on the next page, so one character
/// flies from the opening to where it lands.
struct EyesMark: View {
    var size: CGFloat
    var gaze: CGSize = .zero
    /// How much blue light the mark gives off, 0…1.
    var glow: Double = 0.5
    var act: OrbAct? = nil
    var blinkAt: Date? = nil
    var match: Namespace.ID? = nil

    var body: some View {
        OrbView(size: size, gaze: act == nil ? gaze : .zero, glow: glow, act: act, blinkAt: blinkAt)
            .brandMatched(match)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The mark's shape, measured from the logo file: a flat blue disc with two tall oval eyes, all as fractions of
/// the disc's width. Every drawing of the character uses these, so the opening, sign in and the top bar match.
/// The approved artwork of the mark (Resources/Brand/ignitris-mark.png): a blue disc with the eyes left clear.
/// Wherever the mark is still it is this picture over a white circle; the drawing is only for frames that move.
enum MarkArt {
    nonisolated(unsafe) static let image: NSImage? = {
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

/// The approved artwork at `size`: the picture over a white circle, so its clear eyes read white on any ground.
/// Falls back to the drawing if the picture is missing.
struct MarkArtwork: View {
    let size: CGFloat
    var body: some View {
        Group {
            if let art = MarkArt.image {
                ZStack {
                    Circle().fill(.white).padding(size * 0.06)
                    Image(nsImage: art).resizable().interpolation(.high).antialiased(true)
                }
            } else {
                ZStack {
                    Circle().fill(MarkShape.blue)
                    HStack(spacing: size * MarkShape.eyeGap) {
                        Ellipse().fill(.white).frame(width: size * MarkShape.eyeWidth, height: size * MarkShape.eyeHeight)
                        Ellipse().fill(.white).frame(width: size * MarkShape.eyeWidth, height: size * MarkShape.eyeHeight)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

enum MarkShape {
    static let blue = Color(hex: 0x007BFF)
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
    var match: Namespace.ID? = nil
    var cue: OrbCue? = nil
    @State private var idle: CGSize = .zero
    @State private var player = OrbPlayer()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let f = geo.frame(in: .named(space))
            let look = pointer.map { p in
                CGSize(width: max(-1, min(1, (p.x - f.midX) / 340)), height: max(-1, min(1, (p.y - f.midY) / 280)))
            } ?? idle
            OrbView(size: size, gaze: player.act == nil ? look : .zero, glow: 0.7, act: player.act, blinkAt: player.blinkAt)
        }
        .brandMatched(match)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .onChange(of: cue) { _, c in
            if let c, !reduceMotion { player.play(c.clip) }
        }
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

/// Plays the character's animations and blinks, one at a time, and says when each is over.
@MainActor @Observable
final class OrbPlayer {
    private(set) var act: OrbAct?
    private(set) var blinkAt: Date?
    private var token = 0

    /// Plays `clip`, from `from` seconds in, then `then` round and round if given. Calls `done` when it ends.
    func play(_ clip: OrbClip, from: Double = 0, then: OrbClip? = nil, done: (() -> Void)? = nil) {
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

    func stop() { token += 1; act = nil }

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
/// the Mac it falls asleep, and wakes when they come back. Arriving from sign in, it lands.
struct TopBarMark: View {
    var size: CGFloat
    @Environment(AppModel.self) private var model
    @Environment(\.brandSpace) private var ns
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var player = OrbPlayer()
    @State private var asleep = false

    var body: some View {
        EyesMark(size: size, glow: 0, act: player.act, match: ns)
            .onAppear {
                // Just signed in: it flies up from the sign-in page, and this is the end of its launch.
                if !reduceMotion, let t = model.enteredAt, Date.now.timeIntervalSince(t) < 1.5 {
                    player.play(.launch, from: 0.5)
                }
            }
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
                        player.play(.wakeUp)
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

/// Plays once when Ignitris opens: the character is asleep, stirs, yawns, opens its eyes and perks up, then flies
/// to the page that follows. A click or any key skips it.
struct IntroView: View {
    let done: () -> Void
    @Environment(\.brandSpace) private var ns
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var player = OrbPlayer()
    /// How much of the scope around the eyes has been drawn, 0…1.
    @State private var drawn: CGFloat = 0
    /// Where the lit arc is on the scope, in degrees.
    @State private var sweep: Double = -90
    @State private var leaving = false
    @State private var finished = false
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            ConsoleGround(kind: .glass, glow: false, grid: 0)
            // Light, not colour: the only blue on the screen is the character itself.
            RadialGradient(colors: [.white.opacity(0.085), .white.opacity(0.025), .clear], center: .center, startRadius: 0, endRadius: 360)
                .frame(width: 720, height: 720)
                .opacity(shown ? 1 : 0)
            Scope(drawn: drawn, sweep: sweep)
                .frame(width: 520, height: 520)
                .scaleEffect(leaving ? 1.45 : 1)
                .opacity(leaving ? 0 : 1)
            EyesMark(size: 148, glow: 0.9, act: player.act, match: ns)
                .scaleEffect(shown ? 1 : 0.35)
                .opacity(shown ? 1 : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress { _ in finish(); return .handled }
        .task {
            focused = true
            await play()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ignitris")
    }

    private func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    private func play() async {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.3)) { shown = true; drawn = 1 }
            await pause(0.6)
            finish()
            return
        }
        // The frames are read off the main thread first (a fraction of a second), so nothing stutters.
        _ = await Task.detached(priority: .userInitiated) { OrbLibrary.clips.count }.value
        // It is asleep when it appears.
        let wake = OrbLibrary.duration(.wakeUp)
        player.play(.wakeUp)
        withAnimation(.spring(response: 0.62, dampingFraction: 0.8)) { shown = true }
        // The scope draws itself around it, and a lit arc goes once round while it wakes.
        withAnimation(.easeOut(duration: 0.9).delay(0.15)) { drawn = 1 }
        withAnimation(.easeInOut(duration: max(1, wake - 0.6)).delay(0.3)) { sweep = 270 }
        await pause(max(0.5, wake - 0.15))
        // The scope opens out and lets go as the eyes leave for the next page.
        withAnimation(.easeIn(duration: 0.3)) { leaving = true }
        await pause(0.16)
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        done()
    }
}

/// The drawing around the eyes while Ignitris opens: two hairline rings, marks at the compass points, and one lit
/// arc that goes round. It says "watching" without a word.
private struct Scope: View {
    var drawn: CGFloat
    var sweep: Double

    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: drawn)
                .stroke(.white.opacity(0.24), lineWidth: 1)
                .frame(width: 252, height: 252).rotationEffect(.degrees(-90))
            Circle().trim(from: 0, to: drawn)
                .stroke(.white.opacity(0.16), style: StrokeStyle(lineWidth: 1, dash: [2, 7]))
                .frame(width: 344, height: 344).rotationEffect(.degrees(90))
            Circle().trim(from: 0, to: 0.13)
                .stroke(Theme.sheen(.topLeading, .bottomTrailing), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .frame(width: 252, height: 252).rotationEffect(.degrees(sweep))
                .opacity(Double(drawn))
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                var marks = Path(), long = Path(), corners = Path()
                for k in 0..<4 {
                    let a = CGFloat(k) * .pi / 2
                    let dx = cos(a), dy = sin(a)
                    marks.move(to: CGPoint(x: c.x + dx * 118, y: c.y + dy * 118)); marks.addLine(to: CGPoint(x: c.x + dx * 134, y: c.y + dy * 134))
                    long.move(to: CGPoint(x: c.x + dx * 180, y: c.y + dy * 180)); long.addLine(to: CGPoint(x: c.x + dx * 256, y: c.y + dy * 256))
                    // A small cross at each corner of the square the scope sits in.
                    let q = CGPoint(x: c.x + (k < 2 ? -1 : 1) * 214, y: c.y + (k % 2 == 0 ? -1 : 1) * 214)
                    corners.move(to: CGPoint(x: q.x - 5, y: q.y)); corners.addLine(to: CGPoint(x: q.x + 5, y: q.y))
                    corners.move(to: CGPoint(x: q.x, y: q.y - 5)); corners.addLine(to: CGPoint(x: q.x, y: q.y + 5))
                }
                for k in 0..<24 where k % 6 != 0 {
                    let a = CGFloat(k) * .pi / 12
                    marks.move(to: CGPoint(x: c.x + cos(a) * 122, y: c.y + sin(a) * 122)); marks.addLine(to: CGPoint(x: c.x + cos(a) * 126, y: c.y + sin(a) * 126))
                }
                ctx.stroke(marks, with: .color(.white.opacity(0.5)), lineWidth: 1)
                ctx.stroke(long, with: .color(.white.opacity(0.14)), lineWidth: 1)
                ctx.stroke(corners, with: .color(.white.opacity(0.3)), lineWidth: 1)
            }
            .opacity(Double(drawn))
        }
        .accessibilityHidden(true)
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
    @Environment(\.brandSpace) private var ns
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
                    LivingEyes(size: 88, pointer: pointer, match: ns, cue: cue)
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
                                Image(systemName: method.icon).font(.system(size: 15, weight: .medium))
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
                    .shadow(color: .black.opacity(0.45), radius: 44, y: 22)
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
        .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.1)))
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
