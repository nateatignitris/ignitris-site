import SwiftUI
import AppKit
import IgnitrisCore

// The look of Ignitris: calm, exact and easy to read.
//  • Type starts larger than the Mac default (15 pt body) and grows with View › Bigger Text.
//  • Colour carries meaning only: ember for Ignitris itself, green for proven, amber for not yet clear.
//  • Every number uses tabular digits so columns line up.

enum Theme {
    static let ember = Color(light: 0xFF6B2C, dark: 0xFF6B2C)
    /// Ember dark enough to read as text on light backgrounds.
    static let accent = Color(light: 0xB8461B, dark: 0xFF8A4F)
    static let positive = Color(light: 0x17784A, dark: 0x4CC38A)
    static let caution = Color(light: 0x9A6200, dark: 0xF2B33D)
    static let negative = Color(light: 0xAF2A22, dark: 0xFF7A6E)
    static let neutral = Color(light: 0x5E6470, dark: 0x9AA0AB)
    static let card = Color(nsColor: .controlBackgroundColor)
    static let page = Color(nsColor: .windowBackgroundColor)
    static let line = Color(nsColor: .separatorColor)
    static let muted = Color(nsColor: .secondaryLabelColor)
    static let faint = Color(nsColor: .tertiaryLabelColor)

    static func stageColor(_ s: Stage) -> Color {
        switch s {
        case .draft: neutral
        case .pilot: Color(light: 0x2F5FB3, dark: 0x6F9BEB)
        case .proven: positive
        case .always: accent
        }
    }

    static func statusColor(_ k: PersonStatus.Kind) -> Color {
        switch k {
        case .waiting: neutral
        case .open: Color(light: 0x2F5FB3, dark: 0x6F9BEB)
        case .won: positive
        case .lost: negative
        }
    }
}

extension Color {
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
    case pageTitle, title, heading, body, bodyStrong, label, small, metric, bigMetric

    var size: CGFloat {
        switch self {
        case .pageTitle: 28
        case .title: 20
        case .heading: 16
        case .body, .bodyStrong: 15
        case .label: 13.5
        case .small: 12.5
        case .metric: 26
        case .bigMetric: 40
        }
    }
    var weight: Font.Weight {
        switch self {
        case .pageTitle, .title: .semibold
        case .heading, .bodyStrong: .semibold
        case .metric, .bigMetric: .medium
        default: .regular
        }
    }
}

private struct Styled: ViewModifier {
    @Environment(\.textScale) private var scale
    let style: TextStyle
    func body(content: Content) -> some View {
        content.font(.system(size: style.size * scale, weight: style.weight)).monospacedDigit()
    }
}

extension View {
    func textStyle(_ s: TextStyle) -> some View { modifier(Styled(style: s)) }
}

// MARK: Building blocks

/// A white (or dark) panel with a hairline border.
struct Card<Content: View>: View {
    var padding: CGFloat = 20
    /// Stretch to the tallest card in the row (the row needs `.fixedSize(horizontal: false, vertical: true)`).
    var fill = false
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }
}

/// A screen's title and one plain sentence saying what it is for.
struct PageHeader<Trailing: View>: View {
    let title: String
    let lede: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                Text(title).textStyle(.pageTitle)
                Spacer(minLength: 0)
                trailing
            }
            Text(lede).textStyle(.body).foregroundStyle(Theme.muted)
                .frame(maxWidth: 760, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, lede: String) { self.init(title: title, lede: lede) { EmptyView() } }
}

struct SectionTitle: View {
    let title: String
    var detail: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).textStyle(.title)
            if let detail { Text(detail.keepAmountsTogether).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A labelled number with a plain explanation underneath.
extension String {
    /// Joins a sign to the amount after it so a line never breaks between "+" and "$154,048".
    var keepAmountsTogether: String {
        replacingOccurrences(of: "+$", with: "+\u{2060}$").replacingOccurrences(of: "\u{2212}$", with: "\u{2212}\u{2060}$")
    }
}

struct Metric: View {
    let label: String
    let value: String
    var detail: String? = nil
    var tone: Color? = nil
    var big = false
    /// For words rather than a number ("Every 15 minutes"): smaller, and wraps instead of shrinking.
    var words = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).textStyle(.label).foregroundStyle(Theme.muted)
            if words {
                Text(value).textStyle(.heading).foregroundStyle(tone ?? .primary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(value).textStyle(big ? .bigMetric : .metric).foregroundStyle(tone ?? .primary)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            if let detail { Text(detail.keepAmountsTogether).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small coloured label: a program's stage or a person's status.
struct Chip: View {
    let text: String
    let color: Color
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).textStyle(.label).foregroundStyle(color)
        }
        .padding(.horizontal, 9).padding(.vertical, 3)
        .background(color.opacity(0.1), in: Capsule())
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
                HStack(spacing: 8) {
                    ZStack {
                        Circle().fill(done ? Theme.stageColor(stage) : Color.clear).frame(width: 22, height: 22)
                        Circle().strokeBorder(done ? Theme.stageColor(stage) : Theme.line, lineWidth: 1.5).frame(width: 22, height: 22)
                        if s.step < stage.step { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white) }
                        else if s == stage { Circle().fill(.white).frame(width: 7, height: 7) }
                    }
                    Text(s.label).textStyle(s == stage ? .bodyStrong : .body).foregroundStyle(done ? .primary : Theme.muted)
                }
                if s != .always {
                    Rectangle().fill(s.step < stage.step ? Theme.stageColor(stage) : Theme.line).frame(height: 1.5)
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
        HStack(alignment: .firstTextBaseline) {
            Text(label).textStyle(.body).foregroundStyle(Theme.muted)
            Spacer(minLength: 16)
            Text(value).textStyle(.bodyStrong).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 7)
    }
}

struct Note: View {
    let text: String
    var icon = "info.circle"
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).foregroundStyle(Theme.muted)
            Text(text.keepAmountsTogether).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The standard page frame: scrolls, keeps a readable width, generous margins.
struct Page<Content: View>: View {
    var maxWidth: CGFloat = 1180
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) { content }
                .padding(.horizontal, 36).padding(.top, 28).padding(.bottom, 48)
                .frame(maxWidth: maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .background(Theme.page)
    }
}
