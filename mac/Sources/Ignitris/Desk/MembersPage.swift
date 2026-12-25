import SwiftUI
import IgnitrisCore

/// Everyone on the member list, to search and to filter, and the one who is open beside them.
struct MembersPage: View {
    @Environment(AppModel.self) private var model
    let desk: GymDesk
    @FocusState private var searching: Bool

    private static let tabs: [(MemberFilter, String)] = [(.members, "Members"), (.inactive, "Inactive"), (.new, "Joined lately, inactive"), (.overAYear, "Away over a year"),
                                                         (.frozen, "Frozen"), (.noVisit, "No visit date"), (.former, "Former"),
                                                         (MemberFilter(marks: [.followUp]), "On hold or due"), (MemberFilter(marks: [.notes]), "With notes"), (MemberFilter(marks: [.doNotContact]), "Do not contact")]

    var body: some View {
        let rows = desk.rows
        GeometryReader { g in
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    top(rows.count).padding(.horizontal, 28).padding(.top, 28).padding(.bottom, 12)
                    table(rows, width: g.size.width - (open == nil ? 0 : pane(g.size.width)))
                }
                if let i = open {
                    Rectangle().fill(Paper.line).frame(width: 1)
                    MemberPane(desk: desk, i: i).id(desk.board.member(i).id).frame(width: pane(g.size.width))
                }
            }
        }
    }

    private var open: Int? { desk.member.flatMap { desk.board.row(id: $0) } }
    private func pane(_ all: CGFloat) -> CGFloat { min(420, max(340, all * 0.42)) }

    // MARK: Search and filters

    private func top(_ n: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PageHead(title: "Members", under: "\(Format.plural(n, "person", "people")) shown" + (desk.at.map { " at \($0)" } ?? "")) {
                if open == nil {
                    Button("Export") { model.exportMembers() }.buttonStyle(PaperButton(kind: .alt, small: true)).disabled(n == 0)
                        .help("Saves the people shown as a spreadsheet. Your notes and reasons aren’t in it.").uiTarget("desk:export members")
                }
            }
            let search = HStack(spacing: 8) {
                    IgIcon(name: "search", size: 16).foregroundStyle(Paper.muted)
                    TextField("Search", text: Binding(get: { desk.filter.text }, set: { t in
                        // Someone looked for by name may be anyone, not only those on the tab that is open.
                        if desk.filter.text.trimmed.isEmpty, !t.trimmed.isEmpty, desk.filter == .members { desk.filter = MemberFilter(text: t) } else if t.isEmpty, desk.filter.at(nil) == MemberFilter(text: desk.filter.text) { desk.filter = .members } else { desk.filter.text = t }
                    }), prompt: Text("Name, email, phone or member number").foregroundStyle(Paper.chevron))
                        .textFieldStyle(.plain).labelsHidden().focused($searching).paper(14.5).uiTarget("desk:search")
                    if !desk.filter.text.isEmpty { Button { desk.filter.text = "" } label: { IgIcon(name: "close", size: 14).foregroundStyle(Paper.muted) }.buttonStyle(.plain).accessibilityLabel("Clear search") }
                }
                .padding(.horizontal, 11).frame(minHeight: 34)
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(searching ? Paper.blue : Paper.lineStrong, lineWidth: searching ? 2 : 1))
            let stand = PaperPicker(name: "Outreach", options: stands, choice: Binding(get: { desk.filter.stands }, set: { desk.filter.stands = $0 }), placeholder: "Several", fill: false, small: true)
            let sort = PaperPicker(name: "Sort by", options: [(.name, "By name"), (.club, "By location"), (.since, "Longest away"), (.stand, "By outreach")], choice: Binding(get: { desk.order }, set: { desk.order = $0 }), fill: false, small: true)
            // The same filters either way. With someone open there is only room for them as menus.
            if open == nil {
                HStack(spacing: 8) { search; stand; sort }
                Flow(spacing: 6) {
                    ForEach(Array(Self.tabs.enumerated()), id: \.offset) { i, t in
                        ChipRow<Int>.Chip(text: tab(t), on: base == t.0) { desk.filter = t.0 }.uiTarget("desk:members \(i)")
                    }
                }
            } else {
                search
                Flow(spacing: 8) {
                    PaperPicker(name: "Show", options: Self.tabs.map { ($0.0, tab($0)) }, choice: Binding(get: { base }, set: { desk.filter = $0 }), placeholder: "Chosen people", fill: false, small: true).uiTarget("desk:members menu")
                    stand; sort
                }
            }
            if !said.isEmpty {
                HStack(spacing: 8) {
                    Text(said).paper(14, .medium).lineLimit(2)
                    Button("Clear") { desk.filter = .members }.buttonStyle(PaperLink(size: 14)).padding(.vertical, -10).uiTarget("desk:clear filter")
                }
            }
        }
    }

    private func tab(_ t: (MemberFilter, String)) -> String { "\(t.1) \(Format.int(Double(desk.count(t.0.at(desk.at)))))" }

    /// The tab that is on: what is asked for besides words and where they stand.
    private var base: MemberFilter { var f = desk.filter; f.text = ""; f.stands = []; f.club = nil; return f }

    /// What a number opened, in words, when it isn't one of the tabs.
    private var said: String {
        var parts: [String] = []
        if !Self.tabs.contains(where: { $0.0 == base }) { parts = desk.filter.marks.map(Self.says).sorted() + (base.groups.isEmpty || base.groups == MemberGroup.members ? [] : base.groups.map(DailySays.group).sorted()) }
        return parts.joined(separator: ", ")
    }

    private static func says(_ m: MemberFilter.Mark) -> String {
        func days(_ a: String, _ b: String) -> String { a <= "0001" ? "ever" : a == b ? "on \(DailyWords.short(a))" : "from \(DailyWords.short(a)) to \(DailyWords.short(b))" }
        switch m {
        case .followUpDue: return "Follow-up due"
        case .followUp: return "On hold or due"
        case .notes: return "With notes"
        case .doNotContact: return "Do not contact"
        case .contacted(let a, let b): return "Contacted \(days(a, b))"
        case .emailed(let a, let b): return "Emailed \(days(a, b))"
        case .called(let a, let b): return "Called \(days(a, b))"
        case .skipped(let a, let b): return "Skipped \(days(a, b))"
        case .back(let a, let b): return "Came back, contacted \(days(a, b))"
        case .canceled(let a, let b): return "Canceled \(days(a, b))"
        case .joined(let a, let b): return "Joined \(days(a, b))"
        case .noVisitDate: return "No last visit"
        case .noJoinDate: return "No join date"
        case .noEndDate: return "No cancel date"
        case .noWayToReach: return "No email or phone"
        case .noLocation: return "No location"
        case .changed(let k): return "\(DailySays.change(k).name): \(DailySays.change(k).means.prefix(1).lowercased() + DailySays.change(k).means.dropFirst())"
        case .changedSinceOK: return "Changed since you approved"
        }
    }

    private var stands: [(Set<MemberStand>, String)] {
        [([], "Any outreach")] + ([.today, .contactedToday, .later, .needsOK, .followUpDue, .followUp, .contacted, .skipped, .leftOut, .outsideRules, .paused, .staleList, .doNotContact, .noContact, .sharedInbox, .justLeft, .noState, .stateRules] as [MemberStand])
            .filter { s in desk.filter.stands == [s] || desk.count(MemberFilter(stands: [s], club: desk.at)) > 0 }.map { ([$0], DailySays.stand($0)) }
    }

    // MARK: The list

    private func table(_ rows: [Int], width: CGFloat) -> some View {
        let b = desk.board, many = desk.at == nil && desk.pool.clubs.count > 1, wide = width > 640, place = many && wide
        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                ColumnHead(text: "Name")
                if place { ColumnHead(text: "Location").frame(width: 130) }
                if wide { ColumnHead(text: "Status").frame(width: 126); ColumnHead(text: "Last visit").frame(width: 92) }
                ColumnHead(text: "Outreach").frame(width: 138)
            }
            .padding(.horizontal, 28).padding(.bottom, 6)
            Hair()
            if rows.isEmpty {
                VStack(spacing: 6) {
                    Text("Nobody matches").paper(17, .medium)
                    Text(desk.filter.text.trimmed.isEmpty ? "Choose another filter or location." : "Check the spelling, or look at all locations.").paper(14.5, .regular, Paper.muted)
                    Button("Show all members") { desk.filter = .members; desk.show(at: "") }.buttonStyle(PaperLink(size: 14.5)).uiTarget("desk:all members")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows, id: \.self) { i in
                            MemberLine(m: b.member(i), stand: b.stand(i), today: desk.today, place: place, wide: wide, on: desk.member == b.member(i).id, noted: !b.notes(i).isEmpty) {
                                let id = b.member(i).id
                                desk.member = desk.member == id ? nil : id
                            }
                        }
                    }
                    .padding(.bottom, 60)
                }
                // A new filter starts at its top.
                .id(desk.filter)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct MemberLine: View {
    let m: RosterMember, stand: MemberStand, today: String, place: Bool, wide: Bool, on: Bool, noted: Bool, go: () -> Void
    @State private var hover = false

    static func tone(_ s: MemberStand) -> Color {
        switch s { case .today, .contactedToday: Paper.done; case .needsOK, .followUpDue, .staleList, .noState: Paper.caution; default: Paper.muted }
    }

    var body: some View {
        Button(action: go) {
            HStack(spacing: 14) {
                // The name and the location are always whole. Beside someone who is open, the rest is on two lines.
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 7) {
                        Text(DailyWords.tidy(m.name)).paper(14.5, .medium).lineLimit(1)
                        if noted { IgIcon(name: "edit", size: 13).foregroundStyle(Paper.muted).accessibilityLabel("Has notes") }
                    }
                    if !wide { Text([m.club, DailySays.group(m.group)].filter { !$0.isEmpty }.joined(separator: ", ")).paper(13, .regular, Paper.muted).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if place { Text(m.club).paper(14, .regular, Paper.second).lineLimit(1).frame(width: 130, alignment: .leading) }
                if wide {
                    Text(DailySays.group(m.group)).paper(14, .regular, Paper.second).lineLimit(1).minimumScaleFactor(0.85).frame(width: 126, alignment: .leading)
                    Text(m.lastVisit.map { DailyWords.short($0, now: today) } ?? "–").paper(14, .regular, Paper.second).lineLimit(1).frame(width: 92, alignment: .leading)
                }
                Text(DailySays.stand(stand)).paper(14, .regular, Self.tone(stand)).lineLimit(1).minimumScaleFactor(0.85).frame(width: 138, alignment: .leading)
            }
            .padding(.horizontal, 28).frame(height: wide ? 40 : 52)
            .background(on ? Paper.chosen : hover ? Paper.rowHover : .clear)
            .overlay(alignment: .bottom) { Hair().padding(.leading, 28) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.uiTarget("desk:member \(m.id)")
        .accessibilityElement(children: .ignore).accessibilityLabel("\(m.name), \(m.club), \(DailySays.group(m.group)), \(DailySays.stand(stand))").accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: One member

struct MemberPane: View {
    let desk: GymDesk
    let i: Int
    @State private var typed = ""
    @State private var why = ""
    @State private var until = Date()
    @State private var holding = false
    @State private var reading = false

    private var b: MemberBoard { desk.board }
    private var m: RosterMember { b.member(i) }
    private var stand: MemberStand { b.stand(i) }
    private var first: String { DailyWords.first(m.name) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                head
                outreach
                facts
                notes
                history
            }
            .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 72).frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear { if desk.startsHold { desk.startsHold = false; startHold(b.followUp(i)) } }
    }

    private var head: some View {
        HStack(alignment: .top, spacing: 12) {
            InitialsDisc(name: m.name, id: m.name, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(DailyWords.tidy(m.name)).paper(20, .medium).lineLimit(2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                Text([DailySays.group(m.group), m.club].filter { !$0.isEmpty }.joined(separator: ", ")).paper(14, .regular, Paper.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { desk.member = nil } label: { IgIcon(name: "close", size: 18).foregroundStyle(Paper.muted).frame(width: 30, height: 30).contentShape(Rectangle()) }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Close").uiTarget("desk:close member")
        }
    }

    // MARK: Why, and what to do

    private var outreach: some View {
        let f = b.followUp(i), due = f.map { $0.due <= desk.today } ?? false
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(stand == .none ? "Not on the outreach list" : DailySays.stand(stand)).paper(15, .medium, due ? Paper.caution : Paper.ink)
                Text(stand == .none ? DailySays.because(m.group) : DailySays.because(stand)).paper(14, .regular, Paper.second, leading: 3).fixedSize(horizontal: false, vertical: true)
                if let f {
                    Text("\(due ? "Due" : "Until") \(DailyWords.long(f.due)): “\(f.what)”").paper(14, .medium, leading: 3).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                    Text("Set by \(f.by) on \(DailyWords.long(f.made))").paper(13, .regular, Paper.muted)
                }
                if let c = b.change(i) { Text("Newest list: \(DailySays.change(c.kind).name.lowercased())" + (c.other.map { ". Listed before as \($0)" } ?? "") + ".").paper(13.5, .regular, Paper.muted).fixedSize(horizontal: false, vertical: true) }
            }
            if reading, let p = desk.outreach(m) { message(p) }
            actions(f, due)
            if holding { holdForm(f) }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(due ? Paper.cautionFill : Paper.field, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder private func actions(_ f: DailyFollowUp?, _ due: Bool) -> some View {
        Flow(spacing: 8) {
            switch stand {
            case .today:
                Button("Open message") { desk.write(to: m.id) }.buttonStyle(PaperButton(small: true)).uiTarget("desk:open message")
            case .later:
                Button("Put on today’s list") { put() }.buttonStyle(PaperButton(kind: .alt, small: true)).uiTarget("desk:put today")
            case .followUpDue:
                if desk.outreach(m) != nil { Button("Put on today’s list") { put() }.buttonStyle(PaperButton(small: true)).uiTarget("desk:put today") }
            case .needsOK:
                // Approving one person takes seeing their message first.
                if desk.canApproveAlone(m) {
                    if reading { Button("Approve and put on today’s list") { put(approve: true) }.buttonStyle(PaperButton(small: true)).uiTarget("desk:approve one") }
                    else { Button("Read their message") { reading = true }.buttonStyle(PaperButton(small: true)).uiTarget("desk:read one") }
                } else {
                    Button("Review the playbook") { if let p = desk.outreach(m) { desk.playbook = PlaybookKind(p) }; desk.page = .playbooks }.buttonStyle(PaperButton(small: true))
                }
            case .paused, .outsideRules:
                Button("Open the playbook") { if let p = desk.outreach(m) { desk.playbook = PlaybookKind(p) }; desk.page = .playbooks }.buttonStyle(PaperButton(kind: .alt, small: true))
            default: EmptyView()
            }
            if let f { Button(due ? "Mark done" : "End the hold") { desk.done(f) }.buttonStyle(PaperButton(kind: .alt, small: true)).uiTarget("desk:follow-up done") }
            if m.group != .again, !holding { Button(f == nil ? "Hold until…" : "Change the date") { startHold(f) }.buttonStyle(PaperButton(kind: .alt, small: true)).uiTarget("desk:hold") }
        }
    }

    private func put(approve: Bool = false) { if desk.putOnToday(m, approve: approve) { reading = false } }

    private func message(_ p: DailyPerson) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if p.byEmail { Text(desk.subject(p)).paper(14, .medium) } else { Text("Call \(p.phone)").paper(14, .medium) }
            Text(desk.text(p)).paper(13.5, .regular, Paper.second, leading: 3).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Paper.sheet, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func startHold(_ f: DailyFollowUp?) {
        why = f?.what ?? ""
        until = Self.date(DayNumber.of(desk.today).map { DayNumber.text($0 + 14) } ?? desk.today)
        holding = true
    }

    private func holdForm(_ f: DailyFollowUp?) -> some View {
        let day = DateText.iso(until, calendar: WallClock.localCalendar), soon = DayNumber.of(desk.today) ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            Hair()
            Text("Nobody contacts \(first) before").paper(14, .medium)
            Flow(spacing: 8) {
                DatePicker("Hold until", selection: $until, in: Self.date(DayNumber.text(soon + 1))..., displayedComponents: .date).labelsHidden().datePickerStyle(.compact).fixedSize()
                ChipRow(options: [(7, "1 week"), (14, "2 weeks"), (30, "1 month")], choice: DayNumber.between(desk.today, day), target: "hold for") { until = Self.date(DayNumber.text(soon + $0)) }
            }
            PaperField(name: "Why", text: $why, prompt: "Why? On vacation, injured…", size: 14).uiTarget("desk:hold why")
            Flow(spacing: 8) {
                Button("Hold until \(DailyWords.short(day))") { if desk.hold(m, until: day, why: why) { holding = false } }.buttonStyle(PaperButton(small: true)).disabled(why.trimmed.isEmpty || day <= desk.today).uiTarget("desk:hold save")
                Button("Cancel") { holding = false }.buttonStyle(PaperButton(kind: .alt, small: true))
            }
            Text("Then it’s on Home as a follow-up. They aren’t contacted until you decide.").paper(13, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Noon, so no clock change moves it to another day.
    static func date(_ day: String) -> Date {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return Date() }
        return WallClock.localCalendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) ?? Date()
    }

    // MARK: Facts

    private var facts: some View {
        VStack(alignment: .leading, spacing: 0) {
            fact("Last visit", m.lastVisit.map(ago) ?? "Not in your list")
            if let e = m.ended { fact("Canceled", ago(e)) }
            fact("Joined", m.joined.map(ago) ?? "Not in your list")
            if !m.plan.isEmpty { fact("Membership", m.plan) }
            if !m.number.isEmpty { fact("Member number", m.number) }
            fact("Email", m.email.isEmpty ? "None" : m.email + (m.standIn ? " (a placeholder, not used)" : ""))
            fact("Phone", m.phone.isEmpty ? "None" : m.phone)
            Hair()
            contact.padding(.top, 8)
        }
    }

    private func ago(_ day: String) -> String {
        let n = DayNumber.between(day, desk.today) ?? 0
        return DailyWords.short(day, now: desk.today) + (n > 0 ? ", \(DailyWords.away(n)) ago" : "")
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            Hair()
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label).paper(13.5, .regular, Paper.muted).frame(width: 112, alignment: .leading)
                Text(value).paper(14).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 7)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var contact: some View {
        if let s = desk.ownStop(m) {
            HStack { Text("Do not contact, since \(DailyWords.long(s.day))").paper(14, .medium); Spacer(minLength: 0); Button("Allow again") { desk.allowAgain(m) }.buttonStyle(PaperLink(size: 14)).padding(.vertical, -10).uiTarget("desk:allow again") }
        } else if b.isStopped(i) {
            Text("Someone with the same email address asked not to be contacted.").paper(14, .regular, Paper.second, leading: 2).fixedSize(horizontal: false, vertical: true)
        } else {
            HStack { Text("Asked not to be contacted?").paper(14, .regular, Paper.second); Spacer(minLength: 0); Button("Never contact") { desk.stop(m.name, keys: m.keys) }.buttonStyle(PaperLink(size: 14)).padding(.vertical, -10).uiTarget("desk:never contact") }
        }
    }

    // MARK: Notes

    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notes").paper(15, .medium).accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                PaperField(name: "Add a note", text: $typed, prompt: "Add a note", size: 14).onSubmit(add).uiTarget("desk:note text")
                Button("Add") { add() }.buttonStyle(PaperButton(kind: .alt, small: true)).disabled(typed.trimmed.isEmpty).uiTarget("desk:note add")
            }
            ForEach(b.notes(i), id: \.id) { n in
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(n.text).paper(14, leading: 3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        Text("\(n.by), \(DailyWords.short(n.day, now: desk.today))").paper(13, .regular, Paper.muted)
                    }
                    Spacer(minLength: 0)
                    Button { desk.remove(n) } label: { IgIcon(name: "close", size: 14).foregroundStyle(Paper.muted).frame(width: 26, height: 26).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Delete this note")
                }
                .padding(.vertical, 4)
            }
        }
    }
    private func add() { if desk.note(typed, on: m) { typed = "" } }

    // MARK: History

    private struct Event: Identifiable { let id: String, day: String, title: String, text: String }

    private var events: [Event] {
        var out: [Event] = []
        for t in b.contacts(i) {
            let what = switch t.how { case .sent: "Emailed"; case .called: "Called"; case .skipped: "Skipped, not contacted"; case .alone: "Left out" }
            out.append(Event(id: t.id, day: t.day, title: what, text: t.how == .sent || t.how == .called ? t.body ?? "" : ""))
        }
        for r in b.returns(i) { out.append(Event(id: "r" + r.touch, day: r.day, title: b.contacts(i).first { $0.id == r.touch }?.kind == .quit ? "Rejoined" : "Visited again", text: "")) }
        for f in b.followUpsDone(i) { out.append(Event(id: "f" + f.id, day: f.closed?.day ?? f.due, title: "\(f.closed?.how == .moved ? "Hold moved" : f.closed?.how == .canceled ? "Hold ended" : "Follow-up done"): \(f.what)", text: "")) }
        if let d = b.leftOutOn(i) { out.append(Event(id: "alone", day: d, title: "Left out at random, to compare results", text: "")) }
        return out.sorted { $0.day > $1.day }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("History").paper(15, .medium).accessibilityAddTraits(.isHeader).padding(.bottom, 6)
            let all = events
            if all.isEmpty { Text("Never contacted from Ignitris.").paper(14, .regular, Paper.muted) }
            ForEach(all) { EventLine(title: $0.title, day: DailyWords.short($0.day, now: desk.today), text: $0.text) }
        }
    }

    private struct EventLine: View {
        let title: String, day: String, text: String
        @State private var open = false
        private var line: some View {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).paper(14).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(day).paper(13.5, .regular, Paper.muted).fixedSize()
                if !text.isEmpty { Chevron(down: open).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 } }
            }
            .padding(.vertical, 8).contentShape(Rectangle())
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Hair()
                if text.isEmpty { line } else { Button { open.toggle() } label: { line }.buttonStyle(.plain).accessibilityHint("Shows the message") }
                if open { Text(text).paper(13.5, .regular, Paper.second, leading: 3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Paper.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous)).padding(.bottom, 10) }
            }
        }
    }
}

/// Buttons in a row, on to the next row when there is no more room.
struct Flow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let p = place(subviews, proposal.width ?? .infinity)
        return CGSize(width: proposal.width.map { min($0, p.size.width) } ?? p.size.width, height: p.size.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, o) in zip(subviews, place(subviews, bounds.width).at) { v.place(at: CGPoint(x: bounds.minX + o.x, y: bounds.minY + o.y), proposal: .unspecified) }
    }
    private func place(_ views: Subviews, _ width: CGFloat) -> (at: [CGPoint], size: CGSize) {
        var at: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, wide: CGFloat = 0
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += row + spacing; row = 0 }
            at.append(CGPoint(x: x, y: y))
            x += s.width + spacing; row = max(row, s.height); wide = max(wide, x - spacing)
        }
        return (at, CGSize(width: wide, height: y + row))
    }
}
