import SwiftUI
import IgnitrisCore

/// Today's people on the left, the message to the one chosen on the right.
struct WritePage: View {
    let desk: GymDesk

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                Names(desk: desk).frame(width: min(360, max(300, g.size.width * 0.34)))
                Rectangle().fill(Paper.line).frame(width: 1)
                Group {
                    if let p = desk.person { Message(desk: desk, person: p).id(p.id) } else { AllDone(desk: desk) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

private struct Names: View {
    @Environment(AppModel.self) private var model
    let desk: GymDesk

    private var headline: String { desk.open.isEmpty ? (desk.plan.people.isEmpty ? "Nobody to contact" : "Nobody left to contact") : Format.plural(desk.open.count, "person to contact", "people to contact") }
    /// Nothing once nobody is left: the page beside it says how the day went.
    private var under: String { DailySays.both(inactive: desk.standing.openInactive, former: desk.standing.openFormer) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline).paper(20).lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
                    if !under.isEmpty { Text(under).paper(14, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true) }
                    if DailySays.explains(desk.standing) { Button(DailySays.how) { desk.askWhy(desk.place) }.buttonStyle(PaperLink(size: 14)).padding(.vertical, -6).uiTarget("desk:why") }
                }
                if desk.listAge > 9, !desk.practice {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Your list is \(desk.listAge) days old. Some of these people may have visited since.")
                            .paper(14.5, .regular, Paper.caution, leading: 2).fixedSize(horizontal: false, vertical: true)
                        Button("Add a new list") { model.chooseLists() }.buttonStyle(PaperLink(size: 14.5)).padding(.bottom, -6)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Paper.cautionFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 28).padding(.horizontal, 22).padding(.bottom, 10)
            ScrollViewReader { at in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(desk.plan.people) { p in row(p).id(p.id) }
                    }
                    .padding(.horizontal, 10).padding(.bottom, 12)
                }
                .onChange(of: desk.selected) { _, id in if let id { withAnimation(.easeOut(duration: 0.2)) { at.scrollTo(id) } } }
            }
        }
    }

    private func row(_ p: DailyPerson) -> some View {
        let on = desk.selected == p.id, mark = desk.mark(p)
        let state = switch mark { case .sending: "Sending"; case .sent: "Sent"; case .called: "Called"; case .skipped: "Skipped"; case nil: desk.holdUp(p) != nil ? "Check" : p.byEmail ? "" : "Call" }
        return Button { desk.select(p.id) } label: {
            HStack(spacing: 10) {
                InitialsDisc(name: p.name, id: p.name, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 8) {
                        Text(p.name).paper(15, .medium, mark == nil ? Paper.ink : Paper.muted).lineLimit(1)
                        Spacer(minLength: 0)
                        if !state.isEmpty { Text(state).paper(13.5, .medium, mark == .sent || mark == .called ? Paper.done : Paper.muted).lineLimit(1).fixedSize() }
                    }
                    // The location is never cut off: a long one goes on a second line.
                    Text(DailyWords.why(p)).paper(13.5, .regular, Paper.muted).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .buttonStyle(PaperRow(chosen: on)).uiTarget("desk:person \(p.id)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(p.name), \(DailyWords.why(p))\(state.isEmpty ? "" : ", \(state)")")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

private struct Message: View {
    let desk: GymDesk
    let person: DailyPerson
    @Environment(\.textScale) private var scale
    @State private var hover = false
    @FocusState private var typing: Bool

    private var mark: GymDesk.Mark? { desk.mark(person) }
    private var s: DailySettings { desk.settings }
    private var own: Bool { s.route == .own && !desk.practice }
    private var noted: String? { desk.board.row(id: person.id).flatMap { desk.board.notes($0).first?.text } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                // Beside the name where there is room for both, and under it where there isn't: the name is always whole.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { who; Spacer(minLength: 0); note }
                    VStack(alignment: .leading, spacing: 6) { HStack(spacing: 16) { who; Spacer(minLength: 0) }.frame(minHeight: 40); note }
                    HStack(spacing: 16) { who; Spacer(minLength: 0) }
                }
                .frame(minHeight: 40)
                Text(DailyWords.facts(person, s, today: desk.today)).paper(14.5, .regular, Paper.muted, leading: 3).fixedSize(horizontal: false, vertical: true)
                // What someone has written down about them, before a message goes.
                if let n = noted { Text("Note: \(n)").paper(14, .medium, Paper.caution, leading: 2).lineLimit(2).padding(.top, 2) }
            }
            .padding(.top, 20).padding(.horizontal, 32).padding(.bottom, 14)
            line.padding(.horizontal, 32)
            words
            foot
        }
        .animation(.easeOut(duration: 0.15), value: desk.note)
    }

    @ViewBuilder private var who: some View {
        Text(person.name).paper(24).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
        if desk.board.row(id: person.id) != nil { Button("Details") { desk.open(member: person.id) }.buttonStyle(PaperLink(size: 14)).help("Visits, notes, history and holds").uiTarget("desk:to member") }
    }
    @ViewBuilder private var note: some View {
        if let n = desk.note { NoteStrip(note: n) { desk.takeBack() }.uiTarget("desk:note").transition(.opacity) }
    }

    private var line: some View {
        HStack(spacing: 14) {
            if person.byEmail {
                Text("Subject").paper(14.5, .regular, Paper.muted)
                Text(desk.subject(person)).paper(14.5, .medium).lineLimit(1)
                Spacer(minLength: 8)
                if mark == nil {
                    HStack(spacing: 8) {
                        Pencil()
                        Text("Click to edit").lineLimit(1)
                    }
                    .paper(13.5, .regular, Paper.muted).fixedSize()
                }
            } else {
                Text("Call \(person.phone)").paper(14.5, .medium).textSelection(.enabled)
                Spacer(minLength: 8)
                Text("No email on file").paper(14.5, .regular, Paper.muted)
            }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(Paper.line).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(Paper.line).frame(height: 1) }
    }

    /// The message itself, which can be typed over until it goes.
    private var words: some View {
        Group {
            if mark == nil {
                TextEditor(text: Binding(get: { desk.text(person) }, set: { desk.edit(person, $0) }))
                    .font(.ig(15.5 * scale)).lineSpacing(5 * scale).foregroundStyle(Paper.ink)
                    .scrollContentBackground(.hidden).focused($typing)
                    .padding(.vertical, 14).padding(.horizontal, 11)
                    .background(typing || hover ? Paper.field : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onHover { hover = $0 }.uiTarget("desk:message")
                    .accessibilityLabel("Message to \(person.name)")
            } else {
                ScrollView {
                    Text(desk.text(person)).paper(15.5, .regular, Paper.second, leading: 5).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14).padding(.horizontal, 16)
                }
            }
        }
        .frame(maxWidth: 712, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 16).padding(.top, 6)
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let stuck = desk.stuck { StuckStrip(desk: desk, stuck: stuck) }
            else if desk.holdUp(person) == .offers { offersMoved }
            else if mark == nil { Text(small).paper(13.5, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 12) {
                if let mark {
                    let word = switch mark { case .sending: "Sending"; case .sent: "Sent today"; case .called: "Called today"; case .skipped: "Skipped today" }
                    Text(word).paper(15, .medium).frame(minHeight: 38)
                    if mark == .sent || mark == .called, !desk.book.hasStopped(person) {
                        Button("Don’t contact again") { desk.stop(person.name, keys: person.keys) }.buttonStyle(PaperLink()).padding(.leading, 8)
                    }
                    if desk.book.hasStopped(person) { Text("On your do-not-contact list").paper(15, .regular, Paper.muted).padding(.leading, 8) }
                } else if person.byEmail {
                    Button(own ? (desk.opened[person.id] != nil ? "I sent it" : "Open in my email") : "Send") { desk.send() }
                        .buttonStyle(PaperButton(wide: 110, small: true)).keyboardShortcut(.return, modifiers: .command).help("Send (⌘Return)").disabled(desk.holdUp(person) != nil).uiTarget("desk:send")
                    Button("Skip") { desk.skip() }.buttonStyle(PaperButton(kind: .alt, small: true)).help("They aren’t contacted, and can come up again after \(DailyBook.gap) days").uiTarget("desk:skip")
                } else {
                    Button("I called") { desk.called() }.buttonStyle(PaperButton(wide: 110, small: true)).keyboardShortcut(.return, modifiers: .command).uiTarget("desk:called")
                    Button("Skip") { desk.skip() }.buttonStyle(PaperButton(kind: .alt, small: true)).uiTarget("desk:skip")
                }
                if mark == nil, desk.board.row(id: person.id) != nil {
                    Button("Hold…") { desk.open(member: person.id); desk.startsHold = true }.buttonStyle(PaperButton(kind: .alt, small: true)).help("Wait until a day you choose, and say why").uiTarget("desk:hold from list")
                }
                Spacer(minLength: 0)
                if !own, person.byEmail, desk.letters.count > 1 {
                    Button("Send all \(desk.letters.count) emails…") { desk.askAll() }.buttonStyle(PaperButton(kind: .alt, small: true)).uiTarget("desk:all")
                }
            }
        }
        .padding(.top, 12).padding(.horizontal, 32).padding(.bottom, 22)
    }

    /// Their own words, from before the gym's offers changed: kept, and never sent without a look.
    private var offersMoved: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("The offer changed after you edited this").paper(16, .medium, Paper.caution)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) { Text("Check it before it goes.").paper(15).fixedSize(); Spacer(minLength: 0); eitherWay }
                HStack(spacing: 18) { eitherWay; Spacer(minLength: 0) }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(Paper.cautionFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private var eitherWay: some View {
        Button("Start over") { desk.startOver(person) }.buttonStyle(PaperLink()).fixedSize().uiTarget("desk:start over")
        Button("Keep my version") { desk.keepMine(person) }.buttonStyle(PaperLink()).fixedSize().uiTarget("desk:keep mine")
    }

    private var small: String {
        if desk.holdUp(person) == .empty { return "This message is empty." }
        if !person.byEmail { return "A guide for the call. Press “I called” once it’s made." }
        if own, desk.opened[person.id] != nil { return "It’s open in your email. Press Send there, then “I sent it” here." }
        let me = DailyWords.signer(person, s), from = s.from.trimmed
        return (from.isEmpty ? "" : "From \(me.isEmpty ? s.gym : me) at \(from). ") + "Your address and how to opt out go at the bottom."
    }
}

/// Why something didn’t happen, and what to do about it.
struct StuckStrip: View {
    let desk: GymDesk
    let stuck: GymDesk.Stuck
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(stuck.title).paper(15, .medium, Paper.caution)
                Text(stuck.text).paper(14, .regular, Paper.ink, leading: 3).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let ids = stuck.perhaps { Button("It didn’t go") { desk.didNotGo(ids) }.buttonStyle(PaperLink()).fixedSize().uiTarget("desk:did not go") }
            if stuck.settings { Button("Open Settings") { Mailer.openAutomationSettings() }.buttonStyle(PaperLink()) }
            Button(stuck.perhaps == nil ? "OK" : "It went") { desk.stuck = nil }.buttonStyle(PaperLink()).fixedSize().uiTarget("desk:stuck ok")
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(Paper.cautionFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct Pencil: View {
    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 10.6, y: 2.9)); p.addLine(to: CGPoint(x: 13.1, y: 5.4)); p.addLine(to: CGPoint(x: 5.6, y: 12.9))
            p.addLine(to: CGPoint(x: 2.5, y: 13.5)); p.addLine(to: CGPoint(x: 3.1, y: 10.4)); p.closeSubpath()
        }
        .stroke(Paper.muted, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round)).frame(width: 16, height: 16).accessibilityHidden(true)
    }
}

/// Nobody left on the list that is showing.
private struct AllDone: View {
    let desk: GymDesk

    private var sum: String {
        let done = desk.dayPlan.people.compactMap { desk.mark($0) }
        func n(_ m: GymDesk.Mark) -> Int { done.filter { $0 == m }.count }
        let sent = n(.sent), going = n(.sending)
        return [sent > 0 ? Format.plural(sent, "email sent", "emails sent") : nil, going > 0 ? "\(going) on the way" : nil, n(.called) > 0 ? Format.plural(n(.called), "call made", "calls made") : nil, n(.skipped) > 0 ? "\(n(.skipped)) skipped" : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }

    /// Someone matches a playbook the owner hasn't said yes to.
    private var waits: Bool { PlaybookKind.allCases.contains { desk.waitingForOK($0) != (0, 0) } }

    var body: some View {
        let nobody = desk.plan.people.isEmpty, all = desk.doneToday, later = min(20, desk.dayPlan.later), contacted = desk.dayStanding.contactedToday
        VStack(alignment: .leading, spacing: 20) {
            Text(all && !desk.dayPlan.people.isEmpty ? "Today’s list is done" : nobody && !all ? "Nobody at \(desk.named(desk.place)) today" : nobody ? "Nobody is on today’s list" : "\(desk.named(desk.place)) is done for today")
                .paper(27, leading: 1).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(all && !desk.dayPlan.people.isEmpty ? "\(sum). " + (contacted > 0 && !desk.practice ? "If someone replies “stop”, open them in Members and press Never contact. " : "") + (later > 0 ? "\(Format.plural(later, "more person comes", "more people come")) up next." : "Nobody else on this list is waiting.")
                 : all && waits ? "People are waiting for you to approve them. Nobody comes up here until you do."
                 : all ? "Add a newer member list to see who has gone inactive since."
                 : "\(Format.plural(desk.openToday, "person is", "people are")) on today’s list at your other locations.")
                .paper(16, .regular, Paper.second, leading: 5).frame(maxWidth: 460, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                if !all { Button("Show all locations") { desk.write() }.buttonStyle(PaperButton(small: true)).uiTarget("desk:next") }
                else if !desk.dayPlan.people.isEmpty { Button("Go to Results") { desk.page = .back }.buttonStyle(PaperButton(small: true)).uiTarget("desk:next") }
                else if waits { Button("Review and approve") { desk.page = .playbooks }.buttonStyle(PaperButton(small: true)).uiTarget("desk:next") }
                else { Button("Back to Home") { desk.page = .home }.buttonStyle(PaperButton(small: true)).uiTarget("desk:next") }
            }
            if let n = desk.note { NoteStrip(note: n) { desk.takeBack() } }
            if let stuck = desk.stuck { StuckStrip(desk: desk, stuck: stuck) }
        }
        .padding(.horizontal, 40).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
