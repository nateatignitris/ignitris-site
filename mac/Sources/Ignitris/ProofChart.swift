import SwiftUI
import Charts
import IgnitrisCore

/// Gain per person as it stood each morning, with its 95% range. The result is "clear" once the
/// whole range sits above zero.
struct ProofChart: View {
    let points: [(date: Date, estimate: Estimate)]
    let clearSince: Date?
    let person: String
    var height: CGFloat = 260

    @State private var hover: Date?

    private struct Point: Identifiable {
        let date: Date, diff: Double, lo: Double, hi: Double, n: Double
        var id: Date { date }
    }

    private var rows: [Point] { points.map { Point(date: $0.date, diff: $0.estimate.diff, lo: $0.estimate.lo, hi: $0.estimate.hi, n: $0.estimate.nt) } }

    private var hovered: Point? {
        guard let hover else { return nil }
        return rows.min { abs($0.date.timeIntervalSince(hover)) < abs($1.date.timeIntervalSince(hover)) }
    }

    var body: some View {
        let rows = self.rows
        Chart {
            ForEach(rows) { p in
                AreaMark(x: .value("Day", p.date), yStart: .value("Low", p.lo), yEnd: .value("High", p.hi))
                    .foregroundStyle(Theme.ember.opacity(0.16))
                    .interpolationMethod(.monotone)
            }
            ForEach(rows) { p in
                LineMark(x: .value("Day", p.date), y: .value("Gain", p.diff))
                    .foregroundStyle(Theme.ember)
                    .lineStyle(StrokeStyle(lineWidth: 2.2))
                    .interpolationMethod(.monotone)
            }
            RuleMark(y: .value("Zero", 0))
                .foregroundStyle(Theme.neutral.opacity(0.7))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            if let clearSince {
                RuleMark(x: .value("Clear", clearSince))
                    .foregroundStyle(Theme.positive.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, alignment: .leading, spacing: 4) {
                        Text("Clear since \(Format.day(clearSince))").textStyle(.small).foregroundStyle(Theme.positive)
                    }
            }
            if let h = hovered {
                RuleMark(x: .value("Day", h.date))
                    .foregroundStyle(Theme.faint)
                    .annotation(position: .top, alignment: .center, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Format.dayYear(h.date)).textStyle(.small).foregroundStyle(Theme.muted)
                            Text("\(Format.usdSigned(h.diff, 2)) per \(person)").textStyle(.bodyStrong)
                            Text("Range \(Format.usdSigned(h.lo, 2)) to \(Format.usdSigned(h.hi, 2))").textStyle(.small)
                            Text("\(Format.int(h.n)) \(person)s counted").textStyle(.small).foregroundStyle(Theme.muted)
                        }
                        .padding(10)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
                    }
                PointMark(x: .value("Day", h.date), y: .value("Gain", h.diff)).foregroundStyle(Theme.ember).symbolSize(40)
            }
        }
        .chartXSelection(value: $hover)
        .chartXScale(range: .plotDimension(startPadding: 2, endPadding: 28))
        .chartYAxis {
            AxisMarks(position: .leading) { v in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel { if let d = v.as(Double.self) { Text(Format.usdSigned(d, 0)).textStyle(.small) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { v in
                AxisValueLabel { if let d = v.as(Date.self) { Text(Format.day(d)).textStyle(.small) } }
            }
        }
        .frame(height: height)
        .accessibilityLabel("Gain per \(person) over time, with its 95% range")
    }
}
