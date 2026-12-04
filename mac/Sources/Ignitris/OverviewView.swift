import SwiftUI
import IgnitrisCore

/// The first screen: what intro offers have earned so far, the day's offer decisions, and the programs.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace

    var body: some View {
        GeometryReader { geo in
            // Side by side when there is room; one above the other in a narrow window or at large text.
            let wide = geo.size.width >= 1040 * min(scale, 1.3)
            let flowWidth = max(470 * min(scale, 1.2), (min(geo.size.width, 1480) - 76) * 0.385)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Overview").ov(42, .regular, tracking: -1.1).foregroundStyle(Ov.text)
                    HStack(spacing: 9) {
                        PinGlyph().frame(width: 16 * scale, height: 16 * scale).foregroundStyle(Ov.text3)
                        Text(Format.plural(ws.meta.clubs.count, model.vertical.site, model.vertical.sites))
                        Circle().fill(Ov.text3).frame(width: 3.4, height: 3.4).padding(.horizontal, 4)
                        Text("\(Format.int(Double(ws.meta.members))) \(model.vertical.customers)")
                    }
                    .ov(14).foregroundStyle(Ov.text2)
                    .padding(.top, 14)

                    Group {
                        if wide {
                            HStack(alignment: .top, spacing: 16) {
                                ImpactPanel(ws: ws).frame(maxWidth: .infinity, maxHeight: .infinity)
                                FlowPanel(ws: ws).frame(width: flowWidth).frame(maxHeight: .infinity)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        } else {
                            VStack(spacing: 16) {
                                ImpactPanel(ws: ws)
                                FlowPanel(ws: ws)
                            }
                        }
                    }
                    .padding(.top, 24)

                    ProgramsTable(ws: ws).padding(.top, 27)
                }
                .padding(.leading, 36).padding(.trailing, 38).padding(.top, 39).padding(.bottom, 40)
                .frame(maxWidth: 1420, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollContentBackground(.hidden)
            .scrollBounceBehavior(.basedOnSize)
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
    let ws: Workspace
    @State private var range: ImpactRange = .launch
    @State private var choosing = false
    @State private var picked = Date()
    @State private var menuHover = false

    private var prog: Program? { ws.programs["intro"] ?? ws.snapshot.programs.first { ws.estimate($0) != nil } }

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
        let end = pts.last
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(prog.map { "Impact of \($0.name.lowercased())" } ?? "Impact").ov(19, .regular, tracking: -0.3).foregroundStyle(Ov.text)
                Spacer(minLength: 12)
                rangeMenu(all)
            }
            .frame(minHeight: 38)

            if let end {
                (Text(end.mid < 0 ? "\u{2212}$" : "+$").foregroundStyle(Color(hex: 0x9DA1A9)).fontWeight(.light)
                 + Text(Format.int(abs(end.mid))).foregroundStyle(Ov.text))
                    .ov(60, .regular, tracking: -1)
                    .contentTransition(.numericText(value: end.mid))
                    .padding(.top, 20)
                Text("Estimated gain over the existing offer rule").ov(15).foregroundStyle(Ov.text2).padding(.top, 14)
                ImpactChart(points: pts, calendar: ws.clock.calendar)
                    .frame(height: 196 * min(scale, 1.2))
                    .padding(.top, 16)
                Spacer(minLength: 12)
                HStack(spacing: 10) {
                    HatchSwatch().frame(width: 15, height: 10)
                    Text("95% range").foregroundStyle(Ov.text2)
                    Text("\(Format.usdSigned(end.lo)) to \(Format.usdSigned(end.hi))".keepAmountsTogether)
                        .foregroundStyle(Ov.text).padding(.leading, 8)
                }
                .ov(13)
                .frame(height: 46 * min(scale, 1.2))
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(Ov.rule).frame(height: 1) }
            } else {
                Text("The estimate starts once enough people have been through an offer.")
                    .ov(15).foregroundStyle(Ov.text2).padding(.top, 20)
                Spacer(minLength: 20)
            }
        }
        .padding(.top, 22).padding(.horizontal, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RadialGradient(colors: [Color(hex: 0x496086, opacity: 0.19), .clear], center: UnitPoint(x: 0.85, y: 0.9), startRadius: 0, endRadius: 520)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .ovPanel([Color(hex: 0x222326), Color(hex: 0x1B1C20), Color(hex: 0x191A1D)])
        .animation(.easeOut(duration: 0.35), value: range)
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
            HStack(spacing: 9) {
                Image(systemName: "calendar").font(.system(size: 14 * scale, weight: .light)).foregroundStyle(Ov.text2)
                Text(range.label).ov(14).foregroundStyle(Ov.soft)
                Image(systemName: "chevron.down").font(.system(size: 10 * scale, weight: .medium)).foregroundStyle(Ov.text3)
            }
            .padding(.horizontal, 12).frame(height: 38 * min(scale, 1.2))
            .ovControl(hover: menuHover)
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .onHover { menuHover = $0 }
        .help("Choose the stretch of time the gain is counted over")
        .popover(isPresented: $choosing, arrowEdge: .bottom) {
            if let first = all.first?.date, let last = all.last?.date, first < last {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Count the gain from").font(.system(size: 13, weight: .medium))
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
            ctx.fill(r, with: .color(Color(hex: 0x536072)))
            ctx.clip(to: r)
            var x: CGFloat = -size.height
            while x < size.width {
                var p = Path()
                p.move(to: CGPoint(x: x, y: size.height)); p.addLine(to: CGPoint(x: x + size.height, y: 0))
                ctx.stroke(p, with: .color(Color(hex: 0xC3D2E7).opacity(0.5)), lineWidth: 1)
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
                Canvas { ctx, _ in draw(ctx, f) }
                if let k = hover, k < n {
                    let p = points[k]
                    let px = f.x(k, n), py = f.y(p.mid)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(Format.weekdayDay(p.date)).foregroundStyle(Ov.text3)
                        Text(Format.usdSigned(p.mid)).ov(15, .regular).foregroundStyle(Ov.text)
                        Text("\(Format.usdSigned(p.lo)) to \(Format.usdSigned(p.hi))").foregroundStyle(Ov.text3)
                    }
                    .ov(13)
                    .fixedSize()
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Ov.tile, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Ov.tileEdge))
                    .shadow(color: .black.opacity(0.4), radius: 13, y: 10)
                    .alignmentGuide(.leading) { d in
                        let x = px > geo.size.width * 0.66 ? px - d.width - 14 : px + 14
                        return -min(max(0, x), geo.size.width - d.width)
                    }
                    .alignmentGuide(.top) { _ in -max(0, py - 76) }
                    .allowsHitTesting(false)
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
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(points.last.map { "Gain over time, now \(Format.usdSigned($0.mid)), likely between \(Format.usdSigned($0.lo)) and \(Format.usdSigned($0.hi))" } ?? "Gain over time")
    }

    private func draw(_ ctx: GraphicsContext, _ f: Frame) {
        let n = points.count
        guard n > 0 else { return }
        let mono = Font.system(size: 11 * scale, design: .monospaced)
        var v = f.low
        while v <= f.high + 1e-6 {
            let y = f.y(v)
            var g = Path(); g.move(to: CGPoint(x: f.left, y: y)); g.addLine(to: CGPoint(x: f.right, y: y))
            ctx.stroke(g, with: .color(v == 0 ? Color(hex: 0x3F4349) : Color(hex: 0x323439)),
                       style: StrokeStyle(lineWidth: 1, dash: v == 0 ? [3, 4] : []))
            ctx.draw(Text(Self.tick(v)).font(mono).foregroundStyle(Ov.text3), at: CGPoint(x: f.left - 14, y: y), anchor: .trailing)
            v += f.step
        }

        var band = Path(), line = Path()
        for k in 0..<n {
            let x = f.x(k, n)
            k == 0 ? band.move(to: CGPoint(x: x, y: f.y(points[k].hi))) : band.addLine(to: CGPoint(x: x, y: f.y(points[k].hi)))
            k == 0 ? line.move(to: CGPoint(x: x, y: f.y(points[k].mid))) : line.addLine(to: CGPoint(x: x, y: f.y(points[k].mid)))
        }
        for k in stride(from: n - 1, through: 0, by: -1) { band.addLine(to: CGPoint(x: f.x(k, n), y: f.y(points[k].lo))) }
        band.closeSubpath()
        ctx.fill(band, with: .color(Color(hex: 0x536072).opacity(0.42)))
        ctx.drawLayer { layer in
            layer.clip(to: band)
            let h = f.bottom - f.top + 40
            var x = f.left - h
            while x < f.right {
                var p = Path(); p.move(to: CGPoint(x: x, y: f.bottom + 20)); p.addLine(to: CGPoint(x: x + h, y: f.top - 20))
                layer.stroke(p, with: .color(Color(hex: 0xC3D2E7).opacity(0.24)), lineWidth: 0.7)
                x += 5
            }
        }
        ctx.stroke(line, with: .color(Ov.text), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

        let k = hover ?? n - 1
        let px = f.x(k, n), py = f.y(points[k].mid)
        if hover != nil {
            var c = Path(); c.move(to: CGPoint(x: px, y: f.top)); c.addLine(to: CGPoint(x: px, y: f.bottom))
            ctx.stroke(c, with: .color(Color(hex: 0x6B7280)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: px - 8, y: py - 8, width: 16, height: 16)), with: .color(Color(hex: 0x27374B)))
        let dot = Path(ellipseIn: CGRect(x: px - 4.4, y: py - 4.4, width: 8.8, height: 8.8))
        ctx.fill(dot, with: .color(Color(hex: 0xA3CAFF)))
        ctx.stroke(dot, with: .color(Color(hex: 0xE1EFFF)), lineWidth: 1.5)

        let marks = n < 4 ? [0, n - 1] : [0, (n - 1) / 3, (n - 1) * 2 / 3, n - 1]
        for (j, m) in Set(marks).sorted().enumerated() {
            let anchor: UnitPoint = j == 0 ? .leading : m == n - 1 ? .trailing : .center
            ctx.draw(Text(Format.dayMonth(points[m].date)).font(mono).foregroundStyle(Ov.text3),
                     at: CGPoint(x: f.x(m, n), y: f.bottom + 22 * min(scale, 1.2)), anchor: anchor)
        }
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

private struct FlowPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    @State private var day: Date?
    /// The last day of the week the strip shows.
    @State private var anchor: Date?
    @State private var hover: Int?
    @State private var choosing = false
    @State private var picked = Date()

    private var cal: Calendar { ws.clock.calendar }
    private var today: Date { cal.startOfDay(for: ws.asOf) }
    private var first: Date {
        let starts = ws.snapshot.programs.compactMap { $0.daily?.first.map { cal.startOfDay(for: ws.clock.at($0.d)) } }
        return min(starts.min() ?? today, today)
    }
    private var shown: Date { day ?? today }
    private var weekEnd: Date { anchor ?? today }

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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("Decision flow").ov(19, .regular, tracking: -0.3).foregroundStyle(Ov.text)
                Spacer(minLength: 8)
                Text(Format.weekdayLong(shown) + (isToday ? " · Today" : "")).ov(13.5).foregroundStyle(Ov.text2).lineLimit(1)
                if !isToday {
                    ChipButton(title: "Back to today") { setDay(today) }
                }
            }
            .padding(.leading, 10).padding(.trailing, 4)
            .frame(minHeight: 38)

            week

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(total)").ov(46, .regular, tracking: -0.9).foregroundStyle(Ov.text)
                        .contentTransition(.numericText(value: Double(total)))
                    Text("offer\ndecisions").ov(13.5).foregroundStyle(Ov.text2).fixedSize()
                }
                .padding(.leading, 18)
                .frame(width: 112 * min(scale, 1.25), alignment: .leading)
                FlowRibbons(counts: list.map(\.count), hot: hot)
                    .frame(minWidth: 70)
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                        Button { open(r, isToday: isToday) } label: {
                            HStack(spacing: 10) {
                                Circle().fill(i == hot ? Ov.accent : Color(hex: 0xAAAEB6)).frame(width: 7, height: 7)
                                Text(r.title).ov(14.5).foregroundStyle(i == hot ? Ov.text : Ov.text2).lineLimit(1).fixedSize()
                                Spacer(minLength: 10)
                                Text("\(r.count)").ov(17, .regular, tracking: -0.15).foregroundStyle(i == hot ? Ov.accent : Ov.text)
                                    .contentTransition(.numericText(value: Double(r.count)))
                            }
                            .padding(.leading, 8).padding(.trailing, 12)
                            .frame(maxHeight: .infinity)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(hover == i ? 0.05 : 0)))
                            .overlay(alignment: .top) {
                                if i > 0 { Rectangle().fill(.white.opacity(0.07)).frame(height: 1).padding(.leading, 8).padding(.trailing, 12) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hover = $0 ? i : (hover == i ? nil : hover) }
                        .help(isToday ? "Open \(r.title.lowercased()) in Approvals" : "Open Programs")
                    }
                }
                .frame(minWidth: 226 * min(scale, 1.3))
                .fixedSize(horizontal: true, vertical: false)
                .padding(.trailing, 6)
            }
            .frame(minHeight: 184 * min(scale, 1.25), maxHeight: .infinity)
            .ovBox()
            .animation(.easeOut(duration: 0.18), value: hover)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(isToday ? "Next send" : "Sent at").ov(12.5).foregroundStyle(Ov.text3)
                    HStack(spacing: 8) {
                        Image(systemName: "clock").font(.system(size: 14 * scale, weight: .light)).foregroundStyle(Ov.text2)
                        Text(Format.sendTime).ov(15, .regular).foregroundStyle(Ov.text)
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
            .padding(.leading, 18).padding(.trailing, 11).padding(.vertical, 11)
            .ovBox()
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .ovPanel([Color(hex: 0x202226), Color(hex: 0x191C23), Color(hex: 0x18202D)])
    }

    private func open(_ r: FlowRow, isToday: Bool) {
        guard isToday, let s = ActionStatus(rawValue: r.id) else {
            model.go(.programs, program: ws.programs[r.id] == nil ? nil : r.id)
            return
        }
        model.go(.approvals, approvals: s)
    }

    private func setDay(_ d: Date) {
        let d = min(max(cal.startOfDay(for: d), first), today)
        hover = nil
        // The day changes at once: rows that slide over each other read as a glitch.
        day = d
        if d > weekEnd || d <= (cal.date(byAdding: .day, value: -7, to: weekEnd) ?? d) {
            anchor = min(today, cal.date(byAdding: .day, value: 3, to: d) ?? d)
        }
    }

    private func moveWeek(_ by: Int) {
        let end = min(today, cal.date(byAdding: .day, value: 7 * by, to: weekEnd) ?? weekEnd)
        let lowest = cal.date(byAdding: .day, value: 6, to: first) ?? first
        let newEnd = max(end, min(lowest, today))
        anchor = newEnd
        setDay(cal.date(byAdding: .day, value: 7 * by, to: shown) ?? shown)
        anchor = newEnd
    }

    /// The days of the week shown, a week at a time, with the calendar for any other day.
    private var week: some View {
        let days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: weekEnd) }
        let canBack = (days.first ?? first) > first
        let canForward = weekEnd < today
        return HStack(spacing: 4) {
            StripArrow(symbol: "chevron.left", label: "Earlier week", enabled: canBack) { moveWeek(-1) }
            ForEach(days, id: \.self) { d in
                DayCell(date: d, calendar: cal, on: cal.isDate(d, inSameDayAs: shown), isToday: cal.isDate(d, inSameDayAs: today),
                        enabled: d >= first && d <= today) { setDay(d) }
            }
            StripArrow(symbol: "chevron.right", label: "Later week", enabled: canForward) { moveWeek(1) }
            Rectangle().fill(.white.opacity(0.08)).frame(width: 1).padding(.vertical, 8)
            StripArrow(symbol: "calendar", label: "Pick a date", enabled: true) { picked = shown; choosing = true }
                .frame(width: 40)
                .popover(isPresented: $choosing, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Show the decisions on").font(.system(size: 13, weight: .medium))
                        DatePicker("", selection: $picked, in: first...today, displayedComponents: .date)
                            .datePickerStyle(.graphical).labelsHidden()
                        HStack {
                            Spacer()
                            Button("Cancel") { choosing = false }
                            Button("Show This Day") { choosing = false; setDay(picked) }.keyboardShortcut(.defaultAction)
                        }
                    }
                    .padding(16)
                }
        }
        .padding(6)
        .frame(height: 60 * min(scale, 1.25))
        .ovBox()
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
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Color(hex: 0x2A2D34) : .white.opacity(hover && enabled ? 0.06 : 0)))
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
            Image(systemName: symbol).font(.system(size: 13, weight: .regular))
                .foregroundStyle(hover && enabled ? Ov.text : Ov.text3)
                .frame(minWidth: 34, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(hover && enabled ? 0.07 : 0)))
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
    let hot: Int?

    var body: some View {
        Canvas { ctx, size in
            let n = counts.count
            guard n > 0 else { return }
            let total = max(1, counts.reduce(0, +))
            let x0: CGFloat = 5, x1 = size.width - 4, cx = (x0 + x1) / 2
            let widths = counts.map { max(2.4, CGFloat($0) / CGFloat(total) * size.height * 0.32) }
            let sum = widths.reduce(0, +)
            var top = size.height / 2 - sum / 2
            ctx.fill(Path(roundedRect: CGRect(x: 0, y: top, width: 3, height: sum), cornerRadius: 1.5), with: .color(Color(hex: 0xA8B0C2)))
            let steel = Gradient(colors: [Color(hex: 0x8097BD).opacity(0.55), Color(hex: 0xB0BDD6).opacity(0.9)])
            let ocean = Gradient(colors: [Color(hex: 0x407CCA), Color(hex: 0x9DC9FF)])
            for (i, w) in widths.enumerated() {
                let on = i == hot
                let g = GraphicsContext.Shading.linearGradient(on ? ocean : steel, startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0))
                let yc = size.height * (CGFloat(i) + 0.5) / CGFloat(n)
                let sT = top, sB = top + w, tT = yc - w / 2, tB = yc + w / 2
                var shape = Path()
                shape.move(to: CGPoint(x: x0, y: sT))
                shape.addCurve(to: CGPoint(x: x1, y: tT), control1: CGPoint(x: cx, y: sT), control2: CGPoint(x: cx, y: tT))
                shape.addLine(to: CGPoint(x: x1, y: tB))
                shape.addCurve(to: CGPoint(x: x0, y: sB), control1: CGPoint(x: cx, y: tB), control2: CGPoint(x: cx, y: sB))
                shape.closeSubpath()
                var c = ctx
                c.opacity = on ? 0.3 : 0.14
                c.fill(shape, with: g)
                let strands = max(2, Int((w / 1.9).rounded()))
                var lines = Path()
                for j in 0..<strands {
                    let f = (CGFloat(j) + 0.5) / CGFloat(strands)
                    let ys = sT + w * f, yt = tT + w * f
                    lines.move(to: CGPoint(x: x0, y: ys))
                    lines.addCurve(to: CGPoint(x: x1, y: yt), control1: CGPoint(x: cx, y: ys), control2: CGPoint(x: cx, y: yt))
                }
                var l = ctx
                l.opacity = on ? 1 : 0.8
                l.stroke(lines, with: g, lineWidth: on ? 0.95 : 0.75)
                top = sB
            }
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

/// Buttons in the new look. The primary one is the logo's blue; every other is a charcoal control.
struct OvButtonStyle: ButtonStyle {
    var primary: Bool
    func makeBody(configuration: Configuration) -> some View { OvButton(primary: primary, configuration: configuration) }
}

private struct OvButton: View {
    let primary: Bool
    let configuration: ButtonStyleConfiguration
    @Environment(\.textScale) private var scale
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            configuration.label
        }
        .labelStyle(TrailingIconLabel(hover: hover))
        .ov(14.5, .medium)
        .foregroundStyle(primary ? .white : Ov.soft)
        .padding(.leading, 17).padding(.trailing, 14)
        .frame(height: 42 * min(scale, 1.2))
        .background {
            if primary {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? Color(hex: 0x3A86FD) : Ov.blue)
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center)))
                    .shadow(color: Ov.blue.opacity(0.25), radius: 9, y: 6)
            }
        }
        .modifier(QuietEdge(on: !primary, hover: hover))
        .offset(y: configuration.isPressed ? 1 : 0)
        .contentShape(Rectangle())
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
        let progs = ws.snapshot.programs
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 13) {
                Text("Programs").ov(26, .regular, tracking: -0.55).foregroundStyle(Ov.text)
                Text("\(progs.count)").ov(12, mono: true).foregroundStyle(Ov.text2)
                    .frame(minWidth: 25, minHeight: 25)
                    .background(Color(hex: 0x25272B), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color(hex: 0x3A3D41)))
                Spacer()
                Button { model.go(.programs) } label: {
                    HStack(spacing: 9) {
                        Text("View programs").ov(14)
                        Image(systemName: "arrow.right").font(.system(size: 13 * scale, weight: .regular)).offset(x: hoverMore ? 2 : 0)
                    }
                    .foregroundStyle(hoverMore ? Ov.text : Ov.text2)
                    .padding(.horizontal, 8).frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(hoverMore ? 0.05 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -8)
                .onHover { hoverMore = $0 }
                .animation(.easeOut(duration: 0.15), value: hoverMore)
            }
            VStack(spacing: 0) {
                ProgramRowLayout(icon: { EmptyView() }, name: Text("Program"), audience: Text("Audience"),
                                 stage: Text("Stage"), gain: Text("Gain per person"), unit: Text(""), chevron: false, header: true)
                    .ov(13).foregroundStyle(Ov.text3)
                    .frame(height: 42 * min(scale, 1.2))
                ForEach(progs) { prog in ProgramRow(ws: ws, prog: prog) }
            }
            .ovPanel([Color(hex: 0x222326), Color(hex: 0x1B1C20), Color(hex: 0x191A1D)], radius: 12)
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
        let estimate = ws.estimate(prog)
        let gain = estimate?.diff ?? ws.simulate(prog).gain
        Button { model.go(.programs, program: prog.id) } label: {
            ProgramRowLayout(
                icon: {
                    ProgramGlyph(id: prog.id)
                        .frame(width: 21 * min(scale, 1.2), height: 21 * min(scale, 1.2))
                        .foregroundStyle(Color(hex: 0xCCD1DC))
                        .frame(width: 35 * min(scale, 1.2), height: 35 * min(scale, 1.2))
                        .background(Color(hex: 0x25282D), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(hex: 0x42464D)))
                },
                name: Text(prog.name).foregroundStyle(Ov.text),
                audience: Text(prog.who).foregroundStyle(Ov.text2),
                stage: Text(stage.label).foregroundStyle(Ov.text2),
                gain: Text(Format.usdSigned(gain, 2)).foregroundStyle(Ov.text),
                unit: Text(estimate == nil ? "projected" : "per \(prog.person)").foregroundStyle(Ov.text3),
                chevron: true, header: false, stageColor: Ov.stage(stage), hover: hover)
            .frame(minHeight: 58 * min(scale, 1.2))
            .background(.white.opacity(hover ? 0.035 : 0))
            .overlay(alignment: .top) { Rectangle().fill(Ov.rule).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .accessibilityLabel("\(prog.name), \(prog.who), \(stage.label), \(Format.usdSigned(gain, 2)) \(estimate == nil ? "projected" : "per \(prog.person)")")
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
            (header ? audience : audience.font(.system(size: 15 * scale)))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12)
            HStack(spacing: 11) {
                if !header { Circle().fill(stageColor).frame(width: 6.4, height: 6.4) }
                (header ? stage : stage.font(.system(size: 14 * scale)))
            }
            .frame(width: 150 * s, alignment: .leading)
            if header {
                gain.frame(width: 230 * s, alignment: .trailing).padding(.trailing, 40)
            } else {
                gain.ov(18, .regular, tracking: -0.35).frame(width: 110 * s, alignment: .trailing)
                unit.font(.system(size: 13 * scale)).frame(width: 120 * s, alignment: .leading).padding(.leading, 11)
            }
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .regular))
                .foregroundStyle(hover ? Ov.text : Color(hex: 0x8E9299))
                .offset(x: hover ? 3 : 0)
                .opacity(chevron ? 1 : 0)
                .frame(width: 60 * s)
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

/// The three programs as one set of drawings. The ring is the club and the gap is its door: intro offers come in,
/// cancel saves turn back at the door, win-backs come back from outside.
struct ProgramGlyph: View {
    let id: String

    var body: some View {
        Canvas { ctx, size in
            let k = min(size.width, size.height) / 24
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
            var path = Path()
            /// An arc drawn clockwise on screen from `a0` to `a1` degrees.
            func arc(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ a0: CGFloat, _ a1: CGFloat, start: Bool) {
                let steps = 48
                for i in 0...steps {
                    let a = (a0 + (a1 - a0) * CGFloat(i) / CGFloat(steps)) * .pi / 180
                    let q = p(cx + r * cos(a), cy + r * sin(a))
                    if i == 0 && start { path.move(to: q) } else { path.addLine(to: q) }
                }
            }
            switch id {
            case "intro":
                arc(14, 12, 7, 210, 510, start: true)
                path.move(to: p(2.5, 12)); path.addLine(to: p(12.5, 12))
                path.move(to: p(9.5, 9)); path.addLine(to: p(12.5, 12)); path.addLine(to: p(9.5, 15))
            case "saves":
                arc(10, 12, 7, 30, 330, start: true)
                path.move(to: p(6.5, 14)); path.addLine(to: p(14.5, 14))
                arc(14.5, 12, 2, 90, -90, start: false)
                path.addLine(to: p(7.5, 10))
                path.move(to: p(9.5, 8)); path.addLine(to: p(7.5, 10)); path.addLine(to: p(9.5, 12))
            case "winback":
                arc(8.5, 12, 6, 41.8, 318.2, start: true)
                path.move(to: p(6.5, 10)); path.addLine(to: p(18.5, 10))
                arc(18.5, 12, 2, -90, 90, start: false)
                path.addLine(to: p(8.5, 14))
                path.move(to: p(10.5, 12)); path.addLine(to: p(8.5, 14)); path.addLine(to: p(10.5, 16))
            default:
                path.addRoundedRect(in: CGRect(origin: p(4, 4), size: CGSize(width: 16 * k, height: 16 * k)), cornerSize: CGSize(width: 3 * k, height: 3 * k))
            }
            ctx.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 1.5 * k, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
