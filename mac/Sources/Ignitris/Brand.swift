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

/// The logo. `gaze` is where the eyes look, each axis −1…1. `blink` is 0 open to 1 shut. `match` ties it to the
/// eyes on the next page, so one character flies from the opening to where it lands.
struct EyesMark: View {
    var size: CGFloat
    var gaze: CGSize = .zero
    var blink: CGFloat = 0
    /// How much blue light the mark gives off, 0…1.
    var glow: Double = 0.5
    var match: Namespace.ID? = nil

    var body: some View {
        EyesFace(gaze: gaze, blink: blink, glow: glow)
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

/// The drawing itself. It fills whatever square it is given, so it can grow and shrink smoothly in flight.
private struct EyesFace: View {
    var gaze: CGSize
    var blink: CGFloat
    var glow: Double

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            ZStack {
                if glow > 0 {
                    Circle().fill(MarkShape.blue).blur(radius: size * 0.28).opacity(glow * 0.5)
                }
                if gaze == .zero && blink == 0 && MarkArt.image != nil {
                    // At rest: the approved artwork itself, so the blue and the eyes are exact.
                    MarkArtwork(size: size)
                } else {
                    Circle().fill(MarkShape.blue)
                    // The eyes nearly fill the disc, so they only move a little, and a thin blue rim always stays.
                    HStack(spacing: size * MarkShape.eyeGap) { eye(size); eye(size) }
                        .scaleEffect(x: 1 - abs(gaze.width) * 0.06, y: 1)
                        .offset(x: gaze.width * size * 0.06, y: gaze.height * size * 0.045)
                        .frame(width: size, height: size)
                        .mask(Circle().padding(size * 0.035))
                }
            }
            .frame(width: size, height: size)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }

    private func eye(_ size: CGFloat) -> some View {
        Ellipse().fill(.white)
            .frame(width: size * MarkShape.eyeWidth, height: size * MarkShape.eyeHeight)
            .scaleEffect(x: 1, y: max(0.06, 1 - blink), anchor: .center)
    }
}

/// The mark, alive: it glances around and blinks now and then, and follows the pointer when one is given.
/// `pointer` is in the coordinate space named `space`.
struct LivingEyes: View {
    var size: CGFloat
    var pointer: CGPoint? = nil
    var space = "entrance"
    var match: Namespace.ID? = nil
    @State private var idle: CGSize = .zero
    @State private var blink: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let f = geo.frame(in: .named(space))
            let look = pointer.map { p in
                CGSize(width: max(-1, min(1, (p.x - f.midX) / 340)), height: max(-1, min(1, (p.y - f.midY) / 280)))
            } ?? idle
            EyesFace(gaze: look, blink: blink, glow: 0.7)
                .animation(.spring(response: 0.3, dampingFraction: 0.78), value: look)
        }
        .brandMatched(match)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 2.4...4.8)))
                if Task.isCancelled { break }
                if reduceMotion || Bool.random() {
                    await blinkOnce()
                } else {
                    idle = CGSize(width: Double.random(in: -1...1), height: Double.random(in: -0.6...0.5))
                    try? await Task.sleep(for: .seconds(0.9))
                    idle = .zero
                }
            }
        }
    }

    private func blinkOnce() async {
        withAnimation(.easeIn(duration: 0.07)) { blink = 1 }
        try? await Task.sleep(for: .seconds(0.09))
        withAnimation(.easeOut(duration: 0.13)) { blink = 0 }
    }
}

// MARK: Opening

/// Plays once when Ignitris opens: the eyes appear, look around, blink, look at you, and then fly to the page
/// that follows. A click or any key skips it.
struct IntroView: View {
    let done: () -> Void
    @Environment(\.brandSpace) private var ns
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var gaze: CGSize = .zero
    @State private var blink: CGFloat = 0
    @State private var hop: CGFloat = 0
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
            EyesMark(size: 148, gaze: gaze, blink: blink, glow: 0.9, match: ns)
                .scaleEffect(shown ? 1 : 0.35)
                .opacity(shown ? 1 : 0)
                .offset(y: -hop)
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
        withAnimation(.spring(response: 0.62, dampingFraction: 0.6)) { shown = true }
        // The scope draws itself around the eyes, and a lit arc goes once round it while they look about.
        withAnimation(.easeOut(duration: 0.9).delay(0.15)) { drawn = 1 }
        withAnimation(.easeInOut(duration: 2.3).delay(0.3)) { sweep = 270 }
        await pause(0.7)
        withAnimation(.easeInOut(duration: 0.3)) { gaze = CGSize(width: -1, height: 0.15) }
        await pause(0.55)
        withAnimation(.easeInOut(duration: 0.36)) { gaze = CGSize(width: 1, height: -0.25) }
        await pause(0.6)
        withAnimation(.easeIn(duration: 0.07)) { blink = 1 }
        await pause(0.09)
        withAnimation(.easeOut(duration: 0.13)) { blink = 0 }
        await pause(0.22)
        withAnimation(.spring(response: 0.34, dampingFraction: 0.62)) { gaze = .zero; hop = 12 }
        await pause(0.17)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) { hop = 0 }
        await pause(0.36)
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

    var body: some View {
        let method = model.signInMethod
        ZStack {
            ConsoleGround(kind: .glass, grid: 88)
            VStack(spacing: 0) {
                Spacer(minLength: 40)
                VStack(spacing: 0) {
                    LivingEyes(size: 88, pointer: pointer, match: ns)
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
