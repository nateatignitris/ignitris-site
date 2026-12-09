import SwiftUI
import AppKit
import IgnitrisCore

// The look of Ignitris: graphite soft glass, as in the approved Overview.
//  • A charcoal ground, lit softly from the top left. Panels are one charcoal pane each, with a hairline edge that
//    catches the light from above. No drawing grid, no grain, no decoration that carries no information.
//  • One typeface, Geist, in regular and medium weights; Geist Mono for readouts and axis labels.
//  • Small labels are plain sentence case in a muted grey, never wide capitals, and never under 11 pt.
//  • Numbers lead: large, regular weight, one even tone, so "+$92,282" reads as one number.
//  • Colour is rare and quiet: a stage or a status is a small muted dot beside plain words. Blue belongs to the
//    Ignitris mark and to the one thing waiting for a person (the approvals), nothing else.
//  • The one thing to do next is an off-white button; every other button is a charcoal control with a hairline.
//  • Compact, never small: body text is 14 pt and grows with View › Bigger Text.

enum Theme {
    // The ground and surfaces, darkest to lightest (in the dark look; the light look mirrors them).
    static let pageHex: UInt32 = 0x09090B
    static let page = Color(dark: 0x09090B, light: 0xFAFAFA)
    static let well = Color(dark: 0x0C0C0E, light: 0xF4F4F5)
    static let card = Color(dark: 0x111113, light: 0xFFFFFF)
    /// A card as a pane of glass: what is under it shows through a little.
    static let pane = Color(dark: 0x111113, light: 0xFFFFFF, opacity: 0.96)
    static let cardTop = Color(dark: 0x141416, light: 0xFFFFFF)
    static let raised = Color(dark: 0x18181B, light: 0xFFFFFF)
    static let lift = Color(dark: 0x202024, light: 0xF4F4F5)
    /// The tint laid over frosted glass so it stays calm.
    static let glass = Color(dark: 0x0C0C0E, light: 0xFAFAFA, opacity: 0.62)

    // Lines
    static let line = Color.fg.opacity(0.08)
    static let lineStrong = Color.fg.opacity(0.15)
    /// A card's edge.
    static let edge = Color(dark: 0x222226, light: 0xE4E4E7)

    // Text
    static let text = Color(dark: 0xFAFAFA, light: 0x09090B)
    static let muted = Color(dark: 0xA1A1AA, light: 0x71717A)
    /// For marks that only decorate. Anything a person needs to read uses `muted` or brighter.
    static let faint = Color(dark: 0x8A8A93, light: 0x8A8A93)
    /// Ink on the primary button (white in the dark look, zinc in the light one).
    static let ink = Color(dark: 0x18181B, light: 0xFFFFFF)

    // The brand: the blue of the Ignitris mark.
    static let brand = Color(fixed: 0x007BFF)
    /// What is waiting for a person (the approvals): the one other place blue is used.
    static let waiting = Color(dark: 0x60A5FA, light: 0x2563EB)
    /// The system itself: selection, focus, live data, and the primary button.
    static let signal = Color(dark: 0xFAFAFA, light: 0x18181B)

    // Meaning
    static let positive = Color(dark: 0x4ADE80, light: 0x16A34A)
    /// On white this is a mustard, not a rust: at 0xB45309 it sat a few degrees from the orange of `tangerine` and
    /// "waiting" could not be told from "left".
    static let caution = Color(dark: 0xFBBF24, light: 0xA16207)
    static let negative = Color(dark: 0xF87171, light: 0xDC2626)
    static let neutral = Color(dark: 0xA1A1AA, light: 0x71717A)
    static let violet = Color(dark: 0xA78BFA, light: 0x7C3AED)

    // Tones for dots and thin bars (never fills behind text).
    static let butter = Color(dark: 0xFBBF24, light: 0xCA8A04)
    static let tangerine = Color(dark: 0xFB923C, light: 0xEA580C)
    static let lilac = Color(dark: 0xA78BFA, light: 0x7C3AED)
    static let lime = Color(dark: 0x4ADE80, light: 0x16A34A)
    static let sky = Color(dark: 0x60A5FA, light: 0x2563EB)

    /// Whatever is lit gets a soft edge in the text colour, not a colour.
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
        // The same colours as the four tiles that count them.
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
        case .pageTitle: 32
        case .title: 17
        case .heading: 14.5
        case .body, .bodyStrong: 14
        case .label: 12.5
        case .small: 11.5
        case .metric: 28
        case .bigMetric: 44
        case .hero: 63
        case .tile: 36
        case .eyebrow: 12.5
        case .data: 12
        }
    }
    var weight: Font.Weight {
        switch self {
        case .pageTitle, .title, .heading, .bodyStrong: .medium
        default: .regular
        }
    }
    var mono: Bool { self == .data }
    var tracking: CGFloat {
        switch self {
        case .display: -1.2
        case .pageTitle: -0.9
        case .title: -0.2
        case .metric: -0.9
        case .bigMetric: -1.8
        case .hero: -3.2
        case .tile: -1.3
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

    /// A small label: plain sentence case in a muted grey.
    func eyebrow(_ color: Color = Theme.muted) -> some View {
        textStyle(.eyebrow).foregroundStyle(color)
    }

    /// A card: one charcoal pane on the ground, with a hairline edge that catches the light from above.
    func panel(radius: CGFloat = 15, fill: Color? = nil) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Theme.card))
        }
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.edge, lineWidth: 1)
        }
    }

    /// A sunk area inside a card: darker than the card, with a hairline edge.
    func well(radius: CGFloat = 11) -> some View {
        background(Theme.well, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.fg.opacity(0.07)))
    }

    /// Frosted glass for things that float over other things: chips on a picture, notes in a feed, the toast.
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
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// A pane of dark glass the size of whatever it is behind. `tint` is how much graphite is laid over the blur:
/// 0.4 for a sidebar that glows, 0.6 for a whole page that must stay easy to read.
private struct GlassBaseKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// True under a view that already draws the window's glass once for every page in it (RootView). Pages there
    /// add only their light: the blur of the desktop can't be faded, so two pages each drawing their own would show
    /// it twice, washed out, while one fades into the other.
    var glassBase: Bool {
        get { self[GlassBaseKey.self] }
        set { self[GlassBaseKey.self] = newValue }
    }
}

struct WindowGlass: View {
    var tint = 0.5
    /// Draw the glass itself even under a shared base (the base is drawn this way).
    var base = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.glassBase) private var glassBase
    var body: some View {
        ZStack {
            if glassBase && !base {
                // The glass and its tint are drawn once, under every page.
            } else if reduceTransparency {
                // With Reduce Transparency on, the glass is plain graphite.
                Color(hex: 0x16171A)
            } else if AppModel.isSnapshot {
                // A picture drawn by --snapshot has no desktop behind it, so a still of one stands in.
                DesktopStandIn()
            } else {
                BehindWindow()
            }
            if !glassBase || base { Color(hex: 0x0A0B0C).opacity(tint) }
            // Light of its own, so the glass has depth even over a black desktop: cool from the top left, warm
            // from the lower right. Neutral, never blue.
            GeometryReader { geo in
                let r = max(geo.size.width, geo.size.height)
                ZStack {
                    RadialGradient(colors: [Color.fg.opacity(0.1), Color.fg.opacity(0.03), .clear],
                                   center: UnitPoint(x: 0.08, y: -0.05), startRadius: 0, endRadius: r * 0.7)
                    RadialGradient(colors: [Color(hex: 0x6E7C92).opacity(0.05), .clear],
                                   center: UnitPoint(x: 0.92, y: 1.02), startRadius: 0, endRadius: r * 0.6)
                }
            }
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
                    LinearGradient(colors: [Color(hex: 0x18191C), Color(hex: 0x111214), Color(hex: 0x101114)],
                                   startPoint: UnitPoint(x: 0.15, y: 0), endPoint: UnitPoint(x: 0.85, y: 1))
                case .glass:
                    WindowGlass(tint: 0.8)
                }
                if glow {
                    RadialGradient(colors: [Color.fg.opacity(0.04), Color.fg.opacity(0.01), .clear],
                                   center: UnitPoint(x: 0.3, y: -0.1), startRadius: 0, endRadius: max(w, h) * 0.8)
                }
                // `grid` is kept for the callers' sake; the approved look has no drawing grid.
                let _ = grid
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
                Text(eyebrow).eyebrow(Theme.muted)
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
        let signs = replacingOccurrences(of: "+$", with: "+\u{2060}$").replacingOccurrences(of: "\u{2212}$", with: "\u{2212}\u{2060}$")
        // A range of amounts is never split: "+$3.20 and +$16.14" stays on one line.
        let range = signs.replacingOccurrences(of: #"(\d) and ([+\u2212]?\u2060?\$)"#, with: "$1\u{00A0}and\u{00A0}$2",
                                               options: .regularExpression)
        return range.noLoneLastWord
    }

    /// The last line of a caption never holds one word alone: its last few short words (up to 18 characters) travel
    /// together, so "of the likely gain" ends the caption rather than "gain".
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
                Circle().fill(color)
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
        .background(Color(hex: 0x1C1D21), in: Capsule())
        .overlay(Capsule().strokeBorder(Color(hex: 0x37393E)))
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
            Glyph(icon, size: 12.5).foregroundStyle(Theme.faint).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(text.keepAmountsTogether).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension View {
    /// A table set in a graphite card, inset from the page edges.
    func consoleTable() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Color(hex: 0x1C1D21))
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color(hex: 0x505258), Color(hex: 0x33353A)], startPoint: .top, endPoint: .bottom)))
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
                // 16 between the parts of a page, the same as between the cards inside them.
                VStack(alignment: .leading, spacing: 16) { content }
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

/// Ignitris's buttons. `.primaryAction` is the one thing to do next: off-white with dark ink. `.secondaryAction` is
/// every other button: a charcoal control with a hairline edge. `.quietAction` is a link-like button inside text and
/// rows: underlined, never blue.
/// Which side of a button's label carries a symbol, so that side can be padded 2 points less: a symbol is lighter
/// than a word, and equal padding makes the label look pushed away from it. Set with `.buttonIcon(.trailing)`.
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
                    shape.fill(Color(hex: hover ? 0xF4F7FB : 0xEAF0F8)).brightness(pressed ? -0.08 : 0)
                case .secondary:
                    shape.fill(Color(hex: pressed ? 0x2A2C31 : hover ? 0x222429 : 0x1C1D21))
                case .quiet:
                    EmptyView()
                }
            }
            .overlay {
                switch kind {
                case .primary:
                    shape.strokeBorder(Color(hex: 0xF4F8FF), lineWidth: 1)
                case .secondary:
                    shape.strokeBorder(Color(hex: hover ? 0x474A51 : 0x37393E), lineWidth: 1)
                case .quiet:
                    EmptyView()
                }
            }
            .opacity(enabled ? 1 : 0.4)
            .contentShape(shape)
            // Held down, a button gives a little, to 96%, and springs back on release. Not for links in text, and
            // not with Reduce Motion, where the change of shade alone says it was pressed.
            .scaleEffect(pressed && kind != .quiet && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: pressed)
            .onHover { hover = $0 && enabled }
            .animation(.easeOut(duration: 0.14), value: hover)
    }

    private var foreground: Color {
        switch kind {
        case .primary: Theme.ink
        case .secondary: Color(hex: 0xD7D9DD)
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
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(hex: 0x16171A))
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityHidden(true)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(warning ? Theme.caution.opacity(0.75) : focused ? Color.fg.opacity(0.55) : Color(hex: 0x37393E), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.fg.opacity(0.08), lineWidth: 3)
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
            if let icon { Glyph(icon, size: 12).foregroundStyle(focused ? Theme.text : Theme.faint) }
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

/// A tick box.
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

/// The brand mark: the Ignitris eyes, with no wordmark beside them.
struct BrandMark: View {
    var size: CGFloat = 24
    var body: some View {
        EyesMark(size: size, glow: 0)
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
            .font(.ig(max(10, d * 0.38), .medium))
            .tracking(0.2)
            .foregroundStyle(Theme.text)
            .frame(width: d, height: d)
            .background {
                // People get a calm colour of their own, the same in every list, search and the team circles.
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
