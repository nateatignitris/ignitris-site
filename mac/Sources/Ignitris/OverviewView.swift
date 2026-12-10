import SwiftUI
import IgnitrisCore

/// The first screen: what the offers have earned so far, where the decisions stand, and the programs. For the
/// sample gym the decisions are a day's flow of offers; for a gym working from its own member lists they are its
/// come-back lists, and the gain is read list by list.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    /// The day of decisions shown. Nil is the day the data stands at.
    @State private var day: Date?

    var body: some View {
        GeometryReader { geo in
            // Side by side when there is room; one above the other in a narrow window or at large text.
            let wide = geo.size.width >= 1040 * min(scale, 1.3)
            let flowWidth = max(470 * min(scale, 1.2), (min(geo.size.width, PageSize.widest) - 56) * 0.385)
            let live = !model.isSample
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if live {
                        heading(withDay: false)
                    } else {
                        ViewThatFits(in: .horizontal) {
                            heading(withDay: true)
                            VStack(alignment: .leading, spacing: 18) {
                                heading(withDay: false)
                                DayControl(ws: ws, day: $day)
                            }
                        }
                    }

                    Group {
                        if wide {
                            HStack(alignment: .top, spacing: 16) {
                                ImpactPanel(ws: ws).frame(maxWidth: .infinity, maxHeight: .infinity)
                                Group {
                                    if live { ListsPanel(ws: ws) } else { FlowPanel(ws: ws, day: $day) }
                                }
                                .frame(width: flowWidth).frame(maxHeight: .infinity)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        } else {
                            VStack(spacing: 16) {
                                ImpactPanel(ws: ws)
                                if live { ListsPanel(ws: ws) } else { FlowPanel(ws: ws, day: $day) }
                            }
                        }
                    }
                    .padding(.top, 18)

                    if !live || !ws.snapshot.programs.isEmpty { ProgramsTable(ws: ws).padding(.top, 24) }

                    HStack(spacing: 8) {
                        if model.isSample {
                            Circle().fill(Ov.text3).frame(width: 5, height: 5)
                            Text("Sample workspace").ov(13).foregroundStyle(Ov.text3)
                        }
                        Spacer(minLength: 12)
                        // A gym working from files is as fresh as the newest member list it brought in.
                        if !live {
                            Text("Data as of \(Format.clock(ws.asOf))").ov(12.5, mono: true).foregroundStyle(Ov.text3)
                        } else if let at = model.membersStoredAt {
                            Text("Member list brought in \(Format.when(at, now: .now))").ov(12.5).foregroundStyle(Ov.text3)
                        }
                    }
                    .padding(.top, 20)
                }
                // The same margins as every other page: 28 either side, 24 above.
                .padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 24)
                .frame(maxWidth: PageSize.widest, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollContentBackground(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// The same three lines as every other page's header: a small line, the title, and what the page covers. With
    /// room, the day control stands at the right of the title, centred on its capitals at every text size, as a
    /// button beside any other page's title is.
    private func heading(withDay: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("At a glance").eyebrow(Theme.muted).padding(.bottom, 2)
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text("Overview").textStyle(.pageTitle).foregroundStyle(Theme.text)
                if withDay {
                    Spacer(minLength: 16)
                    DayControl(ws: ws, day: $day).centredOnTitleRow()
                }
            }
            HStack(spacing: 9) {
                LocationsLink(ws: ws, label: Format.plural(ws.meta.clubs.count, model.vertical.site, model.vertical.sites), map: model.isSample)
                Circle().fill(Ov.text3).frame(width: 3.4, height: 3.4).padding(.horizontal, 4)
                // A gym's own count is the people still with it in its newest member list.
                Text("\(Format.int(Double(model.isSample ? ws.meta.members : model.members?.staying ?? ws.meta.members))) \(model.vertical.customers)")
            }
            .ov(14.5).foregroundStyle(Ov.text2)
        }
    }
}

// MARK: Impact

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

private struct ImpactPanel: View {
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let ws: Workspace
    @State private var range: ImpactRange = .launch
    @State private var choosing = false
    @State private var picked = Date()
    @State private var menuHover = false

    @Environment(AppModel.self) private var model

    private var prog: Program? { ws.lead }
    /// The program's name for the title. A gym's own win-backs are named before they are switched on.
    private var name: String? { (prog ?? (model.isSample ? nil : model.winbackPlan))?.name }

    /// The running estimate from launch, starting at nothing on the first day.
    private var full: [ImpactPoint] {
        guard let prog else { return [] }
        var out = ws.series(prog).map { ImpactPoint(date: $0.date, mid: $0.estimate.total, lo: $0.estimate.lo * $0.estimate.nt, hi: $0.estimate.hi * $0.estimate.nt) }
        if let start = ws.start(prog), let first = out.first, start < first.date {
            out.insert(ImpactPoint(date: start, mid: 0, lo: 0, hi: 0), at: 0)
        }
        return out
    }

    /// The gain over the chosen stretch: the running total less where it stood at the start, with the range around
    /// the difference (the uncertainty at the start is taken out of the uncertainty at each day after it).
    private func points(_ all: [ImpactPoint]) -> [ImpactPoint] {
        guard let last = all.last else { return [] }
        let cal = ws.clock.calendar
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

    var body: some View {
        let all = full
        let pts = points(all)
        // A program read list by list has a handful of points, one for each counted result: no stretch to choose.
        let listed = prog?.proofs != nil
        let standing = prog.map { ws.standing($0) } ?? .none
        // A gain is only shown once there are enough people behind it for its range to mean anything.
        let end = listed && !standing.hasResult ? nil : pts.last
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(name.map { "\(Self.singular($0)) impact" } ?? "Impact").ov(19, .regular, tracking: -0.3).foregroundStyle(Ov.text)
                Spacer(minLength: 12)
                if !listed, prog != nil { rangeMenu(all) }
                // The drawing sits in the middle of a 30-point button: pulled out by the 9 points of air to its
                // right, so the drawing itself ends on the card's inset, over the end of the chart.
                if let f = ShareFigures.impact(ws) { ShareResultButton(figures: f).padding(.leading, 2).padding(.trailing, -9) }
            }
            .frame(minHeight: 32 * min(scale, 1.2))

            if let end {
                Text((end.mid < 0 ? "\u{2212}$" : "+$") + Format.int(abs(end.mid)))
                    .foregroundStyle(Ov.text)
                    .ov(57.5, .regular, tracking: -2.3)
                    .contentTransition(.numericText(value: end.mid))
                    .padding(.top, 12)
                HStack(spacing: 10) {
                    Text(listed ? "Estimated gain over today’s offer" : "Estimated gain over the existing offer rule").ov(15.5).foregroundStyle(Ov.text2)
                    if listed, let prog {
                        if let since = ws.clearSince(prog) {
                            HStack(spacing: 7) {
                                Circle().fill(Ov.stage(.proven)).frame(width: 6.4, height: 6.4)
                                Text("Proven since \(Format.day(since))").ov(13).foregroundStyle(Ov.text2)
                            }
                            .padding(.leading, 2)
                        } else {
                            Text("Not proven yet").ov(13).foregroundStyle(Ov.text3)
                        }
                    } else if let week = Self.weekChange(pts) {
                        TrendBadge(change: week, label: Format.usdSigned(week))
                        Text("this week").ov(13).foregroundStyle(Ov.text3)
                    }
                }
                .padding(.top, 1)
                ImpactChart(points: pts, calendar: ws.clock.calendar)
                    .frame(height: 184 * min(scale, 1.2))
                    .padding(.top, 18)
                Spacer(minLength: 4)
                HStack(spacing: 10) {
                    SeriesRing(color: ChartInk.color(0))
                    Text("Gain").foregroundStyle(Ov.text2).padding(.trailing, 12)
                    HatchSwatch().frame(width: 15, height: 10)
                    Text("95% range").foregroundStyle(Ov.text2)
                    (Text(Format.usdSigned(end.lo)).font(.ig(13, mono: true)) + Text("  to  ").font(.ig(12.5)).foregroundColor(Ov.text3)
                        + Text(Format.usdSigned(end.hi)).font(.ig(13, mono: true)))
                        .foregroundStyle(Ov.text).padding(.leading, 4)
                }
                .ov(13)
                .frame(height: 40 * min(scale, 1.2))
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(Ov.rule).frame(height: 1) }
            } else if model.isSample {
                Text("The estimate starts once enough people have been through an offer.")
                    .ov(15).foregroundStyle(Ov.text2).padding(.top, 20)
                Spacer(minLength: 20)
            } else {
                notYet(standing)
            }
        }
        .padding(.top, 20).padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            // A faint cool light in the far corner. On white it is a pale blue: the dark one's grey-blue reads as dirt.
            RadialGradient(colors: [Color(dark: 0x496086, light: 0xBFD3F2, opacity: 0.19), .clear], center: UnitPoint(x: 0.85, y: 0.9), startRadius: 0, endRadius: 520)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .ovPanel([Ov.card, Ov.card])
        // A new range slides in, unless the person has asked for less motion: then it simply appears.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: range)
    }

    /// A gym's own result before there is a gain to show: what has happened so far, in the place of the number,
    /// and the plain counts behind it along the foot of the card where the range would be.
    @ViewBuilder private func notYet(_ standing: Standing) -> some View {
        let words = ResultWords(ws: ws, prog: prog, today: model.today)
        Text(words.headline(standing))
            .ov(34, .regular, tracking: -0.9).foregroundStyle(Ov.text)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 16)
        Text(words.detail(standing).keepAmountsTogether)
            .ov(15.5).foregroundStyle(Ov.text2).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 560 * min(scale, 1.25), alignment: .leading)
            .padding(.top, 8)
        if let line = words.progress(standing) {
            Spacer(minLength: 22)
            ProgressLine(share: line.share, from: line.from, to: line.to, at: line.at)
            Spacer(minLength: 18)
        } else {
            Spacer(minLength: 24)
        }
        let facts = words.facts(standing)
        if !facts.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(facts.enumerated()), id: \.offset) { i, f in
                    if i > 0 { Rectangle().fill(Ov.rule).frame(width: 1, height: 30 * min(scale, 1.2)).padding(.horizontal, 20) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.label).ov(13).foregroundStyle(Ov.text3).lineLimit(1)
                        Text(f.value).ov(17, .regular, tracking: -0.15).foregroundStyle(Ov.text).lineLimit(1)
                    }
                    .fixedSize()
                    .accessibilityElement(children: .combine)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(Ov.rule).frame(height: 1) }
        }
    }

    /// How much the gain grew over the last seven days.
    static func weekChange(_ pts: [ImpactPoint]) -> Double? {
        guard pts.count > 8, let end = pts.last else { return nil }
        return end.mid - pts[pts.count - 8].mid
    }

    /// "Intro offers" → "Intro offer", for the panel's title.
    static func singular(_ name: String) -> String {
        name.hasSuffix("s") ? String(name.dropLast()) : name
    }

    private func rangeMenu(_ all: [ImpactPoint]) -> some View {
        Menu {
            ForEach([ImpactRange.days(7), .days(30), .launch], id: \.label) { r in
                Button { range = r } label: {
                    if range == r { Label(r.label, systemImage: "checkmark") } else { Text(r.label) }
                }
            }
            Divider()
            Button("Start From a Date…") {
                if case .from(let d) = range { picked = d } else { picked = all.last.map { ws.clock.calendar.date(byAdding: .day, value: -14, to: $0.date) ?? $0.date } ?? Date() }
                choosing = true
            }
        } label: {
            HStack(spacing: 7) {
                Text(range.label).ov(14).foregroundStyle(menuHover ? Ov.text : Ov.text2)
                Glyph("chevron.down", size: 9 * scale).foregroundStyle(Ov.text3)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 8).frame(height: 32 * min(scale, 1.2))
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.fg.opacity(menuHover ? 0.05 : 0)))
            .padding(.trailing, -8)
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .onHover { menuHover = $0 }
        .help("Choose the stretch of time the gain is counted over")
        .accessibilityLabel("Gain counted over \(range.label)")
        .popover(isPresented: $choosing, arrowEdge: .bottom) {
            if let first = all.first?.date, let last = all.last?.date, first < last {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Count the gain from").font(.ig(13, .medium))
                    DatePicker("", selection: $picked, in: first...(ws.clock.calendar.date(byAdding: .day, value: -1, to: last) ?? last), displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden()
                    HStack {
                        Spacer()
                        Button("Cancel") { choosing = false }
                        Button("Use This Date") { range = .from(picked); choosing = false }.keyboardShortcut(.defaultAction)
                    }
                }
                .padding(16)
            }
        }
    }
}

/// The diagonal hatch of the 95% range, as a key beside its numbers.
private struct HatchSwatch: View {
    var body: some View {
        Canvas { ctx, size in
            let r = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 2)
            ctx.fill(r, with: .color(ChartInk.color(0).opacity(0.14)))
            ctx.clip(to: r)
            var x: CGFloat = -size.height
            while x < size.width {
                var p = Path()
                p.move(to: CGPoint(x: x, y: size.height)); p.addLine(to: CGPoint(x: x + size.height, y: 0))
                ctx.stroke(p, with: .color(ChartInk.color(0).opacity(0.6)), lineWidth: 0.8)
                x += 3.5
            }
        }
        .accessibilityHidden(true)
    }
}

/// The running gain as a white line in its hatched 95% range. Point at it to read any day.
private struct ImpactChart: View {
    @Environment(\.textScale) private var scale
    let points: [ImpactPoint]
    let calendar: Calendar
    @State private var hover: Int?

    private struct Frame {
        let left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat
        let low: Double, high: Double, step: Double
        func x(_ k: Int, _ n: Int) -> CGFloat { left + (right - left) * (n <= 1 ? 0 : CGFloat(k) / CGFloat(n - 1)) }
        func y(_ v: Double) -> CGFloat { bottom - (bottom - top) * CGFloat((v - low) / (high - low)) }
    }

    private func frame(_ size: CGSize) -> Frame {
        let hi = points.map(\.hi).max() ?? 1, lo = min(0, points.map(\.lo).min() ?? 0)
        // The smallest round step that needs no more than four lines.
        var step = Self.nice(max(1, (hi - lo) / 8)), top = 0.0, bot = 0.0
        for _ in 0..<8 {
            top = max(step, (((hi - step * 0.2) / step).rounded(.up)) * step)
            bot = lo < -step * 0.5 ? (lo / step).rounded(.down) * step : 0
            if (top - bot) / step <= 4.01 { break }
            step = Self.nice(step * 1.51)
        }
        return Frame(left: 58 * min(scale, 1.2), right: size.width - 6, top: 12, bottom: size.height - 34 * min(scale, 1.2),
                     low: bot, high: top, step: step)
    }

    private static func nice(_ raw: Double) -> Double {
        let p = pow(10, floor(log10(raw))), f = raw / p
        return (f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10) * p
    }

    private static func tick(_ v: Double) -> String {
        let a = abs(v)
        let t = a >= 1000 ? (a / 1000).formatted(.number.precision(.fractionLength(0...1))) + "k" : Format.int(a)
        return (v < 0 ? "\u{2212}" : "") + "$" + t
    }

    var body: some View {
        GeometryReader { geo in
            let f = frame(geo.size)
            let n = points.count
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in grid(ctx, f) }
                Canvas { ctx, _ in plot(ctx, f) }
                    .drawsIn(key: (points.first?.date.timeIntervalSince1970 ?? 0) + Double(n), duration: 1.05)
                Canvas { ctx, _ in pointer(ctx, f) }
                if let k = hover, k < n {
                    let p = points[k]
                    let px = f.x(k, n), py = f.y(p.mid), wide = geo.size.width
                    ChartReadout(title: Format.weekdayDay(p.date), rows: [
                        ("Gain", Format.usdSigned(p.mid), ChartInk.color(0)),
                        ("Likely", "\(ChartLabel.money(p.lo)) to \(ChartLabel.money(p.hi))", nil),
                    ])
                    .alignmentGuide(.leading) { d in
                        let x = px > wide * 0.62 ? px - d.width - 16 : px + 16
                        return -min(max(0, x), wide - d.width)
                    }
                    .alignmentGuide(.top) { _ in -max(0, min(py - 40, f.bottom - 90)) }
                    .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let at):
                    guard n > 1 else { hover = n == 1 ? 0 : nil; return }
                    let t = (at.x - f.left) / (f.right - f.left)
                    hover = min(n - 1, max(0, Int((t * CGFloat(n - 1)).rounded())))
                case .ended:
                    hover = nil
                }
            }
            .animation(.easeOut(duration: 0.12), value: hover)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(points.last.map { "Gain over time, now \(Format.usdSigned($0.mid)), likely between \(Format.usdSigned($0.lo)) and \(Format.usdSigned($0.hi))" } ?? "Gain over time")
    }

    private func grid(_ ctx: GraphicsContext, _ f: Frame) {
        let n = points.count
        guard n > 0 else { return }
        let mono = Font.ig(11 * scale, mono: true)
        var v = f.low
        while v <= f.high + 1e-6 {
            let y = f.y(v)
            ctx.dottedLine(from: CGPoint(x: f.left, y: y), to: CGPoint(x: f.right, y: y), strong: abs(v) < 1e-9)
            ctx.draw(Text(Self.tick(v)).font(mono).foregroundStyle(ChartInk.axis), at: CGPoint(x: f.left - 14, y: y), anchor: .trailing)
            v += f.step
        }
        let marks = n < 4 ? [0, n - 1] : [0, (n - 1) / 3, (n - 1) * 2 / 3, n - 1]
        for (j, m) in Set(marks).sorted().enumerated() {
            let anchor: UnitPoint = j == 0 ? .leading : m == n - 1 ? .trailing : .center
            ctx.draw(Text(Format.dayMonth(points[m].date)).font(mono).foregroundStyle(ChartInk.axis),
                     at: CGPoint(x: f.x(m, n), y: f.bottom + 22 * min(scale, 1.2)), anchor: anchor)
        }
    }

    private func plot(_ ctx: GraphicsContext, _ f: Frame) {
        let n = points.count
        guard n > 0 else { return }
        let ink = ChartInk.color(0)
        let hiPts = (0..<n).map { CGPoint(x: f.x($0, n), y: f.y(points[$0].hi)) }
        let loPts = (0..<n).map { CGPoint(x: f.x($0, n), y: f.y(points[$0].lo)) }
        let midPts = (0..<n).map { CGPoint(x: f.x($0, n), y: f.y(points[$0].mid)) }

        // The likely range: a band between the high and low lines, hatched faintly so it reads as "could be".
        var bandShape = Path()
        bandShape.addPath(Curve.smooth(hiPts))
        for p in loPts.reversed() { bandShape.addLine(to: p) }
        bandShape.closeSubpath()
        ctx.fill(bandShape, with: .color(ink.opacity(0.06)))
        ctx.drawLayer { layer in
            layer.clip(to: bandShape)
            let h = f.bottom - f.top + 40
            var x = f.left - h
            while x < f.right {
                var p = Path(); p.move(to: CGPoint(x: x, y: f.bottom + 20)); p.addLine(to: CGPoint(x: x + h, y: f.top - 20))
                layer.stroke(p, with: .color(ink.opacity(0.16)), lineWidth: 0.7)
                x += 6
            }
        }
        ctx.stroke(Curve.smooth(hiPts), with: .color(ink.opacity(0.28)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
        ctx.stroke(Curve.smooth(loPts), with: .color(ink.opacity(0.28)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

        // The gain itself: a smooth line with a soft glow of colour falling to zero.
        let line = Curve.smooth(midPts)
        let zero = min(f.bottom, max(f.top, f.y(0)))
        ctx.softFill(Curve.area(line, midPts, floor: zero), color: ink, top: f.top, bottom: zero, strength: 0.26)
        ctx.stroke(line, with: .color(ink.opacity(0.35)), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        ctx.stroke(line, with: .color(Color(hex: 0xBFDCFF)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        if hover == nil, let end = midPts.last { ctx.marker(at: end, color: ink, radius: 4.6) }
    }

    private func pointer(_ ctx: GraphicsContext, _ f: Frame) {
        let n = points.count
        guard let k = hover, k < n else { return }
        let px = f.x(k, n), py = f.y(points[k].mid)
        var c = Path(); c.move(to: CGPoint(x: px, y: f.top)); c.addLine(to: CGPoint(x: px, y: f.bottom))
        ctx.stroke(c, with: .color(ChartInk.crosshair), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        ctx.marker(at: CGPoint(x: px, y: py), color: ChartInk.color(0), radius: 4.6)
    }
}

// MARK: Decision flow

/// A line of the flow: where some of the day's decisions went.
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

/// The day of decisions shown, in the page's header. It opens a week to step through and a calendar.
private struct DayControl: View {
    @Environment(\.textScale) private var scale
    let ws: Workspace
    @Binding var day: Date?
    @State private var open = false
    @State private var hover = false

    var body: some View {
        let shown = day ?? ws.decisionToday
        Button { open.toggle() } label: {
            HStack(spacing: 11) {
                Glyph("calendar", size: 14.5 * scale).foregroundStyle(Ov.text2)
                    .accessibilityHidden(true)
                Text(Format.weekdayDayYear(shown)).ov(14.5).foregroundStyle(Ov.soft).lineLimit(1).fixedSize()
                Spacer(minLength: 18)
                Glyph("chevron.down", size: 10 * scale).foregroundStyle(Ov.text3)
                    .accessibilityHidden(true)
            }
            .padding(.leading, 14).padding(.trailing, 15)
            .frame(minWidth: 226 * min(scale, 1.2))
            .frame(height: 40 * min(scale, 1.2))
            .ovControl(hover: hover || open)
            .contentShape(Rectangle())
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

private struct FlowPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    @Binding var day: Date?
    @State private var hover: Int?

    private var cal: Calendar { ws.clock.calendar }
    private var today: Date { ws.decisionToday }
    private var shown: Date { day ?? today }

    /// Today: where the decisions stand now. An earlier day: who Ignitris decided for in each program, and the
    /// people kept on the usual offer at random, so there is something to measure against.
    private func rows(_ d: Date) -> (rows: [FlowRow], accent: Int?) {
        if cal.isDate(d, inSameDayAs: today) {
            let a = ws.actionRows
            func c(_ s: ActionStatus) -> Int { a.filter { $0.status == s }.count }
            return ([FlowRow(id: "scheduled", title: "Scheduled", count: c(.scheduled)),
                     FlowRow(id: "approval", title: "For approval", count: c(.approval)),
                     FlowRow(id: "delivered", title: "Delivered", count: c(.delivered)),
                     FlowRow(id: "call", title: "Call list", count: c(.call))], 1)
        }
        var out: [FlowRow] = [], kept = 0
        for prog in ws.snapshot.programs {
            guard let t = prog.daily?.first(where: { cal.isDate(ws.clock.at($0.d), inSameDayAs: d) }) else { continue }
            out.append(FlowRow(id: prog.id, title: prog.name, count: Int(t.n.first ?? 0)))
            kept += Int(t.n.dropFirst().first ?? 0)
        }
        out.append(FlowRow(id: "kept", title: "Kept for comparison", count: kept))
        return (out, nil)
    }

    var body: some View {
        let isToday = cal.isDate(shown, inSameDayAs: today)
        let (list, accent) = rows(shown)
        let total = list.reduce(0) { $0 + $1.count }
        let hot = hover ?? accent
        let s = min(scale, 1.25)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("Decision flow").ov(19, .regular, tracking: -0.3).foregroundStyle(Ov.text)
                Spacer(minLength: 8)
                if isToday {
                    Text("Today").ov(13.5).foregroundStyle(Ov.text2)
                } else {
                    Text(Format.weekdayLong(shown)).ov(13.5).foregroundStyle(Ov.text2).lineLimit(1)
                    ChipButton(title: "Back to today") { day = nil }
                }
            }
            .frame(minHeight: 32 * min(scale, 1.2))

            HStack(alignment: .firstTextBaseline, spacing: 13) {
                Text("\(total)").ov(55, .regular, tracking: -1.9).foregroundStyle(Ov.text)
                    .contentTransition(.numericText(value: Double(total)))
                Text("offer decisions").ov(16).foregroundStyle(Ov.text2).fixedSize()
            }
            .padding(.top, 10)

            HStack(spacing: 0) {
                FlowRibbons(counts: list.map(\.count), colors: list.map { Self.color($0.id, list) }, hot: hover)
                    .frame(minWidth: 80)
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                        Button { open(r, isToday: isToday) } label: {
                            HStack(spacing: 11) {
                                SeriesRing(color: Self.color(r.id, list), size: 9)
                                Text(r.title).ov(14.5).foregroundStyle(i == hot ? Ov.text : Ov.text2).lineLimit(1).fixedSize()
                                Spacer(minLength: 14)
                                Text("\(r.count)").ov(17, .regular, tracking: -0.15).foregroundStyle(i == hot ? Ov.accent : Ov.text)
                                    .contentTransition(.numericText(value: Double(r.count)))
                            }
                            .padding(.leading, 9).padding(.trailing, 2)
                            .frame(maxHeight: .infinity)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.fg.opacity(hover == i ? 0.05 : 0)).padding(.vertical, 3))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hover = $0 ? i : (hover == i ? nil : hover) }
                        .help(isToday ? "Open \(r.title.lowercased()) in Approvals" : "Open Programs")
                    }
                }
                .frame(minWidth: 200 * min(scale, 1.3))
                .fixedSize(horizontal: true, vertical: false)
            }
            .frame(minHeight: 150 * s, maxHeight: .infinity)
            .background { DotField().padding(.horizontal, -8) }
            .padding(.top, 6)
            .animation(.easeOut(duration: 0.18), value: hover)

            Rectangle().fill(Ov.rule).frame(height: 1).padding(.top, 10)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(isToday ? "Next send" : "Sent at").ov(13).foregroundStyle(Ov.text3)
                    HStack(spacing: 8) {
                        Glyph("clock", size: 14 * scale).foregroundStyle(Ov.text2)
                        Text(Format.sendTime).ov(15.5, .regular).foregroundStyle(Ov.text)
                    }
                }
                Spacer(minLength: 8)
                let waiting = list.first { $0.id == "approval" }?.count ?? 0
                if isToday && waiting > 0 {
                    Button { model.go(.approvals, approvals: .approval) } label: {
                        Label("Review \(waiting) \(waiting == 1 ? "offer" : "offers")", systemImage: "arrow.right")
                    }
                    .buttonStyle(OvButtonStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button { model.go(isToday ? .approvals : .programs) } label: {
                        Label(isToday ? "Open Approvals" : "Open Programs", systemImage: "arrow.right")
                    }
                    .buttonStyle(OvButtonStyle(primary: false))
                }
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 18)
        .frame(maxHeight: .infinity, alignment: .top)
        .ovPanel([Ov.card, Ov.card])
    }

    /// Each line of the flow keeps one colour: waiting for approval is the app's blue, as everywhere else.
    static func color(_ id: String, _ list: [FlowRow]) -> Color {
        switch id {
        case "approval": ChartInk.color(0)
        case "scheduled": ChartInk.color(4)
        case "delivered": ChartInk.color(3)
        case "call": ChartInk.color(1)
        case "kept": ChartInk.color(2)
        default: [ChartInk.color(0), ChartInk.color(4), ChartInk.color(3), ChartInk.color(1)][(list.firstIndex { $0.id == id } ?? 0) % 4]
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

/// For a gym working from its own member lists, in the place of the day's flow: everyone on a come-back list and
/// where they stand, and what happens next.
private struct ListsPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    @State private var hover: Int?

    private var lists: ListsSummary { ws.programs[Winback.programID]?.lists ?? ListsSummary() }

    /// Everyone on a list, in the order things happen to them.
    private func rows(_ l: ListsSummary) -> (rows: [FlowRow], accent: Int?) {
        var out: [FlowRow] = []
        if let c = l.toCheck {
            let yes = min(ws.pendingApprovals, c.people - c.kept)
            if yes > 0 { out.append(FlowRow(id: "approval", title: "Waiting for a yes", count: yes)) }
            let rest = c.people - c.kept - yes
            if rest > 0 { out.append(FlowRow(id: "scheduled", title: "Ready to hand over", count: rest)) }
        }
        if l.asked > 0 { out.append(FlowRow(id: "delivered", title: "With the front desk", count: l.asked)) }
        if l.back > 0 || l.settled > 0 { out.append(FlowRow(id: "back", title: "Back as members", count: l.back)) }
        if l.notBack > 0 { out.append(FlowRow(id: "lost", title: "Not back", count: l.notBack)) }
        if l.kept > 0 { out.append(FlowRow(id: "kept", title: "Kept for comparison", count: l.kept)) }
        return (out, out.firstIndex { $0.id == "approval" })
    }

    var body: some View {
        let l = lists
        let (list, accent) = rows(l)
        let hot = hover ?? accent
        let s = min(scale, 1.25)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("Come-back lists").ov(19, .regular, tracking: -0.3).foregroundStyle(Ov.text)
                Spacer(minLength: 8)
                if l.made > 0 { Text(Format.plural(l.made, "list", "lists")).ov(13.5).foregroundStyle(Ov.text2) }
            }
            .frame(minHeight: 32 * min(scale, 1.2))

            if list.isEmpty {
                none(l)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 13) {
                    Text("\(l.people)").ov(55, .regular, tracking: -1.9).foregroundStyle(Ov.text)
                        .contentTransition(.numericText(value: Double(l.people)))
                    Text(l.made == 1 ? "people on your list" : "people on your lists").ov(16).foregroundStyle(Ov.text2).fixedSize()
                }
                .padding(.top, 10)

                HStack(spacing: 0) {
                    FlowRibbons(counts: list.map(\.count), colors: list.map { Self.color($0.id) }, hot: hover)
                        .frame(minWidth: 80)
                    VStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                            Button { model.liveScreen = .winbacks } label: {
                                HStack(spacing: 11) {
                                    SeriesRing(color: Self.color(r.id), size: 9)
                                    Text(r.title).ov(14.5).foregroundStyle(i == hot ? Ov.text : Ov.text2).lineLimit(1).fixedSize()
                                    Spacer(minLength: 14)
                                    Text("\(r.count)").ov(17, .regular, tracking: -0.15).foregroundStyle(i == accent ? Ov.accent : Ov.text)
                                        .contentTransition(.numericText(value: Double(r.count)))
                                }
                                .padding(.leading, 9).padding(.trailing, 2)
                                .frame(maxHeight: .infinity)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.fg.opacity(hover == i ? 0.05 : 0)).padding(.vertical, 3))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { hover = $0 ? i : (hover == i ? nil : hover) }
                            .help("Open Win-backs")
                        }
                    }
                    .frame(minWidth: 200 * min(scale, 1.3))
                    .fixedSize(horizontal: true, vertical: false)
                }
                .frame(minHeight: CGFloat(max(list.count, 3)) * 38 * s, maxHeight: .infinity)
                .background { DotField().padding(.horizontal, -8) }
                .padding(.top, 6)
                .animation(.easeOut(duration: 0.18), value: hover)
            }

            Rectangle().fill(Ov.rule).frame(height: 1).padding(.top, 10)

            let next = next(l)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(next.label).ov(13).foregroundStyle(Ov.text3).lineLimit(1)
                    HStack(spacing: 8) {
                        Glyph(next.icon, size: 14 * scale).foregroundStyle(Ov.text2)
                        Text(next.value).ov(15.5, .regular).foregroundStyle(Ov.text).lineLimit(1)
                    }
                }
                .fixedSize()
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                Button { model.liveScreen = .winbacks } label: {
                    Label(next.button, systemImage: "arrow.right")
                }
                .buttonStyle(OvButtonStyle(primary: next.primary))
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 18)
        .frame(maxHeight: .infinity, alignment: .top)
        .ovPanel([Ov.card, Ov.card])
    }

    /// Before the first list: who could go on one.
    @ViewBuilder private func none(_ l: ListsSummary) -> some View {
        if l.canAsk > 0 {
            HStack(alignment: .firstTextBaseline, spacing: 13) {
                Text("\(l.canAsk)").ov(55, .regular, tracking: -1.9).foregroundStyle(Ov.text)
                Text(l.canAsk == 1 ? "person can be asked back" : "people can be asked back").ov(16).foregroundStyle(Ov.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 10)
        } else {
            Text("No lists yet").ov(34, .regular, tracking: -0.9).foregroundStyle(Ov.text).padding(.top, 16)
        }
        Text(model.winbackProgram == nil
             ? "Win-backs are not switched on yet. Once they are, Ignitris makes a list of former members to ask back from your member list."
             : l.canAsk > 0 ? "A list picks who to ask, keeps some on today’s offer so the gain can be measured, and chooses an offer for everyone else."
                            : "Nobody in your newest member list can be asked back today. People can be asked from 30 days after they leave.")
            .ov(15.5).foregroundStyle(Ov.text2).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8)
        Spacer(minLength: 24)
    }

    private struct Next {
        let label: String, icon: String, value: String, button: String, primary: Bool
    }

    /// The one thing that happens next, and the button that leads to it.
    private func next(_ l: ListsSummary) -> Next {
        if let c = l.toCheck {
            let yes = min(ws.pendingApprovals, c.people - c.kept)
            return Next(label: "Next step", icon: "checkmark.circle", value: "Check list \(c.round)",
                        button: yes > 0 ? "Review \(Format.plural(yes, "offer", "offers"))" : "Open Win-backs", primary: true)
        }
        if let w = l.waiting {
            let ready = w.settles <= model.today
            return Next(label: ready ? "Ready to count" : "Result can be counted from", icon: "calendar",
                        value: ready ? "Bring in a newer member list" : WinbackWords.day(w.settles), button: "Open Win-backs", primary: false)
        }
        if model.winbackProgram == nil {
            return Next(label: "Next step", icon: "arrow.counterclockwise", value: "Switch on win-backs", button: "Open Win-backs", primary: true)
        }
        if l.made == 0, l.canAsk > 0 {
            return Next(label: "Next step", icon: "plus", value: "Make your first list", button: "Make a list", primary: true)
        }
        return Next(label: "Can be asked back now", icon: "person.2", value: Format.plural(l.canAsk, "person", "people"),
                    button: l.canAsk > 0 ? "Make a list" : "Open Win-backs", primary: false)
    }

    /// One colour for each place a person can stand: waiting for a yes is the app's blue, as everywhere else, and
    /// back is the green of a good result.
    static func color(_ id: String) -> Color {
        switch id {
        case "approval": ChartInk.color(0)
        case "scheduled": ChartInk.color(4)
        case "delivered": ChartInk.color(1)
        case "back": ChartInk.color(3)
        case "kept": ChartInk.color(2)
        default: Color(dark: 0x5B5F68, light: 0xA1A1AA)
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
            if let c = l.toCheck { return "List \(c.round) is ready to check. Results start 30 days after it goes to the front desk, when a newer member list shows who came back." }
            return "Results start 30 days after your first list goes to the front desk, when a newer member list shows who came back."
        case .waiting:
            guard let w = l.waiting else { return "" }
            let out = "\(l.out == 1 ? "Your list" : "List \(w.round)") went to the front desk on \(WinbackWords.day(w.sent))."
            let soFar = w.backSoFar.map { " \(Format.plural($0, "person is", "people are")) a member again so far." } ?? ""
            return w.settles <= today
                ? "\(out) It has had its 30 days: bring in a member list exported today and Ignitris counts who came back.\(soFar)"
                : "\(out) Bring in a member list exported on or after \(WinbackWords.day(w.settles)) and Ignitris counts who came back.\(soFar)"
        case .early:
            guard let e = prog.flatMap({ ws.estimate($0) }) else { return "" }
            let need = prog.flatMap { ws.peopleNeeded($0) }.map { " At this rate it takes about \(Format.int(Double($0))) people on your lists." } ?? " It builds up with every list."
            return "\(Self.of(e.ignitris)) Ignitris chose an offer for \(e.ignitris.successes == 1 ? "is a member" : "are members") again, and \(Self.of(e.control)) kept on today’s offer. That is too few people to tell a real gain from chance, so nothing is owed.\(need)"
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
                    (label: "30 days later", value: "Count who came back")]
        case .waiting:
            return [(label: "Asked back", value: Format.plural(l.asked + l.back, "person", "people")),
                    (label: "Kept for comparison", value: Format.plural(l.kept, "person", "people"))]
        case .early, .open, .proven:
            guard let e = prog.flatMap({ ws.estimate($0) }) else { return [] }
            return [("Back, with an offer from Ignitris", "\(Format.int(e.ignitris.successes)) of \(Format.int(e.ignitris.n))"),
                    ("Back, on today’s offer", "\(Format.int(e.control.successes)) of \(Format.int(e.control.n))")]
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
            let x0: CGFloat = 5, x1 = w - 5, px = x0 + (x1 - x0) * t
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    var rest = Path(); rest.move(to: CGPoint(x: px, y: y)); rest.addLine(to: CGPoint(x: x1, y: y))
                    ctx.stroke(rest, with: .color(Ov.text3.opacity(0.55)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [1.5, 5]))
                    var done = Path(); done.move(to: CGPoint(x: x0, y: y)); done.addLine(to: CGPoint(x: px, y: y))
                    ctx.stroke(done, with: .color(ChartInk.color(0)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    // The far end: an open ring, still to be reached.
                    let ring = Path(ellipseIn: CGRect(x: x1 - 4, y: y - 4, width: 8, height: 8))
                    ctx.fill(ring, with: .color(Ov.card))
                    ctx.stroke(ring, with: .color(Ov.text3), lineWidth: 1.2)
                    ctx.marker(at: CGPoint(x: px, y: y), color: ChartInk.color(0), radius: 4.6)
                }
                Text(at).ov(13).foregroundStyle(Ov.text).lineLimit(1).fixedSize()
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

/// A faint field of dots behind the flow, fading out at its edges.
private struct DotField: View {
    var body: some View {
        Canvas { ctx, size in
            let pitch: CGFloat = 11
            var dots = Path()
            var y = pitch / 2
            while y < size.height {
                var x = pitch / 2
                while x < size.width {
                    dots.addEllipse(in: CGRect(x: x - 0.6, y: y - 0.6, width: 1.2, height: 1.2))
                    x += pitch
                }
                y += pitch
            }
            ctx.fill(dots, with: .color(Color.fg.opacity(0.075)))
        }
        .mask(RadialGradient(colors: [.white, Color.fg.opacity(0)], center: .center, startRadius: 40, endRadius: 330))
        .accessibilityHidden(true)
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
                Text("\(calendar.component(.day, from: date))").ov(15, on ? .medium : .regular).foregroundStyle(on ? .white : Color(hex: 0xD0D3D8))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Color(hex: 0x2A2D34) : Color.fg.opacity(hover && enabled ? 0.06 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(on ? Color(hex: 0x4A4E57) : .clear))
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
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.fg.opacity(hover && enabled ? 0.07 : 0)))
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

/// Where the day's decisions went: one band from the total fans out to each line, as thick as its count.
private struct FlowRibbons: View {
    let counts: [Int]
    let colors: [Color]
    let hot: Int?
    @State private var grown: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Canvas { ctx, size in
            let n = counts.count
            guard n > 0 else { return }
            let total = max(1, counts.reduce(0, +))
            let x0: CGFloat = 4, x1 = size.width - 6, cx = (x0 + x1) / 2
            // Ribbons as wide as their share of the day; the source is one bar of all of them.
            let gap: CGFloat = 7
            let usable = max(20, size.height - gap * CGFloat(n - 1) - 8)
            let widths = counts.map { max(2.5, CGFloat($0) / CGFloat(total) * usable * 0.72) }
            let sum = widths.reduce(0, +)
            var top = size.height / 2 - sum / 2
            ctx.fill(Path(roundedRect: CGRect(x: 0, y: top, width: 4, height: sum), cornerRadius: 2), with: .color(Color(hex: 0xC4CAD6)))
            for (i, w) in widths.enumerated() {
                let on = hot == nil || i == hot
                let c = colors[safe: i] ?? ChartInk.color(i)
                let yc = size.height * (CGFloat(i) + 0.5) / CGFloat(n)
                let sT = top, sB = top + w, tT = yc - w / 2, tB = yc + w / 2
                var shape = Path()
                shape.move(to: CGPoint(x: x0, y: sT))
                shape.addCurve(to: CGPoint(x: x1, y: tT), control1: CGPoint(x: cx, y: sT), control2: CGPoint(x: cx, y: tT))
                shape.addLine(to: CGPoint(x: x1, y: tB))
                shape.addCurve(to: CGPoint(x: x0, y: sB), control1: CGPoint(x: cx, y: tB), control2: CGPoint(x: cx, y: sB))
                shape.closeSubpath()
                let g = Gradient(colors: [Color(hex: 0xC4CAD6).opacity(on ? 0.16 : 0.06), c.opacity(on ? 0.5 : 0.14)])
                ctx.fill(shape, with: .linearGradient(g, startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0)))
                // A fine edge along the top of each ribbon, so the stacked ones stay apart.
                var edge = Path()
                edge.move(to: CGPoint(x: x0, y: sT))
                edge.addCurve(to: CGPoint(x: x1, y: tT), control1: CGPoint(x: cx, y: sT), control2: CGPoint(x: cx, y: tT))
                ctx.stroke(edge, with: .linearGradient(Gradient(colors: [Color.fg.opacity(0.0), c.opacity(on ? 0.75 : 0.25)]), startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0)), lineWidth: 0.8)
                ctx.fill(Path(roundedRect: CGRect(x: x1, y: tT, width: 4, height: max(2.5, w)), cornerRadius: 2), with: .color(c.opacity(on ? 1 : 0.45)))
                top = sB
            }
        }
        .mask(alignment: .leading) { GeometryReader { g in Rectangle().frame(width: g.size.width * grown + 8) } }
        .onAppear {
            if reduceMotion { grown = 1 } else { withAnimation(.timingCurve(0.22, 0.8, 0.2, 1, duration: 1.0).delay(0.15)) { grown = 1 } }
        }
        .accessibilityHidden(true)
    }
}

/// The small chip beside the date: back to today.
private struct ChipButton: View {
    let title: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(title).ov(13).foregroundStyle(Ov.soft)
                .padding(.horizontal, 11).frame(height: 28)
                .ovControl(hover: hover, radius: 7)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .fixedSize()
    }
}

/// Buttons in the new look. The primary one is off-white with dark words; every other is a charcoal control.
struct OvButtonStyle: ButtonStyle {
    var primary: Bool
    func makeBody(configuration: Configuration) -> some View { OvButton(primary: primary, configuration: configuration) }
}

private struct OvButton: View {
    let primary: Bool
    let configuration: ButtonStyleConfiguration
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            configuration.label
        }
        .labelStyle(TrailingIconLabel(hover: hover))
        // The height, the letters and the room at the sides of every other large button (it was 44 tall).
        .ov(14, .medium)
        .foregroundStyle(primary ? Theme.ink : Ov.soft)
        .padding(.leading, 15).padding(.trailing, 13)
        .frame(height: 36 * min(scale, 1.2))
        .background {
            if primary {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Color(hex: 0xF4F7FB) : Color(hex: 0xEAF0F8))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(hex: 0xF4F8FF)))
            }
        }
        .modifier(QuietEdge(on: !primary, hover: hover))
        .contentShape(Rectangle())
        // Held down, the button gives a little, to 96%, as every button does (see ConsoleButton).
        .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: configuration.isPressed)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .fixedSize()
    }
}

private struct QuietEdge: ViewModifier {
    let on: Bool
    let hover: Bool
    func body(content: Content) -> some View {
        if on { content.ovControl(hover: hover) } else { content }
    }
}

/// A button's words with its arrow after them; the arrow steps forward under the pointer.
private struct TrailingIconLabel: LabelStyle {
    let hover: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.title
            configuration.icon.font(.system(size: 13, weight: .medium)).offset(x: hover ? 2 : 0)
        }
    }
}

// MARK: Programs

private struct ProgramsTable: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    @State private var hoverMore = false

    var body: some View {
        // A gym's own running program first: the others wait for a direct connection.
        let all = ws.snapshot.programs
        let progs = model.isSample ? all : all.filter { $0.proofs != nil } + all.filter { $0.proofs == nil }
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 13) {
                Text("Programs").ov(26, .regular, tracking: -0.55).foregroundStyle(Ov.text)
                Text("\(progs.count)").ov(12, mono: true).foregroundStyle(Ov.text2)
                    .frame(minWidth: 25, minHeight: 25)
                    .background(Color(hex: 0x25272B), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color(hex: 0x3A3D41)))
                Spacer()
                Button { if model.isSample { model.go(.programs) } else { model.liveScreen = .winbacks } } label: {
                    HStack(spacing: 9) {
                        Text(model.isSample ? "View programs" : "Open Win-backs").ov(14)
                        Glyph("arrow.right", size: 13 * scale).offset(x: hoverMore ? 2 : 0)
                    }
                    .foregroundStyle(hoverMore ? Ov.text : Ov.text2)
                    .padding(.horizontal, 8).frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.fg.opacity(hoverMore ? 0.05 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -8)
                .onHover { hoverMore = $0 }
                .animation(.easeOut(duration: 0.15), value: hoverMore)
            }
            VStack(spacing: 0) {
                // The headings of every other table (see ConsoleList): the same letters, height and faint band.
                ProgramRowLayout(icon: { EmptyView() }, name: Text("Program"), audience: Text("Audience"),
                                 stage: Text("Stage"), gain: Text("Gain per person"), unit: Text(""), chevron: false, header: true,
                                 trendTitle: model.isSample ? "30 days" : "List by list")
                    .eyebrow(Theme.text.opacity(0.78))
                    .frame(height: 26 + 14 * scale)
                    .background(Color.fg.opacity(0.022))
                ForEach(progs) { prog in ProgramRow(ws: ws, prog: prog) }
            }
            .ovPanel([Ov.card, Ov.card], radius: 12)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

private struct ProgramRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let prog: Program
    @State private var hover = false

    var body: some View {
        let stage = ws.stage(prog)
        // A program read list by list has a gain to show only once enough people are behind it. Until then the row
        // says where it stands, and no figure.
        let listed = prog.proofs != nil
        let standing = ws.standing(prog)
        let estimate = listed && !standing.hasResult ? nil : ws.estimate(prog)
        let gain = estimate?.diff ?? ws.simulate(prog).gain
        let live = !model.isSample
        let stageLabel = live ? Self.word(standing, started: stage != .draft) : stage.label
        let stageColor = live ? Ov.stage(standing == .proven ? .proven : stage == .draft ? .draft : .pilot) : Ov.stage(stage)
        // What a gym's own row says while it has no figure: where its lists stand, or that it can't run from files.
        let waiting = !listed ? "Needs daily data"
            : standing.hasResult ? "\(Format.plural(prog.proofs?.filter(\.enough).count ?? 0, "result", "results")) so far" : Self.waitingWord(standing)
        Button {
            if !live { model.go(.programs, program: prog.id) } else { model.liveScreen = listed ? .winbacks : .start }
        } label: {
            ProgramRowLayout(
                icon: {
                    // The same icon box as the browser workspace (demo/dashboard.css .program-glyph and .i).
                    ProgramGlyph(id: prog.id)
                        .frame(width: 19 * min(scale, 1.2), height: 19 * min(scale, 1.2))
                        .foregroundStyle(Color(hex: 0xF2F3F5))
                        .frame(width: 34 * min(scale, 1.2), height: 34 * min(scale, 1.2))
                        .background(Color.fg.opacity(0.012), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color(hex: 0x424650)))
                },
                name: Text(prog.name).foregroundStyle(Ov.text),
                audience: Text(prog.who).foregroundStyle(Ov.text2),
                stage: Text(stageLabel).foregroundStyle(Ov.text2),
                // A gym's own row never shows a projected figure: only what its lists have measured.
                gain: Text(live && estimate == nil ? "\u{2013}" : Format.usdSigned(gain, 2)).foregroundStyle(live && estimate == nil ? Ov.text3 : Ov.text),
                unit: Text(estimate != nil ? "per \(prog.person)" : live ? "" : "projected").foregroundStyle(Ov.text3),
                chevron: true, header: false, stageColor: stageColor, hover: hover,
                trend: estimate == nil ? [] : Array(ws.series(prog).suffix(30).map(\.estimate.diff)),
                noTrend: live ? waiting : "Not measured yet")
            .frame(minHeight: 58 * min(scale, 1.2))
            .background(Color.fg.opacity(hover ? 0.035 : 0))
            .overlay(alignment: .top) { Rectangle().fill(Ov.rule).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .accessibilityLabel(live && estimate == nil
            ? "\(prog.name), \(prog.who), \(stageLabel), \(waiting.lowerFirst)"
            : "\(prog.name), \(prog.who), \(stageLabel), \(Format.usdSigned(gain, 2)) \(estimate == nil ? "projected" : "per \(prog.person)")")
    }

    /// Where a gym's own program stands, in a word or two.
    static func word(_ s: Standing, started: Bool) -> String {
        switch s {
        case .none: started ? "Running" : "Not started"
        case .waiting, .early, .open: "Running"
        case .proven: "Proven"
        }
    }

    /// In the place of the small line, while there is nothing to draw.
    static func waitingWord(_ s: Standing) -> String {
        switch s {
        case .none: "No list out yet"
        case .waiting: "Waiting for a result"
        case .early: "Too early to say"
        case .open, .proven: ""
        }
    }
}

/// The columns of the programs table, the same for the heading and every row so they line up.
private struct ProgramRowLayout<Icon: View>: View {
    @Environment(\.textScale) private var scale
    @ViewBuilder let icon: () -> Icon
    let name: Text
    let audience: Text
    let stage: Text
    let gain: Text
    let unit: Text
    let chevron: Bool
    let header: Bool
    var stageColor: Color = .clear
    var hover = false
    /// The gain per person over the last 30 days, for the small line in its own column.
    var trend: [Double] = []
    /// The heading of that column, and what it says while there is no line to draw.
    var trendTitle = "30 days"
    var noTrend = "Not measured yet"

    var body: some View {
        let s = min(scale, 1.3)
        HStack(spacing: 0) {
            if header {
                name.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 24)
            } else {
                HStack(spacing: 15) {
                    icon()
                    name.ov(16, .regular, tracking: -0.1).lineLimit(1)
                }
                .padding(.leading, 23)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            (header ? audience : audience.font(.ig(15 * scale)))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12)
            HStack(spacing: 11) {
                if !header { Circle().fill(stageColor).frame(width: 6.4, height: 6.4) }
                (header ? stage : stage.font(.ig(14 * scale)))
            }
            .frame(width: 150 * s, alignment: .leading)
            Group {
                if header {
                    Text(trendTitle)
                } else if trend.count > 2 {
                    Sparkline(values: trend, color: ChartInk.color(0)).frame(height: 24)
                } else {
                    Text(noTrend).font(.ig(12.5 * scale)).foregroundStyle(Ov.text3).lineLimit(1).minimumScaleFactor(0.85)
                }
            }
            .frame(width: 110 * s, alignment: .leading)
            if header {
                // The same widths as a row, so the flexible columns above share out the same room and line up.
                gain.lineLimit(1).fixedSize().frame(width: 110 * s, alignment: .trailing)
                Color.clear.frame(width: 120 * s, height: 1).padding(.leading, 11)
            } else {
                gain.ov(18, .regular, tracking: -0.35).frame(width: 110 * s, alignment: .trailing)
                unit.font(.ig(13 * scale)).frame(width: 120 * s, alignment: .leading).padding(.leading, 11)
            }
            Glyph("chevron.right", size: 13)
                .foregroundStyle(hover ? Ov.text : Color(hex: 0x8E9299))
                .offset(x: hover ? 3 : 0)
                .opacity(chevron ? 1 : 0)
                .frame(width: 60 * s)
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
            HStack(spacing: 9) {
                PinGlyph().frame(width: 16, height: 16).foregroundStyle(hover && map ? Ov.text2 : Ov.text3)
                Text(label).foregroundStyle(hover && map ? Ov.text : Ov.text2)
                    .underline(hover && map, color: Ov.text3)
            }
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

/// A map pin, drawn to match the program icons.
private struct PinGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let k = min(size.width, size.height) / 24
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
            var path = Path()
            path.move(to: p(12, 21))
            path.addCurve(to: p(19, 9), control1: p(12, 21), control2: p(19, 14.5))
            for i in 1...36 {
                let a = -CGFloat(i) / 36 * .pi
                path.addLine(to: p(12 + 7 * cos(a), 9 + 7 * sin(a)))
            }
            path.addCurve(to: p(12, 21), control1: p(5, 14.5), control2: p(12, 21))
            path.addEllipse(in: CGRect(origin: p(10, 7), size: CGSize(width: 4 * k, height: 4 * k)))
            ctx.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 1.6 * k, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// The three programs as one set of drawings, on a 24-point grid, the same paths as the approved Overview:
/// intro offers a rising line, cancel saves a pulse, win-backs an arrow that comes back round.
struct ProgramGlyph: View {
    let id: String

    /// Each program's own drawing: a new person joining, a life ring, a turn-back arrow.
    var body: some View {
        GeometryReader { g in
            IgIcon(name: ["intro": "intro", "saves": "saves", "winback": "winback"][id] ?? "programs", size: min(g.size.width, g.size.height))
        }
    }
}
