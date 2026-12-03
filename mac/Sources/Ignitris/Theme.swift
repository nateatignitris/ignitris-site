import SwiftUI
import AppKit
import IgnitrisCore

// The look of Ignitris: frosted glass over a deep night sky.
//  • One atmosphere behind everything: near-black blue, a soft aurora from the top left, the lit rim of a planet
//    low in the window, and a fine film grain. Surfaces are frosted glass over it, with edges that catch the light.
//  • The brand is the blue of the Ignitris eyes. It marks the brand, selection, focus and live data.
//  • The one thing to do next is a white pill. Everything else is a quiet glass pill.
//  • Words use the Mac's own type. Small labels, times and codes use SF Mono, like captions on an instrument.
//  • Colour carries meaning only: green proven, amber not yet clear, red a problem, violet always on.
//  • Compact, never small: body text is 14 pt and grows with View › Bigger Text.

enum Theme {
    // The atmosphere and surfaces, darkest to lightest.
    static let pageHex: UInt32 = 0x06080D
    static let page = Color(hex: pageHex)
    static let well = Color(hex: 0x04060A, opacity: 0.72)
    static let card = Color(hex: 0x0D121A)
    static let cardTop = Color(hex: 0x121925)
    static let raised = Color(hex: 0x161E2A)
    static let lift = Color(hex: 0x202A38)
    /// The tint laid over frosted glass so it stays dark and calm.
    static let glass = Color(hex: 0x0B1018, opacity: 0.6)

    // Lines
    static let line = Color.white.opacity(0.07)
    static let lineStrong = Color.white.opacity(0.13)

    // Text
    static let text = Color(hex: 0xEEF2F8)
    static let muted = Color(hex: 0x9AA4B5)
    static let faint = Color(hex: 0x5E6878)

    // The brand: the blue of the Ignitris eyes.
    static let brand = Color(hex: 0x1F7BFF)
    static let brandLight = Color(hex: 0x6CB2FF)
    static let brandDeep = Color(hex: 0x0752D9)
    /// Kept as names the screens already use: `ember` is the brand mark colour, `accent` is it as text.
    static let ember = brand
    static let accent = Color(hex: 0x7DBBFF)
    /// The system itself: selection, focus, live data.
    static let signal = brandLight

    // Meaning
    static let positive = Color(hex: 0x34D399)
    static let caution = Color(hex: 0xFBBF24)
    static let negative = Color(hex: 0xF87171)
    static let neutral = Color(hex: 0x8B95A7)
    static let violet = Color(hex: 0xA78BFA)

    static func stageColor(_ s: Stage) -> Color {
        switch s {
        case .draft: neutral
        case .pilot: signal
        case .proven: positive
        case .always: violet
        }
    }

    static func statusColor(_ k: PersonStatus.Kind) -> Color {
        switch k {
        case .waiting: neutral
        case .open: signal
        case .won: positive
        case .lost: negative
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }

    /// Kept for the printed report, which has its own light colours.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua]) != nil ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

// MARK: Text size

private struct TextScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
extension EnvironmentValues {
    var textScale: CGFloat {
        get { self[TextScaleKey.self] }
        set { self[TextScaleKey.self] = newValue }
    }
}

enum TextSize: Int, CaseIterable, Identifiable {
    case standard = 0, large, larger, largest
    var id: Int { rawValue }
    var scale: CGFloat { [1.0, 1.12, 1.25, 1.4][rawValue] }
    var label: String { ["Standard", "Large", "Larger", "Largest"][rawValue] }
}

enum TextStyle {
    case display, pageTitle, title, heading, body, bodyStrong, label, small, metric, bigMetric, eyebrow, data

    var size: CGFloat {
        switch self {
        case .display: 40
        case .pageTitle: 27
        case .title: 17
        case .heading: 14.5
        case .body, .bodyStrong: 14
        case .label: 12.5
        case .small: 11.5
        case .metric: 26
        case .bigMetric: 38
        case .eyebrow: 10.5
        case .data: 12.5
        }
    }
    var weight: Font.Weight {
        switch self {
        case .display, .pageTitle, .title, .heading, .bodyStrong: .semibold
        case .metric, .eyebrow: .medium
        case .bigMetric: .light
        default: .regular
        }
    }
    var mono: Bool {
        switch self {
        case .eyebrow, .data: true
        default: false
        }
    }
    var tracking: CGFloat {
        switch self {
        case .display: -1.1
        case .pageTitle: -0.55
        case .title: -0.2
        case .eyebrow: 1.2
        case .metric: -0.6
        case .bigMetric: -1.2
        default: 0
        }
    }
}

private struct Styled: ViewModifier {
    @Environment(\.textScale) private var scale
    let style: TextStyle
    func body(content: Content) -> some View {
        content
            .font(.system(size: style.size * scale, weight: style.weight, design: style.mono ? .monospaced : .default))
            .monospacedDigit()
            .tracking(style.tracking)
    }
}

extension View {
    func textStyle(_ s: TextStyle) -> some View { modifier(Styled(style: s)) }

    /// A small uppercase readout label, like the captions on an instrument panel.
    func eyebrow(_ color: Color = Theme.muted) -> some View {
        textStyle(.eyebrow).textCase(.uppercase).foregroundStyle(color)
    }

    /// A frosted glass surface with an edge that catches the light from above and a soft shadow below.
    func panel(radius: CGFloat = 14, fill: Color? = nil) -> some View {
        background {
            ZStack {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill ?? Theme.glass)
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.05), .white.opacity(0)], startPoint: .top, endPoint: .center))
            }
            .shadow(color: .black.opacity(0.4), radius: 22, y: 12)
        }
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.17), .white.opacity(0.05), .white.opacity(0.03)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
    }

    /// A plain glass column, such as the sidebar: frosted, darkened, no edge.
    func glassColumn() -> some View {
        background {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(Color(hex: 0x070A10, opacity: 0.55))
            }
            .ignoresSafeArea()
        }
    }
}

// MARK: The atmosphere

/// Fine film grain, drawn once and tiled.
@MainActor
enum GrainTexture {
    static let image: Image = {
        let n = 192
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        var bytes = [UInt8](repeating: 255, count: n * n * 4)
        for i in 0..<(n * n) {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let v = UInt8(truncatingIfNeeded: seed >> 56)
            bytes[i * 4] = v; bytes[i * 4 + 1] = v; bytes[i * 4 + 2] = v
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let cg = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return Image(decorative: cg, scale: 2)
    }()
}

struct Grain: View {
    var amount = 0.045
    var body: some View {
        GrainTexture.image.resizable(resizingMode: .tile)
            .opacity(amount)
            .blendMode(.overlay)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Behind every screen: a deep night sky, a soft aurora from the top left, the lit rim of a planet low in the
/// window, and fine grain. Pass `glow: false` for a plainer sky.
struct ConsoleGround: View {
    var glow = true
    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1), h = max(geo.size.height, 1)
            let planet = max(w * 2.1, 1600)
            ZStack {
                LinearGradient(colors: [Color(hex: 0x080C15), Color(hex: 0x05070C), Color(hex: 0x04060A)],
                               startPoint: .top, endPoint: .bottom)
                if glow {
                    RadialGradient(colors: [Theme.brand.opacity(0.20), Theme.brand.opacity(0.05), .clear],
                                   center: UnitPoint(x: 0.08, y: -0.08), startRadius: 0, endRadius: max(w, h) * 0.75)
                    RadialGradient(colors: [Theme.violet.opacity(0.07), .clear],
                                   center: UnitPoint(x: 0.95, y: 0.1), startRadius: 0, endRadius: max(w, h) * 0.5)
                    // The planet: a vast dark disc below the window. Only its rim shows, lit blue.
                    Circle()
                        .fill(RadialGradient(colors: [Color(hex: 0x03050A), Color(hex: 0x050911)],
                                             center: .top, startRadius: 0, endRadius: planet * 0.5))
                        .overlay(Circle().strokeBorder(LinearGradient(colors: [Theme.brandLight.opacity(0.75), Theme.brand.opacity(0.15)],
                                                                      startPoint: .top, endPoint: .center), lineWidth: 1.2))
                        .shadow(color: Theme.brand.opacity(0.55), radius: 50)
                        .shadow(color: Theme.brand.opacity(0.25), radius: 140)
                        .frame(width: planet, height: planet)
                        .position(x: w * 0.6, y: h * 0.9 + planet / 2)
                }
                Grain()
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: Building blocks

/// A glass panel holding content.
struct Card<Content: View>: View {
    var padding: CGFloat = 18
    /// Stretch to the tallest card in the row (the row needs `.fixedSize(horizontal: false, vertical: true)`).
    var fill = false
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
            .panel()
    }
}

/// A glass panel with a caption line across the top: an index, a label and, on the right, an optional control.
struct Panel<Content: View, Accessory: View>: View {
    let title: String
    var index: String? = nil
    var padding: CGFloat = 18
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if let index { Text(index).eyebrow(Theme.accent) }
                Text(title).eyebrow(Theme.muted)
                Spacer(minLength: 8)
                accessory
            }
            .padding(.horizontal, padding).frame(minHeight: 40)
            Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, padding * 0.5)
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(padding)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .panel()
    }
}

extension Panel where Accessory == EmptyView {
    init(title: String, index: String? = nil, padding: CGFloat = 18, @ViewBuilder content: () -> Content) {
        self.init(title: title, index: index, padding: padding, accessory: { EmptyView() }, content: content)
    }
}

/// A screen's title and one plain sentence saying what it is for, with an optional caption above.
struct PageHeader<Trailing: View>: View {
    let title: String
    let lede: String
    var eyebrow: String? = nil
    @ViewBuilder var trailing: Trailing
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let eyebrow {
                HStack(spacing: 8) {
                    Circle().fill(Theme.brand).frame(width: 5, height: 5).shadow(color: Theme.brand, radius: 4)
                    Text(eyebrow).eyebrow(Theme.accent)
                }
                .padding(.bottom, 2)
            }
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                Text(title).textStyle(.pageTitle).foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                trailing
            }
            Text(lede).textStyle(.body).foregroundStyle(Theme.muted)
                .frame(maxWidth: 720, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, lede: String, eyebrow: String? = nil) {
        self.init(title: title, lede: lede, eyebrow: eyebrow) { EmptyView() }
    }
}

struct SectionTitle: View {
    let title: String
    var detail: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).textStyle(.title).foregroundStyle(Theme.text)
            if let detail { Text(detail.keepAmountsTogether).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension String {
    /// Joins a sign to the amount after it so a line never breaks between "+" and "$154,048".
    var keepAmountsTogether: String {
        replacingOccurrences(of: "+$", with: "+\u{2060}$").replacingOccurrences(of: "\u{2212}$", with: "\u{2212}\u{2060}$")
    }
}

/// A labelled number with a plain explanation underneath.
struct Metric: View {
    let label: String
    let value: String
    var detail: String? = nil
    var tone: Color? = nil
    var big = false
    /// For words rather than a number ("Every 15 minutes"): smaller, and wraps instead of shrinking.
    var words = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).eyebrow()
            if words {
                Text(value).textStyle(.heading).foregroundStyle(tone ?? Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(value).textStyle(big ? .bigMetric : .metric).foregroundStyle(tone ?? Theme.text)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .shadow(color: (tone ?? .clear).opacity(0.4), radius: 12)
            }
            if let detail { Text(detail.keepAmountsTogether).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A status light: a small dot with a soft glow.
struct StatusDot: View {
    let color: Color
    var size: CGFloat = 7
    var hollow = false
    var body: some View {
        ZStack {
            if hollow {
                Circle().strokeBorder(color, lineWidth: 1.2)
            } else {
                Circle().fill(color).shadow(color: color.opacity(0.85), radius: 4)
            }
        }
        .frame(width: size, height: size)
    }
}

/// A small coloured tag: a program's stage or a person's status.
struct Chip: View {
    let text: String
    let color: Color
    var body: some View {
        HStack(spacing: 6) {
            StatusDot(color: color, size: 6)
            Text(text).textStyle(.small).foregroundStyle(color)
        }
        .padding(.horizontal, 9).padding(.vertical, 3.5)
        .background(color.opacity(0.11), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.26)))
        .fixedSize()
    }
}

/// Draft → Pilot → Proven → Always on.
struct StageSteps: View {
    let stage: Stage
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Stage.allCases, id: \.self) { s in
                let done = s.step <= stage.step
                let tone = Theme.stageColor(stage)
                HStack(spacing: 8) {
                    ZStack {
                        Circle().fill(done ? tone.opacity(0.16) : Color.clear).frame(width: 22, height: 22)
                        Circle().strokeBorder(done ? tone : Theme.lineStrong, lineWidth: 1.2).frame(width: 22, height: 22)
                        if s.step < stage.step { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(tone) }
                        else if s == stage { StatusDot(color: tone, size: 7) }
                    }
                    Text(s.label).textStyle(s == stage ? .bodyStrong : .body).foregroundStyle(done ? Theme.text : Theme.faint)
                }
                if s != .always {
                    Rectangle().fill(s.step < stage.step ? tone.opacity(0.7) : Theme.lineStrong).frame(height: 1)
                        .frame(minWidth: 24, maxWidth: 80).padding(.horizontal, 10)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stage: \(stage.label)")
    }
}

/// A row of label and value in a two-column list.
struct Fact: View {
    let label: String
    let value: String
    var body: some View {
        // A long answer reads better as a sentence under its label than as bold text squeezed to the right.
        if value.count > 56 {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).textStyle(.body).foregroundStyle(Theme.muted)
                Text(value.keepAmountsTogether).textStyle(.body).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 7)
        } else {
            HStack(alignment: .firstTextBaseline) {
                Text(label).textStyle(.body).foregroundStyle(Theme.muted)
                Spacer(minLength: 16)
                Text(value).textStyle(.bodyStrong).foregroundStyle(Theme.text).multilineTextAlignment(.trailing)
            }
            .padding(.vertical, 7)
        }
    }
}

struct Note: View {
    let text: String
    var icon = "info.circle"
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).foregroundStyle(Theme.faint)
            Text(text.keepAmountsTogether).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension View {
    /// A table set in a glass panel, inset from the page edges.
    func consoleTable() -> some View {
        self.scrollContentBackground(.hidden)
            .background {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    Rectangle().fill(Theme.glass)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.15), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom)))
            .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
            .padding(.horizontal, 32).padding(.bottom, 24)
    }
}

/// The standard page: scrolls over the atmosphere and keeps a readable width. The atmosphere itself is drawn
/// once, behind the whole window, by the frame around the page.
struct Page<Content: View>: View {
    var maxWidth: CGFloat = 1180
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) { content }
                .padding(.horizontal, 32).padding(.top, 26).padding(.bottom, 44)
                .frame(maxWidth: maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
    }
}

// MARK: Buttons

/// Ignitris's buttons are pills. `.primaryAction` is the one thing to do next: white, lit. `.secondaryAction` is
/// every other button: quiet glass. `.quietAction` is a link-like button inside text and rows.
struct ConsoleButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, quiet }
    let kind: Kind
    func makeBody(configuration: Configuration) -> some View {
        ConsoleButton(kind: kind, configuration: configuration)
    }
}

private struct ConsoleButton: View {
    let kind: ConsoleButtonStyle.Kind
    let configuration: ButtonStyleConfiguration
    @Environment(\.controlSize) private var size
    @Environment(\.isEnabled) private var enabled
    @Environment(\.textScale) private var scale
    @State private var hover = false

    var body: some View {
        let pressed = configuration.isPressed
        let (h, v, f): (CGFloat, CGFloat, CGFloat) = switch size {
        case .extraLarge: (24, 12, 15)
        case .large: (17, 8.5, 13.5)
        case .small, .mini: (10, 4, 11.5)
        default: (13, 6, 13)
        }
        configuration.label
            .font(.system(size: f * scale, weight: kind == .quiet ? .medium : .semibold))
            .lineLimit(1)
            .padding(.horizontal, kind == .quiet ? 2 : h).padding(.vertical, kind == .quiet ? 1 : v)
            .foregroundStyle(foreground)
            .background {
                switch kind {
                case .primary:
                    Capsule()
                        .fill(LinearGradient(colors: [.white, Color(hex: 0xDCE3EE)], startPoint: .top, endPoint: .bottom))
                        .brightness(pressed ? -0.1 : 0)
                        .shadow(color: .white.opacity(enabled ? (hover ? 0.32 : 0.14) : 0), radius: hover ? 16 : 10)
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                case .secondary:
                    Capsule().fill(.white.opacity(pressed ? 0.16 : hover ? 0.11 : 0.065))
                case .quiet:
                    EmptyView()
                }
            }
            .overlay {
                switch kind {
                case .primary:
                    Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1)
                        .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .center))
                case .secondary:
                    Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(hover ? 0.24 : 0.16), .white.opacity(0.06)],
                                                          startPoint: .top, endPoint: .bottom), lineWidth: 1)
                case .quiet:
                    EmptyView()
                }
            }
            .opacity(enabled ? 1 : 0.38)
            .contentShape(Capsule())
            .onHover { hover = $0 && enabled }
            .animation(.easeOut(duration: 0.14), value: hover)
    }

    private var foreground: Color {
        switch kind {
        case .primary: Color(hex: 0x070A10)
        case .secondary: Theme.text
        case .quiet: hover ? Theme.text : Theme.brandLight
        }
    }
}

extension ButtonStyle where Self == ConsoleButtonStyle {
    static var primaryAction: ConsoleButtonStyle { ConsoleButtonStyle(kind: .primary) }
    static var secondaryAction: ConsoleButtonStyle { ConsoleButtonStyle(kind: .secondary) }
    static var quietAction: ConsoleButtonStyle { ConsoleButtonStyle(kind: .quiet) }
}

// MARK: Fields

extension View {
    /// Draws an input box that glows blue while it has the cursor. A click anywhere in the box, not only on the
    /// line of text, puts the cursor in it.
    func fieldWell(_ focus: FocusState<Bool>.Binding, warning: Bool = false) -> some View {
        let focused = focus.wrappedValue
        return self
            .textFieldStyle(.plain)
            .textStyle(.body)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background {
                Button { focus.wrappedValue = true } label: {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.well)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityHidden(true)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(warning ? Theme.caution.opacity(0.75) : focused ? Theme.brandLight.opacity(0.9) : Theme.lineStrong, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.brand.opacity(0.3), lineWidth: 3)
                        .padding(-2)
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeOut(duration: 0.14), value: focused)
    }
}

/// A text field in a well, for search boxes and short answers.
struct ConsoleField: View {
    let prompt: String
    @Binding var text: String
    var icon: String? = nil
    var onSubmit: () -> Void = {}
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(focused ? Theme.brandLight : Theme.faint) }
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.faint))
                .focused($focused)
                .onSubmit(onSubmit)
        }
        .fieldWell($focused)
    }
}

/// A row of choices where exactly one is picked, drawn as pills on a glass track.
struct Segments<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let (value, label) = options[i]
                let on = value == selection
                Button { selection = value } label: {
                    Text(label).textStyle(on ? .bodyStrong : .body)
                        .foregroundStyle(on ? Theme.text : Theme.muted)
                        .padding(.horizontal, 15).padding(.vertical, 6.5)
                        .frame(maxWidth: .infinity)
                        .background {
                            if on {
                                Capsule().fill(.white.opacity(0.13))
                                    .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.06)],
                                                                                   startPoint: .top, endPoint: .bottom)))
                                    .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.well, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: selection)
        .fixedSize()
    }
}

/// A tick box.
struct Tick: View {
    @Binding var isOn: Bool
    let label: String

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isOn ? AnyShapeStyle(LinearGradient(colors: [Theme.brandLight, Theme.brand], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Theme.well))
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(isOn ? .white.opacity(0.25) : Theme.lineStrong, lineWidth: 1)
                    if isOn { Image(systemName: "checkmark").font(.system(size: 9.5, weight: .heavy)).foregroundStyle(.white) }
                }
                .frame(width: 17, height: 17)
                .shadow(color: isOn ? Theme.brand.opacity(0.5) : .clear, radius: 5)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3.5 }
                Text(label).textStyle(.body).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}

/// The brand mark: the Ignitris eyes and the name.
struct BrandMark: View {
    var size: CGFloat = 24
    var showName = true
    var body: some View {
        HStack(spacing: 9) {
            EyesMark(size: size, glow: 0.35)
            if showName {
                Text("Ignitris").font(.system(size: size * 0.66, weight: .semibold)).tracking(-0.2).foregroundStyle(Theme.text)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ignitris")
    }
}

/// Two letters for a business, in a lit tile.
struct Initials: View {
    let name: String
    var size: CGFloat = 30
    var body: some View {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        Text(letters.isEmpty ? "I" : letters)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [Color(hex: 0x3B8EFF), Color(hex: 0x6A5CFF)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).strokeBorder(.white.opacity(0.25)))
            .accessibilityHidden(true)
    }
}
