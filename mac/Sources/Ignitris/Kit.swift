import SwiftUI
import IgnitrisCore

// Shared components beyond plain cards: large numerals, stat tiles, chips, gauges, sparklines, feed notes.
// Theme.swift has the rules they follow.

// MARK: First sight

/// Values already shown this launch. Views are rebuilt on every visit, so without this every entrance animation
/// (count-ups, rule sweeps) would replay; with it, an entrance plays only the first time a value is seen.
@MainActor enum FirstSight {
    private static var seen: Set<String> = []
    static func hasSeen(_ key: String) -> Bool { seen.contains(key) }
    static func mark(_ key: String) { seen.insert(key) }
}

// MARK: Numbers

/// Large regular-weight numeral in a single tone so "+$92,282" reads as one unit. Only unit words ("to", "pts")
/// are dimmed.
struct Numeral: View {
    let value: String
    var style: TextStyle = .metric
    var tone: Color = Theme.text
    /// Never scales down or truncates; neighbours yield space instead.
    var rigid = false
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// False until the count-up finishes. Starts true for values already seen this launch.
    @State private var rolled: Bool

    init(_ value: String, style: TextStyle = .metric, tone: Color = Theme.text, rigid: Bool = false) {
        self.value = value
        self._rolled = State(initialValue: FirstSight.hasSeen("numeral:" + value))
        self.style = style
        self.tone = tone
        self.rigid = rigid
    }

    /// Sizes ≥ 28pt count up on first sight and on change. Disabled for small sizes, Reduce Motion and snapshots.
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
        // A leading "1" sits centred in a full digit width and looks indented from the label; pull it back to the edge.
        .padding(.leading, value.hasPrefix("1") ? -(style.size * scale * 0.06).rounded() : 0)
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
                    // Dim unit words beside an amount, but not a value that is itself a word ("Proven").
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

/// Key metric in a charcoal tile: label, numeral, explanatory caption. `tone` only colours the dot by the label.
struct StatTile<Extra: View>: View {
    let label: String
    let value: String
    var detail: String? = nil
    /// Caption dot; nil when colour would carry no meaning.
    var tone: Color? = Theme.butter
    var icon: String? = nil
    /// Pin `extra` to the bottom so trailing lines align across a row of tiles.
    var floor = false
    /// Corner radius override (stepper cards use a larger one); nil uses the standard card radius.
    var radius: CGFloat? = nil
    @ViewBuilder var extra: Extra
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let tone { StatusDot(color: tone, size: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 } }
                Text(label).textStyle(.label).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
            }
            // Reserve two caption lines so numerals align across a row.
            .frame(minHeight: 30 * scale, alignment: .top)
            Numeral(value, style: .tile, tone: Theme.text)
                .padding(.top, 8)
            if let detail {
                Text(detail.keepAmountsTogether).textStyle(.small).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            if floor {
                Spacer(minLength: 0)
                extra
            } else {
                extra
                Spacer(minLength: 0)
            }
        }
        // Larger radius needs more inset.
        .padding(radius == nil ? 16 : 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel(radius: radius ?? 15)
        .accessibilityElement(children: .combine)
    }
}

extension StatTile where Extra == EmptyView {
    init(label: String, value: String, detail: String? = nil, tone: Color? = Theme.butter, icon: String? = nil, radius: CGFloat? = nil) {
        self.init(label: label, value: value, detail: detail, tone: tone, icon: icon, radius: radius) { EmptyView() }
    }
}

/// Thin fill bar; `share` is 0…1.
struct InkBar: View {
    let share: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.fg.opacity(0.09))
                Capsule().fill(Color(hex: 0xC9CED7)).frame(width: max(4, geo.size.width * min(max(share, 0), 1)))
            }
        }
        .frame(height: 4)
    }
}

// MARK: Chips, bars and marks

/// Wrapping row of chips; overflow moves to the next line rather than truncating. The last chip can be trailing.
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


/// Count and label in a small rounded box: "14 clubs".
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

/// Retired in the approved style; occupies no layout space.
struct SheenBar: View {
    var width: CGFloat = 3
    var height: CGFloat? = nil
    var body: some View { EmptyView() }
}

/// Retired in the approved style; draws nothing.
struct EyebrowTick: View {
    var height: CGFloat = 11
    var body: some View { EmptyView() }
}

/// Disclosure arrow in a card's corner.
struct CornerArrow: View {
    var body: some View {
        Glyph("arrow.up.right", size: 10).foregroundStyle(Theme.muted)
            .frame(width: 24, height: 24)
            .background(Color.fg.opacity(0.05), in: Circle())
            .overlay(Circle().strokeBorder(Theme.line))
            .accessibilityHidden(true)
    }
}

/// SF Symbol in a tinted disc.
struct IconDisc: View {
    let icon: String
    var tone: Color = Theme.muted
    var size: CGFloat = 32
    var body: some View {
        Glyph(icon, size: size * 0.42).foregroundStyle(Color(hex: 0xCCD1DC))
            .frame(width: size, height: size)
            .background(Color(hex: 0x25282D), in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).strokeBorder(Color(hex: 0x42464D)))
            .accessibilityHidden(true)
    }
}

/// Ring filled to `share` (0…1) with centred content.
struct RingGauge<Center: View>: View {
    let share: Double
    var size: CGFloat = 46
    var line: CGFloat = 4
    /// nil uses the chart blue shared by all rings.
    var tone: Color? = nil
    @ViewBuilder var center: Center
    /// Animates from empty on first appearance and between shares on change.
    @State private var grown: Double = AppModel.isSnapshot ? 1 : 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.chartsStill) private var still

    var body: some View {
        let ink = tone ?? ChartInk.color(0)
        ZStack {
            Circle().stroke(Color.fg.opacity(0.1), lineWidth: line)
            Circle().trim(from: 0, to: min(max(share, 0.004), 1) * (still ? 1 : grown))
                .stroke(ink, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: ink.opacity(0.4), radius: line * 0.9)
            center
        }
        .frame(width: size, height: size)
        .onAppear {
            if reduceMotion { grown = 1 } else { withAnimation(.spring(response: 0.9, dampingFraction: 0.88).delay(0.08)) { grown = 1 } }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.85), value: share)
        .accessibilityHidden(true)
    }
}

extension RingGauge where Center == EmptyView {
    init(share: Double, size: CGFloat = 46, line: CGFloat = 4, tone: Color? = nil) {
        self.init(share: share, size: size, line: line, tone: tone) { EmptyView() }
    }
}


/// Feed entry: icon, message, one action.
struct FeedNote<Action: View>: View {
    let icon: String
    var tone: Color = Theme.muted
    var kicker: String? = nil
    let text: String
    /// First entry gets a lighter fill, like unread.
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
        .background(Color.fg.opacity(lifted ? 0.085 : 0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(LinearGradient(colors: [Color.fg.opacity(lifted ? 0.2 : 0.11), Color.fg.opacity(0.04)], startPoint: .top, endPoint: .bottom)))
    }
}

/// Single-line collapsed feed note; the whole row is the button.
struct FeedLine: View {
    let icon: String
    var tone: Color = Theme.muted
    let text: String
    /// Full text, used as tooltip and VoiceOver label.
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
                Glyph("chevron.right", size: 10).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 13).padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .background(Color.fg.opacity(hover ? 0.075 : 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.fg.opacity(0.11), Color.fg.opacity(0.04)], startPoint: .top, endPoint: .bottom)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(hint)
        .accessibilityHint(hint)
    }
}

/// Hairline with a small square at the start, as in a drawing callout.
struct Callout: View {
    var length: CGFloat = 60
    var body: some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 1).strokeBorder(Color.fg.opacity(0.7), lineWidth: 1).frame(width: 7, height: 7)
            Rectangle().fill(Color.fg.opacity(0.35)).frame(width: length, height: 1)
        }
        .accessibilityHidden(true)
    }
}

// MARK: Rails and edges

/// Chronological entries on a hairline rail; the first is emphasized.
struct Rail: View {
    struct Entry {
        var when: String
        var text: String
        var detail: String? = nil
        var tone: Color? = nil
    }
    let entries: [Entry]
    /// Emphasize the first (newest) entry.
    var lead = true
    /// Spacing below every entry except the last.
    var gap: CGFloat = 14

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
                    .padding(.bottom, i < entries.count - 1 ? gap : 0)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

extension View {
    /// Selection edge: plain white hairline. The sheen is reserved for the single lit slab.
    func litEdge(_ on: Bool = true, radius: CGFloat = 20) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.fg.opacity(0.62), Color.fg.opacity(0.3)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .opacity(on ? 1 : 0)
                .allowsHitTesting(false)
        }
    }

    /// Fades the bottom of a scroll view to signal more content.
    func footFade(_ height: CGFloat = 26) -> some View {
        mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: height)
            }
        }
    }
}


/// Ticked rule placing a figure within its likely range: bright ticks up to the figure, a taller marker on it, dim
/// ticks for the remainder. Sweeps in on first appearance.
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

    /// Evenly spaced hairline ticks; every sixth is taller.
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

/// Page geometry reported to the rail: content frame in the scroll view and each section's offset. Sections
/// register with `.railMark("Proof")`.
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
    /// Registers a section of a `Page` for the section rail; clicking its dash scrolls the section to the top.
    func railMark(_ title: String) -> some View {
        id(RailReading.anchor(title))
            .background(GeometryReader { g in
                Color.clear.preference(key: RailKey.self,
                                       value: RailReading(marks: [.init(title: title, y: g.frame(in: .named("page")).minY)]))
            })
    }
}

/// Right-edge minimap for long pages: one dash per section, fine ticks between, visible range highlighted. Dashes
/// grow on hover, the nearest shows its title, click scrolls. Hidden when the page fits.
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
                // Section offsets on the rail and the visible range.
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
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.fg.opacity(0.28)))
                            .offset(y: near.1 - 12 * scale)
                            .transition(.opacity)
                            .allowsHitTesting(false)
                    }
                    let at = pointer
                    Canvas { ctx, size in
                        func reach(_ y: CGFloat) -> CGFloat {
                            guard let at else { return 0 }
                            return max(0, 1 - abs(y - at) / 34)
                        }
                        // Fine ticks only while hovered; at rest the rail shows section dashes alone.
                        var y: CGFloat = 0
                        while at != nil, y <= height {
                            let w = 4 + 5 * reach(y)
                            let on = seen.contains(y)
                            ctx.fill(Path(CGRect(x: size.width - w, y: y.rounded(), width: w, height: 1)),
                                     with: .color(Color.fg.opacity(on ? 0.42 : 0.16)))
                            y += 6
                        }
                        for (title, at) in places {
                            let on = seen.contains(at) || title == near?.0
                            let w = 10 + 10 * reach(at)
                            // Dim until hovered.
                            let ink = pointer == nil ? (on ? 0.4 : 0.18) : (on ? 0.95 : 0.4)
                            ctx.fill(Path(roundedRect: CGRect(x: size.width - w, y: at.rounded() - 0.5, width: w, height: 2), cornerRadius: 1),
                                     with: .color(Color.fg.opacity(ink)))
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

/// Tick path, short arm to long arm, so it can be trimmed in.
struct TickShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.28, y: r.minY + r.height * 0.53))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.44, y: r.minY + r.height * 0.68))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.73, y: r.minY + r.height * 0.34))
        return p
    }
}

/// Step status ring: done traces a tick, next holds a dot, later is an outline. Always paired with text, so it
/// never carries meaning alone.
struct CheckRing: View {
    enum Mark { case done, next, later }
    let mark: Mark
    var size: CGFloat = 18
    /// Stagger so a list of rings ticks in sequence.
    var delay: Double = 0
    /// FirstSight key: once traced, later visits show it drawn. Without a key (e.g. a toast) it traces every time.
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
            Circle().strokeBorder(mark == .done ? Theme.positive.opacity(0.9) : Color.fg.opacity(mark == .next ? 0.75 : 0.24),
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
