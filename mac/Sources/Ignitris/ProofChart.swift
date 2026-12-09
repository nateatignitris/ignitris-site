import SwiftUI
import Charts
import IgnitrisCore

/// Gain per person as it stood each morning, drawn like the trace on an instrument. The likely range is a soft band,
/// zero is a dashed line marked "No gain", and the gain is a plain white line. A ruler runs along the foot (a tick
/// for every morning, a longer one each week) and up the side. The newest morning carries a flag with its value, and
/// a bracket beside it gives the two ends of the likely range in figures. The result is proven once the whole band
/// sits above zero; that morning is marked.
struct ProofChart: View {
    let points: [(date: Date, estimate: Estimate)]
    let clearSince: Date?
    let person: String
    var height: CGFloat = 260
    /// Takes any extra height it is offered, and never less than `height`.
    var grows = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.textScale) private var scale
    @State private var hover: Date?
    /// The trace is drawn from left to right when it first appears.
    @State private var drawn = AppModel.isSnapshot

    private struct Point: Identifiable {
        let date: Date, diff: Double, lo: Double, hi: Double, n: Double
        var id: Date { date }
    }

    private var rows: [Point] { points.map { Point(date: $0.date, diff: $0.estimate.diff, lo: $0.estimate.lo, hi: $0.estimate.hi, n: $0.estimate.nt) } }

    private func nearest(_ rows: [Point], to date: Date?) -> Point? {
        guard let date else { return nil }
        return rows.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    /// The dollar scale up the side: round numbers that hold every morning's range, with four small steps between
    /// each pair of them.
    private struct Ruler {
        let lo: Double, hi: Double
        let major: [Double], minor: [Double]

        init(_ rows: [Point]) {
            let least = min(0, rows.map(\.lo).min() ?? 0), most = max(0, rows.map(\.hi).max() ?? 1)
            let raw = max(most - least, 1e-6) / 3.2
            let mag = pow(10, floor(log10(raw)))
            let step = [1, 2, 2.5, 5, 10].map { $0 * mag }.first { $0 >= raw } ?? 10 * mag
            // A range that pokes a hair past a round number does not earn a whole extra step.
            let slack = step * 0.06
            let a = ((least + slack) / step).rounded(.down) * step, b = ((most - slack) / step).rounded(.up) * step
            lo = a; hi = max(b, a + step)
            var big: [Double] = [], small: [Double] = []
            let n = Int(((hi - lo) / step).rounded())
            for i in 0...max(n, 1) {
                let v = lo + Double(i) * step
                big.append(abs(v) < step * 1e-6 ? 0 : v)
                if i < n { for k in 1..<5 { small.append(v + step * Double(k) / 5) } }
            }
            major = big; minor = small
        }
    }

    /// The mornings along the foot: which get a name, which a week's tick, and which a small one.
    private struct Days {
        var named: [Date] = [], weeks: [Date] = [], small: [Date] = []

        init(_ rows: [Point], sparse: Bool) {
            guard let first = rows.first?.date, let last = rows.last?.date else { return }
            // With only a few mornings, each one is named, so no day is named twice.
            if sparse { named = rows.map(\.date); return }
            let cal = Calendar.current
            let start = cal.startOfDay(for: first)
            let total = max(1, cal.dateComponents([.day], from: start, to: last).day ?? 1)
            let every = max(1, Int((Double(total) / 6 / 7).rounded(.up))) * 7
            // Counted back from the newest morning, so that one always has its name.
            var d = cal.startOfDay(for: last), k = 0
            while d >= start {
                if k % every == 0 { named.append(d) } else if k % 7 == 0 { weeks.append(d) } else { small.append(d) }
                k += 1
                guard let before = cal.date(byAdding: .day, value: -1, to: d) else { break }
                d = before
            }
        }
    }

    private func figure(_ v: Double) -> String { Format.usdSigned(v, 2) }

    var body: some View {
        let rows = self.rows
        let clear = nearest(rows, to: clearSince)
        let last = rows.last
        let hovered = nearest(rows, to: hover)
        // A few mornings only: each one is shown as a point and the line between them is dashed.
        let sparse = rows.count < 10
        let ruler = Ruler(rows)
        let days = Days(rows, sparse: sparse)
        let proven = clear != nil && clearSince != nil
        // Room at the right for the flag and the two ends of the range.
        let widest = last.map { [figure($0.diff), figure($0.lo), figure($0.hi)].map(\.count).max() ?? 6 } ?? 6
        let gutter = 34 + CGFloat(widest) * 6.9 * scale
        Chart {
            // Everything after the morning the result was proven.
            if let clear, let last, clear.date < last.date {
                RectangleMark(xStart: .value("Day", clear.date), xEnd: .value("Day", last.date))
                    .foregroundStyle(LinearGradient(colors: [Theme.positive.opacity(0.075), Theme.positive.opacity(0.012)], startPoint: .top, endPoint: .bottom))
            }
            band(rows)
            RuleMark(y: .value("Zero", 0))
                .foregroundStyle(Color.fg.opacity(0.42))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .annotation(position: .bottom, alignment: .leading, spacing: 4) {
                    // On a tag the colour of the card, so the dotted edge of the range stops at the words
                    // instead of running through them.
                    Text("No gain").eyebrow(Theme.muted).fixedSize()
                        .padding(.horizontal, 4)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                        .padding(.leading, 4).environment(\.textScale, scale)
                }
            trace(rows, clear: clear, sparse: sparse)
            if let clear, let clearSince {
                RuleMark(x: .value("Proven", clear.date))
                    .foregroundStyle(Theme.positive.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, alignment: .leading, spacing: 5, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        HStack(spacing: 6) {
                            Rectangle().fill(Theme.positive).frame(width: 6, height: 6).rotationEffect(.degrees(45))
                            Text("Proven since \(Format.day(clearSince))").eyebrow(Theme.positive)
                        }
                        .padding(.leading, -3)
                        .fixedSize()
                        .environment(\.textScale, scale)
                    }
                PointMark(x: .value("Proven", clear.date), y: .value("Gain", clear.diff))
                    .symbol {
                        Rectangle().fill(Theme.card).frame(width: 8, height: 8)
                            .overlay(Rectangle().strokeBorder(Theme.positive, lineWidth: 1.5))
                            .rotationEffect(.degrees(45))
                    }
            }
            if let last {
                PointMark(x: .value("Day", last.date), y: .value("Gain", last.diff))
                    .symbol {
                        ZStack {
                            Circle().fill(ChartInk.color(0).opacity(0.18)).frame(width: 22, height: 22)
                            Circle().fill(Color(hex: 0x15161A)).frame(width: 9, height: 9)
                            Circle().strokeBorder(ChartInk.color(0), lineWidth: 2).frame(width: 9, height: 9)
                        }
                    }
            }
            if let h = hovered {
                RuleMark(x: .value("Day", h.date))
                    .foregroundStyle(ChartInk.crosshair)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top, alignment: .center, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        ChartReadout(title: Format.dayYear(h.date), rows: [
                            ("Per \(person)", figure(h.diff), ChartInk.color(0)),
                            ("Likely", "\(figure(h.lo)) to \(figure(h.hi))", nil),
                            ("Counted", Format.int(h.n), nil),
                        ])
                        .environment(\.textScale, scale)
                    }
                PointMark(x: .value("Day", h.date), y: .value("Gain", h.diff))
                    .symbol {
                        ZStack {
                            Circle().fill(ChartInk.color(0).opacity(0.18)).frame(width: 22, height: 22)
                            Circle().fill(Color(hex: 0x15161A)).frame(width: 9, height: 9)
                            Circle().strokeBorder(ChartInk.color(0), lineWidth: 2).frame(width: 9, height: 9)
                        }
                    }
            }
        }
        .chartXSelection(value: $hover)
        .chartXScale(range: .plotDimension(startPadding: 2, endPadding: gutter))
        .chartYScale(domain: ruler.lo...ruler.hi)
        .chartYAxis {
            AxisMarks(position: .leading, values: ruler.minor) { _ in
                AxisTick(length: 3, stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.fg.opacity(0.2))
            }
            AxisMarks(position: .leading, values: ruler.major) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [0.01, 4])).foregroundStyle(ChartInk.grid)
                AxisTick(length: 7, stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.fg.opacity(0.42))
                AxisValueLabel {
                    if let d = v.as(Double.self) { Text(Format.usdSigned(d, 0)).textStyle(.small).foregroundStyle(Theme.muted).fixedSize().environment(\.textScale, scale) }
                }
            }
        }
        .chartXAxis {
            // The ruler: every morning, every week, and the mornings that are named.
            AxisMarks(values: days.small) { _ in
                AxisTick(length: 3, stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.fg.opacity(0.2))
            }
            AxisMarks(values: days.weeks) { _ in
                AxisTick(length: 6, stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.fg.opacity(0.3))
            }
            AxisMarks(values: days.named) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [0.01, 4])).foregroundStyle(ChartInk.grid.opacity(0.6))
                AxisTick(length: 9, stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.fg.opacity(0.42))
                AxisValueLabel(anchor: .top) {
                    if let d = v.as(Date.self) { Text(Format.day(d)).textStyle(.small).foregroundStyle(Theme.muted).fixedSize().environment(\.textScale, scale) }
                }
            }
        }
        .chartLegend(.hidden)
        .chartPlotStyle { plot in plot.overlay { PlotEdges() } }
        .chartOverlay { proxy in
            GeometryReader { geo in
                if let last, let anchor = proxy.plotFrame,
                   let x = proxy.position(forX: last.date), let y = proxy.position(forY: last.diff),
                   let top = proxy.position(forY: last.hi), let foot = proxy.position(forY: last.lo) {
                    let plot = geo[anchor]
                    Readout(plot: plot, at: CGPoint(x: plot.minX + x, y: plot.minY + y), top: plot.minY + top, foot: plot.minY + foot,
                            value: figure(last.diff), high: figure(last.hi), low: figure(last.lo),
                            tone: proven ? Theme.positive : Theme.text, scale: scale)
                }
            }
            .allowsHitTesting(false)
        }
        .frame(minHeight: height, idealHeight: height, maxHeight: grows ? .infinity : height)
        // Head room for the "Proven since" mark, which sits just above the plot, so it never touches what is above.
        .padding(.top, proven ? 16 * scale : 0)
        // Drawn from left to right, once. The cover is taller than the chart so the note under the pointer, which
        // sits above the plot, is never cut off.
        .mask {
            GeometryReader { geo in
                Rectangle()
                    .frame(width: drawn ? geo.size.width + 80 : 0, height: geo.size.height + 240)
                    .offset(x: -40, y: -120)
            }
        }
        .onAppear {
            guard !drawn else { return }
            if reduceMotion { drawn = true } else { withAnimation(.easeOut(duration: 0.8)) { drawn = true } }
        }
        .accessibilityLabel("Gain per \(person) over time, with its likely range")
        .accessibilityValue(last.map { "Now \(figure($0.diff)) per \(person), likely between \(figure($0.lo)) and \(figure($0.hi))" } ?? "")
    }

    /// The likely range: a soft band with a hairline along each edge.
    @ChartContentBuilder
    private func band(_ rows: [Point]) -> some ChartContent {
        ForEach(rows) { p in
            AreaMark(x: .value("Day", p.date), yStart: .value("Low", p.lo), yEnd: .value("High", p.hi))
                .foregroundStyle(LinearGradient(colors: [ChartInk.color(0).opacity(0.16), ChartInk.color(0).opacity(0.06)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)
        }
        ForEach(rows) { p in
            LineMark(x: .value("Day", p.date), y: .value("High", p.hi), series: .value("Line", "high"))
                .foregroundStyle(ChartInk.color(0).opacity(0.4))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                .interpolationMethod(.monotone)
        }
        ForEach(rows) { p in
            LineMark(x: .value("Day", p.date), y: .value("Low", p.lo), series: .value("Line", "low"))
                .foregroundStyle(ChartInk.color(0).opacity(0.4))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                .interpolationMethod(.monotone)
        }
    }

    /// The gain itself: dim until the result is proven, bright after.
    @ChartContentBuilder
    private func trace(_ rows: [Point], clear: Point?, sparse: Bool) -> some ChartContent {
        if let clear {
            ForEach(rows.filter { $0.date <= clear.date }) { p in
                LineMark(x: .value("Day", p.date), y: .value("Gain", p.diff), series: .value("Line", "before"))
                    .foregroundStyle(ChartInk.color(0).opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            ForEach(rows.filter { $0.date >= clear.date }) { p in
                LineMark(x: .value("Day", p.date), y: .value("Gain", p.diff), series: .value("Line", "after"))
                    .foregroundStyle(Color(hex: 0xBFDCFF))
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
        } else {
            ForEach(rows) { p in
                LineMark(x: .value("Day", p.date), y: .value("Gain", p.diff), series: .value("Line", "gain"))
                    .foregroundStyle(Color(hex: 0xBFDCFF))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: sparse ? [5, 4] : []))
                    .interpolationMethod(.monotone)
            }
        }
        if sparse {
            ForEach(rows.dropLast()) { p in
                PointMark(x: .value("Day", p.date), y: .value("Gain", p.diff))
                    .symbol { Circle().strokeBorder(ChartInk.color(0), lineWidth: 1.6).background(Circle().fill(Theme.card)).frame(width: 7, height: 7) }
            }
        }
    }
}

/// The frame of the plot: the two rulers' base lines, and a small mark in each far corner.
private struct PlotEdges: View {
    var body: some View {
        Canvas { ctx, size in
            var base = Path()
            base.move(to: CGPoint(x: 0.5, y: 0)); base.addLine(to: CGPoint(x: 0.5, y: size.height - 0.5))
            base.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
            ctx.stroke(base, with: .color(Color.fg.opacity(0.3)), lineWidth: 1)
            var corners = Path()
            let k: CGFloat = 7
            corners.move(to: CGPoint(x: size.width - k, y: 0.5)); corners.addLine(to: CGPoint(x: size.width - 0.5, y: 0.5))
            corners.addLine(to: CGPoint(x: size.width - 0.5, y: k))
            corners.move(to: CGPoint(x: size.width - 0.5, y: size.height - k)); corners.addLine(to: CGPoint(x: size.width - 0.5, y: size.height - 0.5))
            ctx.stroke(corners, with: .color(Color.fg.opacity(0.3)), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Beside the newest morning: a flag with its value, and a bracket over the likely range with a figure at each end.
private struct Readout: View {
    let plot: CGRect
    /// The newest point.
    let at: CGPoint
    /// Where the high and low ends of the range are, up and down.
    let top: CGFloat
    let foot: CGFloat
    let value: String, high: String, low: String
    let tone: Color
    let scale: CGFloat

    var body: some View {
        Canvas { ctx, _ in
            let size = TextStyle.small.size * scale
            let flagText = ctx.resolve(Text(value).font(.ig(size, .medium)).monospacedDigit().foregroundColor(Theme.ink))
            let highText = ctx.resolve(Text(high).font(.ig(size, .medium)).monospacedDigit().foregroundColor(Theme.text.opacity(0.86)))
            let lowText = ctx.resolve(Text(low).font(.ig(size, .medium)).monospacedDigit().foregroundColor(Theme.text.opacity(0.86)))
            let wide = CGSize(width: 400, height: 100)
            let fs = flagText.measure(in: wide), hs = highText.measure(in: wide), ls = lowText.measure(in: wide)

            // The bracket: from the high end to the low end, just right of the newest point.
            let bx = at.x + 15
            var bracket = Path()
            bracket.move(to: CGPoint(x: bx - 4, y: top)); bracket.addLine(to: CGPoint(x: bx, y: top))
            bracket.addLine(to: CGPoint(x: bx, y: foot)); bracket.addLine(to: CGPoint(x: bx - 4, y: foot))
            ctx.stroke(bracket, with: .color(Color.fg.opacity(0.5)), lineWidth: 1)

            // The flag: a small tag pointing at the newest point.
            let fh = fs.height + 6, fw = fs.width + 13
            let fy = min(max(at.y, plot.minY + fh / 2), plot.maxY - fh / 2)
            let fx = bx + 6
            var flag = Path(roundedRect: CGRect(x: fx, y: fy - fh / 2, width: fw, height: fh), cornerRadius: 5, style: .continuous)
            flag.move(to: CGPoint(x: fx + 1, y: fy - 4.5)); flag.addLine(to: CGPoint(x: fx - 5, y: fy)); flag.addLine(to: CGPoint(x: fx + 1, y: fy + 4.5))
            flag.closeSubpath()
            ctx.fill(flag, with: .color(tone))
            ctx.draw(flagText, at: CGPoint(x: fx + 7, y: fy), anchor: .leading)

            // The two ends in figures: beside their ends of the bracket, moved clear of the flag when the range is narrow.
            let hy = max(min(top, fy - fh / 2 - hs.height / 2 - 2), plot.minY + hs.height / 2)
            let ly = min(max(foot, fy + fh / 2 + ls.height / 2 + 2), plot.maxY - ls.height / 2 - 2)
            // Each figure on a patch of the card: where an end of the range is near zero, the dashed zero line
            // would otherwise strike the figure through.
            for (text, size, y) in [(highText, hs, hy), (lowText, ls, ly)] {
                ctx.fill(Path(CGRect(x: fx - 1, y: y - size.height / 2, width: size.width + 4, height: size.height)), with: .color(Theme.card))
                ctx.draw(text, at: CGPoint(x: fx + 1, y: y), anchor: .leading)
            }

            // Its name, above, where there is room for it.
            let name = ctx.resolve(Text("Likely range").font(.ig(TextStyle.eyebrow.size * scale, .medium))
                .kerning(TextStyle.eyebrow.tracking).foregroundColor(Theme.muted))
            let ns = name.measure(in: wide)
            let ny = hy - hs.height / 2 - 5
            if ny - ns.height >= plot.minY + 2 {
                ctx.draw(name, at: CGPoint(x: plot.maxX - 3, y: ny), anchor: .bottomTrailing)
            }
        }
        .accessibilityHidden(true)
    }
}
