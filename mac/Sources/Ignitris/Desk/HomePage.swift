import SwiftUI
import IgnitrisCore

/// What there is to do today, how the gym stands, and which locations to look at first. Every number opens its people.
struct HomePage: View {
    @Environment(AppModel.self) private var model
    let desk: GymDesk

    private var month: (from: String, to: String) { (desk.since(30), desk.today) }
    private var tally: ListRecord.Tally { ListRecord.sum(desk.at.map { c in desk.tallies.filter { $0.club == c } } ?? desk.tallies) }

    var body: some View {
        DeskPage(title: desk.named(desk.place), under: "\(DailyWords.long(desk.today)). Numbers are from your member list of \(DailyWords.long(desk.read.day)).") {
            EmptyView()
        } content: {
            toDo
            numbers
            SideBySide(first: 440, second: 300, gap: 36) {
                if locations { where_ }
                changes
            }
        }
    }

    private var locations: Bool { desk.at == nil && desk.tallies.count > 1 }

    // MARK: To do

    private struct Job: Identifiable {
        let id: String, title: String, detail: String, button: String
        var go = false
        let act: () -> Void
    }

    private var jobs: [Job] {
        var out: [Job] = []
        let open = desk.open, mail = open.filter(\.byEmail).count, calls = open.count - mail
        let ready = PlaybookKind.allCases.contains { desk.book.playbook($0).approval != nil }
        let due = desk.count(MemberFilter.followUpsDue.at(desk.at))
        let wait = PlaybookKind.allCases.map { ($0, desk.waitingForOK($0)) }, fresh = wait.reduce(0) { $0 + $1.1.new }, moved = wait.reduce(0) { $0 + $1.1.changed }
        if !ready {
            out.append(Job(id: "review", title: "Choose who gets contacted", detail: "\(DailySays.both(inactive: desk.pool.quietCount, former: desk.pool.quitCount)). Look through them and the messages, then approve. Nothing is sent by approving.",
                           button: "Review and approve", go: true) { desk.playbook = wait.first { $0.1.new > 0 }?.0 ?? .inactive; desk.page = .playbooks })
        }
        if !open.isEmpty {
            let parts = [mail > 0 ? Format.plural(mail, "email", "emails") : nil, calls > 0 ? Format.plural(calls, "call", "calls") : nil].compactMap { $0 }
            out.append(Job(id: "write", title: "Contact \(Format.plural(open.count, "person", "people")) today", detail: parts.joined(separator: " and ") + ", written and ready for you to check.", button: "Open today’s outreach", go: true) { desk.write(desk.place) })
        } else if ready, !desk.dayPlan.people.isEmpty {
            out.append(Job(id: "done", title: desk.plan.people.isEmpty ? "Nobody here is on today’s list" : "Today’s list is done", detail: desk.plan.people.isEmpty ? "\(Format.plural(desk.openToday, "person is", "people are")) left at your other locations." : DailySays.done(desk.standing), button: "See it") { desk.write(desk.place) })
        }
        if due > 0 {
            out.append(Job(id: "due", title: "\(Format.plural(due, "follow-up", "follow-ups")) due", detail: "The day you chose has come. They aren’t contacted until you decide.", button: "Review") { desk.open(.followUpsDue) })
        }
        if ready, fresh + moved > 0 {
            out.append(Job(id: "approve", title: "\(Format.plural(fresh + moved, "more person needs", "more people need")) your approval", detail: waits(wait), button: "Review") { desk.playbook = wait.first { $0.1.new + $0.1.changed > 0 }?.0 ?? .inactive; desk.page = .playbooks })
        }
        if desk.settings.offersUnconfirmed {
            out.append(Job(id: "offers", title: "Check your offers", detail: "They were saved in an earlier version. Emails leave them out until you confirm.", button: "Check") { desk.ask = .offers })
        }
        if desk.listAge > 9, !desk.practice {
            out.append(Job(id: "list", title: "Your member list is \(desk.listAge) days old", detail: desk.listAge > DailyBook.staleAfter ? "Nobody is contacted from a list this old." : "Some of these people may have visited since.", button: "Add a new list") { model.chooseLists() })
        }
        return out
    }

    /// The same numbers the playbooks show, one for each that has some.
    private func waits(_ wait: [(PlaybookKind, (new: Int, changed: Int))]) -> String {
        let parts = wait.compactMap { k, w in w.new + w.changed > 0 ? "\(DailySays.playbook(k)): \(DailySays.waiting(w.new, w.changed))" : nil }
        return parts.joined(separator: ". ") + ". " + (desk.pool.clubs.count > 1 ? "Counts all \(desk.pool.clubs.count) locations." : "")
    }

    private var toDo: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(jobs.enumerated()), id: \.element.id) { i, j in
                if i > 0 { Hair() }
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(j.title).paper(i == 0 ? 17 : 15, .medium)
                        Text(j.detail).paper(14, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button(j.button, action: j.act).buttonStyle(PaperButton(kind: j.go ? .go : .alt, small: true)).fixedSize().uiTarget("desk:do \(j.id)")
                }
                .padding(.vertical, i == 0 ? 16 : 12)
            }
            if !desk.practice, let new = desk.pool.unplaced.first {
                if !jobs.isEmpty { Hair() }
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("What state is \(new) in?").paper(15, .medium)
                        Text("For gym discount rules. Until you choose, its former members aren’t contacted." + (desk.pool.unplaced.count > 1 ? " \(desk.pool.unplaced.count - 1) more after this one." : "")).paper(14, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    PaperPicker(name: "State for \(new)", options: AskPage.states, choice: Binding(get: { "" }, set: { desk.setState($0, of: new) }), placeholder: "Choose its state", fill: false, small: true)
                }
                .padding(.vertical, 12)
            }
            if jobs.isEmpty, desk.pool.unplaced.isEmpty {
                Text("Nothing to do today. Add a newer member list to see who has gone inactive since.").paper(15, .regular, Paper.second, leading: 3).padding(.vertical, 16)
            }
        }
        .padding(.horizontal, 18)
        .background(Paper.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: Numbers

    private var numbers: some View {
        let m = month, contacted = MemberFilter(marks: [.contacted(from: m.from, to: m.to)]), back = MemberFilter(marks: [.back(from: m.from, to: m.to)]), t = tally
        return VStack(alignment: .leading, spacing: 8) {
            Figures {
                figure(.inactive, "Inactive members", t.known > 0 ? "\(DailySays.percent(t.quiet, of: t.known)) of \(Format.int(Double(t.known))) counted" : "", "inactive")
                figure(.new, "Joined lately, inactive", t.newAll > 0 ? "of \(Format.int(Double(t.newAll))) new members" : "", "new")
                figure(.former, "Former members", "canceled in the past year", "former")
                figure(contacted, "Contacted", "last 30 days", "contacted")
                figure(back, "Came back", "of those contacted", "back")
            }
            // Everyone with a membership, in groups that add up, so nobody the number leaves out is out of sight.
            Flow(spacing: 14) {
                Text("Of \(Format.plural(t.members, "member", "members")):").paper(14, .regular, Paper.second).frame(minHeight: 28)
                ForEach(DailySays.groups(t), id: \.name) { g in
                    Button("\(Format.int(Double(g.count))) \(g.name)") { desk.open(g.filter) }.buttonStyle(PaperLink(size: 14)).frame(minHeight: 28).padding(.vertical, -6).uiTarget("desk:group \(g.name)")
                }
            }
            Text([DailySays.share(t), DailySays.whoIsInactive, DailySays.whyAYear, desk.settings.dues > 0 ? DailySays.dues(desk.count(MemberFilter.inactive.at(desk.at)), desk.settings) : nil].compactMap { $0 }.joined(separator: " "))
                .paper(13, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func figure(_ f: MemberFilter, _ label: String, _ under: String, _ target: String) -> some View {
        CountFigure(value: desk.count(f.at(desk.at)), label: label, under: under) { desk.open(f) }.uiTarget("desk:figure \(target)")
    }

    // MARK: Locations

    private var where_: some View {
        let all = ListRecord.sum(desk.tallies), usual = all.known > 0 ? Double(all.quiet) / Double(all.known) : 0
        func share(_ t: ListRecord.Tally) -> Double { t.known > 0 ? Double(t.quiet) / Double(t.known) : 0 }
        let sorted = desk.tallies.sorted { (share($0), $0.quiet) > (share($1), $1.quiet) }, top = max(0.01, sorted.first.map(share) ?? 0.01), m = month
        return Section_(title: "Most inactive locations", under: "by share") {
            Button("Compare all") { desk.page = .places }.buttonStyle(PaperLink(size: 14)).padding(.vertical, -10).uiTarget("desk:compare")
        } content: {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    ColumnHead(text: "Location")
                    ColumnHead(text: "Inactive", right: true).frame(width: 66)
                    ColumnHead(text: "Share of those counted").frame(width: 128)
                    ColumnHead(text: "Contacted, 30 days", right: true).frame(width: 112)
                }
                .padding(.bottom, 6)
                ForEach(sorted.prefix(6)) { t in
                    Hair()
                    HStack(spacing: 14) {
                        PlaceLink(name: t.club.isEmpty ? "No location listed" : t.club) { desk.show(at: t.club) }.uiTarget("desk:place \(t.club)")
                        CountLink(value: t.quiet, strong: true) { desk.open(.inactive, at: t.club) }.frame(width: 66).uiTarget("desk:inactive at \(t.club)")
                        HStack(spacing: 8) {
                            Bar(share: share(t) / top, color: share(t) > usual * 1.15 ? Paper.caution : Paper.blue, track: Paper.quiet)
                            Text(DailySays.percent(t.quiet, of: t.known)).paper(14, .regular, Paper.second).frame(width: 38, alignment: .trailing)
                        }
                        .frame(width: 128)
                        CountLink(value: desk.count(MemberFilter(marks: [.contacted(from: m.from, to: m.to)], club: t.club))) { desk.open(MemberFilter(marks: [.contacted(from: m.from, to: m.to)]), at: t.club) }.frame(width: 112)
                    }
                    .frame(minHeight: 40)
                }
                Hair()
            }
            Text("Your whole gym: \(Format.int(Double(all.quiet))) of \(Format.int(Double(all.known))), \(DailySays.percent(all.quiet, of: all.known)). A small location’s share moves a lot from a few people.").paper(13, .regular, Paper.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: What changed

    @ViewBuilder private var changes: some View {
        Section_(title: "What your newest list changed") {
            if let r = desk.record, let earlier = r.earlier {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Since your list from \(DailyWords.long(earlier))").paper(13.5, .regular, Paper.muted).padding(.bottom, 8)
                    ForEach(ListRecord.Kind.allCases, id: \.self) { k in
                        let n = desk.count(MemberFilter(marks: [.changed(k)], club: desk.at))
                        if n > 0 {
                            Hair()
                            HStack(spacing: 10) {
                                Text(DailySays.change(k).name).paper(14.5, .regular, k == .missing || k == .unclear ? Paper.caution : Paper.ink).lineLimit(1).help(DailySays.change(k).means)
                                Spacer(minLength: 0)
                                CountLink(value: n, strong: true) { desk.open(MemberFilter(marks: [.changed(k)])) }.frame(width: 70).uiTarget("desk:changed \(k.rawValue)")
                            }
                            .frame(minHeight: 36)
                        }
                    }
                    Hair()
                }
            } else {
                Text("Add a second member list, a week or so after this one. Ignitris then shows who went inactive, who came back, who canceled, and who is missing.")
                    .paper(14, .regular, Paper.muted, leading: 3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A location's name, which shows every page for it.
struct PlaceLink: View {
    let name: String
    let go: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: go) {
            Text(name).paper(14.5, .regular, hover ? Paper.blue : Paper.ink).underline(hover).lineLimit(1).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help("Show only \(name)")
    }
}
