import SwiftUI
import Charts
import IgnitrisCore

struct ProgramsView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        @Bindable var model = model
        Page {
            Picker("Program", selection: $model.programID) {
                ForEach(ws.snapshot.programs) { p in Text(p.name).tag(p.id) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.large)
            .fixedSize()

            if let prog = ws.programs[model.programID] {
                ProgramDetail(ws: ws, prog: prog).id(prog.id)
            }
        }
    }
}

struct ProgramDetail: View {
    let ws: Workspace
    let prog: Program

    var body: some View {
        PageHeader(title: prog.name,
                   lede: "\(prog.who). Decided \(prog.decides.lowerFirst). Counted as a success: \(prog.success.lowerFirst).")
        StageCard(ws: ws, prog: prog)
        if let e = ws.estimate(prog) {
            ResultCard(ws: ws, prog: prog, e: e)
            OffersCard(ws: ws, prog: prog)
        }
        SettingsCard(ws: ws, prog: prog)
        if ws.estimate(prog) != nil { TrustSection(ws: ws, prog: prog) }
        HistoryCard(ws: ws, prog: prog)
    }
}

// MARK: Stage

struct StageCard: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let prog: Program
    @State private var confirming: Stage?

    var body: some View {
        let stage = ws.stage(prog)
        let s = ws.settings(prog)
        Card {
            HStack(alignment: .center, spacing: 24) {
                StageSteps(stage: stage)
                Spacer(minLength: 12)
                if let next = nextStep(stage) {
                    Button(next.label) { confirming = next.to }
                        .controlSize(.large)
                        .buttonStyle(.borderedProminent)
                }
            }
            Divider().padding(.vertical, 16)
            HStack(alignment: .top, spacing: 40) {
                if let start = ws.start(prog) {
                    Metric(label: "Started", value: Format.day(start), detail: "\(ws.pilotDays(prog)) days ago")
                } else {
                    Metric(label: "Reach", value: "\(Format.int(prog.volume)) \(prog.people)", detail: prog.volumeLabel.upperFirst)
                }
                Metric(label: "Decided by Ignitris", value: Format.pct(1 - s.control / 100, 0), detail: "\(Int(s.control))% stay on today’s rule as the comparison")
                Metric(label: "Status", value: statusLine(stage), detail: statusDetail(stage))
            }
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), titleVisibility: .visible) {
            if let to = confirming {
                Button(confirmButton(to)) { model.setStage(prog, to: to); confirming = nil }
                Button("Cancel", role: .cancel) { confirming = nil }
            }
        } message: {
            Text(confirmMessage.keepAmountsTogether)
        }
    }

    private func nextStep(_ s: Stage) -> (label: String, to: Stage)? {
        switch s {
        case .draft: ("Approve the pilot…", .pilot)
        case .pilot: ws.estimate(prog)?.isClear == true ? ("Mark as proven…", .proven) : nil
        case .proven: ("Switch to always on…", .always)
        case .always: nil
        }
    }

    private func statusLine(_ s: Stage) -> String {
        switch s {
        case .draft: "Projection only"
        case .pilot: ws.estimate(prog)?.isClear == true ? "Clear" : "Not clear yet"
        case .proven, .always: "Proven"
        }
    }

    private func statusDetail(_ s: Stage) -> String {
        if let d = ws.clearSince(prog) { return "Range above zero since \(Format.day(d))" }
        if s == .draft { return "First email \(Format.day(ws.nextSend)) if approved" }
        switch ws.likelyClear(prog) {
        case let .date(d, days)?: return "Likely clear by \(Format.dayMaybeYear(d, now: ws.asOf)), \(days) days in"
        case let .sends(n)?: return "Likely clear after \(Format.plural(n, "email", "emails"))"
        case nil: return "Not expected to clear at these settings"
        }
    }

    private var confirmTitle: String {
        switch confirming {
        case .pilot: "Start the \(prog.name.lowercased()) pilot?"
        case .proven: "Mark \(prog.name.lowercased()) as proven?"
        case .always: "Switch \(prog.name.lowercased()) to always on?"
        default: ""
        }
    }
    private var confirmMessage: String {
        switch confirming {
        case .pilot: "Ignitris will decide offers for \(Format.pct(1 - ws.settings(prog).control / 100, 0)) of \(prog.people), starting with the email on \(Format.day(ws.nextSend)). The rest stay on today’s rule so the result can be measured. Offers over \(Format.usd(ws.settings(prog).approval)) still need a manager’s yes."
        case .proven: "The 95% range for gain per \(prog.person) is above zero. Marking it proven doesn’t change any offers."
        case .always: "Ignitris will decide for 90% of \(prog.people). 10% stay on today’s rule so the result stays measured and you’d see it if it stopped working. You can change this in the settings below."
        default: ""
        }
    }
    private func confirmButton(_ s: Stage) -> String {
        switch s {
        case .pilot: "Start the Pilot"
        case .proven: "Mark as Proven"
        case .always: "Switch to Always On"
        case .draft: "OK"
        }
    }
}

// MARK: Result

struct ResultCard: View {
    let ws: Workspace
    let prog: Program
    let e: Estimate

    var body: some View {
        let gap = e.rateGap
        Card(padding: 22) {
            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "Result", detail: "Ignitris’s \(prog.people) compared with the control group on today’s rule. Only \(prog.people) whose \(prog.mature ?? 14) days are up are counted.")
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Format.usdSigned(e.diff, 2)).textStyle(.bigMetric).foregroundStyle(e.isClear ? Theme.positive : .primary)
                        Text("per \(prog.person)").textStyle(.heading).foregroundStyle(Theme.muted)
                    }
                    Text(e.isClear
                         ? "95% range \(Format.usdSigned(e.lo, 2)) to \(Format.usdSigned(e.hi, 2)). The whole range is above zero.".keepAmountsTogether
                         : "95% range \(Format.usdSigned(e.lo, 2)) to \(Format.usdSigned(e.hi, 2)). It still includes zero, so it isn’t proven yet."
                         .keepAmountsTogether)
                        .textStyle(.body).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 380, alignment: .leading)
                ProofChart(points: ws.series(prog), clearSince: ws.clearSince(prog), person: prog.person, height: 230)
            }
            Divider().padding(.vertical, 18)
            CompareTable(prog: prog, e: e, gapText: "\(Format.pts(gap.diff))\(gap.withinNoise ? ", within noise" : "")")
        }
    }
}

struct CompareTable: View {
    let prog: Program
    let e: Estimate
    let gapText: String

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 32, verticalSpacing: 10) {
            GridRow {
                Text("").gridColumnAlignment(.leading)
                Text("Ignitris").textStyle(.label).foregroundStyle(Theme.muted).gridColumnAlignment(.trailing)
                Text("Today’s rule").textStyle(.label).foregroundStyle(Theme.muted).gridColumnAlignment(.trailing)
                Text("Difference").textStyle(.label).foregroundStyle(Theme.muted).gridColumnAlignment(.trailing)
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            row(prog.people.upperFirst + " counted", Format.int(e.ignitris.n), Format.int(e.control.n), "")
            row(prog.success, Format.pct(e.ignitris.rate), Format.pct(e.control.rate), gapText)
            row("Given per \(prog.successNoun)", Format.usd(e.ignitris.givenPerSuccess, 2), Format.usd(e.control.givenPerSuccess, 2),
                Format.usdSigned(e.ignitris.givenPerSuccess - e.control.givenPerSuccess, 2))
            row("Net value per \(prog.person)", Format.usd(e.ignitris.mean, 2), Format.usd(e.control.mean, 2), Format.usdSigned(e.diff, 2))
        }
    }

    private func row(_ label: String, _ a: String, _ b: String, _ d: String) -> some View {
        GridRow {
            Text(label).textStyle(.body)
            Text(a).textStyle(.bodyStrong)
            Text(b).textStyle(.body)
            Text(d.keepAmountsTogether).textStyle(.body).foregroundStyle(Theme.muted)
        }
    }
}

// MARK: Offers

struct OffersCard: View {
    let ws: Workspace
    let prog: Program

    var body: some View {
        Card(padding: 22) {
            SectionTitle(title: "Offers", detail: "What each group was given, and how often it worked. Today’s rule gives everyone the same offer; Ignitris gives each person the offer worth the most after its cost.")
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 12) {
                GridRow {
                    Text("Offer").textStyle(.label).foregroundStyle(Theme.muted)
                    Text("Cost").textStyle(.label).foregroundStyle(Theme.muted).gridColumnAlignment(.trailing)
                    Text("Ignitris gave it to").textStyle(.label).foregroundStyle(Theme.muted)
                    Text("Worked").textStyle(.label).foregroundStyle(Theme.muted).gridColumnAlignment(.trailing)
                    Text("Today’s rule").textStyle(.label).foregroundStyle(Theme.muted).gridColumnAlignment(.trailing)
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                    GridRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.label).textStyle(.bodyStrong)
                            Text(r.note).textStyle(.small).foregroundStyle(Theme.muted)
                        }
                        Text(Format.price(r.cost)).textStyle(.body)
                        ShareBar(share: share(prog.mix?.ignitris, k), color: Theme.ember).frame(width: 220)
                        Text(rate(prog.rungStats?.ignitris, k)).textStyle(.body)
                        Text(share(prog.mix?.control, k) > 0 ? "Everyone" : "—").textStyle(.body).foregroundStyle(Theme.muted)
                    }
                }
            }
            .padding(.top, 16)
        }
    }

    private func share(_ v: [Double]?, _ k: Int) -> Double {
        guard let v, k < v.count else { return 0 }
        let t = v.reduce(0, +)
        return t > 0 ? v[k] / t : 0
    }
    private func rate(_ v: [[Double]]?, _ k: Int) -> String {
        guard let v, k < v.count, v[k].count == 2, v[k][0] > 0 else { return "—" }
        return Format.pct(v[k][1] / v[k][0])
    }
}

struct ShareBar: View {
    let share: Double
    let color: Color
    var body: some View {
        HStack(spacing: 10) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line.opacity(0.6))
                    Capsule().fill(color).frame(width: max(2, g.size.width * share))
                }
            }
            .frame(height: 8)
            Text(Format.pct(share, 0)).textStyle(.label).frame(width: 44, alignment: .trailing)
        }
    }
}

// MARK: Settings and projection

struct SettingsCard: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let prog: Program
    @State private var draft: PolicySettings?

    var body: some View {
        let saved = ws.settings(prog)
        let current = draft ?? saved
        let binding = Binding<PolicySettings>(get: { draft ?? saved }, set: { draft = $0 })
        Card(padding: 22) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(title: "Settings", detail: "Change a setting and the projection on the right updates straight away. Nothing changes for real until you save.")
                if draft != nil && draft != saved {
                    Text("Unsaved changes").textStyle(.label).foregroundStyle(Theme.caution).fixedSize()
                }
            }
            HStack(alignment: .top, spacing: 36) {
                SettingsForm(prog: prog, s: binding)
                    .frame(maxWidth: .infinity)
                Projection(ws: ws, prog: prog, s: current)
                    .frame(maxWidth: .infinity)
            }
            .padding(.top, 16)
            HStack(spacing: 12) {
                Spacer()
                Button("Undo Changes") { draft = nil }
                    .disabled(draft == nil || draft == saved)
                Button("Save Settings") {
                    if let d = draft { model.saveSettings(prog, d) }
                    draft = nil
                }
                .buttonStyle(.borderedProminent)
                .disabled(draft == nil || draft == saved || !isValid(current))
            }
            .controlSize(.large)
            .padding(.top, 18)
        }
    }

    private func isValid(_ s: PolicySettings) -> Bool { s.value > 0 && s.approval >= 0 && s.budget >= 0 }
}

struct SettingsForm: View {
    let prog: Program
    @Binding var s: PolicySettings

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 18) {
            field(prog.valueLabel, note: prog.valueNote) {
                TextField("", value: $s.value, format: .currency(code: "USD").precision(.fractionLength(0)))
                    .frame(width: 140).multilineTextAlignment(.trailing)
            }
            field("Most generous offer", note: "Ignitris never goes above this.") {
                Picker("", selection: $s.maxRung) {
                    ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                        Text("\(r.label) (\(Format.price(r.cost)))").tag(k)
                    }
                }
                .labelsHidden().frame(width: 300)
            }
            field("Manager’s yes needed over", note: "Offers above this wait for approval before they go out.") {
                TextField("", value: $s.approval, format: .currency(code: "USD").precision(.fractionLength(0)))
                    .frame(width: 140).multilineTextAlignment(.trailing)
            }
            field("Monthly offer budget", note: "Ignitris holds back the costliest offers to stay under it. 0 means no limit.") {
                TextField("", value: $s.budget, format: .currency(code: "USD").precision(.fractionLength(0)))
                    .frame(width: 140).multilineTextAlignment(.trailing)
            }
            field("Kept on today’s rule", note: "The comparison group. Between 5% and 50%: without it, nothing can be proven.") {
                Stepper(value: $s.control, in: PolicySettings.controlRange, step: 5) {
                    Text("\(Int(s.control))%").textStyle(.bodyStrong).frame(width: 50, alignment: .trailing)
                }
            }
        }
        .textFieldStyle(.roundedBorder)
        .controlSize(.large)
    }

    private func field<C: View>(_ label: String, note: String, @ViewBuilder control: () -> C) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).textStyle(.bodyStrong)
                Text(note.keepAmountsTogether).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 260, alignment: .leading)
            control()
        }
    }
}

struct Projection: View {
    let ws: Workspace
    let prog: Program
    let s: PolicySettings

    var body: some View {
        let sim = Policy.simulate(prog, s)
        VStack(alignment: .leading, spacing: 0) {
            Text("With these settings").textStyle(.heading).padding(.bottom, 6)
            Fact(label: "Gain per \(prog.person)", value: "\(Format.usdSigned(sim.gain, 2)) over today’s rule")
            Divider()
            Fact(label: "Extra value, \(prog.volumeLabel)", value: Format.usdSigned(sim.totalGain))
            Divider()
            Fact(label: "Spent on offers, \(prog.volumeLabel)", value: Format.usd(sim.totalSpend) + (sim.budgetBinding ? " (at budget)" : ""))
            Divider()
            Fact(label: prog.success, value: "\(Format.pct(sim.successRate)) vs \(Format.pct(sim.baseSuccessRate)) today")
            Divider()
            Fact(label: "Approvals needed", value: approvals(sim))
            Divider()
            Fact(label: "Likely clear", value: clearText(sim))
            Text("Offer mix").textStyle(.label).foregroundStyle(Theme.muted).padding(.top, 14).padding(.bottom, 6)
            MixBar(mix: sim.mix, labels: prog.rungs.map(\.label))
        }
        .padding(18)
        .background(Theme.page, in: RoundedRectangle(cornerRadius: 8))
    }

    private func approvals(_ sim: Simulation) -> String {
        if let d = sim.approvalsPerDay { return d < 0.5 ? "Fewer than 1 a day" : "About \(Format.int(d)) a day" }
        if let n = sim.approvalsPerSend { return "About \(Format.int(n)) per email" }
        return "—"
    }

    private func clearText(_ sim: Simulation) -> String {
        guard sim.need.isFinite else { return "Not at these settings" }
        if let n = sim.sends(volume: prog.volume) { return "After \(Format.plural(Int(n.rounded(.up)), "email", "emails"))" }
        guard let days = sim.days(volume: prog.volume) else { return "—" }
        let d = Int(days.rounded(.up))
        let date = ws.clock.addDays(ws.start(prog) ?? ws.asOf, d)
        return "\(Format.dayMaybeYear(date, now: ws.asOf)) · \(Format.plural(d, "day", "days"))"
    }
}

struct MixBar: View {
    let mix: [Double]
    let labels: [String]
    private let shades: [Double] = [0.18, 0.45, 0.7, 1.0]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(Array(mix.enumerated()), id: \.offset) { k, m in
                        Rectangle().fill(Theme.ember.opacity(shades[min(k, shades.count - 1)]))
                            .frame(width: max(0, (g.size.width - CGFloat(mix.count - 1) * 2) * m))
                    }
                }
            }
            .frame(height: 12)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            ForEach(Array(zip(labels, mix).enumerated()), id: \.offset) { k, pair in
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.ember.opacity(shades[min(k, shades.count - 1)])).frame(width: 10, height: 10)
                    Text(pair.0).textStyle(.label)
                    Spacer()
                    Text(Format.pct(pair.1, 0)).textStyle(.label).foregroundStyle(Theme.muted)
                }
            }
        }
    }
}

// MARK: Can you trust it

struct TrustSection: View {
    let ws: Workspace
    let prog: Program

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(title: "Can you trust it?", detail: "Three checks anyone can read: does the model’s chance match what happened, does the result hold club by club, and does it treat people of every age the same.")
            HStack(alignment: .top, spacing: 16) {
                if let cal = prog.calibration, !cal.isEmpty { CalibrationCard(prog: prog, points: cal) }
                if let fair = prog.fairness, !fair.isEmpty { FairnessCard(prog: prog, rows: fair) }
            }
            .fixedSize(horizontal: false, vertical: true)
            if let clubs = prog.byClub, !clubs.isEmpty { ClubsCard(prog: prog, clubs: clubs) }
        }
    }
}

struct CalibrationCard: View {
    let prog: Program
    let points: [CalibrationPoint]

    var body: some View {
        let top = max(10, (points.map { max($0.predicted, $0.actual) }.max() ?? 10) * 1.1)
        Card(padding: 22, fill: true) {
            Text("Chance given vs what happened").textStyle(.heading)
            Text("Each dot is a group of \(prog.people) with a similar chance. On the line means the chance was right.")
                .textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            Chart {
                LineMark(x: .value("Given", 0.0), y: .value("Happened", 0.0)).foregroundStyle(Theme.faint)
                LineMark(x: .value("Given", top), y: .value("Happened", top)).foregroundStyle(Theme.faint)
                ForEach(Array(points.enumerated()), id: \.offset) { _, p in
                    PointMark(x: .value("Given", p.predicted), y: .value("Happened", p.actual))
                        .symbolSize(Double(min(400, max(30, p.n / 4))))
                        .foregroundStyle(Theme.ember.opacity(0.8))
                }
            }
            .chartXScale(domain: 0...top)
            .chartYScale(domain: 0...top)
            .chartXAxisLabel("Chance Ignitris gave (%)")
            .chartYAxisLabel("Share who \(prog.successVerb) (%)")
            .frame(height: 240)
            .padding(.top, 12)
        }
    }
}

struct FairnessCard: View {
    let prog: Program
    let rows: [FairnessRow]

    var body: some View {
        Card(padding: 22, fill: true) {
            Text("Fairness by age").textStyle(.heading)
            Text("Age is never used to decide. It’s kept only for this check.").textStyle(.small).foregroundStyle(Theme.muted).padding(.top, 4)
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
                GridRow {
                    Text("Age").textStyle(.label).foregroundStyle(Theme.muted)
                    Text(prog.people.upperFirst).textStyle(.label).foregroundStyle(Theme.muted).gridColumnAlignment(.trailing)
                    Text("Average offer").textStyle(.label).foregroundStyle(Theme.muted).gridColumnAlignment(.trailing)
                    Text(prog.successVerb.upperFirst).textStyle(.label).foregroundStyle(Theme.muted).gridColumnAlignment(.trailing)
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                ForEach(rows, id: \.band) { r in
                    GridRow {
                        Text(r.band).textStyle(.body)
                        Text(Format.int(Double(r.n))).textStyle(.body)
                        Text(Format.usd(r.avgOffer, 2)).textStyle(.body)
                        Text(Format.pct(r.rate)).textStyle(.body)
                    }
                }
            }
            .padding(.top, 14)
        }
    }
}

struct ClubsCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let prog: Program
    let clubs: [ClubTotals]

    /// Round tick values inside lo...hi, about four or five of them.
    static func ticks(_ lo: Double, _ hi: Double) -> [Double] {
        let raw = max(hi - lo, 1) / 4
        let mag = pow(10, floor(log10(raw)))
        let step = [1, 2, 2.5, 5, 10].map { $0 * mag }.first { $0 >= raw } ?? 10 * mag
        var out: [Double] = []
        var t = (lo / step).rounded(.up) * step
        while t <= hi + 1e-9 { out.append(abs(t) < 1e-9 ? 0 : t); t += step }
        return out
    }

    var body: some View {
        let rows = clubs.compactMap { c in prog.estimate(club: c).map { (c.club, $0) } }.sorted { $0.1.diff > $1.1.diff }
        let lo = min(0, rows.map(\.1.lo).min() ?? 0), hi = max(0, rows.map(\.1.hi).max() ?? 1)
        let ticks = Self.ticks(lo, hi)
        let rowH = 28 * scale, axisH = 22 * scale, inset: CGFloat = 26
        let site = model.vertical.site
        Card(padding: 22) {
            Text("Gain per \(prog.person), \(site) by \(site)").textStyle(.heading)
            Text("Each \(site) has fewer \(prog.people), so its range is wider. What matters is that they lean the same way.")
                .textStyle(.small).foregroundStyle(Theme.muted).padding(.top, 4)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows, id: \.0) { name, _ in
                        Text(name).textStyle(.label).lineLimit(1).frame(height: rowH, alignment: .leading)
                    }
                }
                .fixedSize()
                Canvas { ctx, size in
                    let w = size.width - 2 * inset
                    func x(_ v: Double) -> CGFloat { inset + CGFloat((v - lo) / (hi - lo)) * w }
                    let plotH = CGFloat(rows.count) * rowH
                    for t in ticks where t != 0 {
                        var g = Path(); g.move(to: CGPoint(x: x(t), y: 0)); g.addLine(to: CGPoint(x: x(t), y: plotH))
                        ctx.stroke(g, with: .color(Theme.line), lineWidth: 1)
                    }
                    var zero = Path(); zero.move(to: CGPoint(x: x(0), y: 0)); zero.addLine(to: CGPoint(x: x(0), y: plotH))
                    ctx.stroke(zero, with: .color(Theme.neutral.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    for (k, row) in rows.enumerated() {
                        let y = (CGFloat(k) + 0.5) * rowH
                        var bar = Path(); bar.move(to: CGPoint(x: x(row.1.lo), y: y)); bar.addLine(to: CGPoint(x: x(row.1.hi), y: y))
                        ctx.stroke(bar, with: .color(Theme.ember.opacity(0.35)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        let d = 9.0
                        ctx.fill(Path(ellipseIn: CGRect(x: x(row.1.diff) - d / 2, y: y - d / 2, width: d, height: d)), with: .color(Theme.ember))
                    }
                    for t in ticks {
                        ctx.draw(Text(Format.usdSigned(t)).font(.system(size: TextStyle.small.size * scale)).foregroundColor(Theme.muted),
                                 at: CGPoint(x: x(t), y: plotH + 6), anchor: .top)
                    }
                }
                .frame(height: CGFloat(rows.count) * rowH + axisH)
                .accessibilityElement()
                .accessibilityLabel(rows.map { "\($0.0): \(Format.usdSigned($0.1.diff, 2)) per \(prog.person), range \(Format.usdSigned($0.1.lo, 2)) to \(Format.usdSigned($0.1.hi, 2))" }.joined(separator: ". "))
            }
            .padding(.top, 14)
        }
    }
}

// MARK: History

struct HistoryCard: View {
    let ws: Workspace
    let prog: Program

    var body: some View {
        let entries = ws.changes(prog).sorted { $0.at > $1.at }
        Card(padding: 22) {
            SectionTitle(title: "History", detail: "Every decision about this program, newest first. Changes made here are also in the audit trail.")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(entries) { e in
                    HStack(alignment: .firstTextBaseline, spacing: 20) {
                        Text(Format.when(e.at, now: .now)).textStyle(.label).foregroundStyle(Theme.muted).frame(width: 150, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.what.keepAmountsTogether).textStyle(.body).fixedSize(horizontal: false, vertical: true)
                            Text(e.who).textStyle(.small).foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(.vertical, 10)
                    Divider()
                }
            }
            .padding(.top, 10)
        }
    }
}
