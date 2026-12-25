import SwiftUI
import IgnitrisCore

/// What outreach has led to, over a stretch of time and at one location or all of them.
struct ResultsPage: View {
    @Environment(AppModel.self) private var model
    let desk: GymDesk
    @State private var over: String?

    private var from: String? { desk.span.map(desk.since) }
    private var r: DailyResults { desk.results(at: desk.at, from: from) }
    private func mark(_ m: (String, String) -> MemberFilter.Mark) -> MemberFilter { MemberFilter(marks: [m(from ?? "0001-01-01", desk.today)]) }

    var body: some View {
        // Whether there is anything to say is asked of everything done so far, not of the time chosen.
        if DailySays.stage(desk.results) == .results {
            DeskPage(title: "Results", under: under) { tools } content: {
                numbers
                trend
                SideBySide(first: 360, second: 340, gap: 40, even: true) { helped; latest }
                if desk.at == nil, desk.tallies.count > 1 { places }
            }
        } else { empty(desk.results) }
    }

    private var under: String { (desk.practice ? "Made up for the demo. " : "") + "\(desk.at ?? "All locations"). Who came back is as of your member list from \(DailyWords.long(desk.results.listDay ?? desk.read.day))." }

    private var tools: some View {
        HStack(spacing: 8) {
            PaperPicker(name: "Time", options: [(Optional(30), "Last 30 days"), (90, "Last 90 days"), (365, "Last 12 months"), (nil, "Everything")], choice: Binding(get: { desk.span }, set: { desk.span = $0 }), fill: false, small: true)
            Button("Export") { model.exportResults() }.buttonStyle(PaperButton(kind: .alt, small: true)).help("Saves the totals for each location as a spreadsheet. No names are in it.").uiTarget("desk:export results")
            Menu { Button("Export every contact, with names…") { model.exportSent() } } label: { Text("More") }.menuStyle(.button).buttonStyle(PaperButton(kind: .alt, small: true)).fixedSize()
            if desk.practice, desk.today == model.day { Button(desk.working ? "Making them…" : "Skip ahead 4 weeks") { desk.skipAhead() }.buttonStyle(PaperButton(kind: .alt, small: true)).disabled(desk.working || desk.sendingCount > 0).help("Shows the demo after four more weeks").uiTarget("desk:ahead") }
        }
        .fixedSize()
    }

    // MARK: Numbers

    private var numbers: some View {
        let r = r, back = desk.count(mark { .back(from: $0, to: $1) }.at(desk.at))
        return VStack(alignment: .leading, spacing: 8) {
            Figures {
                figure(mark { .contacted(from: $0, to: $1) }, "Contacted", r.wroteEver > r.contacted ? "\(Format.int(Double(r.wroteEver - r.contacted))) too lately to tell" : "all checked on a newer list", "contacted")
                CountFigure(value: back, label: "Came back", under: r.contacted > 0 ? "\(DailySays.percent(r.back, of: r.contacted)) of \(Format.int(Double(r.contacted))) checked" : "") { desk.open(mark { .back(from: $0, to: $1) }) }.uiTarget("desk:result back")
                figure(mark { .emailed(from: $0, to: $1) }, "Emailed", "", "emailed")
                figure(mark { .called(from: $0, to: $1) }, "Called", "", "called")
                figure(mark { .skipped(from: $0, to: $1) }, "Skipped", "not contacted", "skipped")
            }
            Text("Came back means a visit, or joining again, within \(DailyBook.window) days of being contacted. Some would have come back anyway.").paper(13, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func figure(_ f: MemberFilter, _ label: String, _ under: String, _ target: String) -> some View {
        CountFigure(value: desk.count(f.at(desk.at)), label: label, under: under) { desk.open(f) }.uiTarget("desk:result \(target)")
    }

    // MARK: By week

    private var weeks: [DailyWeek] { desk.book.weeks(at: desk.at, until: desk.today, count: min(26, max(5, ((desk.span ?? 182) + 6) / 7))) }

    private var trend: some View {
        let w = weeks, top = max(1, w.map(\.contacted).max() ?? 1), some = w.contains { $0.contacted > 0 }, hit = w.first { $0.id == over }
        return Section_(title: "By week contacted") {
            HStack(spacing: 16) {
                key(Paper.blue, "Came back"); key(Self.rest, "Not back, or not known yet")
            }
        } content: {
            if some {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .bottom, spacing: w.count > 16 ? 5 : 10) {
                        ForEach(w) { k in column(k, top) }
                    }
                    .frame(height: 132)
                    Rectangle().fill(Paper.lineStrong).frame(height: 1)
                    HStack(spacing: w.count > 16 ? 5 : 10) {
                        ForEach(Array(w.enumerated()), id: \.element.id) { i, k in
                            Color.clear.frame(height: 16).frame(maxWidth: .infinity).overlay(alignment: .leading) {
                                if i % max(1, w.count / 6) == 0 { Text(DailyWords.short(k.start)).paper(12, .regular, Paper.muted).fixedSize() }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    Text(hit.map { "Week of \(DailyWords.long($0.start)): \($0.contacted) contacted, \($0.back) back so far" } ?? "The newest weeks fill in as you add newer lists.").paper(13, hit == nil ? .regular : .medium, hit == nil ? Paper.muted : Paper.ink)
                }
            } else { Text("Nobody was contacted in this time.").paper(14, .regular, Paper.muted) }
        }
    }

    static let rest = Color(fixed: 0x8796AC)

    private func key(_ c: Color, _ t: String) -> some View { HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(c).frame(width: 10, height: 10); Text(t).paper(13, .regular, Paper.second) } }

    private func column(_ k: DailyWeek, _ top: Int) -> some View {
        let h: (Int) -> CGFloat = { CGFloat($0) / CGFloat(top) * 108 }, rest = k.contacted - k.back
        return Button { desk.open(MemberFilter(marks: [.contacted(from: k.start, to: DayNumber.of(k.start).map { DayNumber.text($0 + 6) } ?? k.start)])) } label: {
            VStack(spacing: 2) {
                Spacer(minLength: 0)
                if k.contacted > 0, k.contacted == top || over == k.id { Text("\(k.contacted)").paper(12, .medium, Paper.second).fixedSize() }
                if rest > 0 { UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(Self.rest).frame(height: max(2, h(rest) - (k.back > 0 ? 2 : 0))) }
                if k.back > 0 { UnevenRoundedRectangle(topLeadingRadius: rest > 0 ? 0 : 4, topTrailingRadius: rest > 0 ? 0 : 4).fill(Paper.blue).frame(height: max(2, h(k.back))) }
            }
            .frame(maxWidth: 44).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .opacity(over == nil || over == k.id ? 1 : 0.55).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(k.contacted == 0).onHover { over = $0 ? k.id : over == k.id ? nil : over }.uiTarget("desk:week \(k.start)")
        .accessibilityLabel("Week of \(DailyWords.long(k.start)): \(k.contacted) contacted, \(k.back) back")
    }

    // MARK: Did it help

    private var helped: some View {
        let r = r
        return Section_(title: "Did outreach help?") {
            VStack(alignment: .leading, spacing: 14) {
                if r.wrote > 0 {
                    line(DailySays.picked(r), DailySays.share(r.wroteBack, of: r.wrote), r.rate, Paper.blue)
                    if r.alone > 0 { line(DailySays.leftOut(r), DailySays.share(r.aloneBack, of: r.alone), r.aloneRate, Paper.barGrey) }
                }
                Text(DailySays.answer(r)).paper(15, .medium, leading: 3).fixedSize(horizontal: false, vertical: true)
                if r.wrote > 0, r.alone > 0 { Text(DailySays.method(r)).paper(13.5, .regular, Paper.muted, leading: 3).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }

    private func line(_ who: String, _ share: String, _ rate: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(who).paper(14, .regular, Paper.second).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) { Bar(share: rate, color: color, track: Paper.quiet); Text(share).paper(14, .medium).fixedSize() }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Who

    private var latest: some View {
        let r = r, seen = mark { .back(from: $0, to: $1) }
        return Section_(title: "Who came back", under: r.latest.count > 6 ? "latest 6" : "") {
            if r.latest.count > 6 { Button("See all \(Format.int(Double(desk.count(seen.at(desk.at)))))") { desk.open(seen) }.buttonStyle(PaperLink(size: 14)).padding(.vertical, -10) }
        } content: {
            VStack(spacing: 0) {
                ForEach(r.latest.prefix(6)) { p in
                    Hair()
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.name).paper(14.5, .medium).lineLimit(1)
                            Text([DailySays.latestLine(p, today: desk.today), desk.at == nil ? p.club : ""].filter { !$0.isEmpty }.joined(separator: ", ")).paper(13.5, .regular, Paper.muted).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(DailySays.latestDay(p, today: desk.today)).paper(14, .regular, Paper.second).lineLimit(1).fixedSize()
                    }
                    .padding(.vertical, 7).accessibilityElement(children: .combine)
                }
                Hair()
                if r.latest.isEmpty { Text("Nobody contacted in this time shows a visit since.").paper(14, .regular, Paper.muted).padding(.vertical, 16) }
            }
        }
    }

    // MARK: Each location

    private var places: some View {
        Section_(title: "By location") {
            Button("Compare locations") { desk.page = .places }.buttonStyle(PaperLink(size: 14)).padding(.vertical, -10)
        } content: {
            VStack(spacing: 0) {
                HStack(spacing: 14) { ColumnHead(text: "Location"); ColumnHead(text: "Contacted", right: true).frame(width: 80); ColumnHead(text: "Checked", right: true).frame(width: 80); ColumnHead(text: "Came back", right: true).frame(width: 80); ColumnHead(text: "Share back", right: true).frame(width: 80) }.padding(.bottom, 6)
                ForEach(desk.tallies) { t in
                    let x = desk.results(at: t.club, from: from), c = mark { .contacted(from: $0, to: $1) }, b = mark { .back(from: $0, to: $1) }
                    Hair()
                    HStack(spacing: 14) {
                        PlaceLink(name: t.club.isEmpty ? "No location listed" : t.club) { desk.show(at: t.club) }.uiTarget("desk:results at \(t.club)")
                        CountLink(value: desk.count(c.at(t.club))) { desk.open(c, at: t.club) }.frame(width: 80)
                        Text("\(x.contacted)").paper(14.5, .regular, Paper.second).frame(width: 80, alignment: .trailing)
                        CountLink(value: desk.count(b.at(t.club))) { desk.open(b, at: t.club) }.frame(width: 80)
                        Text(x.contacted > 0 ? DailySays.percent(x.back, of: x.contacted) : "–").paper(14.5).frame(width: 80, alignment: .trailing)
                    }
                    .frame(minHeight: 36)
                }
                Hair()
            }
            Text("A share from under 30 people is mostly luck.").paper(13, .regular, Paper.muted)
        }
    }

    // MARK: Nothing yet

    private func empty(_ r: DailyResults) -> some View {
        let stage = DailySays.stage(r)
        return VStack(alignment: .leading, spacing: 14) {
            Text(DailySays.resultsTitle(r)).paper(28).accessibilityAddTraits(.isHeader).fixedSize(horizontal: false, vertical: true)
            Text(DailySays.resultsMeaning(r, today: desk.today)).paper(16, .regular, Paper.second, leading: 5).frame(maxWidth: 520, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                if stage == .waiting, !desk.practice {
                    Button("Add a new list") { model.chooseLists() }.buttonStyle(PaperButton(small: true)).keyboardShortcut(.defaultAction)
                } else if desk.openToday > 0 {
                    Button("Open today’s outreach") { desk.write() }.buttonStyle(PaperButton(small: true)).keyboardShortcut(.defaultAction).uiTarget("desk:results write")
                } else if stage != .waiting {
                    Button("Open Playbooks") { desk.page = .playbooks }.buttonStyle(PaperButton(small: true)).uiTarget("desk:results playbooks")
                }
                if desk.practice {
                    Button(desk.working ? "Making them…" : "Show sample results") { desk.skipAhead() }.buttonStyle(PaperButton(kind: .alt, small: true)).disabled(desk.working || desk.sendingCount > 0).uiTarget("desk:ahead")
                }
            }
            .padding(.top, 4)
            if desk.practice { Text("Made up: four weeks of outreach to 20 people a day.").paper(14, .regular, Paper.muted) }
        }
        .padding(.horizontal, 32).padding(.top, 28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
