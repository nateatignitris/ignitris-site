import SwiftUI
import IgnitrisCore

// One way of drawing numbers, used by every chart in Ignitris so they read as one family:
//  • a dotted grid that recedes, never ruled lines;
//  • smooth lines that never overshoot their points (monotone curves), drawn in from the left when they appear;
//  • a soft fill under a line that fades to nothing at the floor;
//  • point at a chart and a dashed line follows the pointer, with a small card reading out the values, each beside
//    a ring in its series' colour, the same rings the legends use;
//  • numbers in the mono face, labels in the light one.

enum ChartInk {
    /// The series colours, in the order a chart uses them. The first is the app's blue.
    static let series: [Color] = [Color(hex: 0x5DA8FF), Color(hex: 0xF0A35E), Color(hex: 0x8E96A5), Color(hex: 0x7FD1AE), Color(hex: 0xB5A2F2)]
    static let grid = Color.fg.opacity(0.13)
    /// The words along a scale: the app's ordinary second ink, so they pass for contrast in the light look too.
    static let axis = Theme.muted
    static let crosshair = Color(hex: 0x737985)
    static let up = Color(hex: 0x7FD1AE)
    static let down = Color(hex: 0xF0907E)
    /// One colour per offer, by its place on the ladder (cheapest first), the same in every chart and table that
    /// shows offers: slate for no offer, then blue, lilac, and amber for the costliest, which matches the
    /// "needs a yes" mark.
    static let rungs: [Color] = [Color(hex: 0x8E96A5), Color(hex: 0x5DA8FF), Color(hex: 0xB5A2F2), Color(hex: 0xF0A35E), Color(hex: 0x7FD1AE)]
    static func rung(_ k: Int) -> Color { rungs[min(max(k, 0), rungs.count - 1)] }
    static func color(_ i: Int) -> Color { series[((i % series.count) + series.count) % series.count] }
}

// MARK: Curves

enum Curve {
    /// A smooth line through the points that never bulges above or below its neighbours (Fritsch–Carlson), so a
    /// flat stretch stays flat and a peak is never drawn higher than it was.
    static func smooth(_ p: [CGPoint]) -> Path {
        var path = Path()
        guard let first = p.first else { return path }
        path.move(to: first)
        guard p.count > 2 else {
            if p.count == 2 { path.addLine(to: p[1]) }
            return path
        }
        let n = p.count
        var d = [CGFloat](repeating: 0, count: n - 1), m = [CGFloat](repeating: 0, count: n)
        for i in 0..<n - 1 {
            let dx = p[i + 1].x - p[i].x
            d[i] = dx == 0 ? 0 : (p[i + 1].y - p[i].y) / dx
        }
        m[0] = d[0]; m[n - 1] = d[n - 2]
        for i in 1..<n - 1 { m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2 }
        for i in 0..<n - 1 where d[i] != 0 {
            let a = m[i] / d[i], b = m[i + 1] / d[i], s = a * a + b * b
            if s > 9 {
                let t = 3 / s.squareRoot()
                m[i] = t * a * d[i]; m[i + 1] = t * b * d[i]
            } else if d[i] == 0 {
                m[i] = 0; m[i + 1] = 0
            }
        }
        for i in 0..<n - 1 {
            let dx = (p[i + 1].x - p[i].x) / 3
            path.addCurve(to: p[i + 1], control1: CGPoint(x: p[i].x + dx, y: p[i].y + m[i] * dx),
                          control2: CGPoint(x: p[i + 1].x - dx, y: p[i + 1].y - m[i + 1] * dx))
        }
        return path
    }

    /// Steps: level until the next point, then straight up or down to it.
    static func steps(_ p: [CGPoint]) -> Path {
        var path = Path()
        guard let first = p.first else { return path }
        path.move(to: first)
        for i in 1..<max(1, p.count) {
            path.addLine(to: CGPoint(x: p[i].x, y: p[i - 1].y))
            path.addLine(to: p[i])
        }
        return path
    }

    /// The line closed down to `floor`, for the fill under it.
    static func area(_ line: Path, _ p: [CGPoint], floor: CGFloat) -> Path {
        guard let first = p.first, let last = p.last else { return Path() }
        var a = line
        a.addLine(to: CGPoint(x: last.x, y: floor))
        a.addLine(to: CGPoint(x: first.x, y: floor))
        a.closeSubpath()
        return a
    }
}

// MARK: Scales

struct ChartScale {
    let low: Double, high: Double, step: Double

    /// Round lines, no more than `lines` of them, covering the values (and zero).
    init(_ values: [Double], lines: Int = 4, includeZero: Bool = true) {
        var lo = values.min() ?? 0, hi = values.max() ?? 1
        if includeZero { lo = min(0, lo); hi = max(0, hi) }
        if hi - lo < 1e-9 { hi = lo + 1 }
        var step = ChartScale.nice((hi - lo) / Double(lines)), top = 0.0, bot = 0.0
        for _ in 0..<10 {
            top = (hi / step).rounded(.up) * step
            bot = (lo / step).rounded(.down) * step
            if (top - bot) / step <= Double(lines) + 0.01 { break }
            step = ChartScale.nice(step * 1.5)
        }
        low = bot; high = top; self.step = step
    }

    static func nice(_ raw: Double) -> Double {
        guard raw > 0 else { return 1 }
        let p = pow(10, floor(log10(raw))), f = raw / p
        return (f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10) * p
    }

    var ticks: [Double] { stride(from: low, through: high + step * 0.01, by: step).map { $0 } }

    func y(_ v: Double, top: CGFloat, bottom: CGFloat) -> CGFloat {
        bottom - (bottom - top) * CGFloat((v - low) / max(1e-9, high - low))
    }
}

enum ChartLabel {
    /// $1.2k, $950, −$40.
    static func money(_ v: Double) -> String {
        let a = abs(v)
        let t = a >= 1_000_000 ? (a / 1_000_000).formatted(.number.precision(.fractionLength(0...1))) + "M"
            : a >= 1000 ? (a / 1000).formatted(.number.precision(.fractionLength(0...1))) + "k"
            : Format.int(a)
        return (v < 0 ? "\u{2212}" : "") + "$" + t
    }

    static func count(_ v: Double) -> String {
        let a = abs(v)
        let t = a >= 1000 ? (a / 1000).formatted(.number.precision(.fractionLength(0...1))) + "k" : Format.int(a)
        return (v < 0 ? "\u{2212}" : "") + t
    }
}

// MARK: Drawing helpers

extension GraphicsContext {
    /// A dotted level line: dots 1 pt round every 4 pt, quiet enough to read through.
    func dottedLine(from a: CGPoint, to b: CGPoint, color: Color = ChartInk.grid, strong: Bool = false) {
        var p = Path(); p.move(to: a); p.addLine(to: b)
        stroke(p, with: .color(strong ? color.opacity(1.6) : color), style: StrokeStyle(lineWidth: strong ? 1.1 : 1, lineCap: .round, dash: [0.01, 4]))
    }

    /// The marker on a line: a soft halo, a filled dot, a light rim.
    func marker(at p: CGPoint, color: Color, radius: CGFloat = 4.4, halo: Bool = true) {
        if halo { fill(Path(ellipseIn: CGRect(x: p.x - radius * 2.6, y: p.y - radius * 2.6, width: radius * 5.2, height: radius * 5.2)), with: .color(color.opacity(0.16))) }
        let dot = Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
        fill(dot, with: .color(Color(hex: 0x15161A)))
        stroke(dot, with: .color(color), lineWidth: 2)
    }

    /// The fill under a line: the series colour at the line, nothing at the floor.
    func softFill(_ area: Path, color: Color, top: CGFloat, bottom: CGFloat, strength: Double = 0.22) {
        fill(area, with: .linearGradient(Gradient(colors: [color.opacity(strength), color.opacity(strength * 0.35), color.opacity(0)]),
                                         startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
    }
}

// MARK: Pieces shared by every chart

/// The ring a series is known by, in legends and read-outs.
struct SeriesRing: View {
    let color: Color
    var size: CGFloat = 9
    var body: some View {
        Circle().strokeBorder(color, lineWidth: size * 0.24).frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// A row of series names, each after its ring.
struct ChartLegend: View {
    let items: [(String, Color)]
    var body: some View {
        HStack(spacing: 18) {
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 7) {
                    SeriesRing(color: items[i].1)
                    Text(items[i].0).ov(12.5).foregroundStyle(Ov.text2)
                }
            }
        }
    }
}

/// The read-out card that follows the pointer.
struct ChartReadout: View {
    let title: String
    let rows: [(label: String, value: String, color: Color?)]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).ov(11.5, mono: true).foregroundStyle(Ov.text3)
            ForEach(rows.indices, id: \.self) { i in
                HStack(spacing: 8) {
                    if let c = rows[i].color { SeriesRing(color: c, size: 8) }
                    Text(rows[i].label).ov(12.5).foregroundStyle(Ov.text2)
                    Spacer(minLength: 10)
                    Text(rows[i].value).ov(12.5, .medium, mono: true).foregroundStyle(Ov.text)
                }
            }
        }
        .fixedSize()
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color(hex: 0x1E2025, opacity: 0.96), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.fg.opacity(0.1)))
        // One shape casts the shadow. Without this the words and pills inside each cast their own, as smudges.
        .compositingGroup()
        .shadow(color: Color.shade.opacity(0.45), radius: 16, y: 10)
        .allowsHitTesting(false)
    }
}

/// Up or down by a share, in a small tinted capsule: ↑ 18.4%.
struct TrendBadge: View {
    let change: Double
    var good: Bool? = nil
    /// Words to show in place of the share, such as "+$1,240".
    var label: String? = nil
    var body: some View {
        let up = change >= 0
        let ok = good ?? up
        let c = ok ? ChartInk.up : ChartInk.down
        HStack(spacing: 3) {
            Glyph(up ? "arrow.up.right" : "arrow.down.right", size: 9)
            Text(label ?? abs(change).formatted(.percent.precision(.fractionLength(1))))
        }
        .ov(11.5, .medium, mono: true)
        .foregroundStyle(c)
        .padding(.horizontal, 7).frame(height: 21)
        .background(c.opacity(0.11), in: Capsule())
        .overlay(Capsule().strokeBorder(c.opacity(0.28)))
        .accessibilityLabel((up ? "Up " : "Down ") + (label ?? abs(change).formatted(.percent.precision(.fractionLength(1)))))
    }
}

/// True where charts must be drawn whole at once: pictures made for sharing, printing and snapshots.
private struct ChartsStillKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var chartsStill: Bool {
        get { self[ChartsStillKey.self] }
        set { self[ChartsStillKey.self] = newValue }
    }
}

/// Draws a chart in from the left the first time it shows, and again when its data changes.
struct DrawIn: ViewModifier {
    let key: AnyHashable
    var duration: Double = 0.9
    @State private var shown: CGFloat = AppModel.isSnapshot ? 1 : 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.chartsStill) private var still

    func body(content: Content) -> some View {
        content
            .mask(alignment: .leading) {
                GeometryReader { g in
                    Rectangle().frame(width: g.size.width * (still ? 1 : shown) + 24).offset(x: -12)
                }
            }
            .onAppear { run() }
            .onChange(of: key) { _, _ in shown = 0; run() }
    }

    private func run() {
        if reduceMotion { shown = 1; return }
        withAnimation(.timingCurve(0.22, 0.8, 0.2, 1, duration: duration).delay(0.05)) { shown = 1 }
    }
}

extension View {
    func drawsIn(key: AnyHashable = 0, duration: Double = 0.9) -> some View { modifier(DrawIn(key: key, duration: duration)) }
}

// MARK: A line chart

/// One or more series over the same points. Smooth or stepped, with a soft fill under the first series.
struct LineSeries: Identifiable {
    let id: String
    let name: String
    let values: [Double]
    var color: Color
    var fill = false
    var dashed = false
}

struct LineChart: View {
    let labels: [String]
    let series: [LineSeries]
    var stepped = false
    var dots = false
    var format: (Double) -> String = ChartLabel.count
    var lines = 4
    var includeZero = true
    /// Labels shown under the chart; the rest are only in the read-out.
    var axisEvery: Int? = nil
    @State private var hover: Int?

    private struct Frame { let left, right, top, bottom: CGFloat; let scale: ChartScale; let n: Int
        func x(_ k: Int) -> CGFloat { left + (right - left) * (n <= 1 ? 0.5 : CGFloat(k) / CGFloat(n - 1)) }
        func y(_ v: Double) -> CGFloat { scale.y(v, top: top, bottom: bottom) }
    }

    private func frame(_ size: CGSize) -> Frame {
        let scale = ChartScale(series.flatMap(\.values), lines: lines, includeZero: includeZero)
        let widest = scale.ticks.map { format($0).count }.max() ?? 3
        return Frame(left: CGFloat(widest) * 7 + 14, right: size.width - 8, top: 10, bottom: size.height - 26, scale: scale, n: labels.count)
    }

    var body: some View {
        GeometryReader { geo in
            let f = frame(geo.size)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in grid(ctx, f) }
                Canvas { ctx, _ in plot(ctx, f) }.drawsIn(key: series.map(\.values.count).reduce(0, +))
                Canvas { ctx, _ in pointer(ctx, f) }
                if let k = hover, k < f.n {
                    let x = f.x(k), wide = geo.size.width
                    ChartReadout(title: labels[k], rows: series.map { ($0.name, format($0.values[safe: k] ?? 0), $0.color) })
                        .alignmentGuide(.leading) { d in
                            let left = x > wide * 0.62 ? x - d.width - 16 : x + 16
                            return -min(max(0, left), wide - d.width)
                        }
                        .alignmentGuide(.top) { _ in -2 }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let at):
                    guard f.n > 1 else { hover = f.n == 1 ? 0 : nil; return }
                    let t = (at.x - f.left) / max(1, f.right - f.left)
                    hover = min(f.n - 1, max(0, Int((t * CGFloat(f.n - 1)).rounded())))
                case .ended: hover = nil
                }
            }
            .animation(.easeOut(duration: 0.12), value: hover)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(series.map { s in "\(s.name): " + (s.values.last.map(format) ?? "none") }.joined(separator: ", "))
    }

    private func grid(_ ctx: GraphicsContext, _ f: Frame) {
        let mono = Font.ig(11, mono: true)
        for v in f.scale.ticks {
            let y = f.y(v)
            ctx.dottedLine(from: CGPoint(x: f.left, y: y), to: CGPoint(x: f.right, y: y), strong: v == 0 && f.scale.low < 0)
            ctx.draw(Text(format(v)).font(mono).foregroundStyle(ChartInk.axis), at: CGPoint(x: f.left - 10, y: y), anchor: .trailing)
        }
        let every = axisEvery ?? max(1, Int((Double(f.n) / max(1, Double(f.right - f.left) / 64)).rounded(.up)))
        for k in stride(from: 0, to: f.n, by: every) {
            let anchor: UnitPoint = k == 0 ? .leading : .center
            ctx.draw(Text(labels[k]).font(mono).foregroundStyle(ChartInk.axis), at: CGPoint(x: f.x(k), y: f.bottom + 15), anchor: anchor)
        }
    }

    private func plot(_ ctx: GraphicsContext, _ f: Frame) {
        for s in series.reversed() {
            let pts = s.values.indices.map { CGPoint(x: f.x($0), y: f.y(s.values[$0])) }
            let line = stepped ? Curve.steps(pts) : Curve.smooth(pts)
            if s.fill { ctx.softFill(Curve.area(line, pts, floor: f.bottom), color: s.color, top: f.top, bottom: f.bottom) }
            ctx.stroke(line, with: .color(s.color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: s.dashed ? [4, 4] : []))
            if dots { for p in pts { ctx.marker(at: p, color: s.color, radius: 3.4, halo: false) } }
        }
    }

    private func pointer(_ ctx: GraphicsContext, _ f: Frame) {
        guard let k = hover, k < f.n else { return }
        let x = f.x(k)
        var c = Path(); c.move(to: CGPoint(x: x, y: f.top)); c.addLine(to: CGPoint(x: x, y: f.bottom))
        ctx.stroke(c, with: .color(ChartInk.crosshair), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        for s in series { if let v = s.values[safe: k] { ctx.marker(at: CGPoint(x: x, y: f.y(v)), color: s.color) } }
    }
}

// MARK: A sparkline

/// A small line with its soft fill and no axes: the shape of a number over time.
struct Sparkline: View {
    let values: [Double]
    var color: Color = ChartInk.color(0)
    var stepped = false
    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1, let lo = values.min(), let hi = values.max() else { return }
            let span = max(1e-9, hi - lo)
            let pts = values.indices.map { k in
                CGPoint(x: size.width * CGFloat(k) / CGFloat(values.count - 1), y: 3 + (size.height - 6) * CGFloat(1 - (values[k] - lo) / span))
            }
            let line = stepped ? Curve.steps(pts) : Curve.smooth(pts)
            ctx.softFill(Curve.area(line, pts, floor: size.height), color: color, top: 0, bottom: size.height, strength: 0.42)
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
        .drawsIn(key: values.count)
        .accessibilityHidden(true)
    }
}

// MARK: Rings

/// Concentric rings, one per value (0…1), largest outside, each ending in a small capsule with its number.
struct RadialRings: View {
    struct Ring: Identifiable { let id: String; let label: String; let value: Double; let text: String; let color: Color }
    let rings: [Ring]
    var lineWidth: CGFloat = 13
    @State private var grown: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            ZStack {
                ForEach(Array(rings.enumerated()), id: \.element.id) { i, r in
                    let d = side - CGFloat(i) * (lineWidth * 2 + 5)
                    if d > lineWidth * 2 {
                        Circle().stroke(Color.fg.opacity(0.06), lineWidth: lineWidth).frame(width: d - lineWidth, height: d - lineWidth)
                        Circle().trim(from: 0, to: max(0.001, r.value * grown))
                            .stroke(r.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: d - lineWidth, height: d - lineWidth)
                            .shadow(color: r.color.opacity(0.45), radius: 6)
                    }
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear {
            if reduceMotion { grown = 1 } else { withAnimation(.spring(response: 1.1, dampingFraction: 0.86).delay(0.1)) { grown = 1 } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rings.map { "\($0.label) \($0.text)" }.joined(separator: ", "))
    }
}

// MARK: Heatmap

/// Days as small squares, a column a week, darker for fewer and brighter for more: a year of activity at a glance.
struct ActivityHeatmap: View {
    /// One value per day, oldest first, ending today.
    let days: [(date: Date, value: Double)]
    let calendar: Calendar
    var color: Color = ChartInk.color(0)
    var unit: (Double) -> String = { Format.int($0) }
    @State private var hover: Int?

    private var levels: [Double] {
        let vs = days.map(\.value).filter { $0 > 0 }.sorted()
        guard !vs.isEmpty else { return [1, 2, 3, 4] }
        return [0.25, 0.5, 0.75, 1].map { vs[min(vs.count - 1, Int(Double(vs.count - 1) * $0))] }
    }

    private func level(_ v: Double) -> Int {
        guard v > 0 else { return 0 }
        return 1 + (levels.firstIndex { v <= $0 } ?? 3)
    }

    var body: some View {
        let first = days.first?.date ?? .now
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let cols = (lead + days.count + 6) / 7
        GeometryReader { g in
            let gap: CGFloat = 3
            let byWidth = (g.size.width - 28 - gap * CGFloat(cols - 1)) / CGFloat(max(1, cols))
            let byHeight = (g.size.height - 18 - gap * 6) / 7
            let cell = max(6, min(byWidth, byHeight, 26))
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    let lv = levels
                    for (i, d) in days.enumerated() {
                        let slot = i + lead
                        let r = CGRect(x: 28 + CGFloat(slot / 7) * (cell + gap), y: 18 + CGFloat(slot % 7) * (cell + gap), width: cell, height: cell)
                        let l = d.value <= 0 ? 0 : 1 + (lv.firstIndex { d.value <= $0 } ?? 3)
                        let shape = Path(roundedRect: r, cornerRadius: cell * 0.24)
                        ctx.fill(shape, with: .color(l == 0 ? Color.fg.opacity(0.055) : color.opacity([0, 0.28, 0.5, 0.74, 1][l])))
                        if hover == i { ctx.stroke(shape, with: .color(Color.fg.opacity(0.9)), lineWidth: 1.2) }
                    }
                    let mono = Font.ig(10.5, mono: true)
                    for (row, name) in [(1, "Mon"), (3, "Wed"), (5, "Fri")] {
                        ctx.draw(Text(name).font(mono).foregroundStyle(ChartInk.axis), at: CGPoint(x: 0, y: 18 + CGFloat(row) * (cell + gap) + cell / 2), anchor: .leading)
                    }
                    var lastMonth = -1
                    for c in 0..<cols {
                        let idx = max(0, c * 7 - lead)
                        guard idx < days.count else { continue }
                        let m = calendar.component(.month, from: days[idx].date)
                        if m != lastMonth && calendar.component(.day, from: days[idx].date) <= 7 || c == 0 && lastMonth == -1 {
                            ctx.draw(Text(days[idx].date.formatted(.dateTime.month(.abbreviated))).font(mono).foregroundStyle(ChartInk.axis),
                                     at: CGPoint(x: 28 + CGFloat(c) * (cell + gap), y: 6), anchor: .leading)
                        }
                        lastMonth = m
                    }
                }
                if let i = hover, i < days.count {
                    let slot = i + lead
                    ChartReadout(title: days[i].date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)),
                                 rows: [("", unit(days[i].value), nil)])
                        .offset(x: min(g.size.width - 120, 28 + CGFloat(slot / 7) * (cell + gap) + cell + 6), y: max(0, CGFloat(slot % 7) * (cell + gap) - 14))
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    let c = Int((p.x - 28) / (cell + gap)), r = Int((p.y - 18) / (cell + gap))
                    let i = c * 7 + r - lead
                    hover = p.x >= 28 && r >= 0 && r < 7 && i >= 0 && i < days.count ? i : nil
                case .ended: hover = nil
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(days.filter { $0.value > 0 }.count) active days of \(days.count)")
    }

    /// The key: Less ▢▢▢▢▢ More.
    static func key(color: Color = ChartInk.color(0)) -> some View {
        HStack(spacing: 4) {
            Text("Less").ov(11).foregroundStyle(Ov.text3).padding(.trailing, 3)
            ForEach(0..<5, id: \.self) { l in
                RoundedRectangle(cornerRadius: 2.5).fill(l == 0 ? Color.fg.opacity(0.055) : color.opacity([0, 0.28, 0.5, 0.74, 1][l]))
                    .frame(width: 11, height: 11)
            }
            Text("More").ov(11).foregroundStyle(Ov.text3).padding(.leading, 3)
        }
        .accessibilityHidden(true)
    }
}

// MARK: Sankey

/// Where things went: sources on the left, destinations on the right, ribbons as wide as what flowed between them.
struct SankeyChart: View {
    struct Node: Identifiable { let id: String; let label: String; let color: Color }
    struct Link { let from: String; let to: String; let value: Double }
    let left: [Node]
    let right: [Node]
    let links: [Link]
    var format: (Double) -> String = ChartLabel.count
    var labelWidth: CGFloat = 150
    @State private var hover: String?
    @State private var grown: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Placed { let rect: CGRect; let node: Node; let total: Double }

    private func layout(_ size: CGSize) -> (l: [String: Placed], r: [String: Placed], k: CGFloat) {
        let gap: CGFloat = 12
        func total(_ id: String, left: Bool) -> Double { links.filter { (left ? $0.from : $0.to) == id }.reduce(0) { $0 + $1.value } }
        let lt = left.map { total($0.id, left: true) }, rt = right.map { total($0.id, left: false) }
        let sum = max(lt.reduce(0, +), rt.reduce(0, +), 1e-9)
        let usable = size.height - gap * CGFloat(max(left.count, right.count) - 1)
        let k = usable / CGFloat(sum)
        let bar: CGFloat = 7
        var l: [String: Placed] = [:], r: [String: Placed] = [:]
        var y: CGFloat = (size.height - (CGFloat(lt.reduce(0, +)) * k + gap * CGFloat(left.count - 1))) / 2
        for (i, n) in left.enumerated() {
            let h = max(2, CGFloat(lt[i]) * k)
            l[n.id] = Placed(rect: CGRect(x: labelWidth, y: y, width: bar, height: h), node: n, total: lt[i])
            y += h + gap
        }
        y = (size.height - (CGFloat(rt.reduce(0, +)) * k + gap * CGFloat(right.count - 1))) / 2
        for (i, n) in right.enumerated() {
            let h = max(2, CGFloat(rt[i]) * k)
            r[n.id] = Placed(rect: CGRect(x: size.width - labelWidth - bar, y: y, width: bar, height: h), node: n, total: rt[i])
            y += h + gap
        }
        return (l, r, k)
    }

    var body: some View {
        GeometryReader { g in
            let (l, r, k) = layout(g.size)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    var outY: [String: CGFloat] = l.mapValues { $0.rect.minY }
                    var inY: [String: CGFloat] = r.mapValues { $0.rect.minY }
                    for link in links {
                        guard let a = l[link.from], let b = r[link.to] else { continue }
                        let h = CGFloat(link.value) * k
                        let y0 = outY[link.from] ?? 0, y1 = inY[link.to] ?? 0
                        outY[link.from] = y0 + h; inY[link.to] = y1 + h
                        let x0 = a.rect.maxX, x1 = b.rect.minX, mid = (x0 + x1) / 2
                        var p = Path()
                        p.move(to: CGPoint(x: x0, y: y0))
                        p.addCurve(to: CGPoint(x: x1, y: y1), control1: CGPoint(x: mid, y: y0), control2: CGPoint(x: mid, y: y1))
                        p.addLine(to: CGPoint(x: x1, y: y1 + h))
                        p.addCurve(to: CGPoint(x: x0, y: y0 + h), control1: CGPoint(x: mid, y: y1 + h), control2: CGPoint(x: mid, y: y0 + h))
                        p.closeSubpath()
                        let on = hover == nil || hover == link.from || hover == link.to
                        ctx.fill(p, with: .linearGradient(Gradient(colors: [a.node.color.opacity(on ? 0.42 : 0.1), b.node.color.opacity(on ? 0.34 : 0.08)]),
                                                          startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0)))
                    }
                    for p in Array(l.values) + Array(r.values) {
                        ctx.fill(Path(roundedRect: p.rect, cornerRadius: 2.5), with: .color(p.node.color))
                    }
                }
                .mask(alignment: .leading) { Rectangle().frame(width: g.size.width * grown) }
                ForEach(Array(l.values), id: \.node.id) { p in label(p, leading: false).position(x: labelWidth / 2 - 6, y: p.rect.midY).frame(width: labelWidth - 12) }
                ForEach(Array(r.values), id: \.node.id) { p in label(p, leading: true).position(x: g.size.width - labelWidth / 2 + 6, y: p.rect.midY).frame(width: labelWidth - 12) }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let pt):
                    hover = (Array(l.values) + Array(r.values)).first { abs($0.rect.midY - pt.y) < max(12, $0.rect.height / 2 + 4) && abs($0.rect.midX - pt.x) < labelWidth }?.node.id
                case .ended: hover = nil
                }
            }
            .animation(.easeOut(duration: 0.18), value: hover)
        }
        .onAppear {
            if reduceMotion { grown = 1 } else { withAnimation(.timingCurve(0.22, 0.8, 0.2, 1, duration: 1.1)) { grown = 1 } }
        }
    }

    private func label(_ p: Placed, leading: Bool) -> some View {
        let sum = max(1e-9, links.reduce(0) { $0 + $1.value })
        return HStack(spacing: 5) {
            Text(p.node.label).ov(12.5, .medium).foregroundStyle(Ov.text)
            Text("· " + format(p.total)).ov(12, mono: true).foregroundStyle(Ov.text3)
            Text((p.total / sum).formatted(.percent.precision(.fractionLength(0)))).ov(11, mono: true).foregroundStyle(Ov.text3.opacity(0.8))
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
        .opacity(hover == nil || hover == p.node.id ? 1 : 0.45)
    }
}

// MARK: Pieces more than one screen shares

/// A chance as a number and a bar. The number starts on the column's left edge, under its heading, and keeps its
/// width so the bars of every row start on one line; the bar takes what is left of `width`.
struct ChanceLine: View {
    let value: Double
    /// The room the whole line has: the width of its column.
    let width: CGFloat
    var tone: Color = ChartInk.color(0)
    @Environment(\.textScale) private var scale

    var body: some View {
        let number = 34 * scale
        let bar = max(width - number - 9, 16)
        HStack(spacing: 9) {
            Text(Format.pct(value / 100, 0)).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                .lineLimit(1).fixedSize()
                .frame(width: number, alignment: .leading)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.fg.opacity(0.1))
                Capsule().fill(tone).frame(width: max(3, bar * min(max(value, 0), 100) / 100))
            }
            .frame(width: bar, height: 4)
        }
        .accessibilityElement()
        .accessibilityLabel(Format.pct(value / 100, 0))
    }
}

extension View {
    /// For whatever stands at the right of a page's title (a counter, a pair of chips): centred on the title's
    /// capitals instead of sitting on its baseline, and without making the title row any taller.
    func centredOnTitleRow() -> some View { modifier(CentredOnTitleRow()) }
}

private struct CentredOnTitleRow: ViewModifier {
    @Environment(\.textScale) private var scale
    func body(content: Content) -> some View {
        // The middle of a capital in the 32-point title is about 11.5 points above its baseline.
        let rise = 11.5 * scale
        return content
            .fixedSize()
            .frame(height: 0)
            .alignmentGuide(.firstTextBaseline) { _ in rise }
    }
}
