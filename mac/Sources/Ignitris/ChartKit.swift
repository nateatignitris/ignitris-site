import SwiftUI
import IgnitrisCore

// Shared chart conventions:
//  • receding dotted grid, no ruled lines;
//  • monotone curves that never overshoot, drawn in from the left on appear;
//  • soft fill under a line, fading to zero at the floor;
//  • hover shows a dashed crosshair and a readout card with each value beside its series ring (same rings as the
//    legends);
//  • mono numerals, light labels.

enum ChartInk {
    /// Series colours in assignment order; the first is the app blue.
    static let series: [Color] = [Color(hex: 0x5DA8FF), Color(hex: 0xF0A35E), Color(hex: 0x8E96A5), Color(hex: 0x7FD1AE), Color(hex: 0xB5A2F2)]
    static let grid = Color.fg.opacity(0.13)
    /// Axis labels use the standard secondary ink so they pass contrast in light mode.
    static let axis = Theme.muted
    static let crosshair = Color(hex: 0x737985)
    static let up = Color(hex: 0x7FD1AE)
    static let down = Color(hex: 0xF0907E)
    /// Colour per offer rung, cheapest first, consistent across charts and tables: slate (no offer), blue, lilac,
    /// amber for the costliest (matches the needs-approval mark).
    static let rungs: [Color] = [Color(hex: 0x8E96A5), Color(hex: 0x5DA8FF), Color(hex: 0xB5A2F2), Color(hex: 0xF0A35E), Color(hex: 0x7FD1AE)]
    static func rung(_ k: Int) -> Color { rungs[min(max(k, 0), rungs.count - 1)] }
    static func color(_ i: Int) -> Color { series[((i % series.count) + series.count) % series.count] }
}

// MARK: Curves

enum Curve {
    /// Monotone cubic (Fritsch–Carlson): no overshoot, so flats stay flat and peaks are never exaggerated.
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

    /// Step function: hold until the next point, then vertical.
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

    /// Line closed down to `floor`, for area fills.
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

    /// At most `lines` round gridlines covering the values (and zero if `includeZero`).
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
    /// "$1.2k", "$950", "−$40".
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
    /// Dotted gridline: 1pt dots every 4pt.
    func dottedLine(from a: CGPoint, to b: CGPoint, color: Color = ChartInk.grid, strong: Bool = false) {
        var p = Path(); p.move(to: a); p.addLine(to: b)
        stroke(p, with: .color(strong ? color.opacity(1.6) : color), style: StrokeStyle(lineWidth: strong ? 1.1 : 1, lineCap: .round, dash: [0.01, 4]))
    }

    /// Line marker: halo, filled dot, light rim.
    func marker(at p: CGPoint, color: Color, radius: CGFloat = 4.4, halo: Bool = true) {
        if halo { fill(Path(ellipseIn: CGRect(x: p.x - radius * 2.6, y: p.y - radius * 2.6, width: radius * 5.2, height: radius * 5.2)), with: .color(color.opacity(0.16))) }
        let dot = Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
        fill(dot, with: .color(Color(hex: 0x15161A)))
        stroke(dot, with: .color(color), lineWidth: 2)
    }

    /// Area fill from series colour at the line to clear at the floor.
    func softFill(_ area: Path, color: Color, top: CGFloat, bottom: CGFloat, strength: Double = 0.22) {
        fill(area, with: .linearGradient(Gradient(colors: [color.opacity(strength), color.opacity(strength * 0.35), color.opacity(0)]),
                                         startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
    }
}

// MARK: Shared chart parts

/// Series identifier ring for legends and readouts.
struct SeriesRing: View {
    let color: Color
    var size: CGFloat = 9
    var body: some View {
        Circle().strokeBorder(color, lineWidth: size * 0.24).frame(width: size, height: size).accessibilityHidden(true)
    }
}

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

/// Hover readout card.
struct ChartReadout: View {
    let title: String
    let rows: [(label: String, value: String, color: Color?)]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).ov(12).foregroundStyle(Ov.text3)
            ForEach(rows.indices, id: \.self) { i in
                HStack(spacing: 8) {
                    if let c = rows[i].color { SeriesRing(color: c, size: 8) }
                    Text(rows[i].label).ov(12.5).foregroundStyle(Ov.text2)
                    Spacer(minLength: 10)
                    Text(rows[i].value).ov(12.5, .medium).monospacedDigit().foregroundStyle(Ov.text)
                }
            }
        }
        .fixedSize()
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color(hex: 0x1E2025, opacity: 0.96), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.fg.opacity(0.1)))
        // Single shadow for the whole card.
        .compositingGroup()
        .shadow(color: Color.shade.opacity(0.45), radius: 16, y: 10)
        .allowsHitTesting(false)
    }
}

/// Change badge in a tinted capsule: "↑ 18.4%".
struct TrendBadge: View {
    let change: Double
    var good: Bool? = nil
    /// Replaces the percentage, e.g. "+$1,240".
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

/// Charts render fully at once (share images, print, snapshots).
private struct ChartsStillKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var chartsStill: Bool {
        get { self[ChartsStillKey.self] }
        set { self[ChartsStillKey.self] = newValue }
    }
}

/// Draws a chart in from the left on first appearance and on data change.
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

// MARK: Line chart

/// One series over shared x points. Smooth or stepped; the first series gets an area fill.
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
    /// Label every Nth point on the axis; the rest appear only in the readout.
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

// MARK: Sparkline

/// Axis-less line with area fill.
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

// MARK: Shared across screens

/// Probability as number plus bar. The number has a fixed width so bars start on one line across rows; the bar
/// takes the remainder of `width`.
struct ChanceLine: View {
    let value: Double
    /// Column width.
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
    /// Vertically centres trailing title-row content on the title's cap height without growing the row.
    func centredOnTitleRow() -> some View { modifier(CentredOnTitleRow()) }
}

private struct CentredOnTitleRow: ViewModifier {
    @Environment(\.textScale) private var scale
    func body(content: Content) -> some View {
        // Cap midline of the 32pt title sits ~11.5pt above the baseline.
        let rise = 11.5 * scale
        return content
            .fixedSize()
            .frame(height: 0)
            .alignmentGuide(.firstTextBaseline) { _ in rise }
    }
}
