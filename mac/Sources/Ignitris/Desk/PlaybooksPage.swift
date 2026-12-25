import SwiftUI
import IgnitrisCore

/// Who may be contacted and what they get: the rules, the exact people, the message each would get, and the owner's yes.
struct PlaybooksPage: View {
    let desk: GymDesk
    @State private var shown: String?
    /// The people on the right: everyone it reaches, or only those a yes would add.
    @State private var all = false

    private var k: PlaybookKind { desk.playbook }

    var body: some View {
        let v = desk.preview(k), p = desk.book.playbook(k)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                PageHead(title: "Playbooks", under: "Each one is a group of people and the message they get. Nobody is contacted until you approve them here.") { EmptyView() }
                if desk.pool.clubs.count > 1 { scope(v) }
                HStack(spacing: 8) {
                    ForEach(PlaybookKind.allCases) { o in
                        Tab(title: DailySays.playbook(o), state: state(o), on: k == o) { desk.playbook = o; shown = nil; all = false }.uiTarget("desk:playbook \(o.rawValue)")
                    }
                }
            }
            .padding(.horizontal, 32).padding(.top, 28).padding(.bottom, 16)
            Hair()
            GeometryReader { g in
                HStack(alignment: .top, spacing: 0) {
                    ScrollView { rules(v, p).padding(.horizontal, 32).padding(.vertical, 20) }.frame(width: max(350, g.size.width * 0.44)).scrollBounceBehavior(.basedOnSize)
                    Rectangle().fill(Paper.line).frame(width: 1)
                    people(v)
                }
            }
            Hair()
            foot(v, p)
        }
    }

    private func state(_ o: PlaybookKind) -> String {
        let p = desk.book.playbook(o), w = desk.waitingForOK(o)
        if p.paused { return "Paused" }
        guard p.approval != nil else { return w.new > 0 ? "Not approved, \(Format.int(Double(w.new))) waiting" : "Nobody to approve" }
        return w.new + w.changed > 0 ? "\(Format.int(Double(w.new + w.changed))) more to approve" : "Running"
    }

    /// A playbook is the whole gym's. Said in so many words when only one location is being looked at.
    private func scope(_ v: PlaybookPreview) -> some View {
        let n = desk.pool.clubs.count, here = desk.at.map { c in v.recipients.count { $0.club == c } } ?? 0
        return HStack(spacing: 8) {
            IgIcon(name: "pin", size: 16).foregroundStyle(desk.at == nil ? Paper.muted : Paper.caution)
            Text(desk.at.map { "This page covers all \(n) locations, not only \($0). \(Format.int(Double(here))) of the \(Format.int(Double(v.recipients.count))) people in this playbook are at \($0)." } ?? "Covers all \(n) locations. Turn one off under Locations.")
                .paper(14, desk.at == nil ? .regular : .medium, desk.at == nil ? Paper.second : Paper.ink, leading: 2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, desk.at == nil ? 0 : 12).padding(.vertical, desk.at == nil ? 0 : 8)
        .background(desk.at == nil ? .clear : Paper.cautionFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .uiTarget("desk:scope")
    }

    private struct Tab: View {
        let title: String, state: String, on: Bool, go: () -> Void
        @State private var hover = false
        @FocusState private var focused: Bool
        var body: some View {
            Button(action: go) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).paper(14.5, .medium, on ? Paper.blue : Paper.ink).lineLimit(1).minimumScaleFactor(0.85)
                    Text(state).paper(13, .regular, state.contains("more to") || state.contains("waiting") ? Paper.caution : Paper.muted).lineLimit(1).minimumScaleFactor(0.85)
                }
                .padding(.horizontal, 14).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
                .background(on ? Paper.chosen : hover ? Paper.quiet : Paper.rowHover, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain).focused($focused).ring(focused, radius: 9).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    // MARK: Rules

    private func rules(_ v: PlaybookPreview, _ p: Playbook) -> some View {
        let r = desk.rules(k), c = PlaybookRules.choices(k), verb = k == .former ? "Canceled" : "No visit for"
        return VStack(alignment: .leading, spacing: 22) {
            Section_(title: "Who it’s for") {
                VStack(alignment: .leading, spacing: 10) {
                    Text(k == .inactive ? "Active members who stopped coming in, except those who joined in the last \(Drifting.newDays) days." : k == .new ? "Members who joined in the last \(Drifting.newDays) days and stopped coming in." : "People who canceled in the past year.")
                        .paper(14, .regular, Paper.second, leading: 3).fixedSize(horizontal: false, vertical: true)
                    Flow(spacing: 8) {
                        Text(verb).paper(14.5).frame(minHeight: 34)
                        PaperPicker(name: "At least", options: with(c.min.filter { $0 < r.maxDays }, r.minDays).map { ($0, "\($0) days") }, choice: Binding(get: { r.minDays }, set: { var n = r; n.minDays = $0; desk.change(k, n) }), fill: false, small: true)
                        Text("to").paper(14.5).frame(minHeight: 34)
                        PaperPicker(name: "At most", options: with(c.max.filter { $0 > r.minDays }, r.maxDays).map { ($0, $0 >= 365 ? "a year" : "\($0) days") }, choice: Binding(get: { r.maxDays }, set: { var n = r; n.maxDays = $0; desk.change(k, n) }), fill: false, small: true)
                        if k == .former { Text("ago").paper(14.5).frame(minHeight: 34) }
                    }
                    if desk.pool.clubs.count > 1 {
                        Text("Locations").paper(13.5, .regular, Paper.muted)
                        Flow(spacing: 6) {
                            ForEach(desk.pool.clubs, id: \.self) { club in
                                let on = !r.without.contains(club)
                                ChipRow<Int>.Chip(text: on ? club : "\(club), off", on: on) { var n = r; if on { n.without = (n.without + [club]).sorted() } else { n.without.removeAll { $0 == club } }; desk.change(k, n) }.uiTarget("desk:rule \(club)")
                                    .accessibilityValue(on ? "Included" : "Left out")
                            }
                        }
                    }
                }
            }
            if k != .inactive {
                Section_(title: "What it offers") { OfferTicks(s: Binding(get: { desk.offers }, set: { desk.change(offers: $0) }), today: desk.today, only: k, small: true) }
            }
            counts(v)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func with(_ all: [Int], _ now: Int) -> [Int] { all.contains(now) ? all : (all + [now]).sorted() }

    /// Everyone it's about, each in one line only, so the lines add up.
    private func counts(_ v: PlaybookPreview) -> some View {
        Section_(title: "\(Format.int(Double(v.total))) people match your member list") {
            VStack(spacing: 0) {
                if desk.edited(k) || desk.book.playbook(k).approval == nil || desk.book.playbook(k).paused {
                    line(v.recipients.count, "would be contacted", strong: true, open: at(v.recipients.count, [.today, .later, .needsOK]))
                } else {
                    if v.approved > 0 { line(v.approved, "already approved", strong: v.waiting.isEmpty, open: at(v.approved, [.today, .later])) }
                    if !v.waiting.isEmpty { line(v.waiting.count, "waiting for your approval" + (v.changed > 0 && v.added > 0 ? ", \(v.changed) of them changed" : ""), strong: true, open: at(v.waiting.count, [.needsOK])) }
                }
                if v.doneToday > 0 { line(v.doneToday, "contacted or skipped today", open: at(v.doneToday, [.contactedToday, .skippedToday])) }
                ForEach(v.excluded, id: \.why) { e in
                    line(e.count, DailySays.kept(e.why), help: DailySays.because(e.why), open: at(e.count, [e.why]))
                }
                Hair()
            }
        }
    }

    /// Opens these people on Members. Under rules or offers not approved yet they stand elsewhere there, so a number
    /// opens them only once both say the same.
    private func at(_ n: Int, _ stands: Set<MemberStand>) -> (() -> Void)? {
        let f = MemberFilter(groups: [k.group], stands: stands)
        return !desk.edited(k) && desk.count(f) == n ? { desk.open(f, at: "") } : nil
    }

    private func line(_ n: Int, _ text: String, strong: Bool = false, help: String = "", open: (() -> Void)? = nil) -> some View {
        VStack(spacing: 0) {
            Hair()
            HStack(spacing: 14) {
                Group {
                    if let open { CountLink(value: n, strong: strong, open: open) }
                    else { Text(Format.int(Double(n))).paper(14.5, strong ? .medium : .regular).frame(maxWidth: .infinity, alignment: .trailing) }
                }
                .frame(width: 52)
                Text(text).paper(14, strong ? .medium : .regular, strong ? Paper.ink : Paper.second).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 34).help(help)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: The exact people, and what each gets

    private func people(_ v: PlaybookPreview) -> some View {
        // What a yes adds comes first: those are the ones to look at.
        let choose = !desk.edited(k) && v.approved > 0 && !v.waiting.isEmpty, list = choose && !all ? v.recipients.filter { v.waiting.contains($0.id) } : v.recipients
        let p = list.first { $0.id == shown } ?? list.first
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if choose {
                    ChipRow(options: [(false, "\(Format.int(Double(v.waiting.count))) to approve"), (true, "All \(Format.int(Double(v.recipients.count)))")], choice: all, target: "people") { all = $0; shown = nil }
                } else {
                    Text(list.isEmpty ? "Nobody would be contacted" : Format.plural(list.count, "person", "people")).paper(14.5, .medium)
                }
                Spacer(minLength: 0)
                if !list.isEmpty { Text("Best chances first").paper(13, .regular, Paper.muted).lineLimit(1) }
            }
            .frame(minHeight: 30).padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 8)
            if let p {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(list) { r in
                            Button { shown = r.id } label: {
                                HStack(spacing: 10) {
                                    Text(r.name).paper(14, .medium).lineLimit(1)
                                    Text(r.club).paper(13.5, .regular, Paper.muted).lineLimit(1)
                                    Spacer(minLength: 0)
                                    if choose, all, v.waiting.contains(r.id) { Text("New").paper(12.5, .medium, Paper.caution).fixedSize() }
                                    Text("\(DailyWords.away(r.days))\(r.byEmail ? "" : ", call")").paper(13.5, .regular, Paper.muted).lineLimit(1).fixedSize()
                                }
                                .padding(.horizontal, 12).frame(height: 32)
                            }
                            .buttonStyle(PaperRow(chosen: r.id == p.id))
                        }
                    }
                    .padding(.horizontal, 12).padding(.bottom, 8)
                }
                .id("\(k)\(all)").frame(maxHeight: .infinity)
                Hair()
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(p.byEmail ? "What \(p.first) gets" : "Your guide for calling \(p.first)").paper(13.5, .regular, Paper.muted)
                        Spacer(minLength: 0)
                        if p.byEmail { Text("Your address and how to opt out go at the bottom").paper(12.5, .regular, Paper.muted).lineLimit(1).minimumScaleFactor(0.8) }
                    }
                    if p.byEmail { Text(DailyWords.subject(p, desk.offers, today: desk.today)).paper(14.5, .medium) }
                    ScrollView { Text(p.byEmail ? DailyWords.body(p, desk.offers, today: desk.today) : DailyWords.script(p, desk.offers, today: desk.today)).paper(14, .regular, Paper.second, leading: 3.5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                        .scrollBounceBehavior(.basedOnSize)
                }
                .padding(.horizontal, 24).padding(.vertical, 14).frame(height: 236, alignment: .top).background(Paper.field)
            } else {
                Text("Widen the rules, or look at the reasons on the left.").paper(14, .regular, Paper.muted).padding(.horizontal, 24)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: The yes

    private func foot(_ v: PlaybookPreview, _ p: Playbook) -> some View {
        let first = p.approval == nil || desk.edited(k), n = first ? v.recipients.count : v.waiting.count, reach = desk.reach(k), same = v.added == 0 && v.changed == 0 && !desk.edited(k) && p.approval != nil
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(headline(v, p, same)).paper(14.5, .medium).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text(p.paused ? "Nobody in it is contacted while it’s paused." : same ? "Up to 20 people a day come up on Today’s outreach. You send each one." : "Approving sends nothing. Up to 20 people a day come up for you to send.")
                    .paper(13.5, .regular, Paper.muted, leading: 2).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if desk.edited(k) { Button("Undo changes") { desk.dropChanges(k) }.buttonStyle(PaperButton(kind: .alt, small: true)).fixedSize().uiTarget("desk:drop changes") }
            if p.approval != nil { Button(p.paused ? "Start again" : "Pause") { desk.pause(k, !p.paused) }.buttonStyle(PaperButton(kind: .alt, small: true)).fixedSize().uiTarget("desk:pause") }
            if !same, !p.paused {
                Button(n == 0 ? "Save with nobody" : "Approve \(Format.plural(n, first ? "person" : "more person", first ? "people" : "more people"))" + (reach.isEmpty ? "" : " " + reach)) { desk.approve(k) }.buttonStyle(PaperButton(small: true)).fixedSize().disabled(n == 0 && !desk.edited(k)).uiTarget("desk:approve")
            }
        }
        // Clear of the note that says what was just done.
        .padding(.horizontal, 32).padding(.vertical, 10).frame(minHeight: 70)
    }

    private func headline(_ v: PlaybookPreview, _ p: Playbook, _ same: Bool) -> String {
        if p.paused { return "Paused" }
        guard let a = p.approval else { return v.recipients.isEmpty ? "Nobody to approve" : "Not approved yet" }
        if desk.edited(k) { return "You changed this. Approve it to use the changes" }
        if same { return "Approved by \(a.by) on \(DailyWords.long(a.day))" }
        return "\(Format.int(Double(v.approved))) approved. \(DailySays.waiting(v.added, v.changed))"
    }
}

extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
