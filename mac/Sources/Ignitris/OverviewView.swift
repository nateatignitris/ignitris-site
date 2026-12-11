import SwiftUI
import IgnitrisCore

/// The first screen, in the plain look: the extra money so far as one number and one line, where today's offers
/// stand as a counted list, and each program in a sentence. For a gym working from its own member lists the offers
/// are its come-back lists, and the gain is read list by list. No boxes: space and hairlines keep the parts apart.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    /// The day of decisions shown. Nil is the day the data stands at.
    @State private var day: Date?
    /// The stretch of time the gain is counted over. It is chosen on the title line and read by the chart.
    @State private var range: ImpactRange = .launch
    @State private var choosing = false
    @State private var picked = Date()
    @State private var menuHover = false
    @State private var dateHover = false

    private var prog: Program? { ws.lead }

    /// A gym's own lists: one panel for each job that is switched on, come-back lists when none is.
    @ViewBuilder private var lists: some View {
        let on = ListJob.allCases.filter { ws.programs[$0.programID] != nil }
        let jobs = on.isEmpty ? [ListJob.winback] : on
        VStack(alignment: .leading, spacing: 28) {
            ForEach(Array(jobs.enumerated()), id: \.element) { i, job in
                if i > 0 { PlainRule() }
                ListsBlock(ws: ws, job: job)
            }
        }
    }

    var body: some View {
        GeometryReader { geo in
            let inner = max(min(geo.size.width, PageSize.widest) - PageSize.side * 2, 320)
            // Three columns when there is room, the money taking two of them; one column in a narrow window or at
            // large text.
            let wide = inner >= 860 * min(scale, 1.3)
            let gap: CGFloat = inner >= 1040 ? 64 : 44
            let column = max((inner - gap * 2) / 3, 300 * min(scale, 1.2))
            let live = !model.isSample
            let all = Impact.full(ws, prog)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    heading(all)
                    PlainRule().padding(.top, 20)

                    Group {
                        if wide {
                            HStack(alignment: .top, spacing: gap) {
                                ImpactBlock(ws: ws, all: all, range: range)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                Group {
                                    if live { lists } else { OffersBlock(ws: ws, day: $day) }
                                }
                                .frame(width: column).frame(maxHeight: .infinity, alignment: .topLeading)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        } else {
                            VStack(alignment: .leading, spacing: 32) {
                                ImpactBlock(ws: ws, all: all, range: range)
                                PlainRule()
                                if live { lists } else { OffersBlock(ws: ws, day: $day) }
                            }
                        }
                    }
                    .padding(.vertical, 32)

                    if !live || !ws.snapshot.programs.isEmpty {
                        PlainRule()
                        ProgramsBlock(ws: ws, columns: inner >= 700 * min(scale, 1.3) ? 3 : 1, gap: wide ? gap : 36).padding(.top, 32)
                    }
                }
                .padding(.horizontal, PageSize.side).padding(.top, PageSize.top).padding(.bottom, 40)
                .frame(maxWidth: PageSize.widest, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollContentBackground(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// The page's name with what it covers under it, and at the far end of the same line the stretch of time the
    /// gain is counted over. In a narrow window the stretch goes under the title.
    private func heading(_ all: [ImpactPoint]) -> some View {
        // A program read list by list has a handful of points, one for each counted result: no stretch to choose.
        let ranged = prog != nil && prog?.proofs == nil && all.count > 2
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                titles
                Spacer(minLength: 16)
                if ranged { rangeControls(all).padding(.top, 2) }
            }
            VStack(alignment: .leading, spacing: 14) {
                titles
                if ranged { rangeControls(all) }
            }
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Overview").textStyle(.pageTitle).foregroundStyle(Ov.text)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                LocationsLink(ws: ws, label: Format.plural(ws.meta.clubs.count, model.vertical.site, model.vertical.sites), map: model.isSample)
                Text("·").accessibilityHidden(true)
                // A gym's own count is the people still with it in its newest member list.
                Text("\(Format.int(Double(model.isSample ? ws.meta.members : model.members?.staying ?? ws.meta.members))) \(model.vertical.customers)")
            }
            .ov(14).foregroundStyle(Ov.text3)
        }
    }

    /// Two small controls: the stretch by name, and its dates. The dates open a calendar to start from any day.
    private func rangeControls(_ all: [ImpactPoint]) -> some View {
        let shown = Impact.points(all, range, ws.clock.calendar)
        let dates = [shown.first?.date, shown.last?.date].compactMap { $0 }.map(Format.day).joined(separator: " \u{2013} ")
        return HStack(spacing: 8) {
            Menu {
                ForEach([ImpactRange.days(7), .days(30), .launch], id: \.label) { r in
                    Button { range = r } label: {
                        if range == r { Label(r.label, systemImage: "checkmark") } else { Text(r.label) }
                    }
                }
                Divider()
                Button("Start From a Date…") { pickDate(all) }
            } label: {
                PlainControlLabel(text: range.label, chevron: true, hover: menuHover)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .onHover { menuHover = $0 }
            .help("Choose the stretch of time the extra money is counted over")
            .accessibilityLabel("Extra money counted over \(range.label)")

            Button { pickDate(all) } label: {
                PlainControlLabel(icon: "calendar", text: dates, hover: dateHover || choosing)
            }
            .buttonStyle(.plain).fixedSize()
            .onHover { dateHover = $0 }
            .help("Count the extra money from a day you choose")
            .accessibilityLabel("Dates counted, \(dates)")
            .popover(isPresented: $choosing, arrowEdge: .bottom) {
                if let first = all.first?.date, let last = all.last?.date, first < last {
                    StartDatePopover(picked: $picked, days: first...(ws.clock.calendar.date(byAdding: .day, value: -1, to: last) ?? last),
                                     cancel: { choosing = false }, use: { range = .from(picked); choosing = false })
                }
            }
        }
    }

    private func pickDate(_ all: [ImpactPoint]) {
        if case .from(let d) = range { picked = d }
        else { picked = all.last.map { ws.clock.calendar.date(byAdding: .day, value: -14, to: $0.date) ?? $0.date } ?? Date() }
        choosing = true
    }
}

/// The calendar behind the dates control: the day the extra money is counted from.
private struct StartDatePopover: View {
    @Binding var picked: Date
    let days: ClosedRange<Date>
    let cancel: () -> Void
    let use: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Count the extra money from").ov(13).foregroundStyle(Ov.text2)
            DatePicker("", selection: $picked, in: days, displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden()
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                Button("Use This Date", action: use).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
    }
}

/// Overview's two pop-ups side by side on the page, for the picture runs (`--only overview-popups`): they open
/// from a click, so a picture of the page never shows them.
struct OverviewPopups: View {
    let ws: Workspace
    @State private var day: Date?
    @State private var picked = Date()
    var body: some View {
        let cal = ws.clock.calendar
        let last = ws.decisionToday
        HStack(alignment: .top, spacing: 40) {
            StartDatePopover(picked: $picked, days: ws.decisionFirst...(cal.date(byAdding: .day, value: -1, to: last) ?? last), cancel: {}, use: {})
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Ov.hair))
            DayPopover(ws: ws, day: $day) {}
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Ov.hair))
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Ov.page)
        .onAppear { picked = cal.date(byAdding: .day, value: -14, to: last) ?? last }
    }
}

// MARK: Extra money

/// One day of the running estimate: the gain so far, and the 95% range around it.
private struct ImpactPoint: Equatable {
    let date: Date
    let mid: Double
    let lo: Double
    let hi: Double
}

private enum ImpactRange: Equatable {
    case days(Int), launch, from(Date)

    var label: String {
        switch self {
        case .days(let n): "Last \(n) days"
        case .launch: "Since launch"
        case .from(let d): "From \(Format.dayMonth(d))"
        }
    }
}

@MainActor private enum Impact {
    /// The running estimate from launch. Nothing can be counted until the first people have had their days, so
    /// the line lies on $0 until the morning before the first count.
    static func full(_ ws: Workspace, _ prog: Program?) -> [ImpactPoint] {
        guard let prog else { return [] }
        var out = ws.series(prog).map { ImpactPoint(date: $0.date, mid: $0.estimate.total, lo: $0.estimate.lo * $0.estimate.nt, hi: $0.estimate.hi * $0.estimate.nt) }
        if let start = ws.start(prog), let first = out.first, start < first.date {
            let eve = ws.clock.calendar.date(byAdding: .day, value: -1, to: first.date) ?? first.date
            if eve > start { out.insert(ImpactPoint(date: eve, mid: 0, lo: 0, hi: 0), at: 0) }
            out.insert(ImpactPoint(date: start, mid: 0, lo: 0, hi: 0), at: 0)
        }
        return out
    }

    /// The gain over the chosen stretch: the running total less where it stood at the start, with the range around
    /// the difference (the uncertainty at the start is taken out of the uncertainty at each day after it).
    static func points(_ all: [ImpactPoint], _ range: ImpactRange, _ cal: Calendar) -> [ImpactPoint] {
        guard let last = all.last else { return [] }
        let cutoff: Date? = switch range {
        case .launch: nil
        case .days(let n): cal.date(byAdding: .day, value: -n, to: last.date)
        case .from(let d): d
        }
        guard let cutoff, let s = all.firstIndex(where: { $0.date >= cal.startOfDay(for: cutoff) }), s > 0, s < all.count - 1 else { return all }
        let base = all[s], us = base.hi - base.mid, ds = base.mid - base.lo
        return all[s...].map { p in
            let up = p.hi - p.mid, dn = p.mid - p.lo
            let m = p.mid - base.mid
            return ImpactPoint(date: p.date, mid: m, lo: m - (max(0, dn * dn - ds * ds)).squareRoot(), hi: m + (max(0, up * up - us * us)).squareRoot())
        }
    }

    /// How much the gain grew over the last seven days.
    static func weekChange(_ pts: [ImpactPoint]) -> Double? {
        guard pts.count > 8, let end = pts.last else { return nil }
        return end.mid - pts[pts.count - 8].mid
    }

    /// Dollars on a scale: "$100k", "$2,500", "−$20k".
    static func scale(_ v: Double) -> String {
        let a = abs(v)
        let t = a >= 10_000 ? (a / 1000).formatted(.number.precision(.fractionLength(0...1))) + "k" : Format.int(a)
        return (v < 0 ? "\u{2212}" : "") + "$" + t
    }
}

/// The extra money so far: its name, the number, what it is counted from and how sure it is in a sentence, and one
/// plain line of how it built up. For a gym's own lists with no result yet, plain words in the number's place.
private struct ImpactBlock: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let ws: Workspace
    let all: [ImpactPoint]
    let range: ImpactRange

    private var prog: Program? { ws.lead }
    /// The program the money is from. A gym's own win-backs are named before they are switched on.
    private var name: String? { (prog ?? (model.isSample ? nil : model.winbackPlan))?.name }

    var body: some View {
        let pts = Impact.points(all, range, ws.clock.calendar)
        let listed = prog?.proofs != nil
        let standing = prog.map { ws.standing($0) } ?? .none
        // A gain is only shown once there are enough people behind it for its range to mean anything.
        let end = listed && !standing.hasResult ? nil : pts.last
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("Extra money from Ignitris").ov(14, .semibold).foregroundStyle(Ov.text)
                    .accessibilityAddTraits(.isHeader)
                if end != nil {
                    if listed, let prog {
                        if let since = ws.clearSince(prog) { PlainBadge("Proven since \(Format.day(since))", tone: .good) }
                        else { PlainBadge("Not proven yet") }
                    } else if let week = Impact.weekChange(pts) {
                        PlainBadge("\(Format.usdSigned(week)) this week", tone: week > 0 ? .good : .quiet)
                    }
                }
                Spacer(minLength: 8)
                if let f = ShareFigures.impact(ws) { ShareResultButton(figures: f).padding(.trailing, -7) }
            }
            .frame(minHeight: 24 * min(scale, 1.2))

            if let end {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        figure(end)
                        Text(counted(listed)).ov(13).foregroundStyle(Ov.text3).lineLimit(1).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        figure(end)
                        Text(counted(listed)).ov(13).foregroundStyle(Ov.text3)
                    }
                }
                .padding(.top, 8)
                Text("Likely between \(Format.usd(end.lo)) and \(Format.usd(end.hi)), compared with \(listed ? "your usual offer" : "your usual offer").".keepAmountsTogether)
                    .ov(13).foregroundStyle(Ov.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
                PlainLineChart(values: pts.map(\.mid), dates: pts.map(\.date),
                               scaleLabel: Impact.scale,
                               readout: { k in
                                   [("Extra money", Format.usd(pts[k].mid), Ov.accent),
                                    ("Likely", "\(Format.usd(pts[k].lo)) to \(Format.usd(pts[k].hi))", nil)]
                               },
                               leftCaption: pts.first.map { Format.day($0.date) } ?? "",
                               rightCaption: endCaption(pts, listed: listed),
                               spoken: "Extra money over time, now \(Format.usd(end.mid)), likely between \(Format.usd(end.lo)) and \(Format.usd(end.hi))")
                    .frame(height: 228 * min(scale, 1.2))
                    .padding(.top, 22)
                Spacer(minLength: 16)
            } else if model.isSample {
                Text("The number starts once enough people have been through an offer.")
                    .ov(14).foregroundStyle(Ov.text2).padding(.top, 12)
                Spacer(minLength: 20)
            } else {
                notYet(standing)
            }

            HStack(spacing: 12) {
                PlainLink("See the full report") { if model.isSample { model.go(.report) } else { model.liveScreen = .report } }
                Spacer(minLength: 12)
                // A gym working from files is as fresh as the newest member list it brought in.
                if model.isSample {
                    Text("Updated \(Format.clock(ws.asOf))").ov(13).foregroundStyle(Ov.text3).lineLimit(1)
                } else if let at = model.membersStoredAt {
                    Text("Member list brought in \(Format.when(at, now: .now))").ov(13).foregroundStyle(Ov.text3).lineLimit(1)
                }
            }
            .frame(minHeight: 32 * min(scale, 1.2))
        }
        // A new range slides in, unless the person has asked for less motion: then it simply appears.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: range)
    }

    private func figure(_ end: ImpactPoint) -> some View {
        Text(Format.usd(end.mid)).ov(26).foregroundStyle(Ov.text).lineLimit(1).fixedSize()
            .contentTransition(.numericText(value: end.mid))
    }

    /// What the number is counted from: "since Sep 16, all from Intro offers".
    private func counted(_ listed: Bool) -> String {
        let from = name.map { ", all from \($0)" } ?? ""
        if listed { return "so far\(from)" }
        switch range {
        case .launch: return (all.first.map { "since \(Format.day($0.date))" } ?? "so far") + from
        case .days(let n): return "in the last \(n) days\(from)"
        case .from(let d): return "since \(Format.day(d))\(from)"
        }
    }

    /// Under the far end of the line: the day it stands at, and who is not in it yet.
    private func endCaption(_ pts: [ImpactPoint], listed: Bool) -> String {
        guard let last = pts.last else { return "" }
        let day = Format.day(last.date)
        guard !listed, let prog, let wait = prog.mature, wait > 0,
              let through = ws.clock.calendar.date(byAdding: .day, value: -(wait + 1), to: last.date) else { return day }
        return "\(day) · \(prog.people) who started after \(Format.day(through)) are not counted yet"
    }

    /// A gym's own result before there is a gain to show: what has happened so far, in the place of the number,
    /// and the plain counts behind it along the foot where the chart's dates would be.
    @ViewBuilder private func notYet(_ standing: Standing) -> some View {
        let words = ResultWords(ws: ws, prog: prog, today: model.today)
        Text(words.headline(standing))
            .ov(26).foregroundStyle(Ov.text)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8)
        Text(words.detail(standing).keepAmountsTogether)
            .ov(14).foregroundStyle(Ov.text2).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 560 * min(scale, 1.25), alignment: .leading)
            .padding(.top, 6)
        if let line = words.progress(standing) {
            Spacer(minLength: 24)
            ProgressLine(share: line.share, from: line.from, to: line.to, at: line.at)
            Spacer(minLength: 20)
        } else {
            Spacer(minLength: 24)
        }
        let facts = words.facts(standing)
        if !facts.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(facts.enumerated()), id: \.offset) { i, f in
                    if i > 0 { Rectangle().fill(Ov.hair).frame(width: 1, height: 30 * min(scale, 1.2)).padding(.horizontal, 20) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(f.label).ov(13).foregroundStyle(Ov.text3).lineLimit(1)
                        Text(f.value).ov(14, .medium).foregroundStyle(Ov.text).lineLimit(1)
                    }
                    .fixedSize()
                    .accessibilityElement(children: .combine)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { PlainRule() }
            .overlay(alignment: .bottom) { PlainRule() }
            .padding(.bottom, 12)
        }
    }
}

// MARK: Today's offers

/// A line of the list: where some of the day's decisions went.
private struct FlowRow: Identifiable, Equatable {
    let id: String
    let title: String
    let count: Int
    static func == (a: FlowRow, b: FlowRow) -> Bool { a.id == b.id && a.count == b.count }
}

private extension Workspace {
    /// The day the data stands at.
    var decisionToday: Date { clock.calendar.startOfDay(for: asOf) }
    /// The first day any program made a decision.
    var decisionFirst: Date {
        let cal = clock.calendar
        let starts = snapshot.programs.compactMap { $0.daily?.first.map { cal.startOfDay(for: clock.at($0.d)) } }
        return min(starts.min() ?? decisionToday, decisionToday)
    }
}

/// The day of decisions shown, as a small control beside the list's title. It opens a week to step through and a
/// calendar.
private struct DayControl: View {
    @Environment(\.textScale) private var scale
    let ws: Workspace
    @Binding var day: Date?
    @State private var open = false
    @State private var hover = false

    var body: some View {
        let shown = day ?? ws.decisionToday
        Button { open.toggle() } label: {
            HStack(spacing: 5) {
                Glyph("calendar", size: 12 * min(scale, 1.2)).accessibilityHidden(true)
                Text(day == nil ? "Today" : Format.weekdayDay(shown)).ov(13).lineLimit(1).fixedSize()
                Glyph("chevron.down", size: 9 * min(scale, 1.2)).accessibilityHidden(true)
            }
            .foregroundStyle(hover || open ? Ov.text : Ov.text3)
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hover = $0 }
        .help("Choose the day of offer decisions to show")
        .accessibilityLabel("Decisions on \(Format.weekdayLong(shown))")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            DayPopover(ws: ws, day: $day) { open = false }
        }
    }
}

private struct DayPopover: View {
    let ws: Workspace
    @Binding var day: Date?
    let close: () -> Void
    /// The last day of the week the strip shows.
    @State private var anchor: Date?

    private var cal: Calendar { ws.clock.calendar }
    private var today: Date { ws.decisionToday }
    private var first: Date { ws.decisionFirst }
    private var shown: Date { day ?? today }
    private var weekEnd: Date { anchor ?? min(today, cal.date(byAdding: .day, value: 3, to: shown) ?? shown) }

    private func setDay(_ d: Date) {
        let d = min(max(cal.startOfDay(for: d), first), today)
        day = cal.isDate(d, inSameDayAs: today) ? nil : d
        if d > weekEnd || d <= (cal.date(byAdding: .day, value: -7, to: weekEnd) ?? d) {
            anchor = min(today, cal.date(byAdding: .day, value: 3, to: d) ?? d)
        }
    }

    private func moveWeek(_ by: Int) {
        let end = min(today, cal.date(byAdding: .day, value: 7 * by, to: weekEnd) ?? weekEnd)
        let lowest = cal.date(byAdding: .day, value: 6, to: first) ?? first
        let newEnd = max(end, min(lowest, today))
        setDay(cal.date(byAdding: .day, value: 7 * by, to: shown) ?? shown)
        anchor = newEnd
    }

    var body: some View {
        let days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: weekEnd) }
        let isToday = cal.isDate(shown, inSameDayAs: today)
        VStack(alignment: .leading, spacing: 12) {
            Text("Show the offer decisions on").ov(13).foregroundStyle(Ov.text2)
            HStack(spacing: 4) {
                StripArrow(symbol: "chevron.left", label: "Earlier week", enabled: (days.first ?? first) > first) { moveWeek(-1) }
                ForEach(days, id: \.self) { d in
                    DayCell(date: d, calendar: cal, on: cal.isDate(d, inSameDayAs: shown), isToday: cal.isDate(d, inSameDayAs: today),
                            enabled: d >= first && d <= today) { setDay(d) }
                }
                StripArrow(symbol: "chevron.right", label: "Later week", enabled: weekEnd < today) { moveWeek(1) }
            }
            .padding(5)
            .frame(height: 58)
            .ovBox()
            DatePicker("", selection: Binding(get: { shown }, set: { setDay($0) }), in: first...today, displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden()
                .frame(maxWidth: .infinity)
            HStack {
                Button("Back to Today") { setDay(today) }.disabled(isToday)
                Spacer()
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 420)
    }
}

/// A counted list with a bar of its parts above it: the plain shape of "who stands where", used for today's offers
/// and for a gym's own come-back lists.
private struct CountedList: View {
    @Environment(\.textScale) private var scale
    let rows: [FlowRow]
    let color: (FlowRow) -> Color
    let help: (FlowRow) -> String
    let open: (FlowRow) -> Void
    @State private var hover: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PlainSegmentBar(parts: rows.map { ($0.count, color($0)) })
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                    Button { open(r) } label: {
                        HStack(spacing: 10) {
                            PlainKey(color: color(r))
                            Text(r.title).ov(14).foregroundStyle(hover == r.id ? Ov.text : Ov.text2).lineLimit(1)
                            Spacer(minLength: 12)
                            Text("\(r.count)").ov(14).monospacedDigit().foregroundStyle(Ov.text)
                                .contentTransition(.numericText(value: Double(r.count)))
                        }
                        .frame(minHeight: 46 * min(scale, 1.2), maxHeight: .infinity)
                        .overlay(alignment: .top) { if i > 0 { PlainRule() } }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hover = $0 ? r.id : (hover == r.id ? nil : hover) }
                    .help(help(r))
                    .accessibilityLabel("\(r.title), \(r.count)")
                }
            }
            .padding(.top, 8)
            .frame(maxHeight: .infinity)
        }
    }
}

private struct OffersBlock: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    @Binding var day: Date?

    private var cal: Calendar { ws.clock.calendar }
    private var today: Date { ws.decisionToday }
    private var shown: Date { day ?? today }

    /// Today: where the offers stand now, the ones waiting for a person first. An earlier day: who Ignitris decided
    /// for in each program, and the people kept on the usual offer at random, so there is something to measure against.
    private func rows(_ d: Date) -> [FlowRow] {
        if cal.isDate(d, inSameDayAs: today) {
            let a = ws.actionRows
            func c(_ s: ActionStatus) -> Int { a.filter { $0.status == s }.count }
            return [FlowRow(id: "approval", title: "Waiting for your OK", count: c(.approval)),
                    FlowRow(id: "scheduled", title: "Scheduled to send", count: c(.scheduled)),
                    FlowRow(id: "delivered", title: "Sent", count: c(.delivered)),
                    FlowRow(id: "call", title: "On the call list", count: c(.call))]
        }
        var out: [FlowRow] = [], kept = 0
        for prog in ws.snapshot.programs {
            guard let t = prog.daily?.first(where: { cal.isDate(ws.clock.at($0.d), inSameDayAs: d) }) else { continue }
            out.append(FlowRow(id: prog.id, title: prog.name, count: Int(t.n.first ?? 0)))
            kept += Int(t.n.dropFirst().first ?? 0)
        }
        out.append(FlowRow(id: "kept", title: "Kept on your usual offer, to compare", count: kept))
        return out
    }

    var body: some View {
        let isToday = cal.isDate(shown, inSameDayAs: today)
        let list = rows(shown)
        let total = list.reduce(0) { $0 + $1.count }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(isToday ? "Today’s offers" : "Offers on \(Format.weekdayDay(shown))").ov(14, .semibold).foregroundStyle(Ov.text)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                DayControl(ws: ws, day: $day)
            }
            .frame(minHeight: 24 * min(scale, 1.2))

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(total)").ov(26).foregroundStyle(Ov.text)
                    .contentTransition(.numericText(value: Double(total)))
                Text(isToday ? (total == 1 ? "person gets an offer today" : "people get an offer today") : "people Ignitris looked at that day")
                    .ov(13).foregroundStyle(Ov.text3).lineLimit(1)
            }
            .padding(.top, 8)

            CountedList(rows: list, color: { Self.color($0.id, list) },
                        help: { isToday ? "Open \($0.title.lowerFirst) in Approvals" : "Open Programs" },
                        open: { open($0, isToday: isToday) })
                .padding(.top, 22)

            Spacer(minLength: 16)
            HStack(spacing: 14) {
                let waiting = list.first { $0.id == "approval" }?.count ?? 0
                if isToday && waiting > 0 {
                    Button("Review \(waiting) \(waiting == 1 ? "Offer" : "Offers")") { model.go(.approvals, approvals: .approval) }
                        .buttonStyle(OvButtonStyle(primary: true))
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(isToday ? "Open Approvals" : "Open Programs") { model.go(isToday ? .approvals : .programs) }
                        .buttonStyle(OvButtonStyle(primary: false))
                }
                Text("\(isToday ? "Next send" : "Sent at") \(Format.sendTime)").ov(13).foregroundStyle(Ov.text3).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 32 * min(scale, 1.2))
        }
    }

    /// Each line keeps one colour: amber for what waits for a person, blue for what is set to go, green for what
    /// has gone, violet for the phone.
    static func color(_ id: String, _ list: [FlowRow]) -> Color {
        switch id {
        case "approval": Ov.waiting
        case "scheduled": Ov.scheduled
        case "delivered": Ov.sent
        case "call": Ov.calls
        case "kept": Ov.kept
        default: [Ov.scheduled, Ov.sent, Ov.calls, Ov.waiting][(list.firstIndex { $0.id == id } ?? 0) % 4]
        }
    }

    private func open(_ r: FlowRow, isToday: Bool) {
        guard isToday, let s = ActionStatus(rawValue: r.id) else {
            model.go(.programs, program: ws.programs[r.id] == nil ? nil : r.id)
            return
        }
        model.go(.approvals, approvals: s)
    }
}

// MARK: Lists

/// For a gym working from its own member lists, in the place of the day's offers: everyone on a come-back list and
/// where they stand, and what happens next.
private struct ListsBlock: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    var job: ListJob = .winback

    private var lists: ListsSummary { ws.programs[job.programID]?.lists ?? ListsSummary() }
    private var drifting: Bool { job == .drifting }
    private var screen: LiveScreen { drifting ? .drifting : .winbacks }
    private var open: String { drifting ? "Open Drifting members" : "Open Win-backs" }

    /// Everyone on a list, in the order things happen to them.
    private func rows(_ l: ListsSummary) -> [FlowRow] {
        var out: [FlowRow] = []
        if let c = l.toCheck {
            let yes = min(ws.pendingApprovals(in: job.programID), c.people - c.kept)
            if yes > 0 { out.append(FlowRow(id: "approval", title: "Waiting for your OK", count: yes)) }
            let rest = c.people - c.kept - yes
            if rest > 0 { out.append(FlowRow(id: "scheduled", title: "Ready to hand over", count: rest)) }
        }
        if l.asked > 0 { out.append(FlowRow(id: "delivered", title: "With the front desk", count: l.asked)) }
        if l.back > 0 || l.settled > 0 { out.append(FlowRow(id: "back", title: drifting ? "Stayed" : "Back as members", count: l.back)) }
        if l.notBack > 0 { out.append(FlowRow(id: "lost", title: drifting ? "Have left" : "Not back", count: l.notBack)) }
        if l.kept > 0 { out.append(FlowRow(id: "kept", title: "Kept for comparison", count: l.kept)) }
        return out
    }

    var body: some View {
        let l = lists
        let list = rows(l)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(drifting ? "Drifting lists" : "Come-back lists").ov(14, .semibold).foregroundStyle(Ov.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if l.made > 0 { Text(Format.plural(l.made, "list", "lists")).ov(13).foregroundStyle(Ov.text3) }
            }
            .frame(minHeight: 24 * min(scale, 1.2))

            if list.isEmpty {
                none(l)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(l.people)").ov(26).foregroundStyle(Ov.text)
                        .contentTransition(.numericText(value: Double(l.people)))
                    Text(l.made == 1 ? "people on your list" : "people on your lists").ov(13).foregroundStyle(Ov.text3).lineLimit(1)
                }
                .padding(.top, 8)
                CountedList(rows: list, color: { Self.color($0.id) }, help: { _ in open }, open: { _ in model.liveScreen = screen })
                    .padding(.top, 22)
            }

            Spacer(minLength: 16)
            let next = next(l)
            PlainRule()
            HStack(spacing: 8) {
                Text(next.label).ov(13).foregroundStyle(Ov.text3).lineLimit(1)
                Spacer(minLength: 8)
                Text(next.value).ov(14).foregroundStyle(Ov.text).lineLimit(1)
            }
            .frame(minHeight: 42 * min(scale, 1.2))
            .accessibilityElement(children: .combine)
            HStack(spacing: 14) {
                Button(next.button) { model.liveScreen = screen }
                    .buttonStyle(OvButtonStyle(primary: next.primary))
                Spacer(minLength: 0)
            }
            .frame(minHeight: 32 * min(scale, 1.2))
        }
    }

    /// Before the first list: who could go on one.
    @ViewBuilder private func none(_ l: ListsSummary) -> some View {
        if l.canAsk > 0 {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(l.canAsk)").ov(26).foregroundStyle(Ov.text)
                Text(drifting ? (l.canAsk == 1 ? "member has stopped coming in" : "members have stopped coming in")
                              : l.canAsk == 1 ? "person can be asked back" : "people can be asked back").ov(13).foregroundStyle(Ov.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 8)
        } else {
            Text("No lists yet").ov(26).foregroundStyle(Ov.text).padding(.top, 8)
        }
        Text(drifting ? driftingNote(l) : model.winbackProgram == nil
             ? "Win-backs are not switched on yet. Once they are, Ignitris makes a list of former members to ask back from your member list."
             : l.canAsk > 0 ? "A list picks who to ask, keeps some on your usual offer so the gain can be measured, and chooses an offer for everyone else."
                            : "Nobody in your newest member list can be asked back today. People can be asked from 30 days after they leave.")
            .ov(14).foregroundStyle(Ov.text2).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
    }

    private func driftingNote(_ l: ListsSummary) -> String {
        model.program(.drifting) == nil
            ? "Drifting members are not switched on yet. Once they are, Ignitris lists members who have stopped coming in from your member list."
            : l.canAsk > 0 ? "A list picks who to reach, keeps some on your usual offer so the gain can be measured, and chooses what to offer everyone else."
                           : "Nobody in your newest member list has stopped coming in. Members are listed after a month without a visit, or two weeks when new."
    }

    private struct Next {
        let label: String, value: String, button: String, primary: Bool
    }

    /// The one thing that happens next, and the button that leads to it.
    private func next(_ l: ListsSummary) -> Next {
        if let c = l.toCheck {
            let yes = min(ws.pendingApprovals(in: job.programID), c.people - c.kept)
            return Next(label: "Next step", value: "Check list \(c.round)",
                        button: yes > 0 ? "Review \(Format.plural(yes, "Offer", "Offers"))" : open, primary: true)
        }
        if let w = l.waiting {
            let ready = w.settles <= model.today
            return Next(label: ready ? "Ready to count" : "Result can be counted from",
                        value: ready ? "Bring in a newer member list" : WinbackWords.day(w.settles), button: open, primary: false)
        }
        if model.program(job) == nil {
            return Next(label: "Next step", value: drifting ? "Switch on drifting members" : "Switch on win-backs", button: open, primary: true)
        }
        if l.made == 0, l.canAsk > 0 {
            return Next(label: "Next step", value: "Make your first list", button: "Make a list", primary: true)
        }
        return Next(label: drifting ? "Stopped coming in now" : "Can be asked back now", value: Format.plural(l.canAsk, "person", "people"),
                    button: l.canAsk > 0 ? "Make a list" : open, primary: false)
    }

    /// One colour for each place a person can stand: amber waits for a person, as on every screen, and green is
    /// back as a member.
    static func color(_ id: String) -> Color {
        switch id {
        case "approval": Ov.waiting
        case "scheduled": Ov.scheduled
        case "delivered": Ov.calls
        case "back": Ov.sent
        case "kept": Ov.kept
        default: Color(dark: 0x454A54, light: 0xD5DAE2)
        }
    }
}

/// The words for a gym's own result while there is no gain to show yet: what has happened, and what comes next.
@MainActor struct ResultWords {
    let ws: Workspace
    let prog: Program?
    /// Today, as "YYYY-MM-DD".
    let today: String

    private var lists: ListsSummary { prog?.lists ?? ListsSummary() }
    private var drifting: Bool { prog?.id == Drifting.programID }
    /// Days a list is with the front desk before its result can be counted.
    private var days: Int { (prog.flatMap { ListJob(program: $0.id) } ?? .winback).rules.window }
    private var counts: String { drifting ? "counts who stayed" : "counts who came back" }

    func headline(_ s: Standing) -> String {
        switch s {
        case .none: "No results yet"
        case .waiting:
            if let w = lists.waiting { w.settles <= today ? "Ready to count" : "First result from \(WinbackWords.day(w.settles))" } else { "No results yet" }
        case .early: "Too early to say"
        case .open: "Not proven yet"
        case .proven: "Proven"
        }
    }

    func detail(_ s: Standing) -> String {
        let l = lists
        switch s {
        case .none:
            if prog == nil { return "Results show here once win-backs are on and your first list has been with the front desk for 30 days." }
            let shows = drifting ? "who stayed" : "who came back"
            if let c = l.toCheck { return "List \(c.round) is ready to check. Results start \(days) days after it goes to the front desk, when a newer member list shows \(shows)." }
            return "Results start \(days) days after your first list goes to the front desk, when a newer member list shows \(shows)."
        case .waiting:
            guard let w = l.waiting else { return "" }
            let out = "\(l.out == 1 ? "Your list" : "List \(w.round)") went to the front desk on \(WinbackWords.day(w.sent))."
            let soFar = w.backSoFar.map {
                drifting ? " \(Format.plural(w.people - $0, "person has", "people have")) left so far." : " \(Format.plural($0, "person is", "people are")) a member again so far."
            } ?? ""
            return w.settles <= today
                ? "\(out) It has had its \(days) days: bring in a member list exported today and Ignitris \(counts).\(soFar)"
                : "\(out) Bring in a member list exported on or after \(WinbackWords.day(w.settles)) and Ignitris \(counts).\(soFar)"
        case .early:
            guard let e = prog.flatMap({ ws.estimate($0) }) else { return "" }
            let need = prog.flatMap { ws.peopleNeeded($0) }.map { " At this rate it takes about \(Format.int(Double($0))) people on your lists." } ?? " It builds up with every list."
            let are = drifting ? (e.ignitris.successes == 1 ? "is still a member" : "are still members")
                               : (e.ignitris.successes == 1 ? "is a member again" : "are members again")
            return "\(Self.of(e.ignitris)) Ignitris chose an offer for \(are), and \(Self.of(e.control)) kept on your usual offer. That is too few people to tell a real gain from chance, so nothing is owed.\(need)"
        case .open:
            return "The likely range still includes zero, so nothing is owed."
        case .proven:
            return ""
        }
    }

    /// "8 of the 45 people", "1 of the 11 people".
    static func of(_ g: GroupStats) -> String { "\(Format.int(g.successes)) of the \(Format.plural(Int(g.n), "person", "people"))" }

    /// The plain counts behind the words, for the foot of a card.
    func facts(_ s: Standing) -> [(label: String, value: String)] {
        let l = lists
        switch s {
        case .none:
            // Nothing to count yet, so the foot of the card says how a result comes about.
            return [(label: "First", value: "Make a list"),
                    (label: "Then", value: "Hand it to the front desk"),
                    (label: "\(days) days later", value: drifting ? "Count who stayed" : "Count who came back")]
        case .waiting:
            return [(label: drifting ? "Reached" : "Asked back", value: Format.plural(l.asked + l.back + (drifting ? l.notBack : 0), "person", "people")),
                    (label: "Kept for comparison", value: Format.plural(l.kept, "person", "people"))]
        case .early, .open, .proven:
            guard let e = prog.flatMap({ ws.estimate($0) }) else { return [] }
            let word = drifting ? "Stayed" : "Back"
            return [("\(word), with an offer from Ignitris", "\(Format.int(e.ignitris.successes)) of \(Format.int(e.ignitris.n))"),
                    ("\(word), on your usual offer", "\(Format.int(e.control.successes)) of \(Format.int(e.control.n))")]
                + (l.lastCounted.map { [("Counted", WinbackWords.day($0))] } ?? [])
        }
    }

    /// How far along the wait is, where there is something to measure it by: the 30 days before a list can be
    /// counted, or the people needed before a gain can be told from chance.
    func progress(_ s: Standing) -> (share: Double, from: String?, to: String, at: String)? {
        let l = lists
        switch s {
        case .waiting:
            guard let w = l.waiting, let total = DayNumber.between(w.sent, w.settles), total > 0,
                  let gone = DayNumber.between(w.sent, today) else { return nil }
            let day = min(max(gone, 0), total)
            return (Double(day) / Double(total), "Handed over \(WinbackWords.day(w.sent))", "Can be counted \(WinbackWords.day(w.settles))",
                    day >= total ? "Ready today" : day == 0 ? "Today" : "Day \(day) of \(total)")
        case .early:
            guard let prog, let need = ws.peopleNeeded(prog), let e = ws.estimate(prog) else { return nil }
            let have = Int(e.nt + e.nc)
            return (Double(have) / Double(max(need, 1)), nil, "About \(Format.int(Double(need))) needed", "\(Format.int(Double(have))) counted so far")
        default:
            return nil
        }
    }
}

/// How far along something is, as one plain line: solid as far as it has come, dotted for the rest, with a word
/// over where it stands and a word under each end.
private struct ProgressLine: View {
    @Environment(\.textScale) private var scale
    let share: Double
    var from: String?
    let to: String
    let at: String

    var body: some View {
        let s = min(scale, 1.2)
        let t = CGFloat(min(max(share, 0), 1))
        GeometryReader { geo in
            let w = geo.size.width, y = 30 * s
            let x0: CGFloat = 4, x1 = w - 4, px = x0 + (x1 - x0) * t
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    var rest = Path(); rest.move(to: CGPoint(x: px, y: y)); rest.addLine(to: CGPoint(x: x1, y: y))
                    ctx.stroke(rest, with: .color(Ov.strong), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1.5, 5]))
                    var done = Path(); done.move(to: CGPoint(x: x0, y: y)); done.addLine(to: CGPoint(x: px, y: y))
                    ctx.stroke(done, with: .color(Ov.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    // The far end: an open ring, still to be reached.
                    let ring = Path(ellipseIn: CGRect(x: x1 - 4, y: y - 4, width: 8, height: 8))
                    ctx.fill(ring, with: .color(Ov.page))
                    ctx.stroke(ring, with: .color(Ov.text3), lineWidth: 1.2)
                    ctx.fill(Path(ellipseIn: CGRect(x: px - 4, y: y - 4, width: 8, height: 8)), with: .color(Ov.accent))
                }
                Text(at).ov(13, .medium).foregroundStyle(Ov.text).lineLimit(1).fixedSize()
                    .alignmentGuide(.leading) { d in -min(max(0, px - d.width / 2), w - d.width) }
                HStack(spacing: 12) {
                    if let from { Text(from).lineLimit(1) }
                    Spacer(minLength: 0)
                    Text(to).lineLimit(1)
                }
                .ov(13).foregroundStyle(Ov.text3)
                .frame(width: w)
                .alignmentGuide(.top) { _ in -(y + 14 * s) }
            }
        }
        .frame(height: 64 * s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([from, "\(at).", to].compactMap { $0 }.joined(separator: ", "))
    }
}

private struct DayCell: View {
    @Environment(\.textScale) private var scale
    let date: Date
    let calendar: Calendar
    let on: Bool
    let isToday: Bool
    let enabled: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(Format.weekdayShort(date)).ov(11).foregroundStyle(Ov.text3)
                Text("\(calendar.component(.day, from: date))").ov(15, on ? .medium : .regular).foregroundStyle(on ? Ov.text : Ov.text2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(on ? Ov.page : Color.fg.opacity(hover && enabled ? 0.06 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(on ? Ov.strong : .clear))
            .overlay(alignment: .bottom) {
                if isToday { Circle().fill(Ov.accent).frame(width: 4, height: 4).padding(.bottom, 4) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.28)
        .onHover { hover = $0 }
        .accessibilityLabel(Format.weekdayLong(date) + (isToday ? ", today" : ""))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct StripArrow: View {
    let symbol: String
    let label: String
    let enabled: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Glyph(symbol, size: 13)
                .foregroundStyle(hover && enabled ? Ov.text : Ov.text3)
                .frame(minWidth: 34, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.fg.opacity(hover && enabled ? 0.07 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .onHover { hover = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Buttons in the plain look. The one that matters is the logo's blue with white words; every other is the page's
/// own colour with a plain edge. Words only: no arrow after them.
struct OvButtonStyle: ButtonStyle {
    var primary: Bool
    func makeBody(configuration: Configuration) -> some View { OvButton(primary: primary, configuration: configuration) }
}

private struct OvButton: View {
    let primary: Bool
    let configuration: ButtonStyleConfiguration
    @Environment(\.textScale) private var scale
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        configuration.label
            .labelStyle(.titleOnly)
            .ov(13, .medium)
            .lineLimit(1)
            .foregroundStyle(primary ? Color.white : Ov.text)
            .padding(.horizontal, 12)
            .frame(height: 32 * min(scale, 1.2))
            .background {
                if primary { shape.fill(hover || configuration.isPressed ? Ov.blueHover : Ov.blue) }
                else { shape.fill(hover || configuration.isPressed ? Ov.controlHover : Ov.control) }
            }
            .overlay { if !primary { shape.strokeBorder(hover ? Ov.controlEdgeHover : Ov.controlEdge) } }
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Rectangle())
            // Held down, the button gives a little, to 96%, as every button does (see ConsoleButton).
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: configuration.isPressed)
            .onHover { hover = $0 && enabled }
            .fixedSize()
    }
}

// MARK: Programs

/// The programs side by side, each in a few plain lines: what it is, who it is for, the one figure it stands on
/// and a sentence saying where that figure comes from. No table, no small charts: a program's own page has those.
private struct ProgramsBlock: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    var columns = 3
    var gap: CGFloat = 64

    var body: some View {
        // A gym's own running program first: the others wait for a direct connection.
        let all = ws.snapshot.programs
        let progs = model.isSample ? all : all.filter { $0.proofs != nil } + all.filter { $0.proofs == nil }
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Programs").ov(18, .semibold).foregroundStyle(Ov.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                PlainLink(model.isSample ? "View all programs" : "Open Win-backs") {
                    if model.isSample { model.go(.programs) } else { model.liveScreen = .winbacks }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .topLeading), count: max(1, min(columns, progs.count))),
                      alignment: .leading, spacing: 32) {
                ForEach(progs) { prog in ProgramColumn(ws: ws, prog: prog) }
            }
        }
    }
}

private struct ProgramColumn: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let prog: Program

    var body: some View {
        let live = !model.isSample
        let stage = ws.stage(prog)
        // A program read list by list has a gain to show only once enough people are behind it. Until then the
        // column says where it stands, and no figure. A gym's own column never shows a projected figure.
        let listed = prog.proofs != nil
        let standing = ws.standing(prog)
        let e = listed && !standing.hasResult ? nil : ws.estimate(prog)
        let proven = e?.isClear == true
        let badge: (String, BadgeTone) = live
            ? (Self.word(standing, started: stage != .draft), standing == .proven ? .good : stage == .draft ? .quiet : .info)
            : (stage.label, BadgeTone.stage(stage))
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(prog.name).ov(14, .semibold).foregroundStyle(Ov.text).lineLimit(1)
                PlainBadge(badge.0, tone: badge.1)
            }
            Text(prog.who).ov(13).foregroundStyle(Ov.text3).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3)

            Group {
                if let e {
                    // A figure that is not proven yet is written in grey, so it never passes for one that is.
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Format.usdSigned(e.diff, 2)).ov(20).foregroundStyle(proven ? Ov.text : Ov.text3).lineLimit(1).fixedSize()
                        Text(proven ? "per \(prog.person)" : "so far, per \(prog.person)").ov(13).foregroundStyle(Ov.text3).lineLimit(1)
                    }
                } else {
                    Text(live ? Self.waiting(prog, standing) : "Not started").ov(20).foregroundStyle(Ov.text3).lineLimit(1)
                }
            }
            .padding(.top, 10)

            Text(sentence(e, standing: standing, live: live).keepAmountsTogether)
                .ov(14).foregroundStyle(Ov.text2).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)

            // The link and the count on one line, or the count under the link in a narrow column.
            let drifting = prog.id == Drifting.programID
            let link = PlainLink(live ? (listed ? "Open \(prog.name)" : "Open Getting started") : "Open \(prog.name)") {
                if !live { model.go(.programs, program: prog.id) } else { model.liveScreen = !listed ? .start : drifting ? .drifting : .winbacks }
            }
            let count = e.map { Text("\(Format.int($0.nt + $0.nc)) \(prog.people) counted").ov(13).foregroundStyle(Ov.text3).lineLimit(1).fixedSize() }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    link.fixedSize()
                    Spacer(minLength: 8)
                    count
                }
                VStack(alignment: .leading, spacing: 4) {
                    link
                    count
                }
            }
            .padding(.top, 14)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
    }

    /// One sentence on where the figure comes from, or on what happens next when there is none.
    private func sentence(_ e: Estimate?, standing: Standing, live: Bool) -> String {
        guard let e else {
            if live {
                guard prog.proofs != nil else { return "This program needs daily data from your gym’s system, so it can’t run from member lists yet." }
                let job = ListJob(program: prog.id) ?? .winback
                switch standing {
                case .none: return "No list has gone to the front desk yet. Results start \(job.rules.window) days after the first one does."
                case .waiting: return "A list is with the front desk. Who \(job == .drifting ? "stayed" : "came back") is counted \(job.rules.window) days after it was handed over."
                case .early: return "Too few people so far to tell a real gain from chance. It builds up with every list."
                case .open, .proven: return ""
                }
            }
            let n = Format.int(prog.volume)
            return prog.isPerSend
                ? "If you approve the pilot, the first come-back email goes to \(n) \(prog.people) on \(Format.day(ws.nextSend))."
                : "If you approve the pilot, Ignitris starts choosing offers for about \(n) \(prog.people) in the \(prog.volumeLabel)."
        }
        let a = e.ignitris, b = e.control
        let usual = live ? "your usual offer" : "your usual offer"
        guard e.isClear else {
            return "\(Format.pct(a.rate, 0)) \(prog.successVerb) when Ignitris chose the offer, against \(Format.pct(b.rate, 0)) on \(usual). Too early to call it proven."
        }
        let rate = e.rateGap.withinNoise ? "About as many \(prog.people) \(prog.successVerb) as on \(usual)"
            : a.rate > b.rate ? "More \(prog.people) \(prog.successVerb) than on \(usual), \(Format.pct(a.rate, 0)) against \(Format.pct(b.rate, 0))"
                              : "Fewer \(prog.people) \(prog.successVerb) than on \(usual), \(Format.pct(a.rate, 0)) against \(Format.pct(b.rate, 0))"
        guard b.givenPerSuccess > 0 else { return rate + "." }
        let ratio = a.givenPerSuccess / b.givenPerSuccess
        let given = ratio < 0.95 ? "you gave away \(Format.pct(1 - ratio, 0)) less to get them"
            : ratio > 1.05 ? "you gave away \(Format.pct(ratio - 1, 0)) more to get them" : "you gave away about the same to get them"
        return "\(rate), and \(given)."
    }

    /// Where a gym's own program stands, in a word or two.
    static func word(_ s: Standing, started: Bool) -> String {
        switch s {
        case .none: started ? "Running" : "Not started"
        case .waiting, .early, .open: "Running"
        case .proven: "Proven"
        }
    }

    /// In the place of the figure, while a gym's own program has none.
    static func waiting(_ prog: Program, _ s: Standing) -> String {
        guard prog.proofs != nil else { return "Needs daily data" }
        switch s {
        case .none: return "No list out yet"
        case .waiting: return "Waiting for a result"
        case .early: return "Too early to say"
        case .open, .proven: return "No result yet"
        }
    }
}

/// The number of locations under the page title. For the sample it opens the map of them.
private struct LocationsLink: View {
    let ws: Workspace
    let label: String
    let map: Bool
    @State private var open = false
    @State private var hover = false
    var body: some View {
        Button { if map { open = true } } label: {
            Text(label).foregroundStyle(hover && map ? Ov.text : Ov.text3)
                .underline(hover && map, color: Ov.text3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Without a map it is plain words: not a dimmed button.
        .allowsHitTesting(map)
        .onHover { hover = $0 }
        .help(map ? "See them on a map" : "")
        .sheet(isPresented: $open) {
            let waiting = Dictionary(grouping: ws.snapshot.people.filter { $0.approval != nil }, by: \.club)
            LocationsMap(title: "Locations", places: ws.meta.clubs.map { MapPlace(name: $0, n: waiting[$0]?.count ?? 0) }) { open = false }
        }
    }
}
