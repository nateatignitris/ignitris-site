import SwiftUI
import IgnitrisCore

// Two more views of a program: how busy each day has been, and how its offers were shared out.

/// Every day since launch as a square, brighter for more decisions: the contribution grid of a program.
struct ActivityCard: View {
    let ws: Workspace
    let prog: Program

    private var days: [(date: Date, value: Double)] {
        let cal = ws.clock.calendar
        var byDay: [Date: Double] = [:]
        for d in prog.daily ?? [] { byDay[cal.startOfDay(for: ws.clock.at(d.d)), default: 0] += d.n.reduce(0, +) }
        guard let first = byDay.keys.min(), let last = byDay.keys.max() else { return [] }
        var out: [(Date, Double)] = [], d = first
        while d <= last {
            out.append((d, byDay[d] ?? 0))
            guard let next = cal.date(byAdding: .day, value: 1, to: d) else { break }
            d = next
        }
        return out
    }

    var body: some View {
        let all = days
        let total = all.reduce(0) { $0 + $1.value }
        let busiest = all.max { $0.value < $1.value }
        Tile {
            HStack(alignment: .firstTextBaseline) {
                Caption("Decisions each day")
                Spacer()
                ActivityHeatmap.key()
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Format.int(total)).ov(30, .regular, tracking: -0.9, mono: false).foregroundStyle(Ov.text)
                Text("\(prog.person) decisions in \(all.count) days").ov(13.5).foregroundStyle(Ov.text2)
            }
            .padding(.top, 10)
            HStack(alignment: .top, spacing: 30) {
                let cal = ws.clock.calendar
                let lead = all.first.map { (cal.component(.weekday, from: $0.date) - cal.firstWeekday + 7) % 7 } ?? 0
                let cols = (lead + all.count + 6) / 7
                ActivityHeatmap(days: all, calendar: cal, unit: { "\(Format.int($0)) decided" })
                    .frame(width: 28 + CGFloat(cols) * 26, height: 7 * 23 + 22)
                WeekdayBars(days: all, calendar: cal)
                    .frame(maxWidth: .infinity)
                    .frame(height: 7 * 23 + 22)
            }
            .padding(.top, 12)
            if let busiest, busiest.value > 0 {
                Text("Busiest: \(Format.weekdayDay(busiest.date)), \(Format.int(busiest.value)) decided.")
                    .ov(12.5).foregroundStyle(Ov.text3).padding(.top, 6)
            }
        }
    }
}

/// The offers as rings, one per offer, each filled to the share of people Ignitris gave it to.
struct OfferMixCard: View {
    let prog: Program

    var body: some View {
        let counts = (prog.rungStats?.ignitris ?? []).map { $0.first ?? 0 }
        let total = max(1, counts.reduce(0, +))
        let order = counts.indices.sorted { counts[$0] > counts[$1] }
        let rings = order.prefix(4).enumerated().map { k, i in
            RadialRings.Ring(id: "\(i)", label: prog.rungs[safe: i]?.label ?? "Offer \(i + 1)", value: counts[i] / total,
                             text: (counts[i] / total).formatted(.percent.precision(.fractionLength(0))), color: ChartInk.color([0, 4, 3, 1][k]))
        }
        Tile {
            Caption("How the offers were shared")
            Text("Of the \(Format.int(total)) \(prog.person)s Ignitris decided for.")
                .textStyle(.label).foregroundStyle(Theme.muted).padding(.top, 6)
            HStack(alignment: .center, spacing: 20) {
                RadialRings(rings: Array(rings), lineWidth: 11)
                    .frame(width: 150, height: 150)
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(Array(rings)) { r in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            SeriesRing(color: r.color)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.text).ov(16, .regular, mono: true).foregroundStyle(Ov.text)
                                Text(r.label).ov(12).foregroundStyle(Ov.text3).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 14)
            .frame(maxHeight: .infinity)
        }
    }
}

/// The average day of the week, as bars level with the grid's rows.
private struct WeekdayBars: View {
    let days: [(date: Date, value: Double)]
    let calendar: Calendar

    var body: some View {
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        let avg: [Double] = order.map { wd in
            let v = days.filter { calendar.component(.weekday, from: $0.date) == wd }.map(\.value)
            return v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count)
        }
        let top = max(1, avg.max() ?? 1)
        let best = avg.indices.max { avg[$0] < avg[$1] }
        VStack(alignment: .leading, spacing: 0) {
            Text("Average by weekday").ov(11, mono: false).foregroundStyle(ChartInk.axis).frame(height: 18, alignment: .top)
            ForEach(0..<7, id: \.self) { i in
                HStack(spacing: 10) {
                    Text(calendar.shortWeekdaySymbols[order[i] - 1]).ov(10.5, mono: true).foregroundStyle(ChartInk.axis).frame(width: 28, alignment: .leading)
                    GeometryReader { g in
                        Capsule().fill(i == best ? ChartInk.color(0) : ChartInk.color(0).opacity(0.38))
                            .frame(width: max(3, g.size.width * avg[i] / top), height: 7)
                            .frame(maxHeight: .infinity)
                    }
                    Text(Format.int(avg[i])).ov(11, mono: true).foregroundStyle(i == best ? Ov.text : Ov.text3).frame(width: 34, alignment: .trailing)
                }
                .frame(height: 26)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Busiest weekday: " + (best.map { calendar.weekdaySymbols[order[$0] - 1] } ?? ""))
    }
}
