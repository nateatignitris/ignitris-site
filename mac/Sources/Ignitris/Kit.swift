import SwiftUI
import IgnitrisCore

// The pieces the screens are built from, beyond plain cards: big light numbers, colour tiles, chips, gauges, small
// charts and feed notes. See Theme.swift for the rules they follow.

// MARK: First sight

/// What has already been shown once since Ignitris opened. Screens are built afresh each time they are opened, so
/// without this every visit would replay an entrance (a number counting up from zero, a rule sweeping in). With it,
/// an entrance plays the first time a value is seen and later visits show the value straight away.
@MainActor enum FirstSight {
    private static var seen: Set<String> = []
    static func hasSeen(_ key: String) -> Bool { seen.contains(key) }
    static func mark(_ key: String) { seen.insert(key) }
}

// MARK: Numbers

/// A number set large in regular weight and one even tone, so "+$92,282" reads as one number. Only words that sit
/// beside an amount ("to", "pts") step back.
struct Numeral: View {
    let value: String
    var style: TextStyle = .metric
    var tone: Color = Theme.text
    /// Never shrink and never cut: the number takes the room it needs and what is beside it gives way.
    var rigid = false
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// False until the number has rolled up to its value. True from the start for a value already seen since
    /// Ignitris opened, so coming back to a screen shows its numbers at once.
    @State private var rolled: Bool

    init(_ value: String, style: TextStyle = .metric, tone: Color = Theme.text, rigid: Bool = false) {
        self.value = value
        self._rolled = State(initialValue: FirstSight.hasSeen("numeral:" + value))
        self.style = style
        self.tone = tone
        self.rigid = rigid
    }

    /// Large numbers roll up from zero the first time they are seen after Ignitris opens, and roll to a new value
    /// when it changes, like a counter. Small ones, Reduce Motion and still renders just show the number.
    private var rolls: Bool { style.size >= 28 && !reduceMotion && !AppModel.isSnapshot }

    private var shown: String {
        guard rolls, !rolled else { return value }
        return String(value.map { $0.isNumber ? "0" : $0 })
    }

    var body: some View {
        Group {
            if rigid {
                Text(attributed(shown)).monospacedDigit().lineLimit(1).fixedSize().layoutPriority(1)
            } else {
                Text(attributed(shown))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .contentTransition(rolls ? .numericText() : .identity)
        .animation(rolls ? .smooth(duration: 0.5) : nil, value: value)
        .accessibilityLabel(value)
        .onAppear {
            FirstSight.mark("numeral:" + value)
            guard rolls, !rolled else { return }
            withAnimation(.smooth(duration: 0.9).delay(0.12)) { rolled = true }
        }
        .onChange(of: value) { _, new in FirstSight.mark("numeral:" + new) }
    }

    private func attributed(_ value: String) -> AttributedString {
        let size = style.size * scale
        let main = Font.ig(size, style.weight)
        let small = Font.ig(size * 0.58, .regular)
        let dim = tone.opacity(0.55)
        let chars = Array(value)
        let isAmount = chars.contains { "$%".contains($0) }
        var out = AttributedString()
        var afterPoint = false
        for (i, ch) in chars.enumerated() {
            var run = AttributedString(String(ch))
            run.font = main
            run.kern = style.tracking
            if ch.isNumber || ch == "," || ch == "." || ch == "%" || ch == "$" || ch == "+" || ch == "\u{2212}" || ch == "-" {
                run.foregroundColor = tone
                _ = afterPoint; _ = i
            } else {
                afterPoint = false
                if ch.isLetter {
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

/// One of the numbers that matter most, in a charcoal tile: a plain label, the number, and a line on what it means.
/// `tone` is shown only as a small dot beside the label.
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
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                StatusDot(color: tone, size: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                Text(label).textStyle(.label).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
            }
            // Two lines are always kept for the caption, so the numbers of a row of tiles sit on one line.
            .frame(minHeight: 30 * scale, alignment: .top)
            Numeral(value, style: .tile, tone: Theme.text)
                .padding(.top, 8)
            if let detail {
                Text(detail.keepAmountsTogether).textStyle(.small).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            extra
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel(radius: 13)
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
                Capsule().fill(.white.opacity(0.09))
                Capsule().fill(Color(hex: 0xC9CED7)).frame(width: max(4, geo.size.width * min(max(share, 0), 1)))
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
        .background(Color(hex: 0x1C1D21), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(hex: 0x37393E)))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// The upright bar that marks whatever is lit.
/// Was a lit bar before the one caption that matters. The approved look has plain captions, so it is left out of
/// the layout altogether and the caption sits where the others do.
struct SheenBar: View {
    var width: CGFloat = 3
    var height: CGFloat? = nil
    var body: some View { EmptyView() }
}

/// Was a small upright mark before a caption. The approved look has plain captions, so it draws nothing.
struct EyebrowTick: View {
    var height: CGFloat = 11
    var body: some View { EmptyView() }
}

/// The small arrow in the corner of a card that opens something.
struct CornerArrow: View {
    var body: some View {
        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .regular)).foregroundStyle(Theme.muted)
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
        Image(systemName: icon).font(.system(size: size * 0.42, weight: .regular)).foregroundStyle(Color(hex: 0xCCD1DC))
            .frame(width: size, height: size)
            .background(Color(hex: 0x25282D), in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).strokeBorder(Color(hex: 0x42464D)))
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
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .regular)).foregroundStyle(Theme.muted)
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


/// A ticked rule that shows where a figure sits inside its likely range: bright ticks run up to the figure, a taller
/// mark stands on it, and the rest of the range stays dim. The bright ticks sweep in when the rule first appears.
struct RangeRule: View {
    let low: Double
    let value: Double
    let high: Double
    var tone: Color = Theme.text
    var ticks = 49
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swept: Bool

    init(low: Double, value: Double, high: Double, tone: Color = Theme.text, ticks: Int = 49) {
        self.low = low
        self.value = value
        self.high = high
        self.tone = tone
        self.ticks = ticks
        self._swept = State(initialValue: FirstSight.hasSeen(Self.key(low, value, high)))
    }

    private static func key(_ low: Double, _ value: Double, _ high: Double) -> String { "range:\(low)|\(value)|\(high)" }

    private var fraction: CGFloat {
        guard high > low else { return 0.5 }
        return CGFloat(min(max((value - low) / (high - low), 0), 1))
    }

    var body: some View {
        let still = reduceMotion || AppModel.isSnapshot
        GeometryReader { geo in
            let w = geo.size.width
            let at = (w - 1) * fraction
            ZStack(alignment: .leading) {
                TickRow(count: ticks).fill(tone.opacity(0.24))
                TickRow(count: ticks).fill(tone.opacity(0.9))
                    .mask(alignment: .leading) { Rectangle().frame(width: (swept || still) ? at + 1 : 0) }
                RoundedRectangle(cornerRadius: 1).fill(tone)
                    .frame(width: 2, height: geo.size.height)
                    .offset(x: (swept || still) ? at - 0.5 : -0.5)
            }
        }
        .frame(height: 14)
        .onAppear {
            FirstSight.mark(Self.key(low, value, high))
            guard !still, !swept else { return }
            withAnimation(.smooth(duration: 0.9).delay(0.12)) { swept = true }
        }
        .accessibilityHidden(true)
    }

    /// Evenly spaced hairline ticks, every sixth one a little taller.
    private struct TickRow: Shape {
        let count: Int
        func path(in r: CGRect) -> Path {
            var p = Path()
            guard count > 1 else { return p }
            for i in 0..<count {
                let x = (r.width - 1) * CGFloat(i) / CGFloat(count - 1)
                let h = i % 6 == 0 ? r.height * 0.72 : r.height * 0.46
                p.addRect(CGRect(x: x.rounded(), y: r.maxY - h, width: 1, height: h))
            }
            return p
        }
    }
}


// MARK: Section rail

/// What a page tells its rail: where the page's content sits in the scrolling window, and where each named section
/// starts. Sections name themselves with `.railMark("Proof")`.
struct RailReading: Equatable {
    struct Mark: Equatable {
        let title: String
        let y: CGFloat
    }
    var content: CGRect = .zero
    var marks: [Mark] = []

    static func anchor(_ title: String) -> String { "rail:" + title }
}

struct RailKey: PreferenceKey {
    static let defaultValue = RailReading()
    static func reduce(value: inout RailReading, nextValue: () -> RailReading) {
        let next = nextValue()
        if next.content != .zero { value.content = next.content }
        value.marks += next.marks
    }
}

extension View {
    /// Names a section of a `Page`. On a page long enough to scroll, the section gets a dash on the rail at the
    /// right edge, and clicking the dash brings the section to the top.
    func railMark(_ title: String) -> some View {
        id(RailReading.anchor(title))
            .background(GeometryReader { g in
                Color.clear.preference(key: RailKey.self,
                                       value: RailReading(marks: [.init(title: title, y: g.frame(in: .named("page")).minY)]))
            })
    }
}

/// A small map of a long page, down its right edge: one dash for each section and fine ticks for the page between
/// them. The part on screen is bright. Dashes lengthen as the pointer comes near, the nearest one shows its name,
/// and a click goes there. It stays out of the way on a page that fits the window.
struct SectionRail: View {
    let reading: RailReading
    let jump: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.textScale) private var scale
    @State private var pointer: CGFloat?

    var body: some View {
        GeometryReader { geo in
            let viewport = geo.size.height
            let total = reading.content.height
            let marks = reading.marks.sorted { $0.y < $1.y }
            if marks.count >= 3, total > viewport + 160 {
                let height = min(max(viewport * 0.34, 120), 220)
                let offset = -reading.content.minY
                // Each section's place on the rail, and the stretch of the rail that is on screen now.
                let places = marks.map { ($0.title, ($0.y - reading.content.minY) / total * height) }
                let seen = (offset / total * height)...((offset + viewport) / total * height)
                let near = pointer.flatMap { y in places.min { abs($0.1 - y) < abs($1.1 - y) } }.flatMap { p in
                    abs(p.1 - (pointer ?? 0)) < 16 ? p : nil
                }
                HStack(alignment: .top, spacing: 8) {
                    if let near {
                        Text(near.0).eyebrow(Theme.text).fixedSize()
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Theme.ink.opacity(0.92), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.white.opacity(0.28)))
                            .offset(y: near.1 - 12 * scale)
                            .transition(.opacity)
                            .allowsHitTesting(false)
                    }
                    Canvas { ctx, size in
                        func reach(_ y: CGFloat) -> CGFloat {
                            guard let pointer else { return 0 }
                            return max(0, 1 - abs(y - pointer) / 34)
                        }
                        // Fine ticks for the body of the page.
                        var y: CGFloat = 0
                        while y <= height {
                            let w = 4 + 5 * reach(y)
                            let on = seen.contains(y)
                            ctx.fill(Path(CGRect(x: size.width - w, y: y.rounded(), width: w, height: 1)),
                                     with: .color(.white.opacity(on ? 0.42 : 0.16)))
                            y += 6
                        }
                        // A longer dash where each section starts.
                        for (title, at) in places {
                            let on = seen.contains(at) || title == near?.0
                            let w = 10 + 10 * reach(at)
                            ctx.fill(Path(roundedRect: CGRect(x: size.width - w, y: at.rounded() - 0.5, width: w, height: 2), cornerRadius: 1),
                                     with: .color(.white.opacity(on ? 0.95 : 0.4)))
                        }
                    }
                    .frame(width: 22, height: height + 2)
                    .contentShape(Rectangle().inset(by: -6))
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let p): pointer = p.y
                        case .ended: pointer = nil
                        }
                    }
                    .gesture(SpatialTapGesture().onEnded { tap in
                        guard let hit = places.min(by: { abs($0.1 - tap.location.y) < abs($1.1 - tap.location.y) }) else { return }
                        if reduceMotion { jump(hit.0) } else { withAnimation(.smooth(duration: 0.45)) { jump(hit.0) } }
                    })
                    .help("Sections of this page. Click a dash to go there.")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Sections of this page")
                    .accessibilityHint("Use the actions to go to a section.")
                    .accessibilityActions {
                        ForEach(marks, id: \.title) { m in Button("Go to \(m.title)") { jump(m.title) } }
                    }
                }
                .animation(reduceMotion || AppModel.isSnapshot ? nil : .easeOut(duration: 0.14), value: pointer)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .padding(.trailing, 5)
            }
        }
        .allowsHitTesting(true)
    }
}

// MARK: Check ring

/// The two strokes of a tick, drawn from its short arm to its long one so it can be traced in.
struct TickShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.28, y: r.minY + r.height * 0.53))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.44, y: r.minY + r.height * 0.68))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.73, y: r.minY + r.height * 0.34))
        return p
    }
}

/// A small ring that says where a step stands: done traces a tick, next holds a lit dot, later is an empty outline.
/// The words beside it always say the same thing, so it is never the only sign.
struct CheckRing: View {
    enum Mark { case done, next, later }
    let mark: Mark
    var size: CGFloat = 18
    /// How long to wait before the tick is traced, so a list of them ticks off in order.
    var delay: Double = 0
    /// Names this ring for FirstSight: once its tick has been traced, later visits show it already drawn. Without a
    /// key (a toast, say) the tick is traced every time, as it confirms something that just happened.
    var seenKey: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn: Bool

    init(mark: Mark, size: CGFloat = 18, delay: Double = 0, seenKey: String? = nil) {
        self.mark = mark
        self.size = size
        self.delay = delay
        self.seenKey = seenKey
        self._drawn = State(initialValue: seenKey.map { FirstSight.hasSeen("check:" + $0) } ?? false)
    }

    var body: some View {
        ZStack {
            Circle().fill(mark == .done ? Theme.positive.opacity(drawn ? 0.16 : 0) : .clear)
            Circle().strokeBorder(mark == .done ? Theme.positive.opacity(0.9) : .white.opacity(mark == .next ? 0.75 : 0.24),
                                  lineWidth: max(1.2, size * 0.07))
            switch mark {
            case .done:
                TickShape().trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(Theme.positive, style: StrokeStyle(lineWidth: max(1.6, size * 0.1), lineCap: .round, lineJoin: .round))
            case .next:
                Circle().fill(.white).frame(width: size * 0.3, height: size * 0.3)
            case .later:
                EmptyView()
            }
        }
        .frame(width: size, height: size)
        .onAppear {
            if mark == .done, let seenKey { FirstSight.mark("check:" + seenKey) }
            if drawn { return }
            if reduceMotion || AppModel.isSnapshot { drawn = true }
            else { withAnimation(.easeOut(duration: 0.38).delay(0.2 + delay)) { drawn = true } }
        }
        .accessibilityHidden(true)
    }
}
