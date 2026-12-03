import SwiftUI
import IgnitrisCore

/// The first screen: what needs a person today, and what Ignitris has proven so far.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        Page {
            PageHeader(title: "Today", lede: lede, eyebrow: "Daily briefing") {
                Text(Format.dateFull(.now)).textStyle(.data).foregroundStyle(Theme.muted)
            }
            NeedsYou(ws: ws)
            if let intro = ws.programs["intro"], let e = ws.estimate(intro) {
                Headline(ws: ws, prog: intro, e: e)
                ProofCard(ws: ws, prog: intro, e: e)
            }
            ProgramList(ws: ws)
        }
    }

    private var lede: String {
        let m = ws.meta, v = model.vertical
        let control = Int((ws.programs["intro"]?.controlShare ?? 0.2) * 100)
        return "\(m.workspace) runs \(ws.meta.clubs.count) \(v.sites). Ignitris decides who gets an intro offer or a save offer, and keeps a random \(control)% of people on your current rule so every result is measured against it."
    }
}

struct TodoItem: Identifiable {
    let id: String
    let icon: String
    let tone: Color
    let text: String
    let button: String
    let go: () -> Void
}

struct NeedsYou: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        let items = self.items
        Card(padding: 0) {
            HStack {
                Text("Needs you").textStyle(.title)
                Spacer()
                if !items.isEmpty { Text(Format.plural(items.count, "item", "items")).textStyle(.label).foregroundStyle(Theme.muted) }
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10)
            if items.isEmpty {
                Text("Nothing is waiting on you.").textStyle(.body).foregroundStyle(Theme.muted).padding(20)
            }
            ForEach(items) { it in
                Divider()
                HStack(alignment: .center, spacing: 16) {
                    Image(systemName: it.icon).font(.system(size: 17)).foregroundStyle(it.tone).frame(width: 26)
                    Text(it.text.keepAmountsTogether).textStyle(.body).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(it.button, action: it.go).controlSize(.large).fixedSize()
                }
                .padding(.horizontal, 20).padding(.vertical, 14)
            }
        }
    }

    private var items: [TodoItem] {
        var out: [TodoItem] = []
        let rows = ws.actionRows
        let over = Format.usd(ws.meta.approvalOver)
        let pend = rows.filter { $0.status == .approval }.count
        let calls = rows.filter { $0.status == .call }.count
        if pend > 0 {
            out.append(TodoItem(id: "approve", icon: "checkmark.seal", tone: Theme.accent,
                                text: "\(Format.plural(pend, "offer is", "offers are")) over \(over) and need\(pend == 1 ? "s" : "") a manager’s yes before the next 10:00 send. If nobody decides, the best offer under \(over) goes out instead.",
                                button: "Review offers") { model.go(.approvals, approvals: .approval) })
        }
        if calls > 0 {
            out.append(TodoItem(id: "calls", icon: "phone", tone: Theme.accent,
                                text: "\(Format.plural(calls, model.vertical.customer, model.vertical.customers)) asked to cancel online overnight. They’re on this morning’s call list with the offer to make.",
                                button: "Open call list") { model.go(.approvals, approvals: .call) })
        }
        if let intro = ws.programs["intro"], ws.stage(intro) == .proven {
            let since = ws.clearSince(intro).map { " since \(Format.day($0))" } ?? ""
            out.append(TodoItem(id: "always", icon: "arrow.up.forward.circle", tone: Theme.positive,
                                text: "\(intro.name) has been proven\(since). Switch it to always on, with 10% of \(intro.people) kept on today’s rule so the result stays measured.",
                                button: "Decide") { model.go(.programs, program: intro.id) })
        }
        if let wb = ws.programs["winback"], ws.stage(wb) == .draft {
            let sim = ws.simulate(wb)
            out.append(TodoItem(id: "winback", icon: "envelope.open", tone: Theme.neutral,
                                text: "The \(wb.name.lowercased()) draft is ready. Projected \(Format.usdSigned(sim.gain, 2)) per \(wb.person) on the next come-back email to \(Format.int(wb.volume)) people.",
                                button: "Review") { model.go(.programs, program: wb.id) })
        }
        if let sv = ws.programs["saves"], let e = ws.estimate(sv), !e.isClear {
            var when = "a later date"
            if case let .date(d, _)? = ws.likelyClear(sv) { when = Format.dayMaybeYear(d, now: ws.asOf) }
            out.append(TodoItem(id: "saves", icon: "hourglass", tone: Theme.caution,
                                text: "\(sv.name) is \(ws.pilotDays(sv)) days in and not clear yet. At \(Format.int(sv.volume)) \(sv.people) a month it’s likely to clear by \(when).",
                                button: "See why") { model.go(.programs, program: sv.id) })
        }
        return out
    }
}

struct Headline: View {
    let ws: Workspace
    let prog: Program
    let e: Estimate

    var body: some View {
        let gap = e.rateGap
        let less = e.control.givenPerSuccess > 0 ? 1 - e.ignitris.givenPerSuccess / e.control.givenPerSuccess : 0
        Grid(horizontalSpacing: 16, verticalSpacing: 16) {
            GridRow {
                Card(fill: true) {
                    Metric(label: "Extra value from \(prog.name.lowercased())", value: Format.usdSigned(e.total),
                           detail: "95% range \(Format.usdSigned(e.lo * e.nt)) to \(Format.usdSigned(e.hi * e.nt))", tone: Theme.positive)
                }
                Card(fill: true) {
                    Metric(label: "Given per \(prog.successNoun)", value: Format.usd(e.ignitris.givenPerSuccess, 2),
                           detail: "Today’s rule \(Format.usd(e.control.givenPerSuccess, 2)) · \(Format.pct(less, 0)) less")
                }
                Card(fill: true) {
                    Metric(label: prog.success, value: Format.pct(e.ignitris.rate),
                           detail: "Today’s rule \(Format.pct(e.control.rate)) · \(Format.pts(gap.diff))\(gap.withinNoise ? ", within noise" : "")")
                }
                Card(fill: true) {
                    Metric(label: "Ignitris fee to date", value: Format.usd(e.fee(share: ws.meta.feeShare)),
                           detail: "\(Format.pct(ws.meta.feeShare, 0)) of the low end of the range. Nothing is owed unless the range clears zero.")
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ProofCard: View {
    let ws: Workspace
    let prog: Program
    let e: Estimate

    var body: some View {
        let clear = ws.clearSince(prog)
        Card(padding: 22) {
            HStack(alignment: .top, spacing: 32) {
                SectionTitle(title: "Measured against your current rule",
                             detail: "Each point counts only \(prog.people) whose \(prog.mature ?? 14) days were up by that morning, so nothing still in play moves it.\(clear.map { " The whole range has stayed above zero since \(Format.day($0))." } ?? "")")
                HStack(spacing: 28) {
                    Metric(label: "Gain per \(prog.person)", value: Format.usdSigned(e.diff, 2), tone: Theme.positive)
                    Metric(label: "95% range", value: "\(Format.usdSigned(e.lo, 2)) to \(Format.usdSigned(e.hi, 2))")
                }
                .frame(width: 420)
            }
            ProofChart(points: ws.series(prog), clearSince: clear, person: prog.person)
                .padding(.top, 18)
        }
    }
}

struct ProgramList: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Programs")
            Card(padding: 0) {
                ForEach(Array(ws.snapshot.programs.enumerated()), id: \.element.id) { i, prog in
                    if i > 0 { Divider() }
                    Button { model.go(.programs, program: prog.id) } label: {
                        ProgramRow(ws: ws, prog: prog).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct ProgramRow: View {
    let ws: Workspace
    let prog: Program

    var body: some View {
        let stage = ws.stage(prog)
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(prog.name).textStyle(.heading)
                Text(prog.who).textStyle(.label).foregroundStyle(Theme.muted)
            }
            .frame(width: 300, alignment: .leading)
            Chip(text: stage.label, color: Theme.stageColor(stage)).frame(width: 120, alignment: .leading)
            result.frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").foregroundStyle(Theme.faint)
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
    }

    @ViewBuilder private var result: some View {
        if let e = ws.estimate(prog) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(Format.usdSigned(e.diff, 2)) per \(prog.person)").textStyle(.bodyStrong)
                    .foregroundStyle(e.isClear ? Theme.positive : .primary)
                Text(e.isClear
                     ? "Clear\(ws.clearSince(prog).map { " since \(Format.day($0))" } ?? "") · range \(Format.usdSigned(e.lo, 2)) to \(Format.usdSigned(e.hi, 2))"
                     : "Not clear yet · range \(Format.usdSigned(e.lo, 2)) to \(Format.usdSigned(e.hi, 2))")
                    .textStyle(.label).foregroundStyle(Theme.muted)
            }
        } else {
            let sim = ws.simulate(prog)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(Format.usdSigned(sim.gain, 2)) per \(prog.person)").textStyle(.bodyStrong)
                Text("Projected for \(Format.int(prog.volume)) \(prog.people) on the \(prog.volumeLabel)").textStyle(.label).foregroundStyle(Theme.muted)
            }
        }
    }
}
