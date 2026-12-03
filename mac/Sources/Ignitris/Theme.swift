import SwiftUI
import AppKit
import IgnitrisCore

// The look of Ignitris: graphite glass.
//  • Neutral graphite, never navy. The ground is near-black with a fine grain and a hairline drawing grid, like a
//    schematic. Colour comes from the content, not from the background.
//  • The window is dark glass all the way through: the sidebar is the clearest pane, the work surface a darker
//    one set into it, and each card a lighter pane on top. Light comes from above and from the one lit slab.
//  • Cards have a hairline edge that catches that light, and are laid out as a bento.
//  • Numbers are the heroes: large and light, with the unit and the cents dimmed.
//  • The few numbers that matter most sit on solid colour tiles (butter, tangerine, lilac, lime, sky) in black ink.
//  • One thing at a time is "lit": one slab in a drawing (and the bar beside its caption) carries the iridescent
//    sheen (sky, peach, butter, pink). Whatever is merely chosen gets a plain white hairline.
//  • Blue belongs to the Ignitris eyes alone. The one thing to do next is a white pill.
//  • Small labels are wide capitals, never under 11 pt.
//  • Compact, never small: body text is 14 pt and grows with View › Bigger Text.

enum Theme {
    // The ground and surfaces, darkest to lightest.
    static let pageHex: UInt32 = 0x09090A
    static let page = Color(hex: pageHex)
    static let well = Color(hex: 0x0D0E0F)
    static let card = Color(hex: 0x151617)
    /// A card as a pane of glass: what is under it shows through a little.
    static let pane = Color(hex: 0x1C1D20, opacity: 0.74)
    static let cardTop = Color(hex: 0x1A1B1D)
    static let raised = Color(hex: 0x1F2022)
    static let lift = Color(hex: 0x2B2C2F)
    /// The tint laid over frosted glass so it stays dark and calm.
    static let glass = Color(hex: 0x101112, opacity: 0.62)

    // Lines
    static let line = Color.white.opacity(0.075)
    static let lineStrong = Color.white.opacity(0.14)

    // Text
    static let text = Color(hex: 0xF4F4F5)
    static let muted = Color(hex: 0xA3A4AA)
    /// For marks that only decorate. Anything a person needs to read uses `muted` or brighter.
    static let faint = Color(hex: 0x85868D)
    /// Ink on a colour tile.
    static let ink = Color(hex: 0x0B0C0E)

    // The brand: the blue of the Ignitris eyes.
    static let brand = Color(hex: 0x1F7BFF)
    /// The system itself: selection, focus, live data. Neutral: blue belongs to the eyes alone.
    static let signal = Color(hex: 0xE9E9EC)

    // Meaning
    static let positive = Color(hex: 0x6EE7A8)
    static let caution = Color(hex: 0xF6C453)
    static let negative = Color(hex: 0xFF7D6E)
    static let neutral = Color(hex: 0x8E8F96)
    static let violet = Color(hex: 0xB99CF0)

    // The colour tiles.
    static let butter = Color(hex: 0xFEDE67)
    static let tangerine = Color(hex: 0xF29A62)
    static let lilac = Color(hex: 0xBB98EA)
    static let lime = Color(hex: 0xADE66A)
    static let sky = Color(hex: 0x9BD9F4)

    /// The sheen of whatever is lit: sky, peach, butter, pink, and back to sky.
    static let sheenColors = [Color(hex: 0x8FD8F6), Color(hex: 0xF0B79A), Color(hex: 0xEDE3AE), Color(hex: 0xE6C3D0), Color(hex: 0x9DD8F1)]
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
        // The same colours as the four tiles that count them.
        case .waiting: butter
        case .open: lilac
        case .won: lime
        case .lost: tangerine
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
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
        case .display: 44
        case .pageTitle: 30
        case .title: 17
        case .heading: 14.5
        case .body, .bodyStrong: 14
        case .label: 12.5
        case .small: 11.5
        case .metric: 28
        case .bigMetric: 44
        case .hero: 64
        case .tile: 40
        case .eyebrow: 11
        case .data: 12.5
        }
    }
    var weight: Font.Weight {
        switch self {
        case .title, .heading, .bodyStrong, .eyebrow, .tile: .semibold
        case .pageTitle: .medium
        case .bigMetric, .hero: .light
        default: .regular
        }
    }
    var mono: Bool { self == .data }
    /// Small labels are set wide, like the captions on a drawing.
    var wide: Bool { self == .eyebrow }
    var tracking: CGFloat {
        switch self {
        case .display: -1.5
        case .pageTitle: -0.8
        case .title: -0.2
        case .eyebrow: 0.55
        case .metric: -0.8
        case .bigMetric: -1.7
        case .hero: -2.8
        case .tile: -1.3
        default: 0
        }
    }
}

private struct Styled: ViewModifier {
    @Environment(\.textScale) private var scale
    let style: TextStyle
    func body(content: Content) -> some View {
        content
            .font(.system(size: style.size * scale, weight: style.weight, design: style.mono ? .monospaced : .default)
                .width(style.wide ? .expanded : .standard))
            .monospacedDigit()
            .tracking(style.tracking)
    }
}

extension View {
    func textStyle(_ s: TextStyle) -> some View { modifier(Styled(style: s)) }

    /// A small label in wide capitals, like the captions on a drawing.
    func eyebrow(_ color: Color = Theme.muted) -> some View {
        textStyle(.eyebrow).textCase(.uppercase).foregroundStyle(color)
    }

    /// A card: a lighter pane of glass on the work surface, with a hairline edge that catches the light from above
    /// and a soft shadow below.
    func panel(radius: CGFloat = 20, fill: Color? = nil) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill ?? Theme.pane)
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.055), .white.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.55)))
                }
                .shadow(color: .black.opacity(0.4), radius: 18, y: 9)
        }
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.075), .white.opacity(0.045)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
    }

    /// A sunk area inside a card: darker than the card, with a hairline edge.
    func well(radius: CGFloat = 14) -> some View {
        background(Theme.well, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.line))
    }

    /// Frosted glass for things that float over other things: chips on a picture, notes in a feed, the toast.
    func glass(radius: CGFloat = 16, tint: Color = .white.opacity(0.06)) -> some View {
        background {
            ZStack {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(tint)
            }
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        }
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
    }
}

// MARK: The ground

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
    var amount = 0.05
    var body: some View {
        GrainTexture.image.resizable(resizingMode: .tile)
            .opacity(amount)
            .blendMode(.overlay)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The desktop behind the window, blurred: what real glass shows.
private struct BehindWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.isEmphasized = true
        v.appearance = NSAppearance(named: .vibrantDark)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// A pane of dark glass the size of whatever it is behind. `tint` is how much graphite is laid over the blur:
/// 0.4 for a sidebar that glows, 0.6 for a whole page that must stay easy to read.
struct WindowGlass: View {
    var tint = 0.5
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        ZStack {
            if reduceTransparency {
                // With Reduce Transparency on, the glass is plain graphite.
                Color(hex: 0x16171A)
            } else if AppModel.isSnapshot {
                // A picture drawn by --snapshot has no desktop behind it, so a still of one stands in.
                DesktopStandIn()
            } else {
                BehindWindow()
            }
            Color(hex: 0x0A0B0C).opacity(tint)
            // Light of its own, so the glass has depth even over a black desktop: cool from the top left, warm
            // from the lower right. Neutral, never blue.
            GeometryReader { geo in
                let r = max(geo.size.width, geo.size.height)
                ZStack {
                    RadialGradient(colors: [.white.opacity(0.1), .white.opacity(0.03), .clear],
                                   center: UnitPoint(x: 0.08, y: -0.05), startRadius: 0, endRadius: r * 0.7)
                    RadialGradient(colors: [Color(hex: 0xF0B79A).opacity(0.07), .clear],
                                   center: UnitPoint(x: 0.92, y: 1.02), startRadius: 0, endRadius: r * 0.6)
                }
            }
            Grain(amount: 0.045)
        }
        .accessibilityHidden(true)
    }
}

/// A misty grey scene, as a blurred desktop picture would look through glass. Only used in snapshots.
private struct DesktopStandIn: View {
    var body: some View {
        GeometryReader { geo in
            let r = max(geo.size.width, geo.size.height)
            ZStack {
                LinearGradient(colors: [Color(hex: 0x565A60), Color(hex: 0x4B4A49), Color(hex: 0x2C2D30)], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Color(hex: 0xA9ADB3).opacity(0.85), .clear], center: UnitPoint(x: 0.22, y: 0.08), startRadius: 0, endRadius: r * 0.55)
                RadialGradient(colors: [Color(hex: 0xB79E82).opacity(0.7), .clear], center: UnitPoint(x: 0.72, y: 0.5), startRadius: 0, endRadius: r * 0.5)
                RadialGradient(colors: [Color(hex: 0x1D1F22).opacity(0.9), .clear], center: UnitPoint(x: 0.25, y: 0.95), startRadius: 0, endRadius: r * 0.6)
                RadialGradient(colors: [Color(hex: 0x8E9AA0).opacity(0.5), .clear], center: UnitPoint(x: 0.98, y: 0.12), startRadius: 0, endRadius: r * 0.35)
            }
        }
    }
}

/// Behind every screen. `.matte` is the work surface: a darker pane set into the window's glass, with a fine
/// drawing grid and grain. `.glass` is the way in (opening, sign in, welcome, setup): the whole window is one pane
/// of dark glass over the desktop.
struct ConsoleGround: View {
    enum Kind { case matte, glass }
    var kind: Kind = .matte
    /// A soft light from above.
    var glow = true
    /// The pitch of the drawing grid, in points. 0 for none.
    var grid: CGFloat = 72

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1), h = max(geo.size.height, 1)
            ZStack {
                switch kind {
                case .matte:
                    // Not quite opaque: the glass of the window, and whatever light is in it, shows through.
                    LinearGradient(colors: [Color(hex: 0x0D0D0E, opacity: 0.7), Color(hex: 0x09090A, opacity: 0.78), Color(hex: 0x070708, opacity: 0.86)],
                                   startPoint: .top, endPoint: .bottom)
                case .glass:
                    WindowGlass(tint: 0.62)
                }
                if glow {
                    RadialGradient(colors: [.white.opacity(0.055), .white.opacity(0.012), .clear],
                                   center: UnitPoint(x: 0.5, y: -0.12), startRadius: 0, endRadius: max(w, h) * 0.8)
                }
                if grid > 0 { DrawingGrid(pitch: grid) }
                if kind == .matte { Grain() }
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Hairlines every `pitch` points with a small cross where every fourth pair meets, fading towards the bottom.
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
            ctx.stroke(lines, with: .color(.white.opacity(0.03 * strength)), lineWidth: 1)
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
            ctx.stroke(crosses, with: .color(.white.opacity(0.13 * strength)), lineWidth: 1)
        }
        .mask(LinearGradient(colors: [.white, .white.opacity(0.55), .white.opacity(0.2)], startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
    }
}

// MARK: Building blocks

/// A graphite card holding content.
struct Card<Content: View>: View {
    var padding: CGFloat = 20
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

/// A screen's title and one plain sentence saying what it is for, with an optional caption above.
struct PageHeader<Trailing: View>: View {
    let title: String
    let lede: String
    var eyebrow: String? = nil
    @ViewBuilder var trailing: Trailing
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let eyebrow {
                HStack(spacing: 9) {
                    EyebrowTick()
                    Text(eyebrow).eyebrow(Theme.muted)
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
                Numeral(value, style: big ? .bigMetric : .metric, tone: tone ?? Theme.text)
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

/// A small tag: a program's stage or a person's status. Neutral glass and plain words; only the dot is coloured.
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
        .background(.white.opacity(0.07), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
        .fixedSize()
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
    /// A table set in a graphite card, inset from the page edges.
    func consoleTable() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Theme.pane)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.15), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)))
            .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
            .padding(.horizontal, 32).padding(.bottom, 24)
    }
}

/// The standard page: scrolls over the ground and keeps a readable width. The ground itself is drawn once,
/// behind the whole work surface, by the frame around the page.
struct Page<Content: View>: View {
    var maxWidth: CGFloat = 1240
    @ViewBuilder var content: Content
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { content }
                    .padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 44)
                    .frame(maxWidth: maxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .background(GeometryReader { g in
                        Color.clear.preference(key: RailKey.self, value: RailReading(content: g.frame(in: .named("page"))))
                    })
            }
            .scrollContentBackground(.hidden)
            .coordinateSpace(name: "page")
            // A long page gets a rail of its sections down the right edge (see SectionRail in Kit.swift).
            .overlayPreferenceValue(RailKey.self) { reading in
                SectionRail(reading: reading) { title in
                    proxy.scrollTo(RailReading.anchor(title), anchor: .top)
                }
            }
        }
    }
}

// MARK: Buttons

/// Ignitris's buttons are pills. `.primaryAction` is the one thing to do next: white, lit. `.secondaryAction` is
/// every other button: quiet glass. `.quietAction` is a link-like button inside text and rows: underlined, never blue.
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
            .underline(kind == .quiet, color: .white.opacity(hover ? 0.8 : 0.34))
            .background {
                switch kind {
                case .primary:
                    Capsule()
                        .fill(LinearGradient(colors: [.white, Color(hex: 0xE4E4E7)], startPoint: .top, endPoint: .bottom))
                        .brightness(pressed ? -0.1 : 0)
                        .shadow(color: .white.opacity(enabled ? (hover ? 0.32 : 0.14) : 0), radius: hover ? 16 : 10)
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                case .secondary:
                    Capsule().fill(.white.opacity(pressed ? 0.17 : hover ? 0.12 : 0.075))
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
        case .primary: Theme.ink
        case .secondary: Theme.text
        case .quiet: hover ? .white : Theme.text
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
    /// Draws an input box whose edge brightens while it has the cursor. A click anywhere in the box, not only on the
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
                    .strokeBorder(warning ? Theme.caution.opacity(0.75) : focused ? Color.white.opacity(0.62) : Theme.lineStrong, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.1), lineWidth: 3)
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
            if let icon { Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(focused ? Theme.text : Theme.faint) }
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.faint))
                .focused($focused)
                .onSubmit(onSubmit)
        }
        .fieldWell($focused)
    }
}

/// A row of choices where exactly one is picked: pill tabs. The picked one is a lit pill, the rest are plain words.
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
                        .padding(.horizontal, 16).padding(.vertical, 7.5)
                        .frame(maxWidth: .infinity)
                        .background {
                            if on {
                                Capsule().fill(Theme.lift)
                                    .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.05)],
                                                                                   startPoint: .top, endPoint: .bottom)))
                                    .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.white.opacity(0.055), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
        .animation(reduceMotion || AppModel.isSnapshot ? nil : .spring(response: 0.32, dampingFraction: 0.86), value: selection)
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
                        .fill(isOn ? AnyShapeStyle(LinearGradient(colors: [.white, Color(hex: 0xE4E4E7)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Theme.well))
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(isOn ? .white.opacity(0.25) : Theme.lineStrong, lineWidth: 1)
                    if isOn { Image(systemName: "checkmark").font(.system(size: 9.5, weight: .heavy)).foregroundStyle(Theme.ink) }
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

/// The brand mark: the Ignitris eyes and the name.
struct BrandMark: View {
    var size: CGFloat = 24
    var showName = true
    @Environment(\.textScale) private var scale
    var body: some View {
        HStack(spacing: 9) {
            EyesMark(size: size, glow: 0.35)
            if showName {
                Text("Ignitris").font(.system(size: size * 0.66 * min(scale, 1.25), weight: .semibold)).tracking(-0.2).foregroundStyle(Theme.text)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ignitris")
    }
}

/// Two letters for a business or a person, on a small pane of glass. Never a colour tile: those are for numbers.
struct Initials: View {
    let name: String
    var size: CGFloat = 30
    /// People are round; businesses are rounded squares.
    var round = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        let d = size * min(scale, 1.25)
        let shape = RoundedRectangle(cornerRadius: round ? d / 2 : d * 0.3, style: .continuous)
        Text(letters.isEmpty ? "I" : letters)
            .font(.system(size: max(10, d * 0.38), weight: .semibold))
            .tracking(0.3)
            .foregroundStyle(Theme.text)
            .frame(width: d, height: d)
            .background {
                shape.fill(LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom))
            }
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .accessibilityHidden(true)
    }
}
