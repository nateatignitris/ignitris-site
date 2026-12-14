import SwiftUI
import IgnitrisCore

// Plain-style chart primitives shared by Overview and Programs: line over time, segmented bar, share bar, control
// label. No decoration: every mark encodes a number that's also printed beside it.

/// Line chart: hairline at the scale top, firmer baseline, both labelled in the right margin; first date and an
/// end caption below. Hover reads any day.
struct PlainLineChart: View {
    /// Dashed vertical annotation at a day: "Proven since Nov 7".
    struct Mark: Equatable {
        let at: Int
        let label: String
    }

    let values: [Double]
    let dates: [Date]
    /// Scale label formatter: "$100k", "+$25".
    let scaleLabel: (Double) -> String
    /// Readout rows for a day index.
    let readout: (Int) -> [(label: String, value: String, color: Color?)]
    /// Right-margin label for the final value.
    var endLabel: String? = nil
    var mark: Mark? = nil
    let leftCaption: String
    let rightCaption: String
    /// VoiceOver label for the chart.
    var spoken: String = "Chart"

    @Environment(\.textScale) private var scale
    @State private var hover: Int?

    private struct Frame {
        let left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat
        let low: Double, high: Double
        /// Each point's x position, 0…1, by date, so gaps are drawn to scale.
        let along: [CGFloat]
        func x(_ k: Int, _ n: Int) -> CGFloat { left + (right - left) * (along.indices.contains(k) ? along[k] : 0) }
        func y(_ v: Double) -> CGFloat { bottom - (bottom - top) * CGFloat((v - low) / (high - low)) }
        /// Index of the nearest point to `px`.
        func nearest(_ px: CGFloat) -> Int {
            let t = (px - left) / max(right - left, 1)
            return along.indices.min { abs(along[$0] - t) < abs(along[$1] - t) } ?? 0
        }
    }

    /// Date-proportional x positions; evenly spaced if any point lacks a date.
    private var along: [CGFloat] {
        let n = values.count
        guard n > 1 else { return [0] }
        let even = (0..<n).map { CGFloat($0) / CGFloat(n - 1) }
        guard dates.count == n, let a = dates.first?.timeIntervalSince1970, let b = dates.last?.timeIntervalSince1970, b > a else { return even }
        return dates.map { CGFloat(($0.timeIntervalSince1970 - a) / (b - a)) }
    }

    /// Smallest nice number ≥ `v`: 96,000 → 100,000; 24.3 → 25.
    static func ceilNice(_ v: Double) -> Double {
        guard v > 0 else { return 0 }
        let p = pow(10, floor(log10(v)))
        for m in [1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10] where m * p >= v * 0.999 { return m * p }
        return 10 * p
    }

    private func frame(_ size: CGSize) -> Frame {
        let s = min(scale, 1.2)
        let hi = max(values.max() ?? 1, 0), lo = min(values.min() ?? 0, 0)
        var top = Self.ceilNice(hi)
        let bot = lo < 0 ? -Self.ceilNice(-lo) : 0
        if top <= bot { top = bot + 1 }
        return Frame(left: 0, right: size.width - 58 * s, top: 8, bottom: size.height - 26 * s, low: bot, high: top, along: along)
    }

    var body: some View {
        GeometryReader { geo in
            let f = frame(geo.size)
            let n = values.count
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in scaleLines(ctx, f) }
                Canvas { ctx, _ in line(ctx, f) }
                    .drawsIn(key: (dates.first?.timeIntervalSince1970 ?? 0) + Double(n), duration: 0.9)
                Canvas { ctx, _ in pointer(ctx, f) }
                if let k = hover, k < n {
                    let px = f.x(k, n), py = f.y(values[k]), wide = geo.size.width
                    ChartReadout(title: dates.indices.contains(k) ? Format.weekdayDay(dates[k]) : "", rows: readout(k))
                        .alignmentGuide(.leading) { d in
                            let x = px > wide * 0.6 ? px - d.width - 14 : px + 14
                            return -min(max(0, x), wide - d.width)
                        }
                        .alignmentGuide(.top) { d in -max(0, min(py - d.height - 10, f.bottom - d.height - 6)) }
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let at):
                    guard n > 1, at.x <= f.right + 8 else { hover = nil; return }
                    hover = f.nearest(at.x)
                case .ended:
                    hover = nil
                }
            }
            .animation(.easeOut(duration: 0.12), value: hover)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private func scaleLines(_ ctx: GraphicsContext, _ f: Frame) {
        let n = values.count
        guard n > 0 else { return }
        let s = min(scale, 1.2)
        let small = Font.ig(12 * scale)
        func rule(_ v: Double, _ color: Color) {
            var p = Path(); p.move(to: CGPoint(x: f.left, y: f.y(v))); p.addLine(to: CGPoint(x: f.right, y: f.y(v)))
            ctx.stroke(p, with: .color(color), lineWidth: 1)
        }
        func name(_ v: Double) {
            ctx.draw(Text(scaleLabel(v)).font(small).foregroundStyle(Ov.faint), at: CGPoint(x: f.right + 14, y: f.y(v)), anchor: .leading)
        }
        // Scale top and baseline; if the scale crosses zero, zero gets its own hairline.
        let endY = f.y(values[n - 1])
        rule(f.high, Ov.hair)
        rule(f.low, Ov.strong)
        if f.low < 0 { rule(0, Ov.hair) }
        // Scale labels yield to the end label.
        let clear: (Double) -> Bool = { endLabel == nil || abs(f.y($0) - endY) > 15 * s }
        if clear(f.high) { name(f.high) }
        if clear(f.low) { name(f.low) }
        if f.low < 0, clear(0), abs(f.y(0) - f.y(f.low)) > 15 * s, abs(f.y(0) - f.y(f.high)) > 15 * s { name(0) }
        if let endLabel {
            ctx.draw(Text(endLabel).font(.ig(12 * scale, .medium)).foregroundStyle(Ov.text), at: CGPoint(x: f.right + 10, y: endY), anchor: .leading)
        }
        if let mark, mark.at >= 0, mark.at < n {
            let x = f.x(mark.at, n)
            var p = Path(); p.move(to: CGPoint(x: x, y: f.top)); p.addLine(to: CGPoint(x: x, y: f.bottom))
            ctx.stroke(p, with: .color(Ov.strong), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            // Place the label on whichever side has room.
            let right = x < (f.right - f.left) * 0.7
            ctx.draw(Text(mark.label).font(small).foregroundStyle(Ov.text3),
                     at: CGPoint(x: x + (right ? 8 : -8), y: f.top + 11 * s), anchor: right ? .leading : .trailing)
        }
        let y = f.bottom + 15 * s
        ctx.draw(Text(leftCaption).font(small).foregroundStyle(Ov.text3), at: CGPoint(x: f.left, y: y), anchor: .leading)
        ctx.draw(Text(rightCaption).font(small).foregroundStyle(Ov.text3), at: CGPoint(x: f.right, y: y), anchor: .trailing)
    }

    private func line(_ ctx: GraphicsContext, _ f: Frame) {
        let n = values.count
        guard n > 0 else { return }
        var p = Path()
        for k in 0..<n {
            let pt = CGPoint(x: f.x(k, n), y: f.y(values[k]))
            if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        ctx.stroke(p, with: .color(Ov.accent), style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
        if hover == nil {
            let end = CGPoint(x: f.x(n - 1, n), y: f.y(values[n - 1]))
            ctx.fill(Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)), with: .color(Ov.accent))
        }
    }

    private func pointer(_ ctx: GraphicsContext, _ f: Frame) {
        let n = values.count
        guard let k = hover, k < n else { return }
        let px = f.x(k, n), py = f.y(values[k])
        var c = Path(); c.move(to: CGPoint(x: px, y: f.top)); c.addLine(to: CGPoint(x: px, y: f.bottom))
        ctx.stroke(c, with: .color(Ov.strong), lineWidth: 1)
        ctx.fill(Path(ellipseIn: CGRect(x: px - 5, y: py - 5, width: 10, height: 10)), with: .color(Ov.page))
        ctx.fill(Path(ellipseIn: CGRect(x: px - 3.5, y: py - 3.5, width: 7, height: 7)), with: .color(Ov.accent))
    }
}

/// Segmented bar, widths proportional to counts. Colours match the list below, which carries the numbers.
struct PlainSegmentBar: View {
    let parts: [(count: Int, color: Color)]
    var body: some View {
        GeometryReader { geo in
            let live = parts.filter { $0.count > 0 }
            let total = CGFloat(max(1, live.reduce(0) { $0 + $1.count }))
            let gap: CGFloat = 2
            let room = max(0, geo.size.width - gap * CGFloat(max(live.count - 1, 0)))
            HStack(spacing: gap) {
                ForEach(Array(live.enumerated()), id: \.offset) { _, p in
                    RoundedRectangle(cornerRadius: 2, style: .continuous).fill(p.color)
                        .frame(width: max(3, room * CGFloat(p.count) / total))
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// Thin bar filled to `share` of its width.
struct PlainShareBar: View {
    let share: Double
    var color: Color = Ov.accent
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Ov.hair)
                if share > 0 { Capsule().fill(color).frame(width: max(4, geo.size.width * CGFloat(min(share, 1)))) }
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

/// Title-row control label: text with a leading icon or trailing chevron.
struct PlainControlLabel: View {
    var icon: String? = nil
    let text: String
    var chevron = false
    var hover = false
    @Environment(\.textScale) private var scale
    var body: some View {
        HStack(spacing: 7) {
            if let icon { Glyph(icon, size: 12.5 * min(scale, 1.2)).foregroundStyle(Ov.text3).accessibilityHidden(true) }
            Text(text).ov(13, .medium).foregroundStyle(Ov.text).lineLimit(1).fixedSize()
            if chevron { Glyph("chevron.down", size: 10 * min(scale, 1.2)).foregroundStyle(Ov.text3).accessibilityHidden(true) }
        }
        .padding(.horizontal, 12)
        .frame(height: 32 * min(scale, 1.2))
        .ovControl(hover: hover)
        .contentShape(Rectangle())
    }
}

/// Colour swatch beside a list's name.
struct PlainKey: View {
    let color: Color
    var body: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color).frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }
}
