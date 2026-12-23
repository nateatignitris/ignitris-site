import SwiftUI
import IgnitrisCore

/// Today's people on the left, the message to the one chosen on the right.
struct WritePage: View {
    let desk: GymDesk

    var body: some View {
        HStack(spacing: 0) {
            Names(desk: desk).frame(width: 392)
            Rectangle().fill(Paper.line).frame(width: 1)
            Group {
                if let p = desk.person { Message(desk: desk, person: p).id(p.id) } else { AllDone(desk: desk) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .sheet()
        .frame(maxWidth: 1304)
        .padding(.horizontal, 28).padding(.top, 4).padding(.bottom, 32)
    }
}

private struct Names: View {
    @Environment(AppModel.self) private var model
    let desk: GymDesk

    private var headline: String { desk.open.isEmpty ? "All done here" : Format.plural(desk.open.count, "person to write to", "people to write to") }
    private var under: String {
        let more = min(20, desk.dayPlan.later)
        if !desk.place.isEmpty {
            let n = desk.pool.places.first { $0.name == desk.place }?.count ?? 0
            return "\(Format.plural(n, "person has", "people have")) stopped coming here." + (desk.plan.later > 0 ? " The best chances come up first, 20 a day." : "")
        }
        return (desk.open.isEmpty ? "" : "Best chances first. ") + (more > 0 ? "\(more) more tomorrow." : "That’s everyone for now.")
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline).paper(22, .medium).accessibilityAddTraits(.isHeader)
                    Text(under).paper(15, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
                }
                if desk.pool.clubs.count > 1 {
                    PaperPicker(name: "Location", options: [("", "All locations")] + desk.pool.clubs.map { ($0, $0) },
                                choice: Binding(get: { desk.place }, set: { desk.write($0) }))
                }
                if desk.listAge > 9 {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Your list is \(desk.listAge) days old. Some of these people may have been in since.")
                            .paper(14.5, .regular, Paper.caution, leading: 2).fixedSize(horizontal: false, vertical: true)
                        Button("Bring in a newer list") { desk.practice ? (desk.page = .back) : model.chooseLists() }.buttonStyle(PaperLink(size: 14.5)).padding(.bottom, -6)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Paper.cautionFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 22).padding(.horizontal, 24).padding(.bottom, 14)
            ScrollViewReader { at in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(desk.plan.people) { p in row(p).id(p.id) }
                    }
                    .padding(.horizontal, 12).padding(.bottom, 12)
                }
                .onChange(of: desk.selected) { _, id in if let id { withAnimation(.easeOut(duration: 0.2)) { at.scrollTo(id) } } }
            }
        }
    }

    private func row(_ p: DailyPerson) -> some View {
        let on = desk.selected == p.id, mark = desk.mark(p)
        let state = switch mark { case .sending: "Sending"; case .sent: "Sent"; case .called: "Called"; case .skipped: "Skipped"; case nil: p.byEmail ? "" : "Call" }
        return Button { desk.select(p.id) } label: {
            HStack(spacing: 14) {
                InitialsDisc(name: p.name, id: p.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).paper(16.5, .medium, mark == nil ? Paper.ink : Paper.muted).lineLimit(1)
                    Text(DailyWords.why(p)).paper(14.5, .regular, Paper.muted).lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 4)
                if !state.isEmpty { Text(state).paper(14, .medium, mark == .sent || mark == .called ? Paper.done : Paper.muted).lineLimit(1).fixedSize() }
            }
            .padding(12)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 16) {
                    Text(person.name).paper(29).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if let n = desk.note { NoteStrip(note: n) { desk.takeBack() }.uiTarget("desk:note").transition(.opacity) }
                }
                .frame(minHeight: 44)
                Text(DailyWords.facts(person, s, today: desk.today)).paper(16, .regular, Paper.muted, leading: 3).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 26).padding(.horizontal, 40).padding(.bottom, 18)
            line.padding(.horizontal, 40)
            words
            foot
        }
        .animation(.easeOut(duration: 0.15), value: desk.note)
    }

    private var line: some View {
        HStack(spacing: 14) {
            if person.byEmail {
                Text("Subject").paper(16, .regular, Paper.muted)
                Text(desk.subject(person)).paper(16, .medium).lineLimit(1)
                Spacer(minLength: 8)
                if mark == nil {
                    HStack(spacing: 8) {
                        Pencil()
                        Text("Click the words to change them").lineLimit(1)
                    }
                    .paper(15, .regular, Paper.muted).fixedSize()
                }
            } else {
                Text("Call \(person.phone)").paper(16, .medium).textSelection(.enabled)
                Spacer(minLength: 8)
                Text("No email on file").paper(16, .regular, Paper.muted)
            }
        }
        .padding(.vertical, 14)
        .overlay(alignment: .top) { Rectangle().fill(Paper.line).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(Paper.line).frame(height: 1) }
    }

    /// The message itself, which can be typed over until it goes.
    private var words: some View {
        Group {
            if mark == nil {
                TextEditor(text: Binding(get: { desk.text(person) }, set: { desk.edit(person, $0) }))
                    .font(.ig(17 * scale)).lineSpacing(6.5 * scale).foregroundStyle(Paper.ink)
                    .scrollContentBackground(.hidden).focused($typing)
                    .padding(.vertical, 14).padding(.horizontal, 11)
                    .background(typing || hover ? Paper.field : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onHover { hover = $0 }.uiTarget("desk:message")
                    .accessibilityLabel("Message to \(person.name)")
            } else {
                ScrollView {
                    Text(desk.text(person)).paper(17, .regular, Paper.second, leading: 6.5).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14).padding(.horizontal, 16)
                }
            }
        }
        .frame(maxWidth: 712, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 24).padding(.top, 6)
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let stuck = desk.stuck { StuckStrip(desk: desk, stuck: stuck) }
            else if mark == nil { Text(small).paper(15, .regular, Paper.muted, leading: 3).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 12) {
                if let mark {
                    let word = switch mark { case .sending: "Sending"; case .sent: "Sent today"; case .called: "Called today"; case .skipped: "Skipped today" }
                    Text(word).paper(17, .medium).frame(minHeight: 50)
                    if mark == .sent || mark == .called, !desk.book.hasStopped(person) {
                        Button("\(person.first) asked us to stop") { desk.stop(person.name, keys: person.keys) }.buttonStyle(PaperLink()).padding(.leading, 8)
                    }
                    if desk.book.hasStopped(person) { Text("Won’t be written to again").paper(15, .regular, Paper.muted).padding(.leading, 8) }
                } else if person.byEmail {
                    Button(own ? (desk.opened.contains(person.id) ? "I sent it" : "Open in my email") : "Send") { desk.send() }
                        .buttonStyle(PaperButton(wide: 150)).keyboardShortcut(.return, modifiers: .command).help("Send (⌘Return)").uiTarget("desk:send")
                    Button("Skip") { desk.skip() }.buttonStyle(PaperButton(kind: .alt)).uiTarget("desk:skip")
                } else {
                    Button("I called") { desk.called() }.buttonStyle(PaperButton(wide: 150)).keyboardShortcut(.return, modifiers: .command).uiTarget("desk:called")
                    Button("Skip") { desk.skip() }.buttonStyle(PaperButton(kind: .alt))
                }
                Spacer(minLength: 0)
                if !own, person.byEmail, desk.letters.count > 1 {
                    Button("Send all \(desk.letters.count) emails…") { desk.askAll() }.buttonStyle(PaperButton(kind: .alt)).uiTarget("desk:all")
                }
            }
        }
        .padding(.top, 14).padding(.horizontal, 40).padding(.bottom, 28)
    }

    private var small: String {
        if !person.byEmail { return "Press “I called” when you or the front desk have called." }
        if own, desk.opened.contains(person.id) { return "It’s open in your email. Press Send there, then “I sent it” here." }
        let me = DailyWords.signer(person, s), from = s.from.trimmed
        return (from.isEmpty ? "" : "From \(me.isEmpty ? s.gym : me) at \(from). ") + "Your gym’s address and how to stop these emails go at the bottom."
    }
}

/// Why the last email didn't go, in the words of what to do about it.
/// Why something didn’t happen, and what to do about it.
struct StuckStrip: View {
    let desk: GymDesk
    let stuck: GymDesk.Stuck
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(stuck.title).paper(16, .medium, Paper.caution)
                Text(stuck.text).paper(15, .regular, Paper.ink, leading: 3).fixedSize(horizontal: false, vertical: true)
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
        return [sent > 0 ? Format.plural(sent, "email sent", "emails sent") : nil, going > 0 ? "\(going) on the way" : nil, n(.called) > 0 ? "\(n(.called)) called" : nil, n(.skipped) > 0 ? "\(n(.skipped)) skipped" : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }

    var body: some View {
        let nobody = desk.dayPlan.people.isEmpty, all = desk.doneToday, later = min(20, desk.dayPlan.later)
        VStack(alignment: .leading, spacing: 20) {
            Text(nobody ? "Nobody to write to today." : all ? "That’s everyone for today." : "That’s everyone at \(desk.named(desk.place)).")
                .paper(38, leading: 1).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(nobody ? "Bring in a newer list on Monday and we’ll look again."
                 : all ? "\(sum). Replies come to your inbox. " + (later > 0 ? "The next \(later) will be ready tomorrow morning." : "That’s everyone on this list.")
                 : "\(Format.plural(desk.openToday, "person", "people")) at your other locations still to write to.")
                .paper(18, .regular, Paper.second, leading: 6).frame(maxWidth: 460, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Button(all ? "See what happens next" : "Show the rest") { if all { desk.page = .back } else { desk.write() } }.buttonStyle(PaperButton()).uiTarget("desk:next")
            if let n = desk.note { NoteStrip(note: n) { desk.takeBack() } }
            if let stuck = desk.stuck { StuckStrip(desk: desk, stuck: stuck) }
        }
        .padding(.horizontal, 64).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
