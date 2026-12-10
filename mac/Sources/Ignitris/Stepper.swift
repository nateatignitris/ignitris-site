import SwiftUI

// The look of every form in Ignitris: setup, Getting started and the sheets. One card with 28-point corners. At its
// top, a grey track of the steps: a done step is a filled circle with a tick, the current one a raised pill, the
// ones still to come faint numbers. Under it, one short question with a grey line, then its fields. Back sits on
// the left of the foot and Continue, the one dark pill, on the right. A new step slides in with a spring.

enum StepLook {
    static let track = Color(dark: 0x18181B, light: 0xF4F4F5)
    static let raised = Color(dark: 0x27272A, light: 0xFFFFFF)
    static let raisedEdge = Color(dark: 0x3F3F46, light: 0xE4E4E7)
    /// A done step's circle and the Continue pill.
    static let done = Color(dark: 0xFAFAFA, light: 0x18181B)
    static let doneInk = Color(dark: 0x09090B, light: 0xFFFFFF)
    static let field = Color(dark: 0x18181B, light: 0xF4F4F5)
    static let fieldEdge = Color(dark: 0x27272A, light: 0xE4E4E7)
    static let chosen = Color(dark: 0x1C1C1F, light: 0xFFFFFF)
    static let chosenEdge = Color(dark: 0x52525B, light: 0xA1A1AA)
    static let back = Color(dark: 0x18181B, light: 0xFFFFFF)
    static let backEdge = Color(dark: 0x2A2A2F, light: 0xE4E4E7)
    /// The steps still to come, and the question count. Quiet, but still easy to read: 5 to 1 against the card in
    /// both looks. (At 0x71717A and 0x8A8A93 it was nearer 3 to 1.)
    static let faint = Color(dark: 0x8B8B94, light: 0x6B6B74)
    /// A box to type in: a shade off the card in the dark look, white with a clear edge in the light one, so it never
    /// reads as switched off.
    static let input = Color(dark: 0x18181B, light: 0xFFFFFF)
    static let inputEdge = Color(dark: 0x2E2E33, light: 0xD4D4D8)

    static let radius: CGFloat = 28
    /// The spring a new step slides in with.
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.9)
}

/// The card a form sits in.
struct StepCard<Content: View>: View {
    var shadow = true
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous)
        content
            .padding(8)
            .environment(\.inStepper, true)
            .background(Theme.card, in: shape)
            .overlay(shape.strokeBorder(Theme.edge, lineWidth: 1))
            // One shape casts the shadow. Without this the words and pills inside each cast their own, as smudges.
            .compositingGroup()
            .shadow(color: Color.shade.opacity(shadow ? 0.22 : 0), radius: 28, y: 14)
    }
}

/// The steps on a grey track. A step already reached can be clicked to go back to it.
struct StepTrack: View {
    let names: [String]
    let current: Int
    /// The furthest step that may be opened. Nil: none can be clicked.
    var reached: Int? = nil
    /// Which steps are done, when that isn't simply the ones before the current one.
    var done: Set<Int>? = nil
    var go: ((Int) -> Void)? = nil
    @Namespace private var pill
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(named: true)
            row(named: false)
        }
        .padding(4)
        .background(StepLook.track, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .animation(reduceMotion ? nil : StepLook.spring, value: current)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Steps")
    }

    private func row(named: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(names.indices, id: \.self) { i in step(i, named: named || i == current) }
        }
    }

    private func step(_ i: Int, named: Bool) -> some View {
        let done = self.done.map { $0.contains(i) } ?? (i < current), on = i == current
        let open = go != nil && !on && i <= (reached ?? -1)
        let disc = (20 * min(scale, 1.25)).rounded()
        return Button { if open { go?(i) } } label: {
            HStack(spacing: 8) {
                ZStack {
                    if done {
                        Circle().fill(StepLook.done)
                        Glyph("checkmark", size: disc * 0.42).foregroundStyle(StepLook.doneInk)
                    } else {
                        Circle().strokeBorder(on ? Theme.text : StepLook.faint, lineWidth: 1.5)
                        Text("\(i + 1)").font(.ig(disc * 0.55, .medium, mono: true))
                            .foregroundStyle(on ? Theme.text : StepLook.faint)
                    }
                }
                .frame(width: disc, height: disc)
                if named {
                    Text(names[i]).font(.ig(13.5 * scale, .medium)).tracking(-0.1)
                        .foregroundStyle(done || on ? Theme.text : StepLook.faint)
                        .lineLimit(1).fixedSize()
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: (40 * min(scale, 1.25)).rounded())
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(StepLook.raised)
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(StepLook.raisedEdge, lineWidth: 1))
                        .shadow(color: Color.shade.opacity(0.18), radius: 4, y: 2)
                        .matchedGeometryEffect(id: "on", in: pill)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        // Never greyed by the system: the step's own colours already say which can be opened.
        .allowsHitTesting(open)
        .help(open ? "Open \(names[i])" : "")
        .accessibilityLabel("Step \(i + 1) of \(names.count), \(names[i])\(on ? ", current" : done ? ", done" : "")")
    }
}

/// The question of a step: a small count, the question, and one grey line about it.
struct StepHeading: View {
    var count: String? = nil
    let title: String
    var sub: String? = nil
    /// The title's size: 21 in a sheet, larger where the question has a whole page to itself.
    var size: CGFloat = 21
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let count {
                Text(count.uppercased()).font(.ig(12 * scale, .regular, mono: true)).tracking(0.3)
                    .foregroundStyle(StepLook.faint)
                    .padding(.bottom, 8)
            }
            Text(title).font(.ig(size * scale, .medium)).tracking(-0.012 * size).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let sub {
                Text(sub).font(.ig(14 * scale)).foregroundStyle(Theme.muted).lineSpacing(2)
                    .frame(maxWidth: 600, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// True inside a stepper card or sheet, where boxes to type in take the stepper's softer corners.
private struct InStepperKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var inStepper: Bool {
        get { self[InStepperKey.self] }
        set { self[InStepperKey.self] = newValue }
    }
}

// MARK: Buttons

/// Continue: the one pill in the logo's blue, with a chevron. The same blue as every other main button.
struct StepGoStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration) }

    private struct Look: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled
        @Environment(\.textScale) private var scale
        var body: some View {
            configuration.label
                .font(.ig(14 * scale, .medium))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 18)
                .frame(minHeight: (40 * min(scale, 1.25)).rounded())
                .background(Ov.blue, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .opacity(enabled ? (configuration.isPressed ? 0.86 : 1) : 0.35)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

/// Back: a light pill with a hairline.
struct StepBackStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration) }

    private struct Look: View {
        let configuration: Configuration
        @Environment(\.textScale) private var scale
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            configuration.label
                .font(.ig(14 * scale, .medium))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 16)
                .frame(minHeight: (40 * min(scale, 1.25)).rounded())
                .background(configuration.isPressed ? StepLook.track : StepLook.back, in: shape)
                .overlay(shape.strokeBorder(StepLook.backEdge, lineWidth: 1))
                .compositingGroup()
                .shadow(color: Color.shade.opacity(0.1), radius: 3, y: 1)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .contentShape(shape)
        }
    }
}

/// Cancel in a sheet: plain grey words.
struct StepQuietStyle: ButtonStyle {
    /// First in the foot: its words start on the card's content edge, level with the heading above, not a
    /// button's padding in from it.
    var leads = false
    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration, leads: leads) }

    private struct Look: View {
        let configuration: Configuration
        let leads: Bool
        @Environment(\.textScale) private var scale
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(.ig(14 * scale, .medium))
                .foregroundStyle(hover ? Theme.text : Theme.muted)
                .padding(.leading, leads ? 0 : 14).padding(.trailing, 14)
                .frame(minHeight: (40 * min(scale, 1.25)).rounded())
                .contentShape(Rectangle())
                .onHover { hover = $0 }
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
        }
    }
}

/// Back, with its chevron.
struct StepBackButton: View {
    let action: () -> Void
    @Environment(\.textScale) private var scale
    var body: some View {
        Button(action: action) {
            // The chevron's own side bearing makes it look further in than the word: pulled 3 points toward the edge.
            HStack(spacing: 6) { Glyph("chevron.left", size: 10.5 * scale); Text("Back") }.padding(.leading, -3)
        }
        .buttonStyle(StepBackStyle())
        .fixedSize()
    }
}

/// Continue, or the last step's own word, with its chevron.
struct StepGoButton: View {
    var title = "Continue"
    let action: () -> Void
    @Environment(\.textScale) private var scale
    var body: some View {
        // A title that ends in "…" opens a panel instead of going on, so it carries no chevron: one mark, not two.
        let opens = title.hasSuffix("…")
        Button(action: action) {
            // The chevron's own side bearing makes it look further in than the word: pulled 3 points toward the edge.
            HStack(spacing: 6) { Text(title); if !opens { Glyph("chevron.right", size: 10.5 * scale) } }
                .padding(.trailing, opens ? 0 : -3)
        }
        .buttonStyle(StepGoStyle())
        .keyboardShortcut(.defaultAction)
        .fixedSize()
    }
}

// MARK: Choices

/// One choice as a soft card: a mark, its name and a grey line, and a tick on the right. The chosen one is
/// raised, edged and ticked.
struct StepChoice<Lead: View, Trail: View>: View {
    let title: String
    var caption: String? = nil
    let on: Bool
    let pick: () -> Void
    @ViewBuilder var lead: Lead
    @ViewBuilder var trail: Trail
    @State private var hover = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button(action: pick) {
            HStack(alignment: caption == nil ? .center : .top, spacing: 12) {
                lead.foregroundStyle(on ? Theme.text : Theme.muted)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.ig(14 * scale, .medium)).foregroundStyle(Theme.text)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    if let caption {
                        Text(caption).font(.ig(12.5 * scale)).foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                trail
                StepTick(on: on)
            }
            .padding(.horizontal, 16).padding(.vertical, caption == nil ? 12 : 13)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .background(on ? StepLook.chosen : hover ? StepLook.chosen.opacity(0.6) : StepLook.field, in: shape)
            .overlay(shape.strokeBorder(on ? StepLook.chosenEdge : StepLook.fieldEdge, lineWidth: 1))
            // One shape casts the shadow. Without this the words and pills inside each cast their own, as smudges.
            .compositingGroup()
            .shadow(color: Color.shade.opacity(on ? 0.16 : 0), radius: 4, y: 2)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

extension StepChoice where Trail == EmptyView {
    init(title: String, caption: String? = nil, on: Bool, pick: @escaping () -> Void, @ViewBuilder lead: () -> Lead) {
        self.init(title: title, caption: caption, on: on, pick: pick, lead: lead, trail: { EmptyView() })
    }
}

/// The round tick of a choice: an empty ring, or a filled circle with a tick.
struct StepTick: View {
    let on: Bool
    @Environment(\.textScale) private var scale
    var body: some View {
        let d = (18 * min(scale, 1.25)).rounded()
        ZStack {
            if on {
                Circle().fill(StepLook.done)
                Glyph("checkmark", size: d * 0.42).foregroundStyle(StepLook.doneInk)
            } else {
                Circle().strokeBorder(StepLook.chosenEdge.opacity(0.7), lineWidth: 1.5)
            }
        }
        .frame(width: d, height: d)
        .accessibilityHidden(true)
    }
}

/// What still needs an answer before Continue goes on, in a soft yellow box inside the card.
struct StepMissing: View {
    let lines: [String]
    @Environment(\.textScale) private var scale
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(Theme.caution).frame(width: 6, height: 6).padding(.top, 6 * scale)
            VStack(alignment: .leading, spacing: 3) {
                Text("Before you go on").font(.ig(12.5 * scale, .medium)).foregroundStyle(Theme.caution)
                ForEach(lines, id: \.self) {
                    Text($0).font(.ig(13 * scale)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(Theme.caution.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.caution.opacity(0.28), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// A column that is as tall as what it holds, up to `max`, and scrolls past that.
struct StepScroll<Content: View>: View {
    let max: CGFloat
    /// Take all of `max` even when the content is shorter, and stand the content here in it. A card that keeps
    /// one height from question to question holds its track and its foot still.
    var fill: Alignment? = nil
    /// How far above the middle the content stands when it is centred: its faint first line makes the true middle
    /// look low.
    var lift: CGFloat = 0
    @ViewBuilder var content: Content
    @State private var tall: CGFloat = 0

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                .frame(minHeight: fill == nil ? nil : max, alignment: fill ?? .top)
                .offset(y: fill == nil ? 0 : -Swift.min(lift, Swift.max(0, (max - tall) / 2)))
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollContentBackground(.hidden)
        .frame(height: fill == nil ? Swift.max(40, Swift.min(tall, max)) : max)
        // A long list fades out over the height of a row, so it reads as "there is more" and not as cut off.
        .footFade(tall > max ? 44 : 0)
    }
}

// MARK: Sheets

/// A sheet in the stepper look: the steps on their track, the open step, and its foot. A new step slides in from
/// the side it lies on.
struct StepSheet<Content: View, Foot: View>: View {
    let steps: [String]
    let current: Int
    var width: CGFloat = 600
    @ViewBuilder var content: Content
    @ViewBuilder var foot: Foot
    @State private var last = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let forward = current >= last
        VStack(alignment: .leading, spacing: 0) {
            StepTrack(names: steps, current: current)
            ZStack(alignment: .top) {
                content
                    .padding(.horizontal, 16).padding(.top, 24)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .id(current)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .offset(x: forward ? 30 : -30).combined(with: .opacity),
                        removal: .opacity.animation(.easeOut(duration: 0.1))))
            }
            .clipped()
            // 24 from the card's edge on every side: 16 here and the card's own 8.
            foot.padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 16)
        }
        .padding(8)
        .environment(\.inStepper, true)
        .frame(width: width)
        // The sheet is the same card as Gym setup: its 28-point corners, so the track inside it (20, and 8 in) stays
        // concentric. The system's own sheet has tighter corners than the track, which made the inside rounder than
        // the outside; the window behind the card is cleared and the card draws its own shape.
        .background(Theme.card, in: RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous).strokeBorder(Theme.edge, lineWidth: 1))
        .presentationBackground(.clear)
        .animation(reduceMotion ? .easeOut(duration: 0.16) : StepLook.spring, value: current)
        .onChange(of: current) { _, new in last = new }
    }
}

/// Whose sheet it is: their initials, their name and one grey line.
struct StepWho: View {
    let name: String
    let line: String
    @Environment(\.textScale) private var scale
    var body: some View {
        HStack(spacing: 12) {
            Initials(name: name, size: 36, round: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.ig(15 * scale, .medium)).foregroundStyle(Theme.text)
                Text(line).font(.ig(12.5 * scale)).foregroundStyle(Theme.muted).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
