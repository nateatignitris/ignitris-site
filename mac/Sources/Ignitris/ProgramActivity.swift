import SwiftUI
import IgnitrisCore

// How busy a program has been: the people who came through each day as one plain line, and beside it the average
// for each day of the week.

struct ActivityBlock: View {
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let prog: Program
    let e: Estimate?
    let grid: PageGrid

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
        let every = days
        let total = every.reduce(0) { $0 + $1.value }
        // The newest days are not finished: today is not over, and people who came in the last day or two may not
        // have had their offer chosen yet. Drawn with the full days they would look like a collapse, and they would
        // pull their weekdays' averages down. The line and the averages are the full days; the total counts everyone.
        let all = Self.fullDays(every, today: ws.asOf, ws.clock.calendar)
        let busiest = all.max { $0.value < $1.value }
        Split(grid: grid) {
            VStack(alignment: .leading, spacing: 0) {
                Caption("\(prog.people.upperFirst) each day")
                Text(counts(total, every, full: all).keepAmountsTogether)
                    .ov(13).foregroundStyle(Ov.text3).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                if all.count > 1 {
                    PlainLineChart(values: all.map(\.value), dates: all.map(\.date),
                                   scaleLabel: { Format.int($0) },
                                   readout: { k in [(label: prog.people.upperFirst, value: Format.int(all[k].value), color: Ov.accent)] },
                                   leftCaption: all.first.map { Format.day($0.date) } ?? "",
                                   rightCaption: (all.last.map { Format.day($0.date) } ?? "") + (all.count < every.count ? " · newer days are still coming in" : ""),
                                   spoken: "\(prog.people.upperFirst) each day, \(Format.int(total)) in all")
                        .frame(height: 168 * min(scale, 1.2))
                        .padding(.top, 16)
                }
            }
        } right: {
            VStack(alignment: .leading, spacing: 0) {
                Caption("Average by day of the week")
                WeekdayList(days: all, calendar: ws.clock.calendar).padding(.top, 10)
                if let busiest, busiest.value > 0 {
                    Text("Busiest day: \(Format.weekdayDay(busiest.date)), with \(Format.int(busiest.value)).")
                        .ov(13).foregroundStyle(Ov.text3).padding(.top, 10)
                }
            }
        }
    }

    /// The days that are finished: not today, and not up to two days before it that have so far reached less than
    /// half of what a day usually brings.
    static func fullDays(_ days: [(date: Date, value: Double)], today: Date, _ cal: Calendar) -> [(date: Date, value: Double)] {
        var out = days
        if out.count > 2, let last = out.last, cal.isDate(last.date, inSameDayAs: today) { out.removeLast() }
        for _ in 0..<2 {
            guard out.count > 15, let last = out.last else { break }
            let usual = out.dropLast().suffix(14).map(\.value).sorted()[7]
            if last.value < usual / 2 { out.removeLast() } else { break }
        }
        return out
    }

    /// How many came through, and how that number splits into the people counted in the sums higher up and the
    /// newer ones, so the two totals on the page can be seen to agree.
    private func counts(_ total: Double, _ all: [(date: Date, value: Double)], full: [(date: Date, value: Double)]) -> String {
        let since = all.first.map { " since \(Format.day($0.date))" } ?? ""
        let aDay = full.isEmpty ? 0 : full.reduce(0) { $0 + $1.value } / Double(full.count)
        var s = "\(Format.int(total)) \(prog.people)\(since), about \(Format.int(aDay)) a day."
        if let e {
            let counted = e.nt + e.nc
            let newer = total - counted
            if newer >= 1 {
                s += " \(Format.int(counted)) are counted in the sums above. The \(Format.int(newer)) newest are still inside their \(prog.mature ?? 14) days."
            }
        }
        return s
    }
}

/// The average for each day of the week: its name, a thin bar and the number.
private struct WeekdayList: View {
    @Environment(\.textScale) private var scale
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
        VStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                HStack(spacing: 12) {
                    Text(calendar.weekdaySymbols[order[i] - 1]).ov(13).foregroundStyle(Ov.text2)
                        .lineLimit(1).frame(width: 84 * min(scale, 1.2), alignment: .leading)
                    PlainShareBar(share: avg[i] / top)
                    Text(Format.int(avg[i])).ov(13).monospacedDigit().foregroundStyle(Ov.text)
                        .lineLimit(1).frame(width: 40 * min(scale, 1.2), alignment: .trailing)
                }
                .frame(height: 31 * min(scale, 1.2))
                .overlay(alignment: .top) { if i > 0 { PlainRule() } }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Busiest day of the week: " + (best.map { calendar.weekdaySymbols[order[$0] - 1] } ?? ""))
    }
}
