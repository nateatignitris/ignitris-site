import SwiftUI
import IgnitrisCore

// The look of the three screens: a pale ground, white sheets, one blue, plain weights and big targets.

enum Paper {
    static let ground = Color(fixed: 0xEEF2F7)
    static let sheet = Color(fixed: 0xFFFFFF)
    static let ink = Color(fixed: 0x1B2533)
    static let second = Color(fixed: 0x3B475A)
    static let muted = Color(fixed: 0x56637A)
    static let blue = Color(fixed: 0x0B62D6)
    static let blueHover = Color(fixed: 0x0954B8)
    static let quiet = Color(fixed: 0xE9EEF5)
    static let quietHover = Color(fixed: 0xDDE5EF)
    static let line = Color(fixed: 0xE3E8EF)
    static let lineStrong = Color(fixed: 0xD5DEE9)
    static let edge = Color(fixed: 0xC6D0DD)
    static let chosen = Color(fixed: 0xE6EFFB)
    static let rowHover = Color(fixed: 0xF3F6FA)
    static let field = Color(fixed: 0xF5F8FB)
    static let note = Color(fixed: 0xEAF0F8)
    static let track = Color(fixed: 0xDFE6EF)
    static let barTrack = Color(fixed: 0xDBE3ED)
    static let barGrey = Color(fixed: 0x6D7C93)
    static let done = Color(fixed: 0x1F6241)
    static let caution = Color(fixed: 0x7D4A0E)
    static let cautionFill = Color(fixed: 0xFBF0DD)
    static let chevron = Color(fixed: 0x7B889C)
    static let focus = Color(fixed: 0x8EBCF7)
    static let tints: [(Color, Color)] = [(Color(fixed: 0xDBE8FB), Color(fixed: 0x1D4F94)), (Color(fixed: 0xF9E6CF), Color(fixed: 0x7D4A0E)),
                                          (Color(fixed: 0xDCF0E4), Color(fixed: 0x1F6241)), (Color(fixed: 0xEBE2F8), Color(fixed: 0x5A3B91)),
                                          (Color(fixed: 0xFBE0E2), Color(fixed: 0x8F2F3B))]
}

// MARK: Words

private struct PaperText: ViewModifier {
    @Environment(\.textScale) private var scale
    let size: CGFloat, weight: Font.Weight, color: Color, leading: CGFloat
    func body(content: Content) -> some View {
        content.font(.ig(size * scale, weight)).monospacedDigit()
            .tracking(size >= 40 ? -size * 0.032 : size >= 26 ? -size * 0.024 : size >= 20 ? -size * 0.012 : 0)
            .lineSpacing(leading * scale).foregroundStyle(color)
    }
}

extension View {
    func paper(_ size: CGFloat = 16, _ weight: Font.Weight = .regular, _ color: Color = Paper.ink, leading: CGFloat = 0) -> some View {
        modifier(PaperText(size: size, weight: weight, color: color, leading: leading))
    }

    func sheet(radius: CGFloat = 28) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Paper.sheet)
                .shadow(color: Paper.ink.opacity(0.06), radius: 1, y: 1)
                .shadow(color: Paper.ink.opacity(0.10), radius: 18, y: 14)
        }
    }

    /// The blue ring around whatever the keyboard is on.
    func ring(_ on: Bool, radius: CGFloat) -> some View {
        overlay { if on { RoundedRectangle(cornerRadius: radius + 3, style: .continuous).strokeBorder(Paper.focus, lineWidth: 3).padding(-4) } }
    }
}

// MARK: Buttons

/// The one thing to do next: blue. Anything else that is a button: pale.
struct PaperButton: ButtonStyle {
    enum Kind { case go, alt }
    var kind = Kind.go
    var wide: CGFloat = 0
    /// Among a page's numbers and lists, where the big one would shout.
    var small = false

    func makeBody(configuration: Configuration) -> some View { Face(kind: kind, wide: wide, small: small, configuration: configuration) }

    private struct Face: View {
        let kind: Kind, wide: CGFloat, small: Bool
        let configuration: Configuration
        @Environment(\.textScale) private var scale
        @Environment(\.isEnabled) private var enabled
        @Environment(\.isFocused) private var focused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hover = false

        var body: some View {
            let go = kind == .go, r: CGFloat = small ? 9 : 14
            configuration.label
                .font(.ig((small ? 14 : 16.5) * scale, .medium)).monospacedDigit().lineLimit(1)
                .foregroundStyle(go ? Color.white : Paper.ink)
                .padding(.horizontal, small ? 14 : go ? 26 : 22)
                .frame(minWidth: wide, minHeight: (small ? 34 : 50) * min(scale, 1.2))
                .background(go ? (hover ? Paper.blueHover : Paper.blue) : (hover ? Paper.quietHover : Paper.quiet), in: RoundedRectangle(cornerRadius: r, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: r, style: .continuous))
                .ring(focused, radius: r)
                .opacity(enabled ? 1 : 0.42)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
                .animation(.easeOut(duration: 0.13), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.13), value: hover)
                .onHover { hover = $0 }
        }
    }
}

/// A button that is only its words, in blue.
struct PaperLink: ButtonStyle {
    var size: CGFloat = 15
    func makeBody(configuration: Configuration) -> some View { Face(size: size, configuration: configuration) }
    private struct Face: View {
        let size: CGFloat
        let configuration: Configuration
        @Environment(\.textScale) private var scale
        @Environment(\.isFocused) private var focused
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        var body: some View {
            configuration.label.font(.ig(size * scale, .medium)).foregroundStyle(!enabled ? Paper.muted : hover ? Paper.blueHover : Paper.blue).underline(hover && enabled)
                .frame(minHeight: 40).contentShape(Rectangle()).opacity(!enabled ? 0.6 : configuration.isPressed ? 0.7 : 1).ring(focused, radius: 6).onHover { hover = $0 }
        }
    }
}

/// A whole row that can be pressed.
struct PaperRow: ButtonStyle {
    var chosen = false
    func makeBody(configuration: Configuration) -> some View { Face(chosen: chosen, configuration: configuration) }
    private struct Face: View {
        let chosen: Bool
        let configuration: Configuration
        @Environment(\.isFocused) private var focused
        @State private var hover = false
        var body: some View {
            configuration.label
                .background(chosen ? Paper.chosen : hover ? Paper.rowHover : .clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .ring(focused, radius: 14)
                .animation(.easeOut(duration: 0.1), value: hover)
                .onHover { hover = $0 }
        }
    }
}

// MARK: Pieces

struct Chevron: View {
    var down = false
    var color = Paper.chevron
    var body: some View {
        Path { p in
            p.move(to: down ? CGPoint(x: 4, y: 6.2) : CGPoint(x: 6.2, y: 4))
            p.addLine(to: down ? CGPoint(x: 8, y: 10.2) : CGPoint(x: 10.2, y: 8))
            p.addLine(to: down ? CGPoint(x: 12, y: 6.2) : CGPoint(x: 6.2, y: 12))
        }
        .stroke(color, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        .frame(width: 16, height: 16).accessibilityHidden(true)
    }
}

struct InitialsDisc: View {
    let name: String
    let id: String
    var size: CGFloat = 42
    var body: some View {
        let t = Paper.tints[Int(Shuffle.hash(id) % UInt64(Paper.tints.count))]
        Text(DailyWords.initials(name)).font(.ig(size * 0.345, .medium)).foregroundStyle(t.1)
            .frame(width: size, height: size).background(t.0, in: Circle()).accessibilityHidden(true)
    }
}

/// How long something is against the longest, as a bar.
struct Bar: View {
    let share: Double
    var color = Paper.blue
    var track: Color? = nil
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                if let track { Capsule().fill(track) }
                Capsule().fill(color).frame(width: max(share > 0 ? 8 : 0, g.size.width * min(1, max(0, share))))
            }
        }
        .frame(height: 8).accessibilityHidden(true)
    }
}

/// A list to pick one thing from: a white box with the choice in it.
struct PaperPicker<T: Hashable>: View {
    let name: String
    let options: [(T, String)]
    @Binding var choice: T
    var placeholder = ""
    var fill = true
    var small = false
    @Environment(\.textScale) private var scale
    @State private var hover = false

    var body: some View {
        let r: CGFloat = small ? 9 : 12
        Menu {
            ForEach(Array(options.enumerated()), id: \.offset) { _, o in
                Button { choice = o.0 } label: { if o.0 == choice { Label(o.1, systemImage: "checkmark") } else { Text(o.1) } }
            }
        } label: {
            HStack(spacing: 10) {
                Text(options.first { $0.0 == choice }?.1 ?? placeholder).font(.ig((small ? 14 : 15.5) * scale)).foregroundStyle(Paper.ink).lineLimit(1)
                if fill { Spacer(minLength: 0) }
                Chevron(down: true, color: Paper.muted)
            }
            .padding(.leading, small ? 11 : 14).padding(.trailing, small ? 8 : 12)
            .frame(minHeight: small ? 34 : 44)
            .background(hover ? Paper.field : Paper.sheet, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(Paper.lineStrong, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: r, style: .continuous))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize(horizontal: !fill, vertical: true)
        .onHover { hover = $0 }
        .accessibilityLabel(name)
        .accessibilityValue(options.first { $0.0 == choice }?.1 ?? placeholder)
    }
}

struct PaperField: View {
    let name: String
    @Binding var text: String
    var prompt = ""
    var size: CGFloat = 16
    @Environment(\.textScale) private var scale
    @FocusState private var focused: Bool
    var body: some View {
        TextField(name, text: $text, prompt: Text(prompt).foregroundStyle(Paper.chevron))
            .textFieldStyle(.plain).labelsHidden().focused($focused)
            .font(.ig(size * scale)).foregroundStyle(Paper.ink)
            .padding(.horizontal, size < 15 ? 11 : 14).frame(minHeight: size > 20 ? 58 : size < 15 ? 34 : 44)
            .background(Paper.sheet, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(focused ? Paper.blue : Paper.edge, lineWidth: focused ? 2 : 1))
            .accessibilityLabel(name)
    }
}

/// A tick box with a sentence beside it. The sentence can be pressed too.
struct PaperTick: View {
    let text: String
    @Binding var on: Bool
    var small = false
    var body: some View {
        Button { on.toggle() } label: {
            HStack(alignment: .top, spacing: small ? 10 : 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(on ? Paper.blue : Paper.sheet)
                    RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(on ? Paper.blue : Paper.chevron, lineWidth: 1.5)
                    if on {
                        Path { p in p.move(to: CGPoint(x: 5.5, y: 11.5)); p.addLine(to: CGPoint(x: 9.5, y: 15.3)); p.addLine(to: CGPoint(x: 16.5, y: 7)) }
                            .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    }
                }
                .frame(width: 22, height: 22).padding(.top, 1)
                Text(text).paper(small ? 14.5 : 16, leading: 3).multilineTextAlignment(.leading).padding(.top, small ? 1 : 0).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore).accessibilityLabel(text).accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isToggle)
    }
}

/// What just happened, with a way to take it back.
struct NoteStrip: View {
    let note: GymDesk.Note
    let back: () -> Void
    var body: some View {
        HStack(spacing: 4) {
            Text(note.text).paper(16).lineLimit(1)
            if note.back != .none {
                Button(note.back == .cancel ? "Cancel" : "Undo", action: back).buttonStyle(PaperLink(size: 16)).padding(.horizontal, 12)
            }
        }
        .padding(.leading, 18).padding(.trailing, note.back == .none ? 18 : 4).frame(minHeight: 44)
        .background(Paper.note, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .fixedSize()
        // With nothing to press on it, whatever is under it can still be clicked.
        .allowsHitTesting(note.back != .none)
        .accessibilityElement(children: .contain)
    }
}
