import SwiftUI
import IgnitrisCore

/// What is asked over the page, on a white sheet with the page dimmed behind it.
struct AskOver: View {
    let desk: GymDesk
    let ask: GymDesk.Ask

    var body: some View {
        ZStack {
            Paper.ink.opacity(0.38).ignoresSafeArea()
                .onTapGesture { if ask == .all { desk.ask = nil } }
            GeometryReader { g in
                Group {
                    switch ask {
                    case .first(let all): FirstCheck(desk: desk, all: all, room: g.size.height - 48)
                    case .all: SendAll(desk: desk)
                    case .details: DetailsCard(desk: desk, room: g.size.height - 48)
                    }
                }
                .frame(maxWidth: ask == .details ? 660 : 560)
                .background { RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Paper.sheet).shadow(color: Paper.ink.opacity(0.3), radius: 40, y: 24) }
                .padding(24).frame(width: g.size.width, height: g.size.height)
            }
        }
        .onExitCommand { desk.ask = nil }
        .accessibilityAddTraits(.isModal)
    }
}

/// A sheet's lines, which scroll when the window is too short for them, so its buttons can always be seen.
private struct SheetLines<C: View>: View {
    /// The most height there is for the lines.
    let room: CGFloat
    @ViewBuilder var content: C
    @State private var tall: CGFloat = 0
    var body: some View {
        ScrollView {
            content.padding(.horizontal, 32).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(max(tall, 1), max(120, room)))
    }
}

/// One line of a sheet: what it is, and its answer.
struct AnswerLine<A: View>: View {
    let label: String
    var wide: CGFloat = 122
    @ViewBuilder var answer: A
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(label).paper(16, .regular, Paper.muted).frame(width: wide, alignment: .leading)
            answer.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 9).frame(minHeight: 48)
        .overlay(alignment: .top) { Rectangle().fill(Paper.line).frame(height: 1) }
    }
}

private struct SendAll: View {
    let desk: GymDesk
    var body: some View {
        let l = desk.letters, offers = l.filter(\.quit).count, checks = l.count - offers
        let what = [checks > 0 ? Format.plural(checks, "check-in", "check-ins") : nil,
                    offers > 0 ? (desk.settings.half ? Format.plural(offers, "half-price offer", "half-price offers") : Format.plural(offers, "email to someone who quit", "emails to people who quit")) : nil].compactMap { $0 }.joined(separator: " and ")
        VStack(alignment: .leading, spacing: 14) {
            Text("Send all \(l.count) emails?").paper(26, .medium).accessibilityAddTraits(.isHeader)
            Text("\(what). Each one has its own message." + (desk.settings.route == .mail && !desk.practice ? " They go out through Mail, one after another." : ""))
                .paper(17, .regular, Paper.second, leading: 5).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Spacer()
                Button("Not now") { desk.ask = nil }.buttonStyle(PaperButton(kind: .alt))
                Button("Send \(l.count)") { desk.sendAll() }.buttonStyle(PaperButton()).uiTarget("desk:all yes").keyboardShortcut(.defaultAction)
            }
            .padding(.top, 14)
        }
        .padding(32)
    }
}

/// Once, before the first email ever goes out.
private struct FirstCheck: View {
    let desk: GymDesk
    let all: Bool
    let room: CGFloat
    @Environment(\.textScale) private var scale
    @State private var s = DailySettings()
    @State private var ready = false
    @State private var testing = false
    @State private var tested: String?
    @State private var wrong: GymDesk.Stuck?

    var body: some View {
        let own = s.route == .own
        VStack(alignment: .leading, spacing: 14) {
            Text("Before your first email goes out").paper(26, .medium).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader).padding(.horizontal, 32)
            SheetLines(room: room - (scale > 1.1 ? 270 : 190)) { VStack(spacing: 0) {
                AnswerLine(label: "Signed by") { PaperField(name: "Signed by", text: $s.signer, prompt: "Dana") }
                AnswerLine(label: "Sent from") {
                    VStack(alignment: .leading, spacing: 6) {
                        PaperField(name: "Sent from", text: $s.from, prompt: "hello@yourgym.com").uiTarget("desk:check from")
                        Text(own ? "Each message opens in your own email, and you press Send there." : "An address you already use in Mail on this Mac. Replies go there too.").paper(14.5, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
                        if !desk.practice {
                            Button(own ? "Send them through Mail instead" : "I don’t use Mail on this Mac") { s.route = own ? .mail : .own }.buttonStyle(PaperLink(size: 14.5)).padding(.vertical, -6)
                        }
                    }
                }
                AnswerLine(label: "Your address") {
                    VStack(alignment: .leading, spacing: 6) {
                        PaperField(name: "Your gym’s mailing address", text: $s.address, prompt: "Street, city, state and ZIP").uiTarget("desk:check address")
                        Text("The law asks for it at the bottom of every email.").paper(14.5, .regular, Paper.muted)
                    }
                }
                AnswerLine(label: "Discounts") {
                    Text(discounts).paper(16, leading: 4).fixedSize(horizontal: false, vertical: true)
                }
                PaperTick(text: "Leave 1 in 5 people alone, picked at random. Then you’ll see how many come back because you wrote.", on: $s.compare)
                    .padding(.top, 14)
                    .overlay(alignment: .top) { Rectangle().fill(Paper.line).frame(height: 1) }
            } }
            if let wrong { WrongLine(wrong: wrong) }
            if let tested { Text(tested).paper(15, .regular, Paper.muted, leading: 3).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 32) }
            // At the larger text sizes the test goes on a line of its own, so no button is cut short.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { testFirst(own); Spacer(minLength: 0); answers(own) }
                VStack(alignment: .trailing, spacing: 6) {
                    testFirst(own).frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 12) { answers(own) }
                }
            }
            .padding(.top, 10).padding(.horizontal, 32)
        }
        .padding(.vertical, 32)
        .onAppear { if !ready { s = desk.settings; ready = true } }
    }

    @ViewBuilder private func testFirst(_ own: Bool) -> some View {
        if !desk.practice, !own {
            Button(testing ? "Sending…" : "Send me a test first") { test() }.buttonStyle(PaperLink()).fixedSize().disabled(testing || !s.missing.isEmpty)
        }
    }

    @ViewBuilder private func answers(_ own: Bool) -> some View {
        Button("Not now") { desk.ask = nil }.buttonStyle(PaperButton(kind: .alt)).fixedSize()
        Button(own && !desk.practice ? "Looks good" : all ? "Looks good, send \(desk.letters.count)" : "Looks good, send") { wrong = desk.passCheck(s, all: all) ? nil : desk.takeStuck() }
            .buttonStyle(PaperButton()).fixedSize().keyboardShortcut(.defaultAction).disabled(!s.missing.isEmpty).uiTarget("desk:check yes")
    }

    private var discounts: String {
        guard s.half else { return "None. People who quit are asked back at your usual price." }
        let price = s.samePrice && s.dues > 0 ? "first month back at \(DailyWords.money(s.dues / 2))" : "first month back at half price"
        return "Only for people who quit: \(price)\((s.joiningFee ?? 0) > 0 ? ", no joining fee" : "")."
    }

    private func test() {
        testing = true
        tested = nil
        Task {
            let wrong = await desk.sendTest(s)
            testing = false
            tested = wrong.map { "\($0.title). \($0.text)" } ?? "Sent to \(s.from.trimmed). Look for it there, and check it says who it’s from."
        }
    }
}

/// Why a sheet's button didn't do it, on the sheet itself.
private struct WrongLine: View {
    let wrong: GymDesk.Stuck
    var body: some View {
        Text("\(wrong.title). \(wrong.text)").paper(15, .regular, Paper.caution, leading: 3).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Paper.cautionFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).padding(.horizontal, 32)
    }
}

/// Everything about the gym that its emails and its sums use.
struct DetailsCard: View {
    let desk: GymDesk
    let room: CGFloat
    @State private var s = DailySettings()
    @State private var ready = false
    @State private var states = false
    @State private var asked = ""
    @State private var wrong: GymDesk.Stuck?

    var body: some View {
        let w: CGFloat = 170
        VStack(alignment: .leading, spacing: 0) {
            Text("Your gym’s details").paper(26, .medium).accessibilityAddTraits(.isHeader).padding(.horizontal, 32).padding(.bottom, 16)
            SheetLines(room: room - (wrong == nil ? 200 : 290)) { VStack(alignment: .leading, spacing: 0) {
            AnswerLine(label: "Someone said stop?", wide: w) {
                VStack(alignment: .leading, spacing: 6) {
                    PaperField(name: "Someone who asked for no more emails", text: $asked, prompt: "Type their name or email").uiTarget("desk:stop name")
                    let found = desk.find(asked)
                    ForEach(found) { m in
                        HStack {
                            Text(m.name).paper(15, .medium).lineLimit(1)
                            Text(m.email).paper(14.5, .regular, Paper.muted).lineLimit(1)
                            Spacer(minLength: 6)
                            Button("Never write again") {
                                if desk.stop(m.name, keys: m.keys) { asked = ""; wrong = nil } else { wrong = desk.takeStuck() }
                            }
                            .buttonStyle(PaperLink()).fixedSize().uiTarget("desk:stop \(m.email.isEmpty ? m.name : m.email)")
                        }
                    }
                    if found.isEmpty, asked.trimmed.count >= 2 {
                        Text(desk.alreadyStopped(asked) ? "They already won’t be written to again." : "Nobody by that name. Type their whole email address and you can stop that.")
                            .paper(14.5, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
                    }
                    if asked.isEmpty { Text(desk.book.stops.isEmpty ? "They won’t come up again." : "\(Format.plural(desk.book.stops.count, "person", "people")) won’t be written to again.").paper(14.5, .regular, Paper.muted) }
                }
            }
            AnswerLine(label: "Name", wide: w) { PaperField(name: "Gym name", text: $s.gym) }
            AnswerLine(label: "Membership", wide: w) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        if ready { PaperMoney(name: "Membership price a month", amount: $s.dues).frame(width: 120) }
                        Text("a month").paper(16, .regular, Paper.muted)
                    }
                    PaperTick(text: "Everyone pays this price", on: $s.samePrice)
                }
            }
            AnswerLine(label: "Joining fee", wide: w) {
                HStack(spacing: 12) {
                    if ready { PaperMoney(name: "Joining fee", amount: Binding(get: { s.joiningFee ?? 0 }, set: { s.joiningFee = $0 > 0 ? $0 : nil })).frame(width: 120) }
                    Text("Leave it empty if you don’t charge one").paper(15, .regular, Paper.muted).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            AnswerLine(label: "Emails signed by", wide: w) { PaperField(name: "Emails signed by", text: $s.signer, prompt: "Dana") }
            AnswerLine(label: "Sent from", wide: w) { PaperField(name: "Sent from", text: $s.from, prompt: "hello@yourgym.com") }
            AnswerLine(label: "Mailing address", wide: w) { PaperField(name: "Mailing address", text: $s.address, prompt: "Street, city, state and ZIP") }
            AnswerLine(label: "How they’re sent", wide: w) {
                PaperPicker(name: "How emails are sent", options: [(DailyRoute.mail, "Ignitris sends them through Mail"), (.own, "I send each one from my own email")], choice: $s.route)
            }
            AnswerLine(label: "What we offer", wide: w) {
                VStack(alignment: .leading, spacing: 12) {
                    PaperTick(text: "People who quit: first month back at half price", on: $s.half)
                    PaperTick(text: "New members: a free half hour with a coach", on: $s.coach)
                    PaperTick(text: "Leave 1 in 5 people alone, to see what writing does", on: $s.compare)
                }
                .padding(.vertical, 5)
            }
            if !desk.pool.clubs.isEmpty {
                AnswerLine(label: "Locations", wide: w) {
                    VStack(alignment: .leading, spacing: 8) {
                        Button(states ? "Hide them" : "Who signs, and the state, for each of \(desk.pool.clubs.count)") { states.toggle() }.buttonStyle(PaperLink(size: 16))
                        if states {
                            ForEach(desk.pool.clubs, id: \.self) { c in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(c).paper(15, .medium).lineLimit(1)
                                    HStack(spacing: 8) {
                                        PaperField(name: "Signed by at \(c)", text: Binding(get: { s.signers[c] ?? "" }, set: { s.signers[c] = $0.isEmpty ? nil : $0 }), prompt: s.signer.isEmpty ? "Signed by" : s.signer)
                                        PaperPicker(name: "State for \(c)", options: AskPage.states,
                                                    choice: Binding(get: { s.states[c] ?? "" }, set: { s.states[c] = $0.isEmpty ? nil : $0 }), placeholder: "State").frame(width: 190)
                                    }
                                }
                                .padding(.bottom, 6)
                            }
                        }
                    }
                }
            }
            } }
            if let wrong { WrongLine(wrong: wrong).padding(.bottom, 14) }
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { desk.ask = nil }.buttonStyle(PaperButton(kind: .alt))
                Button("Save") { if desk.change(s) { desk.ask = nil } else { wrong = desk.takeStuck() } }.buttonStyle(PaperButton()).uiTarget("desk:save").keyboardShortcut(.defaultAction).disabled(s.gym.trimmed.isEmpty)
            }
            .padding(.top, 18).padding(.horizontal, 32)
            .overlay(alignment: .top) { Rectangle().fill(Paper.line).frame(height: 1) }
        }
        .padding(.vertical, 32)
        .onAppear { if !ready { s = desk.settings; ready = true } }
    }
}

/// The Settings window: how the app itself behaves on this Mac.
struct DeskSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage("signInOnOpen") private var signInOnOpen = true

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 0) {
            AnswerLine(label: "Text size", wide: 150) { PaperPicker(name: "Text size", options: TextSize.allCases.map { ($0, $0.label) }, choice: $model.textSize) }
            AnswerLine(label: "Opening Ignitris", wide: 150) { PaperTick(text: "Ask for Touch ID or your Mac’s password", on: $signInOnOpen).padding(.vertical, 6) }
            if model.gymDesk != nil, model.signedIn {
                AnswerLine(label: "New lists", wide: 150) {
                    if let f = model.listFolder {
                        HStack { Text(f.lastPathComponent).paper(16).lineLimit(1); Spacer(); Button("Stop watching") { model.stopWatchingListFolder() }.buttonStyle(PaperLink()) }
                    } else {
                        Button("Watch a folder for them…") { model.chooseListFolder() }.buttonStyle(PaperLink(size: 16))
                    }
                }
            }
            AnswerLine(label: "Your data", wide: 150) {
                HStack(spacing: 18) {
                    Button("Show in Finder") { NSWorkspace.shared.open(AppModel.dataDirectory) }.buttonStyle(PaperLink(size: 16))
                    Button("Daily backups") {
                        try? FileManager.default.createDirectory(at: AppModel.backupsDirectory, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(AppModel.backupsDirectory)
                    }
                    .buttonStyle(PaperLink(size: 16))
                }
            }
            Text("Everything Ignitris knows about your members stays on this Mac.").paper(15, .regular, Paper.muted).padding(.top, 14)
        }
        .padding(28).frame(width: 540).background(Paper.sheet)
    }
}
