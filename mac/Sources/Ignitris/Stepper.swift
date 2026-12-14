import SwiftUI

// Shared form styling for setup, Getting started and sheets: one card with 28pt corners, a step track on top
// (done: filled tick circle; current: raised pill; upcoming: faint number), a question with a subtitle, fields,
// and a foot with Back leading and Continue trailing. Steps transition with a spring.

enum StepLook {
    static let track = Color(dark: 0x18181B, light: 0xF4F4F5)
    static let raised = Color(dark: 0x27272A, light: 0xFFFFFF)
    static let raisedEdge = Color(dark: 0x3F3F46, light: 0xE4E4E7)
    /// Done-step circle and Continue fill.
    static let done = Color(dark: 0xFAFAFA, light: 0x18181B)
    static let doneInk = Color(dark: 0x09090B, light: 0xFFFFFF)
    static let field = Color(dark: 0x18181B, light: 0xF4F4F5)
    static let fieldEdge = Color(dark: 0x27272A, light: 0xE4E4E7)
    static let chosen = Color(dark: 0x1C1C1F, light: 0xFFFFFF)
    static let chosenEdge = Color(dark: 0x52525B, light: 0xA1A1AA)
    static let back = Color(dark: 0x18181B, light: 0xFFFFFF)
    static let backEdge = Color(dark: 0x2A2A2F, light: 0xE4E4E7)
    /// Upcoming steps and question count. 5:1 contrast against the card in both modes.
    static let faint = Color(dark: 0x8B8B94, light: 0x6B6B74)
    /// Text field fill: a shade off the card in dark mode, white with a visible border in light, so it never reads as
    /// disabled.
    static let input = Color(dark: 0x18181B, light: 0xFFFFFF)
    static let inputEdge = Color(dark: 0x2E2E33, light: 0xD4D4D8)

    static let radius: CGFloat = 28
    /// Step transition.
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.9)
}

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
            // Single shadow for the whole card; otherwise each subview casts its own.
            .compositingGroup()
            .shadow(color: Color.shade.opacity(shadow ? 0.22 : 0), radius: 28, y: 14)
    }
}

/// Step track; reached steps are clickable.
struct StepTrack: View {
    let names: [String]
    let current: Int
    /// Furthest openable step; nil disables navigation.
    var reached: Int? = nil
    /// Explicit done set, when it isn't simply every step before the current one.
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
        // Disable hit-testing rather than .disabled, so the system doesn't grey the custom styling.
        .allowsHitTesting(open)
        .help(open ? "Open \(names[i])" : "")
        .accessibilityLabel("Step \(i + 1) of \(names.count), \(names[i])\(on ? ", current" : done ? ", done" : "")")
    }
}

/// Step header: question count, title, subtitle.
struct StepHeading: View {
    var count: String? = nil
    let title: String
    var sub: String? = nil
    /// Title size: 21 in sheets, larger on full-page steps.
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

/// Inside a stepper card or sheet; text fields use the stepper's softer corners.
private struct InStepperKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var inStepper: Bool {
        get { self[InStepperKey.self] }
        set { self[InStepperKey.self] = newValue }
    }
}

// MARK: Buttons

/// Continue: brand-blue pill with a chevron, same blue as every primary button.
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

/// Back: light pill with a hairline.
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

/// Sheet Cancel: plain grey text.
struct StepQuietStyle: ButtonStyle {
    /// Leading button in the foot: text aligns with the card's content edge rather than inset by button padding.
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

struct StepBackButton: View {
    let action: () -> Void
    @Environment(\.textScale) private var scale
    var body: some View {
        Button(action: action) {
            // Optical correction: the chevron's side bearing makes it look inset, so pull it 3pt toward the edge.
            HStack(spacing: 6) { Glyph("chevron.left", size: 10.5 * scale); Text("Back") }.padding(.leading, -3)
        }
        .buttonStyle(StepBackStyle())
        .fixedSize()
    }
}

/// Continue (or the final step's label) with a chevron.
struct StepGoButton: View {
    var title = "Continue"
    let action: () -> Void
    @Environment(\.textScale) private var scale
    var body: some View {
        // Titles ending in "…" open a panel, so they omit the chevron.
        let opens = title.hasSuffix("…")
        Button(action: action) {
            // Optical correction for the chevron's side bearing, as in StepBackButton.
            HStack(spacing: 6) { Text(title); if !opens { Glyph("chevron.right", size: 10.5 * scale) } }
                .padding(.trailing, opens ? 0 : -3)
        }
        .buttonStyle(StepGoStyle())
        .keyboardShortcut(.defaultAction)
        .fixedSize()
    }
}

// MARK: Choices

/// Choice card: icon, title, subtitle, trailing tick. Selected is raised, bordered and ticked.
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
            // Single shadow for the whole card.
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

/// Choice tick: empty ring or filled circle with a check.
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

/// Unanswered requirements blocking Continue, in a yellow inset.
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

/// Sizes to content up to `max`, then scrolls.
struct StepScroll<Content: View>: View {
    let max: CGFloat
    /// Always take the full `max` and align content within it, so the track and foot stay still between questions.
    var fill: Alignment? = nil
    /// Upward offset when centred; the faint first line makes true centre look low.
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
        // Fade over one row height so a long list reads as continuing, not clipped.
        .footFade(tall > max ? 44 : 0)
    }
}

// MARK: Sheets

/// Sheet in the stepper style: track, current step, foot. Steps slide in from their side.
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
            // 24pt total inset: 16 here plus the card's 8.
            foot.padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 16)
        }
        .padding(8)
        .environment(\.inStepper, true)
        .frame(width: width)
        // Draw our own 28pt card instead of the system sheet's background: the system's tighter radius made the inner
        // track (20pt, 8pt inset) look rounder than its container.
        .background(Theme.card, in: RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous).strokeBorder(Theme.edge, lineWidth: 1))
        .presentationBackground(.clear)
        .animation(reduceMotion ? .easeOut(duration: 0.16) : StepLook.spring, value: current)
        .onChange(of: current) { _, new in last = new }
    }
}

/// Sheet subject: initials, name, subtitle.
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
