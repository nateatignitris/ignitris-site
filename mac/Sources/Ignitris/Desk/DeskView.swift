import SwiftUI
import IgnitrisCore

/// A gym: its name, the three pages along the top, and the one that is open.
struct DeskView: View {
    @Environment(AppModel.self) private var model
    let desk: GymDesk
    @State private var over = false

    var body: some View {
        ZStack {
            Paper.ground.ignoresSafeArea()
            if model.intake.step != .start {
                StartFlow().transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    header
                    Group {
                        switch desk.page {
                        case .leaving: LeavingPage(desk: desk)
                        case .write: WritePage(desk: desk)
                        case .back: BackPage(desk: desk)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .overlay { if over { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Paper.blue, lineWidth: 4).padding(8).allowsHitTesting(false) } }
                .overlay(alignment: .bottom) {
                    // Write today says it beside its buttons.
                    if desk.page != .write, let stuck = desk.stuck { StuckStrip(desk: desk, stuck: stuck).frame(maxWidth: 760).padding(24) }
                }
                .takesLists(desk.practice ? .constant(false) : $over)
                .disabled(desk.ask != nil)
            }
            if let ask = desk.ask { AskOver(desk: desk, ask: ask).transition(.opacity) }
        }
        // The header takes the title bar's place: the window's own three buttons sit beside the gym's name.
        .ignoresSafeArea(.container, edges: .top)
        .animation(.easeOut(duration: 0.16), value: desk.ask)
        .animation(.easeOut(duration: 0.25), value: model.intake.step == .start)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in desk.newDay() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in desk.newDay() }
    }

    private var header: some View {
        HStack(spacing: 20) {
            HStack(spacing: 12) {
                EyesMark(size: 30, glow: 0, spot: .topBar)
                Text(desk.settings.gym).paper(17, .medium).lineLimit(1)
            }
            // Clear of the window's own three buttons.
            .padding(.leading, 66)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                ForEach(GymDesk.Page.allCases) { p in Tab(title: title(p), on: desk.page == p) { go(p) }.uiTarget("desk:tab \(p.rawValue)") }
            }
            .padding(4).background(Paper.track, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .fixedSize()
            HStack(spacing: 18) {
                if desk.practice {
                    Text("Practice gym").paper(15, .regular, Paper.muted)
                    Button("Leave") { model.leavePractice() }.buttonStyle(PaperLink()).uiTarget("desk:leave")
                } else {
                    Button("Your gym’s details") { desk.ask = .details }.buttonStyle(PaperLink()).uiTarget("desk:details")
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 28).frame(height: 76)
    }

    private func title(_ p: GymDesk.Page) -> String { p == .write && desk.openToday > 0 ? "Write today (\(desk.openToday))" : p.title }
    private func go(_ p: GymDesk.Page) { if p == .write { if desk.page != .write { desk.write(desk.place) } } else { desk.page = p } }

    private struct Tab: View {
        let title: String, on: Bool, go: () -> Void
        @Environment(\.textScale) private var scale
        @State private var hover = false
        @FocusState private var focused: Bool
        var body: some View {
            Button(action: go) {
                Text(title).font(.ig(15.5 * scale, .medium)).monospacedDigit().foregroundStyle(on || hover ? Paper.ink : Color(fixed: 0x4A576C)).lineLimit(1)
                    .padding(.horizontal, 20).frame(minHeight: 42)
                    .background(on ? Paper.sheet : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain).focused($focused).ring(focused, radius: 10).onHover { hover = $0 }
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

/// Two halves side by side: what it means on the left, the list it comes from on the right.
private struct Halves<L: View, R: View>: View {
    @ViewBuilder var left: L
    @ViewBuilder var right: R
    var body: some View {
        GeometryReader { g in
            let w = min(1200, g.size.width - 56), gap: CGFloat = g.size.width < 1200 ? 48 : 72
            ScrollView {
                HStack(alignment: .center, spacing: gap) {
                    left.frame(width: (w - gap) * 5 / 12, alignment: .leading)
                    right.frame(width: (w - gap) * 7 / 12)
                }
                .padding(.top, 16).padding(.bottom, 48)
                .frame(maxWidth: .infinity, minHeight: g.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

// MARK: Who's leaving

struct LeavingPage: View {
    @Environment(AppModel.self) private var model
    let desk: GymDesk

    private var pool: DailyPool { desk.pool }
    private var s: DailySettings { desk.settings }

    var body: some View {
        Halves { left } right: { places }
    }

    private var left: some View {
        let n = pool.quietCount
        return VStack(alignment: .leading, spacing: 22) {
            Text(n == 0 ? "Nobody has stopped coming in." : "\(Format.plural(n, "member has", "members have")) stopped coming in.")
                .paper(46, leading: 1).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if n > 0 {
                (Text(n == 1 ? "They still pay you " : "They still pay you ") + Text((s.samePrice ? "" : "about ") + Format.usd(Double(n) * s.dues) + " a month").font(.ig(19 * scale, .semibold)).foregroundStyle(Paper.ink)
                    + Text(". Members who stop coming are usually the next to cancel."))
                    .paper(19, .regular, Paper.second, leading: 6).fixedSize(horizontal: false, vertical: true)
            }
            Text(counted).paper(16, .regular, Paper.muted, leading: 5).fixedSize(horizontal: false, vertical: true)
            if desk.openToday > 0 {
                Button("Write to today’s \(desk.openToday)") { desk.write() }.buttonStyle(PaperButton()).keyboardShortcut(.defaultAction).uiTarget("desk:write")
            } else {
                Text(desk.dayPlan.people.isEmpty ? "Nobody to write to today." : "You’ve written to everyone for today.").paper(17, .medium)
            }
            if !desk.practice, let new = pool.unplaced.first { whichState(new) }
            if let q = quitLine {
                Text(q).paper(16, .regular, Paper.muted, leading: 5).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 20)
                    .overlay(alignment: .top) { Rectangle().fill(Paper.lineStrong).frame(height: 1) }
            }
        }
    }
    @Environment(\.textScale) private var scale

    /// A location the gym was never asked about: a new one, in most lists.
    private func whichState(_ club: String) -> some View {
        let more = pool.unplaced.count - 1
        return VStack(alignment: .leading, spacing: 10) {
            Text("Which state is \(club) in?").paper(17, .medium)
            Text("Some states have rules about gym discounts. Until you say, we won’t write to people who quit there." + (more > 0 ? " \(more) more to ask after this." : ""))
                .paper(15, .regular, Paper.second, leading: 3).fixedSize(horizontal: false, vertical: true)
            PaperPicker(name: "State for \(club)", options: AskPage.states, choice: Binding(get: { "" }, set: { desk.setState($0, of: club) }), placeholder: "Choose its state", fill: false)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(Paper.cautionFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var counted: String {
        var out = "That’s \(Format.int(Double(pool.quietCount))) of your \(Format.plural(pool.members, "member", "members")). We count anyone not in for a month, or two weeks if they’re new."
        if pool.overAYear > 0 { out += " Another \(Format.int(Double(pool.overAYear))) haven’t been in for over a year. We leave them be: an email mostly reminds them to cancel." }
        if pool.noVisit * 20 > pool.members { out += " \(Format.int(Double(pool.noVisit))) have no last visit in your list, so we can’t tell." }
        return out
    }

    private var quitLine: String? {
        guard pool.quitCount > 0 else { return pool.members > 0 ? "Your list has only current members in it. Put past members in the next one, and you can ask them back too." : nil }
        var out = "Another \(Format.int(Double(pool.quitCount))) quit in the last year. The likeliest to say yes get one email each, \(s.half ? "with their first month back at half price" : "asking them back")."
        let held = pool.byLaw.values.reduce(0, +)
        if held > 0 { out += " We leave out \(Format.int(Double(held))) in \(StateRules.list(pool.byLaw.keys.sorted())), where a gym’s discounts must be open to everyone." }
        return out
    }

    private var places: some View {
        let most = Double(pool.places.map(\.count).max() ?? 1), many = pool.places.count > 7
        return VStack(spacing: 0) {
            HStack { Text("Location"); Spacer(); Text("Paying a month").padding(.trailing, 26) }
                .paper(15, .regular, Paper.muted).padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 12)
            let rows = VStack(spacing: 0) {
                ForEach(pool.places) { l in
                    Button { desk.write(l.name) } label: {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(desk.named(l.name)).paper(17, .medium).lineLimit(1)
                                Text(l.count == 1 ? "1 person" : "\(Format.int(Double(l.count))) people").paper(15, .regular, Paper.muted).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(Format.usd(Double(l.count) * s.dues)).paper(17, .medium)
                                Chevron().alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                            }
                            Bar(share: Double(l.count) / most).padding(.trailing, 26)
                        }
                        .padding(.vertical, 13).padding(.horizontal, 20)
                    }
                    .buttonStyle(PaperRow()).uiTarget("desk:place \(l.name)")
                    .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
                    .accessibilityLabel("\(desk.named(l.name)), \(l.count) people. Write to them")
                }
            }
            if many { ScrollView { rows }.frame(height: 7.5 * 61) } else { rows }
            if pool.places.isEmpty { Text("Everyone has been in lately.").paper(16, .regular, Paper.muted).padding(.vertical, 40) }
            HStack(spacing: 16) {
                Text(from).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Bring in a newer list") { desk.practice ? (desk.page = .back) : model.chooseLists() }.buttonStyle(PaperLink())
            }
            .paper(15, .regular, Paper.muted).padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 2)
        }
        .padding(.top, 20).padding(.horizontal, 12).padding(.bottom, 12)
        .sheet()
    }

    private var from: String {
        let age = desk.listAge
        if age <= 0 { return "From the list you brought in today. Next one Monday." }
        if age > 9 { return "From a list \(age) days old. Time for a newer one." }
        return "From your list of \(DailyWords.long(desk.read.day)). Next one Monday."
    }
}

// MARK: Who came back

struct BackPage: View {
    @Environment(AppModel.self) private var model
    let desk: GymDesk

    var body: some View {
        let r = desk.results
        if r.listDay == nil || r.wroteEver == 0 { empty(r) } else { Halves { left(r) } right: { latest(r) } }
    }

    private func empty(_ r: DailyResults) -> some View {
        VStack(spacing: 20) {
            Text("Nobody to show yet.").paper(42).accessibilityAddTraits(.isHeader)
            Text("Bring in a new member list each Monday. We check who has been in since you wrote to them, and show them here.")
                .paper(19, .regular, Paper.second, leading: 6).frame(maxWidth: 540).fixedSize(horizontal: false, vertical: true)
            if desk.practice {
                Button(desk.working ? "Skipping ahead…" : "Skip ahead four weeks") { desk.skipAhead() }.buttonStyle(PaperButton()).uiTarget("desk:ahead").keyboardShortcut(.defaultAction).disabled(desk.working)
                Text("Only the practice gym can skip ahead. It goes on as if you had written to your 20 every day.").paper(15, .regular, Paper.muted)
            } else if r.wroteEver == 0 {
                Button("Write to today’s \(desk.openToday)") { desk.write() }.buttonStyle(PaperButton()).keyboardShortcut(.defaultAction).disabled(desk.openToday == 0)
            } else {
                Button("Bring in a newer list") { model.chooseLists() }.buttonStyle(PaperButton()).keyboardShortcut(.defaultAction)
                Text("You’ve written to \(Format.plural(r.wroteEver, "person", "people")) so far. Your next list is due \(DailyWords.long(DailyWords.nextMonday(desk.today))).").paper(15, .regular, Paper.muted)
            }
        }
        .multilineTextAlignment(.center).padding(.horizontal, 28).padding(.bottom, 60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func left(_ r: DailyResults) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(r.back == 0 ? "Nobody has come back yet." : "\(Format.plural(r.back, "member", "members")) came back in.")
                .paper(46, leading: 1).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            answer(r).paper(19, .regular, Paper.second, leading: 6).fixedSize(horizontal: false, vertical: true)
            if r.wrote > 0 {
                VStack(alignment: .leading, spacing: 18) {
                    Text("How we worked it out").paper(17, .medium)
                    line("You wrote to \(Format.int(Double(r.wrote)))" + (r.skipped > 0 ? ", counting \(r.skipped) you skipped" : ""), r.rate, Paper.blue)
                    if r.alone > 0 {
                        line("The \(Format.int(Double(r.alone))) you left alone", r.aloneRate, Paper.barGrey)
                        Text(foot(r)).paper(15, .regular, Paper.muted, leading: 4).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 24)
                .overlay(alignment: .top) { Rectangle().fill(Paper.lineStrong).frame(height: 1) }
            }
        }
    }
    @Environment(\.textScale) private var scale

    private func answer(_ r: DailyResults) -> Text {
        if r.wrote == 0 { return Text("You wrote to them less than a week before this list. Give them a little longer.") }
        switch r.answer {
        case .about(let n, _):
            let s = desk.settings, pay = (s.samePrice ? "" : "about ") + Format.usd(Double(n) * s.dues) + " a month"
            return Text("Our best guess is that \(Format.int(Double(n))) of them came because you wrote. They pay ") + Text(pay).font(.ig(19 * scale, .semibold)).foregroundStyle(Paper.ink) + Text(" you might have lost.")
        case .noComparison: return Text("You wrote to everyone, so we can’t tell how many would have come back anyway.")
        case .tooFew: return Text("It’s too early to say how many came because you wrote. That takes about \(50) people written to and \(20) left alone.")
        case .noMore: return Text("The people you left alone came back just as often, so we can’t say it was your emails.")
        }
    }

    private func foot(_ r: DailyResults) -> String {
        if case .about(_, true) = r.answer { return "The people left alone were picked at random, so the difference is what writing did. It’s still a guess, and it gets surer every month." }
        return "It’s a guess while the numbers are small. It gets surer every month."
    }

    private func line(_ who: String, _ rate: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(who).paper(16).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text("\(Int((rate * 100).rounded())) in 100 came back").paper(16, .medium).lineLimit(1).fixedSize()
            }
            Bar(share: rate, color: color, track: Paper.barTrack)
        }
        .accessibilityElement(children: .combine)
    }

    private func latest(_ r: DailyResults) -> some View {
        VStack(spacing: 0) {
            HStack { Text("Latest to come back"); Spacer(); Text("List from \(DailyWords.long(r.listDay ?? ""))") }
                .paper(15, .regular, Paper.muted).padding(.horizontal, 12).padding(.bottom, 10)
            ForEach(r.latest.prefix(7)) { p in
                HStack(spacing: 14) {
                    InitialsDisc(name: p.name, id: p.name)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).paper(17, .medium).lineLimit(1)
                        Text(desk.named(p.club)).paper(15, .regular, Paper.muted).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text((p.joinedAgain ? "Joined again " : "In on ") + DailyWords.short(p.day, now: desk.today)).paper(16, .regular, Paper.second).lineLimit(1)
                }
                .padding(.vertical, 11).padding(.horizontal, 12)
                .accessibilityElement(children: .combine)
            }
            if r.latest.isEmpty { Text("Nobody you wrote to has been in since.").paper(16, .regular, Paper.muted).padding(.vertical, 48) }
        }
        .padding(.top, 24).padding(.horizontal, 20).padding(.bottom, 16)
        .sheet()
    }
}
