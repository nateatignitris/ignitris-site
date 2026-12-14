import SwiftUI
import AppKit
import IgnitrisCore

// Design system: graphite surfaces with hairline edges, Geist / Geist Mono, sentence-case labels >= 11 pt.
// Colour is reserved for status dots; blue is limited to the brand mark and pending approvals.
// Body text is 14 pt and scales with View > Bigger Text.

enum Theme {
    // Surfaces, darkest to lightest in dark mode; light mode mirrors the order.
    static let pageHex: UInt32 = 0x101114
    static let page = Color(dark: 0x101114, light: 0xFFFFFF)
    static let well = Color(dark: 0x16181C, light: 0xF6F7F9)
    /// Same fill as the page; separated only by its hairline.
    static let card = Color(dark: 0x101114, light: 0xFFFFFF)
    /// Translucent card fill.
    static let pane = Color(dark: 0x101114, light: 0xFFFFFF, opacity: 0.96)
    static let cardTop = Color(dark: 0x121316, light: 0xFFFFFF)
    static let raised = Color(dark: 0x1A1C21, light: 0xFFFFFF)
    static let lift = Color(dark: 0x22252B, light: 0xF4F5F7)
    /// Tint over frosted materials.
    static let glass = Color(dark: 0x101114, light: 0xFFFFFF, opacity: 0.62)

    // Lines
    static let line = Color.fg.opacity(0.08)
    static let lineStrong = Color.fg.opacity(0.15)
    static let edge = Color(dark: 0x23262C, light: 0xE8EBEF)

    // Text
    static let text = Color(dark: 0xF2F3F5, light: 0x1A1F2C)
    static let muted = Color(dark: 0x9AA1AD, light: 0x677084)
    /// Decorative only. Readable text uses `muted` or brighter.
    static let faint = Color(dark: 0x8B929E, light: 0x6F7889)
    /// Foreground on `.primaryAction`.
    static let ink = Color(dark: 0x18181B, light: 0xFFFFFF)

    static let brand = Color(fixed: 0x007BFF)
    /// Pending-approval accent; the only non-brand use of blue.
    static let waiting = Color(dark: 0x60A5FA, light: 0x2563EB)
    /// Selection, focus, live data, primary button.
    static let signal = Color(dark: 0xFAFAFA, light: 0x18181B)

    // Meaning
    static let positive = Color(dark: 0x4ADE80, light: 0x16A34A)
    /// Darker than 0xB45309 so it stays distinguishable from `tangerine` on white.
    static let caution = Color(dark: 0xFBBF24, light: 0xA16207)
    static let negative = Color(dark: 0xF87171, light: 0xDC2626)
    static let neutral = Color(dark: 0xA1A1AA, light: 0x71717A)
    static let violet = Color(dark: 0xA78BFA, light: 0x7C3AED)

    // Dot and thin-bar tones; never used as fills behind text.
    static let butter = Color(dark: 0xFBBF24, light: 0xCA8A04)
    static let tangerine = Color(dark: 0xFB923C, light: 0xEA580C)
    static let lilac = Color(dark: 0xA78BFA, light: 0x7C3AED)
    static let lime = Color(dark: 0x4ADE80, light: 0x16A34A)
    static let sky = Color(dark: 0x60A5FA, light: 0x2563EB)

    /// Highlight edge, drawn in the text colour rather than a hue.
    static let sheenColors = [Color(dark: 0xFAFAFA, light: 0x18181B), Color(dark: 0xD4D4D8, light: 0x3F3F46), Color(dark: 0xF4F4F5, light: 0x27272A)]
    static func sheen(_ start: UnitPoint = .leading, _ end: UnitPoint = .trailing) -> LinearGradient {
        LinearGradient(colors: sheenColors, startPoint: start, endPoint: end)
    }

    static func stageColor(_ s: Stage) -> Color {
        switch s {
        case .draft: neutral
        case .pilot: butter
        case .proven: positive
        case .always: lilac
        }
    }

    static func statusColor(_ k: PersonStatus.Kind) -> Color {
        switch k {
        // Must match the four summary tiles.
        case .waiting: butter
        case .open: lilac
        case .won: lime
        case .lost: tangerine
        }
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
    case display, pageTitle, title, heading, body, bodyStrong, label, small, metric, bigMetric, hero, tile, eyebrow, data

    var size: CGFloat {
        switch self {
        case .display: 40
        case .pageTitle: 26
        case .title: 17
        case .heading: 14.5
        case .body, .bodyStrong: 14
        case .label: 12.5
        case .small: 11.5
        case .metric: 26
        case .bigMetric: 34
        case .hero: 44
        case .tile: 28
        case .eyebrow: 12.5
        case .data: 12
        }
    }
    var weight: Font.Weight {
        switch self {
        case .pageTitle: .semibold
        case .title, .heading, .bodyStrong: .medium
        default: .regular
        }
    }
    var mono: Bool { self == .data }
    var tracking: CGFloat {
        switch self {
        case .display: -0.6
        case .pageTitle: -0.2
        case .title: -0.2
        case .metric: -0.3
        case .bigMetric: -0.5
        case .hero: -0.8
        case .tile: -0.3
        default: -0.1
        }
    }
}

private struct Styled: ViewModifier {
    @Environment(\.textScale) private var scale
    let style: TextStyle
    func body(content: Content) -> some View {
        content
            .font(.ig(style.size * scale, style.weight, mono: style.mono))
            .monospacedDigit()
            .tracking(style.tracking)
    }
}

extension View {
    func textStyle(_ s: TextStyle) -> some View { modifier(Styled(style: s)) }

    func eyebrow(_ color: Color = Theme.muted) -> some View {
        textStyle(.eyebrow).foregroundStyle(color)
    }

    func panel(radius: CGFloat = 12, fill: Color? = nil) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Theme.card))
        }
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.edge, lineWidth: 1)
        }
    }

    /// Inset area: darker than the card, with a hairline.
    func well(radius: CGFloat = 11) -> some View {
        background(Theme.well, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.fg.opacity(0.07)))
    }

    /// Frosted material for floating elements (chips over images, feed notes, toast).
    func glass(radius: CGFloat = 16, tint: Color = Color.fg.opacity(0.06)) -> some View {
        background {
            ZStack {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(dark: 0x18181B, light: 0xFFFFFF, opacity: 0.96))
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(tint)
            }
            .shadow(color: Color.shade.opacity(0.35), radius: 14, y: 6)
        }
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.edge, lineWidth: 1)
        }
    }
}

// MARK: The ground

/// Procedural grain tile, generated once with a fixed-seed LCG.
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
    var amount = 0.05
    var body: some View {
        GrainTexture.image.resizable(resizingMode: .tile)
            .opacity(amount)
            .blendMode(.overlay)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Flat page background for onboarding, sign-in, error and Settings screens.
struct ConsoleGround: View {
    enum Kind { case matte, glass }
    /// Retained for source compatibility; both kinds render the flat page.
    var kind: Kind = .matte
    var glow = true
    var grid: CGFloat = 72

    var body: some View {
        Theme.page
            .allowsHitTesting(false)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// Hairline grid with a cross at every fourth intersection, fading toward the bottom.
struct DrawingGrid: View {
    var pitch: CGFloat = 72
    var strength = 1.0
    var body: some View {
        Canvas { ctx, size in
            var lines = Path()
            var x = pitch
            while x < size.width { lines.move(to: CGPoint(x: x, y: 0)); lines.addLine(to: CGPoint(x: x, y: size.height)); x += pitch }
            var y = pitch
            while y < size.height { lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y)); y += pitch }
            ctx.stroke(lines, with: .color(Color.fg.opacity(0.03 * strength)), lineWidth: 1)
            var crosses = Path()
            var cy = pitch
            var row = 1
            while cy < size.height {
                var cx = pitch
                var col = 1
                while cx < size.width {
                    if row % 2 == 0, col % 2 == 0 {
                        crosses.move(to: CGPoint(x: cx - 4, y: cy)); crosses.addLine(to: CGPoint(x: cx + 4, y: cy))
                        crosses.move(to: CGPoint(x: cx, y: cy - 4)); crosses.addLine(to: CGPoint(x: cx, y: cy + 4))
                    }
                    cx += pitch; col += 1
                }
                cy += pitch; row += 1
            }
            ctx.stroke(crosses, with: .color(Color.fg.opacity(0.13 * strength)), lineWidth: 1)
        }
        .mask(LinearGradient(colors: [.white, Color.fg.opacity(0.55), Color.fg.opacity(0.2)], startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
    }
}

// MARK: Building blocks

struct Card<Content: View>: View {
    var padding: CGFloat = 20
    /// Match the tallest card in the row; the row needs `.fixedSize(horizontal: false, vertical: true)`.
    var fill = false
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
            .panel()
    }
}

/// Page title with a one-line lede and optional trailing control.
struct PageHeader<Trailing: View>: View {
    let title: String
    let lede: String
    var eyebrow: String? = nil
    @ViewBuilder var trailing: Trailing
    @Environment(\.textScale) private var scale
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                Text(title).textStyle(.pageTitle).foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                // Vertically centred on cap height (~9.5 pt above baseline) and zero layout height, so a trailing
                // button never changes header height.
                let rise = 9.5 * scale
                trailing
                    .fixedSize()
                    .frame(height: 0)
                    .alignmentGuide(.firstTextBaseline) { _ in rise }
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
    /// Non-breaking join between a sign and its amount ("+" / "$154,048").
    var keepAmountsTogether: String {
        let signs = replacingOccurrences(of: "+$", with: "+\u{2060}$").replacingOccurrences(of: "\u{2212}$", with: "\u{2212}\u{2060}$")
        // Keep amount ranges on one line: "+$3.20 and +$16.14".
        let range = signs.replacingOccurrences(of: #"(\d) and ([+\u2212]?\u2060?\$)"#, with: "$1\u{00A0}and\u{00A0}$2",
                                               options: .regularExpression)
        return range.noLoneLastWord
    }

    /// Binds the trailing short words (<= 18 chars) so a caption never ends on a widow.
    var noLoneLastWord: String {
        var words = components(separatedBy: " ")
        guard words.count > 2 else { return self }
        var tail = words.removeLast()
        while words.count > 1, let last = words.last, last.count + 1 + tail.count <= 18 {
            tail = words.removeLast() + "\u{00A0}" + tail
        }
        return (words + [tail]).joined(separator: " ")
    }
}

struct Metric: View {
    let label: String
    let value: String
    var detail: String? = nil
    var tone: Color? = nil
    var big = false
    /// Text value instead of a number: smaller, wraps rather than scaling down.
    var words = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).eyebrow()
            if words {
                Text(value).textStyle(.heading).foregroundStyle(tone ?? Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Numeral(value, style: big ? .bigMetric : .metric, tone: tone ?? Theme.text)
            }
            if let detail { Text(detail.keepAmountsTogether).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 7
    var hollow = false
    var body: some View {
        ZStack {
            if hollow {
                Circle().strokeBorder(color, lineWidth: 1.2)
            } else {
                Circle().fill(color)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Stage or status tag: neutral glass, only the dot is tinted.
struct Chip: View {
    let text: String
    let color: Color
    var hollow = false
    var body: some View {
        HStack(spacing: 6) {
            StatusDot(color: color, size: 6, hollow: hollow)
            Text(text).textStyle(.small).foregroundStyle(Theme.text.opacity(0.92))
        }
        .padding(.horizontal, 9).padding(.vertical, 3.5)
        .background(Color(hex: 0x1C1D21), in: Capsule())
        .overlay(Capsule().strokeBorder(Color(hex: 0x37393E)))
        .fixedSize()
    }
}

struct Fact: View {
    let label: String
    let value: String
    var body: some View {
        // Long values wrap under the label instead of squeezing into the trailing column.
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
            Glyph(icon, size: 12.5).foregroundStyle(Theme.faint).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(text.keepAmountsTogether).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension View {
    func consoleTable() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.edge))
            .padding(.horizontal, PageSize.side).padding(.bottom, 24)
    }
}

/// Max width of a scrolling page. 1828 is a full-screen 1920-pt window minus the rail, which keeps titles
/// aligned with the split-view pages (People, Approvals, Members).
enum PageSize {
    static let widest: CGFloat = 1828
    /// Horizontal page inset; top-bar search aligns to it.
    static let side: CGFloat = 48
    static let top: CGFloat = 12
}

struct Page<Content: View>: View {
    var maxWidth: CGFloat = PageSize.widest
    @ViewBuilder var content: Content
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding(.horizontal, PageSize.side).padding(.top, PageSize.top).padding(.bottom, 44)
                    .frame(maxWidth: maxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .background(GeometryReader { g in
                        Color.clear.preference(key: RailKey.self, value: RailReading(content: g.frame(in: .named("page"))))
                    })
            }
            .scrollContentBackground(.hidden)
            .coordinateSpace(name: "page")
            // Section rail for long pages; see SectionRail in Kit.swift.
            .overlayPreferenceValue(RailKey.self) { reading in
                SectionRail(reading: reading) { title in
                    proxy.scrollTo(RailReading.anchor(title), anchor: .top)
                }
            }
        }
    }
}

// MARK: Buttons

/// Icon side of a button label; that side gets 2 pt less padding so the label looks optically centred.
/// Set with `.buttonIcon(.trailing)`.
enum ButtonIconSide { case none, leading, trailing }
private struct ButtonIconSideKey: EnvironmentKey { static let defaultValue = ButtonIconSide.none }
extension EnvironmentValues {
    var buttonIconSide: ButtonIconSide {
        get { self[ButtonIconSideKey.self] }
        set { self[ButtonIconSideKey.self] = newValue }
    }
}
extension View {
    func buttonIcon(_ side: ButtonIconSide) -> some View { environment(\.buttonIconSide, side) }
}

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
    @Environment(\.buttonIconSide) private var iconSide
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hover = false

    var body: some View {
        let pressed = configuration.isPressed
        let (h, v, f): (CGFloat, CGFloat, CGFloat) = switch size {
        case .extraLarge: (20, 12, 15)
        case .large: (15, 9, 14)
        case .small, .mini: (10, 4.5, 12)
        default: (12.5, 6.5, 13.5)
        }
        let shape = RoundedRectangle(cornerRadius: size == .small || size == .mini ? 7 : 8, style: .continuous)
        configuration.label
            .font(.ig(f * scale, .medium))
            .lineLimit(1)
            .padding(.leading, kind == .quiet ? 2 : h - (iconSide == .leading ? 2 : 0))
            .padding(.trailing, kind == .quiet ? 2 : h - (iconSide == .trailing ? 2 : 0))
            .padding(.vertical, kind == .quiet ? 1 : v)
            .foregroundStyle(foreground)
            .underline(kind == .quiet, color: Color.fg.opacity(hover ? 0.8 : 0.34))
            .background {
                switch kind {
                case .primary:
                    shape.fill(pressed || hover ? Ov.blueHover : Ov.blue)
                case .secondary:
                    shape.fill(pressed || hover ? Ov.controlHover : Ov.control)
                case .quiet:
                    EmptyView()
                }
            }
            .overlay {
                switch kind {
                case .primary:
                    EmptyView()
                case .secondary:
                    shape.strokeBorder(hover ? Ov.controlEdgeHover : Ov.controlEdge, lineWidth: 1)
                case .quiet:
                    EmptyView()
                }
            }
            .opacity(enabled ? 1 : 0.4)
            .contentShape(shape)
            // Press feedback, skipped for quiet buttons and under Reduce Motion.
            .scaleEffect(pressed && kind != .quiet && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: pressed)
            .onHover { hover = $0 && enabled }
            .animation(.easeOut(duration: 0.14), value: hover)
    }

    private var foreground: Color {
        switch kind {
        case .primary: .white
        case .secondary: Ov.text
        case .quiet: hover ? Color.fg : Theme.text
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
    /// Input well whose edge brightens on focus; the whole box is a click target for focus.
    func fieldWell(_ focus: FocusState<Bool>.Binding, warning: Bool = false) -> some View {
        modifier(FieldWell(focus: focus, warning: warning))
    }
}

private struct FieldWell: ViewModifier {
    let focus: FocusState<Bool>.Binding
    let warning: Bool
    /// Inside a stepper the well matches the 40 pt button height and uses softer corners.
    @Environment(\.inStepper) private var soft

    func body(content: Content) -> some View {
        let focused = focus.wrappedValue
        let r: CGFloat = soft ? 12 : 8
        content
            .textFieldStyle(.plain)
            .textStyle(.body)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, soft ? 14 : 12).padding(.vertical, soft ? 11 : 9)
            .background {
                Button { focus.wrappedValue = true } label: {
                    RoundedRectangle(cornerRadius: r, style: .continuous).fill(soft ? StepLook.input : Color(hex: 0x16171A))
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityHidden(true)
            }
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(warning ? Theme.caution.opacity(0.75) : focused ? Color.fg.opacity(0.55) : soft ? StepLook.inputEdge : Color(hex: 0x37393E), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: r + 2, style: .continuous)
                        .stroke(Color.fg.opacity(0.08), lineWidth: 3)
                        .padding(-2)
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeOut(duration: 0.14), value: focused)
    }
}

struct ConsoleField: View {
    let prompt: String
    @Binding var text: String
    var icon: String? = nil
    var onSubmit: () -> Void = {}
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let icon { Glyph(icon, size: 12).foregroundStyle(focused ? Theme.text : Theme.faint) }
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.faint))
                .focused($focused)
                .onSubmit(onSubmit)
        }
        .fieldWell($focused)
    }
}

/// Single-selection pill tabs.
struct Segments<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                let (value, label) = options[i]
                let on = value == selection
                Button { selection = value } label: {
                    Text(label).textStyle(on ? .bodyStrong : .body)
                        .foregroundStyle(on ? Theme.text : Theme.muted)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(hex: 0x2A2C31))
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color(hex: 0x474A51)))
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color(hex: 0x1C1D21), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color(hex: 0x37393E)))
        .animation(reduceMotion || AppModel.isSnapshot ? nil : .spring(response: 0.32, dampingFraction: 0.86), value: selection)
        .fixedSize()
    }
}

struct Tick: View {
    @Binding var isOn: Bool
    let label: String

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isOn ? AnyShapeStyle(Color(hex: 0xEAF0F8)) : AnyShapeStyle(Theme.well))
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(isOn ? Color.fg.opacity(0.25) : Theme.lineStrong, lineWidth: 1)
                    if isOn { Glyph("checkmark", size: 9.5).foregroundStyle(Theme.ink) }
                }
                .frame(width: 17, height: 17)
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

/// Brand mark without the wordmark.
struct BrandMark: View {
    var size: CGFloat = 24
    var body: some View {
        EyesMark(size: size, glow: 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ignitris")
    }
}

/// Two-letter monogram on glass. Never a colour tile; those are reserved for data.
struct Initials: View {
    let name: String
    var size: CGFloat = 30
    /// People render round, businesses as rounded squares.
    var round = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        let d = size * min(scale, 1.25)
        let shape = RoundedRectangle(cornerRadius: round ? d / 2 : d * 0.3, style: .continuous)
        Text(letters.isEmpty ? "I" : letters)
            .font(.ig(max(10, d * 0.38), .medium))
            .tracking(0.2)
            .foregroundStyle(Theme.text)
            .frame(width: d, height: d)
            .background {
                // Stable per-person colour, consistent across lists, search and team views.
                if round {
                    shape.fill(LinearGradient(colors: [avatarTint(name), avatarTint(name).opacity(0.72)], startPoint: .top, endPoint: .bottom))
                } else {
                    shape.fill(Color(hex: 0x25272D))
                }
            }
            .overlay(shape.strokeBorder(round ? Color.fg.opacity(0.12) : Color(hex: 0x40434A), lineWidth: 1))
            .accessibilityHidden(true)
    }
}
