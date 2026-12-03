import SwiftUI
import IgnitrisCore

/// The first screen: the clubs under watch, what needs a person today, and what Ignitris has proven so far.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace

    var body: some View {
        GeometryReader { geo in
            // The picture and the feed take whatever height is left, so the headline tiles end just above the foot
            // of the window: the whole briefing is on one screen at any window size that has room for it.
            let hero = min(max(geo.size.height - 372 * scale - 14, 404 * min(scale, 1.2)), 640)
            // In a narrow window the feed goes under the picture instead of beside it.
            let narrow = geo.size.width < 860 * min(scale, 1.25)
            Page {
                PageHeader(title: "Today", lede: lede, eyebrow: "Daily briefing") {
                    Text(Format.dateFull(ws.asOf)).textStyle(.data).foregroundStyle(Theme.muted).fixedSize()
                }
                Readouts(ws: ws)
                if narrow {
                    if let intro = ws.programs["intro"], let e = ws.estimate(intro) {
                        Watch(ws: ws, prog: intro, e: e, narrow: true).frame(height: hero + 64 * scale)
                            .railMark(model.vertical.sites.upperFirst)
                    }
                    NeedsYou(ws: ws, open: true)
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        if let intro = ws.programs["intro"], let e = ws.estimate(intro) {
                            Watch(ws: ws, prog: intro, e: e)
                        }
                        NeedsYou(ws: ws).frame(width: 340 * min(scale, 1.2))
                    }
                    .frame(height: hero)
                    .railMark(model.vertical.sites.upperFirst)
                }
                if let intro = ws.programs["intro"], let e = ws.estimate(intro) {
                    Headline(ws: ws, prog: intro, e: e, columns: narrow ? 2 : 4).railMark("Numbers")
                    ProofCard(ws: ws, prog: intro, e: e).railMark("Proof")
                }
                ProgramList(ws: ws, stacked: narrow).railMark("Programs")
            }
        }
    }

    private var lede: String {
        let m = ws.meta, v = model.vertical
        let control = Int((ws.programs["intro"]?.controlShare ?? 0.2) * 100)
        return "\(m.workspace) runs \(Format.plural(ws.meta.clubs.count, v.site, v.sites)). Ignitris decides who gets an intro offer or a save offer, and keeps a random \(control)% of people on today’s offer, so every result is measured against it."
    }
}

/// A row of counts under the title: the size of what Ignitris is watching.
private struct Readouts: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        let rows = ws.actionRows
        // The counts go on to a second line when the window is narrow or the text is large. None is ever cut.
        ChipFlow(spacing: 8) {
            StatChip(value: "\(ws.meta.clubs.count)", label: model.vertical.sites)
            StatChip(value: Format.int(Double(ws.meta.members)), label: model.vertical.customers)
            StatChip(value: "\(ws.snapshot.people.count)", label: "people with an open offer")
            StatChip(value: "\(rows.filter { $0.status == .scheduled }.count)", label: "offers going out at \(Format.sendTime)", tone: Theme.positive)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The picture of the group: every location as a slab around Ignitris, as tall as the extra value proven there.
/// Nothing lies on the drawing: the count of locations doing well is a chip in the corner that opens the full
/// table, and the total stands at the foot.
private struct Watch: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let prog: Program
    let e: Estimate
    /// In a narrow window the drawing starts below the caption and the chip, so its name plates never meet them.
    var narrow = false

    var body: some View {
        let rows = (prog.byClub ?? []).compactMap { c in prog.estimate(club: c).map { (c.club, $0) } }
        let clubs = rows.map { ClubField.Club(name: $0.0, value: $0.1.total, caption: Format.usdSigned($0.1.total)) }
        let best = rows.max { $0.1.total < $1.1.total }
        let up = rows.filter { $0.1.diff > 0 }.count
        let site = model.vertical.site, sites = model.vertical.sites
        ZStack {
            DrawingGrid(pitch: 44, strength: 0.9)
            ClubField(clubs: clubs, marked: best?.0, anchor: UnitPoint(x: narrow ? 0.68 : 0.61, y: 0.44), topInset: narrow ? 62 * scale : 0)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 9) {
                            EyebrowTick()
                            Text("\(sites) under watch").eyebrow(Theme.muted)
                        }
                        Text("Taller means more extra value.\nPoint at one to read it.")
                            .textStyle(.small).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if !rows.isEmpty {
                        Button { model.go(.programs, program: prog.id) } label: {
                            HStack(spacing: 10) {
                                RingGauge(share: Double(up) / Double(max(rows.count, 1)), size: 38 * min(scale, 1.2), line: 3.5) {
                                    Text("\(up)").font(.system(size: 13 * min(scale, 1.2), weight: .semibold)).monospacedDigit().foregroundStyle(Theme.text)
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("of \(rows.count) \(sites) ahead").textStyle(.label).foregroundStyle(Theme.text)
                                    Text("See \(site) by \(site)").textStyle(.small).foregroundStyle(Theme.muted)
                                }
                                CornerArrow()
                            }
                            .padding(.leading, 9).padding(.trailing, 10).padding(.vertical, 8)
                            .glass(radius: 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("\(up) of \(rows.count) \(sites) are ahead of today’s offer. Click to see every \(site).")
                        .accessibilityLabel("\(up) of \(rows.count) \(sites) are ahead. See \(site) by \(site).")
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Extra value from \(prog.name.lowercased())").eyebrow()
                    Numeral(Format.usdSigned(e.total), style: .hero, tone: Theme.text)
                    RangeRule(low: e.lo * e.nt, value: e.total, high: e.hi * e.nt)
                        .padding(.top, 2).padding(.bottom, 5)
                    Text("Whole group · likely between \(Format.usdSigned(e.lo * e.nt)) and \(Format.usdSigned(e.hi * e.nt))".keepAmountsTogether)
                        .textStyle(.label).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 330 * min(scale, 1.25), alignment: .leading)
                .help("Measured across the whole group. Each \(site) is also measured on its own, so the \(sites) don’t add up exactly to this total.")
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .panel()
    }
}

struct TodoItem: Identifiable {
    let id: String
    let icon: String
    let tone: Color
    let kicker: String
    /// A few words for when the note is shown as one line.
    let short: String
    let text: String
    let button: String
    let go: () -> Void
}

/// What is waiting on a person, as a feed down the side. Every item is always in sight: as many as fit are written
/// out in full, and the rest are one line each that opens the same place. Nothing is cut off and nothing scrolls
/// unless the window is too small even for that.
struct NeedsYou: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    /// With no fixed height (the feed has the full width of a narrow window), every note is written out.
    var open = false

    var body: some View {
        let items = self.items
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Needs you").textStyle(.title).foregroundStyle(Theme.text)
                Spacer()
                if !items.isEmpty {
                    Text("\(items.count)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Theme.tangerine, in: Capsule())
                        .accessibilityLabel(Format.plural(items.count, "item", "items"))
                }
            }
            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 12)
            if items.isEmpty {
                Text("Nothing is waiting on you.").textStyle(.body).foregroundStyle(Theme.muted).padding(18)
                if !open { Spacer(minLength: 0) }
            } else if open {
                notes(items, full: items.count).padding(.horizontal, 10).padding(.bottom, 10)
            } else {
                // The most notes that fit written out in full; the rest as one line each.
                ViewThatFits(in: .vertical) {
                    ForEach(Array(stride(from: items.count, through: 0, by: -1)), id: \.self) { n in
                        notes(items, full: n).padding(.horizontal, 10).padding(.bottom, 10)
                    }
                    ScrollView { notes(items, full: 0).padding(.horizontal, 10).padding(.bottom, 10) }
                        .scrollContentBackground(.hidden)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: open ? nil : .infinity, alignment: .top)
        .panel()
    }

    private func notes(_ items: [TodoItem], full n: Int) -> some View {
        VStack(spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                if i < n {
                    FeedNote(icon: it.icon, tone: it.tone, kicker: it.kicker, text: it.text, lifted: i == 0) {
                        Button(it.button, action: it.go).controlSize(.small)
                            .buttonStyle(i == 0 ? .primaryAction : .secondaryAction)
                    }
                } else {
                    FeedLine(icon: it.icon, tone: it.tone, text: it.short, hint: it.text, action: it.go)
                }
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
            out.append(TodoItem(id: "approve", icon: "checkmark.seal", tone: Theme.tangerine, kicker: "Before \(Format.sendTime)", short: "\(Format.plural(pend, "offer needs", "offers need")) a yes",
                                text: "\(Format.plural(pend, "offer is", "offers are")) over \(over) and need\(pend == 1 ? "s" : "") a manager’s yes before the next \(Format.sendTime) send. If nobody decides, the best offer under \(over) goes out instead.",
                                button: "Review Offers") { model.go(.approvals, approvals: .approval) })
        }
        if calls > 0 {
            out.append(TodoItem(id: "calls", icon: "phone", tone: Theme.butter, kicker: "Call list", short: "\(Format.plural(calls, model.vertical.customer, model.vertical.customers)) to call",
                                text: "\(Format.plural(calls, model.vertical.customer, model.vertical.customers)) asked to cancel online overnight. They’re on this morning’s call list with the offer to make.",
                                button: "Open Call List") { model.go(.approvals, approvals: .call) })
        }
        if let intro = ws.programs["intro"], ws.stage(intro) == .proven {
            let since = ws.clearSince(intro).map { " since \(Format.day($0))" } ?? ""
            out.append(TodoItem(id: "always", icon: "arrow.up.forward.circle", tone: Theme.positive, kicker: "Proven", short: "\(intro.name) is proven",
                                text: "The \(intro.name.lowercased()) program has been proven\(since). Switch it to always on, with 10% of \(intro.people) kept on today’s offer so the result stays measured.",
                                button: "Decide") { model.go(.programs, program: intro.id) })
        }
        if let wb = ws.programs["winback"], ws.stage(wb) == .draft {
            let sim = ws.simulate(wb)
            out.append(TodoItem(id: "winback", icon: "envelope.open", tone: Theme.lilac, kicker: "Draft ready", short: "\(wb.name) draft is ready",
                                text: "The \(wb.name.lowercased()) draft is ready. It is projected to earn \(Format.usdSigned(sim.gain, 2)) per \(wb.person) on the next come-back email to \(Format.int(wb.volume)) people.",
                                button: "Review") { model.go(.programs, program: wb.id) })
        }
        if let sv = ws.programs["saves"], let e = ws.estimate(sv), !e.isClear {
            var when = "a later date"
            if case let .date(d, _)? = ws.likelyClear(sv) { when = Format.dayMaybeYear(d, now: ws.asOf) }
            out.append(TodoItem(id: "saves", icon: "hourglass", tone: Theme.signal, kicker: "Not proven yet", short: "\(sv.name) is not proven yet",
                                text: "\(sv.name) is \(ws.pilotDays(sv)) days in and not proven yet. At \(Format.int(sv.volume)) \(sv.people) a month it’s likely to be proven by \(when).",
                                button: "See Why") { model.go(.programs, program: sv.id) })
        }
        return out
    }
}

/// The numbers that matter most, on colour tiles.
struct Headline: View {
    let ws: Workspace
    let prog: Program
    let e: Estimate
    /// Four in a row, or two rows of two in a narrow window.
    var columns = 4

    var body: some View {
        let gap = e.rateGap
        let less = e.control.givenPerSuccess > 0 ? 1 - e.ignitris.givenPerSuccess / e.control.givenPerSuccess : 0
        let gain = StatTile(label: "Gain per \(prog.person)", value: Format.usdSigned(e.diff, 2),
                            detail: "Likely between \(Format.usdSigned(e.lo, 2)) and \(Format.usdSigned(e.hi, 2))", tone: Theme.lime, icon: "arrow.up.right")
        let given = StatTile(label: "Given per \(prog.successNoun)", value: Format.usd(e.ignitris.givenPerSuccess, 2),
                             detail: "Today’s offer \(Format.usd(e.control.givenPerSuccess, 2)) · \(Format.pct(less, 0)) less", tone: Theme.butter, icon: "gift") {
            InkBar(share: e.control.givenPerSuccess > 0 ? e.ignitris.givenPerSuccess / e.control.givenPerSuccess : 0).padding(.top, 10)
        }
        let rate = StatTile(label: prog.success, value: Format.pct(e.ignitris.rate),
                            detail: "Today’s offer \(Format.pct(e.control.rate)) · \(gap.withinNoise ? "too close to call" : Format.pts(gap.diff))", tone: Theme.sky, icon: "person.badge.plus")
        let fee = StatTile(label: "Ignitris fee to date", value: Format.usd(e.fee(share: ws.meta.feeShare)),
                           detail: "\(Format.pct(ws.meta.feeShare, 0)) of the low end of the likely gain. Nothing is owed until a gain is proven.", tone: Theme.lilac, icon: "creditcard")
        Group {
            if columns >= 4 {
                HStack(spacing: 14) { gain; given; rate; fee }
            } else {
                VStack(spacing: 14) {
                    HStack(spacing: 14) { gain; given }.fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 14) { rate; fee }.fixedSize(horizontal: false, vertical: true)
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
        let title = SectionTitle(title: "Measured against today’s offer",
                                 detail: "Each point counts only \(prog.people) whose \(prog.mature ?? 14) days were up by that morning, so nothing still in play moves it.\(clear.map { " The whole likely range has stayed above zero since \(Format.day($0))." } ?? "")")
        Card(padding: 22) {
            // What the tiles above don't say: how many people stand behind the number. Beside the title when there
            // is room, under it when there isn't.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 32) {
                    // A wrapped paragraph's natural width is one long line, so it is given a modest one to be judged by.
                    title.frame(minWidth: 300, idealWidth: 380, maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 28) { counts(clear) }.fixedSize()
                }
                VStack(alignment: .leading, spacing: 16) {
                    title
                    ChipFlow(spacing: 24) { counts(clear) }
                }
            }
            ProofChart(points: ws.series(prog), clearSince: clear, person: prog.person)
                .padding(.top, 18)
        }
    }

    @ViewBuilder private func counts(_ clear: Date?) -> some View {
        Metric(label: "\(prog.people.upperFirst) Ignitris decided for", value: Format.int(e.nt)).fixedSize()
        Metric(label: "Kept on today’s offer", value: Format.int(e.nc)).fixedSize()
        if let clear { Metric(label: "Proven since", value: Format.day(clear), tone: Theme.positive).fixedSize() }
    }
}

/// The programs, side by side: each one's stage, its gain so far, and the shape of that gain over time.
struct ProgramList: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    /// One under the other, for a narrow window.
    var stacked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Programs")
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
            layout {
                ForEach(ws.snapshot.programs) { prog in
                    Button { model.go(.programs, program: prog.id) } label: {
                        ProgramTile(ws: ws, prog: prog).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ProgramTile: View {
    let ws: Workspace
    let prog: Program

    var body: some View {
        let stage = ws.stage(prog)
        let tone = Theme.stageColor(stage)
        let e = ws.estimate(prog)
        let series = ws.series(prog).map(\.estimate.diff)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Chip(text: stage.label, color: tone)
                Spacer()
                CornerArrow()
            }
            Text(prog.name).textStyle(.title).foregroundStyle(Theme.text).padding(.top, 14)
            Text(prog.who).textStyle(.label).foregroundStyle(Theme.muted).lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 3)
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Numeral(Format.usdSigned(e?.diff ?? ws.simulate(prog).gain, 2), style: .bigMetric,
                        tone: e?.isClear == true ? Theme.positive : Theme.text)
                Text("per \(prog.person)").textStyle(.label).foregroundStyle(Theme.muted)
            }
            .padding(.top, 14)
            Group {
                if series.count > 2 {
                    Sparkline(values: series, tone: e?.isClear == true ? Theme.positive : Theme.text, rule: 0)
                } else {
                    // Nothing measured yet: an empty track where the line will be.
                    Rectangle().fill(.clear)
                        .overlay(alignment: .center) {
                            Rectangle().fill(.white.opacity(0.14)).frame(height: 1)
                                .mask(LinearGradient(colors: [.clear, .white, .clear], startPoint: .leading, endPoint: .trailing))
                        }
                }
            }
            .frame(height: 46).padding(.top, 10)
            Text(caption(e)).textStyle(.small).foregroundStyle(Theme.muted).lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel()
    }

    private func caption(_ e: Estimate?) -> String {
        if let e {
            let range = "likely between \(Format.usdSigned(e.lo, 2)) and \(Format.usdSigned(e.hi, 2))"
            return (e.isClear
                    ? "Proven\(ws.clearSince(prog).map { " since \(Format.day($0))" } ?? "") · \(range)"
                    : "Not proven yet · \(range)").keepAmountsTogether
        }
        return "Projected for \(Format.int(prog.volume)) \(prog.people) on the \(prog.volumeLabel)"
    }
}
