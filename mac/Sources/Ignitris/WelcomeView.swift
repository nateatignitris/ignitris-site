import SwiftUI
import IgnitrisCore

/// The first thing a new person sees after the opening, laid out like a drawing: on the left what Ignitris is and
/// two ways in; on the right its three steps as slabs, one a full slab above the next, each with a note in its own
/// ruled cell. One step is lit at a time.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.textScale) private var scale
    @State private var shown = false
    @State private var pointer: CGPoint?
    /// Glad to meet you: it lights up once, after the page has settled.
    @State private var hello: OrbCue?
    @State private var step = 0
    /// Set when the person points at a step, so it stays lit while they read.
    @State private var held = false

    /// How long each step stays lit before the next one takes over.
    static let dwell: Double = 3.6

    static let steps: [(title: String, text: String)] = [
        ("Spot", "Who is on a free pass, who has stopped coming in, and who has asked to cancel."),
        ("Offer", "The best offer for each person, never past your limits. Bigger ones wait for your yes."),
        ("Prove", "A random few stay on what you offer today, so you can compare. Every gain is measured, not guessed."),
    ]

    /// Where the drawing puts things, worked out from the room it has.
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
                // A rule above each note, so each one sits at the top of its own cell.
                let rules = (0..<3).map { i in plan.top + stack.corner(i, in: size).y - 36 }
                ZStack(alignment: .topLeading) {
                    Frame(split: split, rules: rules).opacity(shown ? 0.4 : 0)
                    HStack(spacing: 0) {
                        // The compact column when the full one (444 points tall at the standard text size) won't fit.
                        // Worked out from the height, not picked by trying both: a view inside a pick-what-fits
                        // container can't take part in the flight from the opening, and the eyes would jump.
                        intro(compact: h - 88 < 444 * max(scale, 1))
                        .padding(.leading, w < 1200 ? 52 : 64).padding(.trailing, 36)
                        // Kept clear of the ruled border at the top and the foot.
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
        // Starts afresh whenever the person stops pointing at a step, so the lit bar and the clock agree.
        .task(id: held) {
            guard !held, !reduceMotion, !AppModel.isSnapshot else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.dwell))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.5)) { step = (step + 1) % 3 }
            }
        }
    }

    private func intro(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LivingEyes(size: compact ? 56 : 84, pointer: pointer, spot: .welcome, cue: hello)
                .background { if !compact { ScopeRing(size: 84).opacity(shown ? 1 : 0) } }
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
                Text("Ignitris finds the people who are ready to join or about to leave, offers each one the right thing within limits you set, and proves what that earned you.")
                    .textStyle(.body).foregroundStyle(Theme.muted)
                    .frame(maxWidth: 400 * min(scale, 1.25), alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, compact ? 10 : 14)
                // Both buttons take the width of the wider one, at any text size.
                VStack(alignment: .leading, spacing: 10) {
                    Button { model.startSetup() } label: {
                        HStack(spacing: 10) {
                            Text(model.draftExists ? (model.draftName.map { "Continue Setting Up \($0)" } ?? "Continue Setting Up Your Gym") : "Set Up Your Gym")
                            Image(systemName: "arrow.right").font(.system(size: 12 * scale, weight: .medium))
                        }
                        .frame(minWidth: 250, maxWidth: .infinity)
                    }
                    .buttonStyle(.primaryAction).controlSize(compact ? .large : .extraLarge)
                    .buttonIcon(.trailing)
                    .keyboardShortcut(.defaultAction)
                    Button { model.openSample() } label: { Text("Look Around a Sample Gym First").frame(minWidth: 250, maxWidth: .infinity) }
                        .buttonStyle(.secondaryAction).controlSize(compact ? .large : .extraLarge)
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.top, compact ? 18 : 34)
                if !compact {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { specs }
                        VStack(alignment: .leading, spacing: 8) { specs }
                    }
                    .padding(.top, 30)
                }
            }
            .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 8)
        }
    }

    @ViewBuilder private var specs: some View {
        Spec(text: "Setup takes 4 short steps")
        Spec(text: "Saved as you go")
        Spec(text: "Stays on this Mac")
    }

    /// The largest slabs that leave every note room to be read. A slab stands a full slab above the next, so every
    /// top face and its icon is in clear view.
    private func plan(width: CGFloat, height: CGFloat) -> Plan {
        let noteMin = 232 * min(scale, 1.3)
        let longest = CGFloat(Self.steps.map(\.text.count).max() ?? 90)
        var pick = Plan(side: 96, gap: 84, stackWidth: 96 * Iso.cx * 2 + 20, left: 30, top: 30, noteWidth: noteMin)
        for side in stride(from: CGFloat(232), through: 96, by: -4) {
            let stackWidth = side * Iso.cx * 2 + 20
            let noteWidth = min(400 * min(scale, 1.25), width - stackWidth - 30 - 34)
            // A rough height for the longest note: its heading and its wrapped lines.
            let line = max(120, noteWidth - 66)
            let lines = (longest * 6.4 * scale / line).rounded(.up)
            let noteHeight = 24 * scale + lines * 17 * scale
            // A full slab apart, and further when the notes need the room.
            let gap = max(side * 0.88, noteHeight + 44)
            let stackHeight = side * Iso.cy * 2 + gap * 2 + side * 0.2 + 24
            pick = Plan(side: side, gap: gap, stackWidth: stackWidth, left: max(30, (width - stackWidth - noteWidth - 6) / 2 - 8),
                        top: max(26, (height - stackHeight) / 2), noteWidth: max(160, noteWidth))
            if noteWidth >= noteMin, stackHeight <= height - 52 { break }
        }
        return pick
    }

    /// The three slabs with a note beside each, joined to it by a hairline.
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

/// The ruled lines of the drawing: a border, an upright between the two halves, and a rule across the right half
/// between each pair of notes.
private struct Frame: View {
    let split: CGFloat
    let rules: [CGFloat]
    var body: some View {
        Canvas { ctx, size in
            let inset: CGFloat = 22
            var p = Path()
            p.addRect(CGRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2))
            p.move(to: CGPoint(x: split, y: inset)); p.addLine(to: CGPoint(x: split, y: size.height - inset))
            ctx.stroke(p, with: .color(.white.opacity(0.1)), lineWidth: 1)
            var cells = Path(), ticks = Path()
            for y in rules where y > inset + 20 && y < size.height - inset - 20 {
                cells.move(to: CGPoint(x: split, y: y.rounded() + 0.5)); cells.addLine(to: CGPoint(x: size.width - inset, y: y.rounded() + 0.5))
                // A small cross where the rule meets the upright and the border, as on a drawing sheet.
                for x in [split, size.width - inset] {
                    ticks.move(to: CGPoint(x: x - 5, y: y.rounded() + 0.5)); ticks.addLine(to: CGPoint(x: x + 5, y: y.rounded() + 0.5))
                    ticks.move(to: CGPoint(x: x, y: y - 5)); ticks.addLine(to: CGPoint(x: x, y: y + 5))
                }
            }
            for k in 0...8 {
                let y = inset + (size.height - inset * 2) * CGFloat(k) / 8
                ticks.move(to: CGPoint(x: split - 4, y: y)); ticks.addLine(to: CGPoint(x: split + 4, y: y))
            }
            ctx.stroke(cells, with: .color(.white.opacity(0.075)), lineWidth: 1)
            ctx.stroke(ticks, with: .color(.white.opacity(0.24)), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A note beside a slab: a hairline from the slab, the lit bar, the step and what it does. Every note is easy to
/// read whether or not its slab is lit; the lit one is marked by its bar and its white title, not by dimming the rest.
private struct StepNote: View {
    @Environment(\.textScale) private var scale
    let index: Int
    let title: String
    let text: String
    let on: Bool
    /// The person is pointing at a step, so nothing is counting down.
    var held = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How much of the lit bar is filled. It fills while the step is lit, and the next step lights when it is full.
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
                    RoundedRectangle(cornerRadius: 1.5).fill(.white.opacity(0.16))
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

private struct Spec: View {
    let text: String
    var body: some View {
        HStack(spacing: 7) {
            Rectangle().fill(Theme.lineStrong).frame(width: 10, height: 1)
            Text(text).eyebrow(Theme.muted)
        }
        .fixedSize()
    }
}
