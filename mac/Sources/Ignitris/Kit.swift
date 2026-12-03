import SwiftUI
import IgnitrisCore

// The pieces the screens are built from, beyond plain cards: big light numbers, colour tiles, chips, gauges, small
// charts and feed notes. See Theme.swift for the rules they follow.

// MARK: Numbers

/// A number set large and light, with its sign, currency mark, cents and units dimmed so the digits lead:
/// "+$92,282", "23.2%", "$39.92".
struct Numeral: View {
    let value: String
    var style: TextStyle = .metric
    var tone: Color = Theme.text
    /// Never shrink and never cut: the number takes the room it needs and what is beside it gives way.
    var rigid = false
    @Environment(\.textScale) private var scale

    init(_ value: String, style: TextStyle = .metric, tone: Color = Theme.text, rigid: Bool = false) {
        self.value = value
        self.style = style
        self.tone = tone
        self.rigid = rigid
    }

    var body: some View {
        if rigid {
            Text(attributed).monospacedDigit().lineLimit(1).fixedSize().layoutPriority(1).accessibilityLabel(value)
        } else {
            Text(attributed)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel(value)
        }
    }

    private var attributed: AttributedString {
        let size = style.size * scale
        let main = Font.system(size: size, weight: style.weight)
        let small = Font.system(size: size * 0.58, weight: style.weight == .light ? .regular : style.weight)
        let dim = tone.opacity(0.5)
        let chars = Array(value)
        let isAmount = chars.contains { "$%".contains($0) }
        var out = AttributedString()
        var afterPoint = false
        for (i, ch) in chars.enumerated() {
            var run = AttributedString(String(ch))
            run.font = main
            run.kern = style.tracking
            if ch.isNumber {
                run.foregroundColor = afterPoint ? dim : tone
            } else if ch == "," {
                run.foregroundColor = tone
            } else if ch == ".", i + 1 < chars.count, chars[i + 1].isNumber, i > 0, chars[i - 1].isNumber {
                afterPoint = true
                run.foregroundColor = dim
            } else {
                afterPoint = false
                if ch == "%" {
                    run.font = small
                    run.foregroundColor = dim
                } else if ch.isLetter {
                    // Words beside an amount ("to", "pts") step back; a value that is a word ("Proven") does not.
                    run.foregroundColor = isAmount ? dim : tone
                    if isAmount { run.font = small }
                } else {
                    run.foregroundColor = ch == " " ? tone : dim
                }
            }
            out += run
        }
        return out
    }
}

// MARK: Colour tiles

/// One of the numbers that matter most, on a solid colour tile in black ink.
struct StatTile<Extra: View>: View {
    let label: String
    let value: String
    var detail: String? = nil
    var tone: Color = Theme.butter
    var icon: String? = nil
    @ViewBuilder var extra: Extra
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                Text(label).textStyle(.eyebrow).textCase(.uppercase).foregroundStyle(Theme.ink.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if let icon {
                    Image(systemName: icon).font(.system(size: 11.5, weight: .bold)).foregroundStyle(Theme.ink.opacity(0.8))
                        .frame(width: 26, height: 26)
                        .background(Theme.ink.opacity(0.1), in: Circle())
                }
            }
            // Two lines are always kept for the caption, so the numbers of a row of tiles sit on one line.
            .frame(minHeight: 30 * scale, alignment: .top)
            Numeral(value, style: .tile, tone: Theme.ink)
                .padding(.top, 10)
            if let detail {
                Text(detail.keepAmountsTogether).font(.system(size: 11.5 * scale, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.74))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }
            extra
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(tone)
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0)], startPoint: .topLeading, endPoint: .center))
                }
                .shadow(color: tone.opacity(0.16), radius: 18, y: 8)
        }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 0.75))
        .accessibilityElement(children: .combine)
    }
}

extension StatTile where Extra == EmptyView {
    init(label: String, value: String, detail: String? = nil, tone: Color = Theme.butter, icon: String? = nil) {
        self.init(label: label, value: value, detail: detail, tone: tone, icon: icon) { EmptyView() }
    }
}

/// A thin bar of ink on a tile, filled to `share` (0…1).
struct InkBar: View {
    let share: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.ink.opacity(0.14))
                Capsule().fill(Theme.ink.opacity(0.85)).frame(width: max(4, geo.size.width * min(max(share, 0), 1)))
            }
        }
        .frame(height: 4)
    }
}

// MARK: Chips, bars and marks

/// Chips in a row. When the row runs out of room they go on to a second line, so none is ever cut off or hidden.
/// The last one can sit at the far end.
struct ChipFlow: Layout {
    var spacing: CGFloat = 8
    var lastTrailing = false

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], height: CGFloat) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for v in subviews {
            let size = v.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += row + spacing; row = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            row = max(row, size.height)
        }
        if lastTrailing, width.isFinite, let last = frames.indices.last {
            frames[last].origin.x = max(frames[last].minX, width - frames[last].width)
        }
        return (frames, y + row)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let made = arrange(subviews, width: width)
        return CGSize(width: width.isFinite ? width : (made.frames.map(\.maxX).max() ?? 0), height: made.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let made = arrange(subviews, width: bounds.width)
        for (v, f) in zip(subviews, made.frames) {
            v.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }
}


/// A count with its name, in a small rounded box: "14 clubs".
struct StatChip: View {
    let value: String
    let label: String
    var tone: Color? = nil
    var body: some View {
        HStack(spacing: 7) {
            if let tone { StatusDot(color: tone, size: 6) }
            Text(value).textStyle(.bodyStrong).foregroundStyle(Theme.text)
            Text(label).textStyle(.label).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.line))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// The upright bar that marks whatever is lit.
struct SheenBar: View {
    var width: CGFloat = 3
    var height: CGFloat? = nil
    var body: some View {
        RoundedRectangle(cornerRadius: width / 2, style: .continuous)
            .fill(Theme.sheen(.top, .bottom))
            .frame(width: width, height: height)
            .accessibilityHidden(true)
    }
}

/// The small upright mark before a caption. Plain: the sheen is kept for whatever is lit.
struct EyebrowTick: View {
    var height: CGFloat = 11
    var body: some View {
        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
            .fill(Theme.text.opacity(0.62))
            .frame(width: 3, height: height)
            .accessibilityHidden(true)
    }
}

/// The small arrow in the corner of a card that opens something.
struct CornerArrow: View {
    var body: some View {
        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
            .frame(width: 24, height: 24)
            .background(.white.opacity(0.05), in: Circle())
            .overlay(Circle().strokeBorder(Theme.line))
            .accessibilityHidden(true)
    }
}

/// A symbol in a soft disc of its own colour.
struct IconDisc: View {
    let icon: String
    var tone: Color = Theme.muted
    var size: CGFloat = 32
    var body: some View {
        Image(systemName: icon).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(tone)
            .frame(width: size, height: size)
            .background(tone.opacity(0.13), in: Circle())
            .overlay(Circle().strokeBorder(tone.opacity(0.28)))
            .accessibilityHidden(true)
    }
}

/// A ring filled to `share` (0…1), with something in the middle.
struct RingGauge<Center: View>: View {
    let share: Double
    var size: CGFloat = 46
    var line: CGFloat = 4
    /// nil draws the ring in plain white. The sheen is kept for the lit slab.
    var tone: Color? = nil
    @ViewBuilder var center: Center

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.1), lineWidth: line)
            Circle().trim(from: 0, to: min(max(share, 0.004), 1))
                .stroke(tone ?? Theme.text, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            center
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension RingGauge where Center == EmptyView {
    init(share: Double, size: CGFloat = 46, line: CGFloat = 4, tone: Color? = nil) {
        self.init(share: share, size: size, line: line, tone: tone) { EmptyView() }
    }
}

/// A small line chart with no axes: the shape of a number over time.
struct Sparkline: View {
    let values: [Double]
    var tone: Color = Theme.text
    var fill = true
    /// A level to rule across the chart, such as zero.
    var rule: Double? = nil

    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1 else { return }
            let lo = min(values.min() ?? 0, rule ?? .infinity), hi = max(values.max() ?? 1, rule ?? -.infinity)
            let span = max(hi - lo, 1e-9)
            let inset: CGFloat = 3
            func pt(_ i: Int) -> CGPoint {
                CGPoint(x: inset + (size.width - 2 * inset) * CGFloat(i) / CGFloat(values.count - 1),
                        y: inset + (size.height - 2 * inset) * CGFloat(1 - (values[i] - lo) / span))
            }
            if let rule {
                let y = inset + (size.height - 2 * inset) * CGFloat(1 - (rule - lo) / span)
                var r = Path(); r.move(to: CGPoint(x: 0, y: y)); r.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(r, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            }
            var line = Path()
            line.move(to: pt(0))
            for i in 1..<values.count { line.addLine(to: pt(i)) }
            if fill {
                var area = line
                area.addLine(to: CGPoint(x: pt(values.count - 1).x, y: size.height))
                area.addLine(to: CGPoint(x: pt(0).x, y: size.height))
                area.closeSubpath()
                ctx.fill(area, with: .linearGradient(Gradient(colors: [tone.opacity(0.28), tone.opacity(0)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            ctx.stroke(line, with: .color(tone), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            let end = pt(values.count - 1)
            ctx.fill(Path(ellipseIn: CGRect(x: end.x - 5, y: end.y - 5, width: 10, height: 10)), with: .color(tone.opacity(0.25)))
            ctx.fill(Path(ellipseIn: CGRect(x: end.x - 2.5, y: end.y - 2.5, width: 5, height: 5)), with: .color(.white))
        }
        .accessibilityHidden(true)
    }
}

/// A note in a feed: a symbol, what it says, and one thing to do about it.
struct FeedNote<Action: View>: View {
    let icon: String
    var tone: Color = Theme.muted
    var kicker: String? = nil
    let text: String
    /// The first note in a feed is lighter, like an unread message.
    var lifted = false
    @ViewBuilder var action: Action

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            IconDisc(icon: icon, tone: tone, size: 34)
            VStack(alignment: .leading, spacing: 6) {
                if let kicker { Text(kicker).eyebrow(tone) }
                Text(text.keepAmountsTogether).textStyle(.label).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                action.padding(.top, 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(13)
        .background(.white.opacity(lifted ? 0.085 : 0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(LinearGradient(colors: [.white.opacity(lifted ? 0.2 : 0.11), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom)))
    }
}

/// A feed note folded to one line: its disc, a few words and an arrow. The whole line is the button.
struct FeedLine: View {
    let icon: String
    var tone: Color = Theme.muted
    let text: String
    /// The full note, shown when the pointer rests on the line and read out by VoiceOver.
    var hint: String = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                IconDisc(icon: icon, tone: tone, size: 26)
                Text(text).textStyle(.label).foregroundStyle(Theme.text).lineLimit(2)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 13).padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .background(.white.opacity(hover ? 0.075 : 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.11), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(hint)
        .accessibilityHint(hint)
    }
}

/// A hairline with a small square at the start: the callout line on a drawing.
struct Callout: View {
    var length: CGFloat = 60
    var body: some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 1).strokeBorder(.white.opacity(0.7), lineWidth: 1).frame(width: 7, height: 7)
            Rectangle().fill(.white.opacity(0.35)).frame(width: length, height: 1)
        }
        .accessibilityHidden(true)
    }
}

// MARK: Bars, rails and lit edges

/// A chance from 0 to 100 as a number and a thin bar. Safe in a table cell: it reads nothing from the model.
struct ChanceBar: View {
    let value: Double
    var tone: Color = Theme.text
    var width: CGFloat = 60

    var body: some View {
        HStack(spacing: 9) {
            Text(Format.pct(value / 100, 0)).textStyle(.bodyStrong).monospacedDigit().foregroundStyle(Theme.text)
                .frame(minWidth: 38, alignment: .trailing)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.1))
                Capsule().fill(tone).frame(width: max(3, width * min(max(value, 0), 100) / 100))
            }
            .frame(width: width, height: 4)
        }
        .accessibilityElement()
        .accessibilityLabel(Format.pct(value / 100, 0))
    }
}

/// Things that happened, in order, on a hairline rail. The first one is the brightest.
struct Rail: View {
    struct Entry {
        var when: String
        var text: String
        var detail: String? = nil
        var tone: Color? = nil
    }
    let entries: [Entry]
    /// Whether the first entry is the bright one (the newest).
    var lead = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { i, e in
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) {
                        Group {
                            if i == 0 && lead && e.tone == nil { Circle().fill(Theme.text) }
                            else { Circle().fill(e.tone ?? Theme.neutral) }
                        }
                        .frame(width: 7, height: 7).padding(.top, 4)
                        if i < entries.count - 1 {
                            Rectangle().fill(Theme.lineStrong).frame(width: 1).frame(maxHeight: .infinity).padding(.top, 4)
                        }
                    }
                    .frame(width: 7)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(e.when).eyebrow(Theme.muted)
                        Text(e.text.keepAmountsTogether).textStyle(.label).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if let d = e.detail {
                            Text(d).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.bottom, i < entries.count - 1 ? 14 : 0)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

extension View {
    /// The edge of whatever is chosen: a plain white hairline. (The sheen is kept for the one lit slab.)
    func litEdge(_ on: Bool = true, radius: CGFloat = 20) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.62), .white.opacity(0.3)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .opacity(on ? 1 : 0)
                .allowsHitTesting(false)
        }
    }

    /// For a column that scrolls: its last few points fade out, so a cut line reads as "there is more below".
    func footFade(_ height: CGFloat = 26) -> some View {
        mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: height)
            }
        }
    }
}
