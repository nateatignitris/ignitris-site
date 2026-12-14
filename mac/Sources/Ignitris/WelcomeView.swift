import SwiftUI
import IgnitrisCore

/// First-run screen: product summary and two entry points on the left; the three steps as stacked slabs on the
/// right, each with a note in a ruled cell. Steps highlight in rotation.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.textScale) private var scale
    @State private var shown = false
    @State private var pointer: CGPoint?
    /// Greeting cue, played once after the page settles.
    @State private var hello: OrbCue?
    @State private var step = 0
    /// Hovering a step pauses the rotation.
    @State private var held = false

    /// Seconds each step stays highlighted.
    static let dwell: Double = 3.6

    static let steps: [(title: String, text: String)] = [
        ("Spot", "Who is on a free pass, who has stopped coming in, and who has asked to cancel."),
        ("Offer", "The best offer for each person, never past your limits. Bigger ones wait for your yes."),
        ("Prove", "A random few stay on what you offer today, so you can compare. Every gain is measured, not guessed."),
    ]

    /// Layout computed from available space.
    private struct Plan {
        var side: CGFloat
        var gap: CGFloat
        var stackWidth: CGFloat
        var left: CGFloat
        var top: CGFloat
        var noteWidth: CGFloat
    }

    var body: some View {
        ZStack {
            ConsoleGround(kind: .glass, grid: 0)
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let split = min(max(430, w * 0.4), 620)
                let plan = plan(width: w - split, height: h)
                let stack = IsoStack(lit: step, side: plan.side, gap: plan.gap)
                let size = CGSize(width: plan.stackWidth, height: stack.height)
                ZStack(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        // Compact column when the full one (444pt at standard text) won't fit. Chosen by height rather than ViewThatFits,
                        // because a view inside ViewThatFits can't participate in the launch flight and the eyes would jump.
                        intro(compact: h - 88 < 444 * max(scale, 1), room: split - (w < 1200 ? 52 : 64) - 36)
                        .padding(.leading, w < 1200 ? 52 : 64).padding(.trailing, 36)
                        // Clear of the ruled border top and bottom.
                        .padding(.vertical, 44)
                        .frame(width: split, height: h, alignment: .leading)
                        drawing(stack, plan: plan, size: size, width: w - split, height: h)
                            .opacity(shown ? 1 : 0)
                    }
                }
            }
        }
        .coordinateSpace(name: "entrance")
        .onContinuousHover(coordinateSpace: .named("entrance")) { phase in
            switch phase {
            case .active(let p): pointer = p
            case .ended: pointer = nil
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onAppear { withAnimation(.easeOut(duration: 0.6).delay(0.3)) { shown = true } }
        .task {
            try? await Task.sleep(for: .seconds(1.1))
            hello = OrbCue(clip: .delighted)
        }
        // Restart on hover end so the progress bar and timer stay in sync.
        .task(id: held) {
            guard !held, !reduceMotion, !AppModel.isSnapshot else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.dwell))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.5)) { step = (step + 1) % 3 }
            }
        }
    }

    private func intro(compact: Bool, room: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LivingEyes(size: compact ? 56 : 84, pointer: pointer, spot: .welcome, cue: hello)
                .background { if !compact { ScopeRing(size: 84).opacity(shown ? 1 : 0) } }
                // Ring extends 21pt past the eyes; include it in the block height so centring accounts for it.
                .padding(.top, compact ? 0 : 21)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    EyebrowTick()
                    Text("Ignitris for gyms").eyebrow(Theme.muted)
                }
                .padding(.top, compact ? 16 : 34)
                Text("Welcome to Ignitris")
                    .textStyle(compact ? .pageTitle : .display).foregroundStyle(Theme.text)
                    .lineLimit(2).minimumScaleFactor(0.7)
                    .padding(.top, compact ? 8 : 12)
                // Single measure so text, buttons and rule share a trailing edge. Capped to the column so large text in a small
                // window doesn't run under the drawing.
                let measure = min(372 * min(scale, 1.25), room)
                Text("Ignitris finds the people who are ready to join or about to leave, offers each one the right thing within limits you set, and proves what that earned you.")
                    .textStyle(.body).foregroundStyle(Theme.muted)
                    .frame(width: measure, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, compact ? 10 : 14)
                // Stepper buttons, as in Gym setup (which the first one opens).
                VStack(alignment: .leading, spacing: 10) {
                    Button { model.startSetup() } label: {
                        HStack(spacing: 6) {
                            Text(model.draftExists ? (model.draftName.map { "Continue Setting Up \($0)" } ?? "Continue Setting Up Your Gym") : "Set Up Your Gym")
                                .lineLimit(1).minimumScaleFactor(0.85)
                            Glyph("chevron.right", size: 10.5 * scale)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StepGoStyle())
                    .keyboardShortcut(.defaultAction)
                    Button { model.openSample() } label: { Text("Look Around a Sample Gym First").lineLimit(1).frame(maxWidth: .infinity) }
                        .buttonStyle(StepBackStyle())
                }
                .frame(width: measure)
                .padding(.top, compact ? 18 : 32)
                if !compact {
                    Text("4 short steps  ·  Saved as you go  ·  Stays on this Mac")
                        .font(.ig(12.5 * scale)).foregroundStyle(StepLook.faint)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: measure, alignment: .leading)
                        .padding(.top, 20)
                }
            }
            .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 8)
        }
    }

    /// Largest slab size that leaves every note readable, with a full slab of spacing so each top face stays visible.
    private func plan(width: CGFloat, height: CGFloat) -> Plan {
        let noteMin = 232 * min(scale, 1.3)
        let longest = CGFloat(Self.steps.map(\.text.count).max() ?? 90)
        var pick = Plan(side: 96, gap: 84, stackWidth: 96 * Iso.cx * 2 + 20, left: 30, top: 30, noteWidth: noteMin)
        for side in stride(from: CGFloat(232), through: 96, by: -4) {
            let stackWidth = side * Iso.cx * 2 + 20
            let noteWidth = min(400 * min(scale, 1.25), width - stackWidth - 30 - 34)
            // Estimated height of the longest note: heading plus wrapped lines.
            let line = max(120, noteWidth - 66)
            let lines = (longest * 6.4 * scale / line).rounded(.up)
            let noteHeight = 24 * scale + lines * 17 * scale
            // At least one slab apart, more if the notes need it.
            let gap = max(side * 0.88, noteHeight + 44)
            let stackHeight = side * Iso.cy * 2 + gap * 2 + side * 0.2 + 24
            pick = Plan(side: side, gap: gap, stackWidth: stackWidth, left: max(30, (width - stackWidth - noteWidth - 6) / 2 - 8),
                        top: max(26, (height - stackHeight) / 2), noteWidth: max(160, noteWidth))
            if noteWidth >= noteMin, stackHeight <= height - 52 { break }
        }
        return pick
    }

    /// The three slabs with leader-linked notes.
    private func drawing(_ stack: IsoStack, plan: Plan, size: CGSize, width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            stack.frame(width: plan.stackWidth).offset(x: plan.left, y: plan.top)
            ForEach(0..<3, id: \.self) { i in
                let c = stack.corner(i, in: size)
                StepNote(index: i, title: Self.steps[i].title, text: Self.steps[i].text, on: i == step, held: held)
                    .frame(width: plan.noteWidth, alignment: .leading)
                    .offset(x: plan.left + c.x + 6, y: plan.top + c.y - 7)
                    .onHover { inside in
                        held = inside
                        if inside { withAnimation(.easeInOut(duration: 0.3)) { step = i } }
                    }
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: step)
    }
}

/// Step note with a leader to its slab. All notes stay fully legible; the active one is marked by its bar and
/// white title, not by dimming the rest.
private struct StepNote: View {
    @Environment(\.textScale) private var scale
    let index: Int
    let title: String
    let text: String
    let on: Bool
    /// Hovered: countdown paused.
    var held = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Progress bar fill; the next step activates when it's full.
    @State private var fill: CGFloat = 1

    private func run() {
        guard on, !held, !reduceMotion, !AppModel.isSnapshot else {
            withAnimation(.easeOut(duration: 0.2)) { fill = 1 }
            return
        }
        var still = Transaction(); still.disablesAnimations = true
        withTransaction(still) { fill = 0 }
        withAnimation(.linear(duration: WelcomeView.dwell)) { fill = 1 }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Callout(length: 34).opacity(on ? 1 : 0.5).padding(.top, 4)
            HStack(alignment: .top, spacing: 14) {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 1.5).fill(Color.fg.opacity(0.16))
                    if on {
                        SheenBar(width: 3)
                            .mask(alignment: .top) { Rectangle().scaleEffect(x: 1, y: fill, anchor: .top) }
                    }
                }
                .frame(width: 3)
                .onAppear(perform: run)
                .onChange(of: on) { run() }
                .onChange(of: held) { run() }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("0\(index + 1)").eyebrow(Theme.muted)
                        Text(title).font(.ig(15 * scale, .medium))
                            .foregroundStyle(on ? Theme.text : Theme.text.opacity(0.74))
                    }
                    Text(text).textStyle(.label).foregroundStyle(on ? Theme.text.opacity(0.92) : Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, 12)
            .fixedSize(horizontal: false, vertical: true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
