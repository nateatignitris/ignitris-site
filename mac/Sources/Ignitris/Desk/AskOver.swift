import SwiftUI
import IgnitrisCore

/// What is asked over the page, on a white sheet with the page dimmed behind it.
struct AskOver: View {
    let desk: GymDesk
    let ask: GymDesk.Ask

    var body: some View {
        ZStack {
            Paper.ink.opacity(0.38).ignoresSafeArea()
                .onTapGesture { if ask == .all || ask == .why { desk.ask = nil } }
            GeometryReader { g in
                Group {
                    switch ask {
                    case .first(let all): FirstCheck(desk: desk, all: all, room: g.size.height - 48)
                    case .offers: FirstCheck(desk: desk, all: false, offers: true, room: g.size.height - 48)
                    case .all: SendAll(desk: desk)
                    case .details: DetailsCard(desk: desk, room: g.size.height - 48)
                    case .why: WhySheet(desk: desk, room: g.size.height - 48)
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
        let l = desk.letters, former = l.filter(\.quit).count, left = desk.toCheck.count
        VStack(alignment: .leading, spacing: 14) {
            Text("Send all \(l.count) emails?").paper(26, .medium).accessibilityAddTraits(.isHeader)
            Text("To \(DailySays.both(inactive: l.count - former, former: former))." + (former > 0 && desk.settings.offersHalf ? " Former members get your half-price offer." : "")
                 + (desk.practice ? " This is the demo, so nothing is really sent." : "")
                 + (left > 0 ? " Not included: \(left == 1 ? "1 edited message you need to check" : "\(left) edited messages you need to check")." : ""))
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

/// Where everyone counted on the list stands today: why the day's list is shorter. The numbers add up to all of them.
private struct WhySheet: View {
    let desk: GymDesk
    let room: CGFloat
    var body: some View {
        let at = desk.whyAt, one = !at.isEmpty, c = one ? desk.standing : desk.dayStanding, pool = one ? desk.pool.at(at) : desk.pool
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(DailySays.how).paper(26, .medium).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(DailySays.builtFrom(c, place: at)).paper(16, .regular, Paper.second, leading: 4).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 32)
            SheetLines(room: room - 220) {
                VStack(spacing: 0) {
                    ForEach(DailySays.standing(c, states: pool.byLaw.keys.sorted())) { l in
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text(Format.int(Double(l.count))).paper(17, .medium).frame(minWidth: 52, alignment: .trailing)
                            Text(l.text).paper(16, .regular, Paper.second, leading: 3).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 10)
                        .overlay(alignment: .top) { Rectangle().fill(Paper.line).frame(height: 1) }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            HStack { Spacer(); Button("Done") { desk.ask = nil }.buttonStyle(PaperButton()).keyboardShortcut(.defaultAction).uiTarget("desk:why done") }
                .padding(.top, 8).padding(.horizontal, 32)
        }
        .padding(.vertical, 32)
    }
}

/// What the gym's emails may offer. Off means no email mentions it.
struct OfferTicks: View {
    @Binding var s: DailySettings
    let today: String
    /// Offers kept from before anyone was asked: a tick of their own says they still hold.
    var fromBefore = false
    /// The same, on a page whose button is the yes.
    var asking = false
    /// Only what one playbook's messages offer.
    var only: PlaybookKind?
    var small = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if only != .new { PaperTick(text: only == nil ? "Former members: half-price first month back" : "Half-price first month back", on: tick(\.half), small: small).uiTarget("desk:offer half") }
            if s.half, only != .new {
                VStack(alignment: .leading, spacing: 8) {
                    if (s.joiningFee ?? 0) > 0 { PaperTick(text: "No enrollment fee", on: Binding(get: { s.noFee == true }, set: { s.noFee = $0; agree() }), small: small).uiTarget("desk:offer fee") }
                    if let says = DailyWords.offer(asked, today: today) { note("“\(says.prefix(1).uppercased() + says.dropFirst())”") }
                }
                .padding(.leading, 36)
            }
            if only != .former { PaperTick(text: only == nil ? "New members: free 30-minute coach session" : "Free 30-minute coach session", on: tick(\.coach), small: small).uiTarget("desk:offer coach") }
            if fromBefore, s.half || s.coach {
                VStack(alignment: .leading, spacing: 6) {
                    PaperTick(text: "Yes, use these offers in emails", on: Binding(get: { s.offersAgreed == true }, set: { s.offersAgreed = $0 })).uiTarget("desk:offer agree")
                    note("Saved in an earlier version. Emails leave them out until you confirm.")
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Paper.cautionFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                note(asking && (s.half || s.coach) ? "Saved in an earlier version. Keep them only if your gym still offers them." : "Only tick what your gym will honor.")
            }
        }
        .padding(.vertical, 5)
    }
    /// The offer as it would read, once agreed to.
    private var asked: DailySettings { var t = s; t.offersAgreed = true; return t }
    private func agree() { if !fromBefore { s.offersAgreed = true } }
    private func tick(_ k: WritableKeyPath<DailySettings, Bool>) -> Binding<Bool> { Binding(get: { s[keyPath: k] }, set: { s[keyPath: k] = $0; agree() }) }
    private func note(_ t: String) -> some View { Text(t).paper(14.5, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true) }
}

/// Once, before the first email ever goes out; and for a gym that was sending before offers were asked about, once more
/// for those alone.
private struct FirstCheck: View {
    let desk: GymDesk
    let all: Bool
    /// Only about the offers, with no email waiting behind it.
    var offers = false
    let room: CGFloat
    @Environment(\.textScale) private var scale
    @State private var s = DailySettings()
    @State private var ready = false
    @State private var testing = false
    @State private var tested: String?
    @State private var wrong: GymDesk.Stuck?
    @State private var offersOnly = false

    var body: some View {
        let own = s.route == .own
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(offersOnly ? "Are these offers still right?" : "Before your first email").paper(26, .medium).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                if offersOnly {
                    Text("They were saved in an earlier version. Emails leave them out until you confirm.")
                        .paper(16, .regular, Paper.second, leading: 4).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 32)
            SheetLines(room: room - around) { VStack(spacing: 0) {
                if offersOnly { OfferTicks(s: $s, today: desk.today) } else { lines(own) }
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
        .onAppear {
            guard !ready else { return }
            offersOnly = offers || desk.settings.checked && desk.settings.missing.isEmpty
            s = desk.settings
            // The button below is the yes.
            s.offersAgreed = true
            ready = true
        }
    }

    @ViewBuilder private func lines(_ own: Bool) -> some View {
        AnswerLine(label: "Signed by") { PaperField(name: "Signed by", text: $s.signer, prompt: "Dana") }
        AnswerLine(label: "Sent from") {
            VStack(alignment: .leading, spacing: 6) {
                PaperField(name: "Sent from", text: $s.from, prompt: "hello@yourgym.com").uiTarget("desk:check from")
                note(own ? "Each email opens in your email app. You press Send there." : "An address you use in Mail on this Mac.")
                if !desk.practice {
                    Button(own ? "Send with Mail instead" : "I don’t use Mail on this Mac") { s.route = own ? .mail : .own }.buttonStyle(PaperLink(size: 14.5)).padding(.vertical, -6)
                }
            }
        }
        AnswerLine(label: "Gym address") {
            VStack(alignment: .leading, spacing: 6) {
                PaperField(name: "Your gym’s mailing address", text: $s.address, prompt: "Street, city, state and ZIP").uiTarget("desk:check address")
                note("Goes at the bottom of every email.")
            }
        }
        AnswerLine(label: "Offers") { OfferTicks(s: $s, today: desk.today, asking: desk.settings.offersUnconfirmed) }
        AnswerLine(label: "Opt-outs") { note("Ignitris can’t read replies. If someone replies “stop”, add them to Do not contact in Gym settings.") }
        AnswerLine(label: "Compare") { PaperTick(text: "Leave out 1 in 5 people at random", on: $s.compare).padding(.vertical, 5) }
        note("Email and discount rules differ by state. Check yours.").frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
            .overlay(alignment: .top) { Rectangle().fill(Paper.line).frame(height: 1) }
    }

    private func note(_ t: String) -> some View { Text(t).paper(14.5, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder private func testFirst(_ own: Bool) -> some View {
        if !desk.practice, !own, !offers {
            Button(testing ? "Sending…" : "Send me a test first") { test() }.buttonStyle(PaperLink()).fixedSize().disabled(testing || !s.missing.isEmpty || desk.testPerson == nil).uiTarget("desk:check test")
        }
    }

    @ViewBuilder private func answers(_ own: Bool) -> some View {
        Button("Not now") { desk.ask = nil }.buttonStyle(PaperButton(kind: .alt)).fixedSize()
        Button(offers ? "Save" : changed ? "Save and show the email" : own && !desk.practice ? "Looks good" : all ? "Looks good, send \(desk.letters.count)" : "Looks good, send it") { wrong = desk.passCheck(s, all: all) ? nil : desk.takeStuck() }
            .buttonStyle(PaperButton()).fixedSize().keyboardShortcut(.defaultAction).disabled(!offers && !s.missing.isEmpty).uiTarget("desk:check yes")
    }

    /// What the sheet needs besides its lines: the title, the buttons (on two rows when the words are long or large) and
    /// anything it has to say.
    private var around: CGFloat {
        (scale > 1.1 || changed ? 280 : 190) + (offersOnly ? 60 * scale : 0) + (tested == nil ? 0 : 54 * scale) + (wrong == nil ? 0 : 100 * scale)
    }

    /// The offers here aren't the ones in the message they were reading, so it is shown again before it goes.
    private var changed: Bool { ready && !s.offersSame(as: desk.settings) }

    private func test() {
        testing = true
        tested = nil
        // Whose message it is, and whether it carries the changes made to it.
        let who = desk.testPerson, mine = who.flatMap { p in desk.hasEdits(p) ? desk.testIsMine(p, s) : nil }
        Task {
            let wrong = await desk.sendTest(s)
            testing = false
            tested = wrong.map { "\($0.title). \($0.text)" } ?? "Sent to \(s.from.trimmed): \(who?.first ?? "today")’s email" + (mine == false ? ", without your edits, because the offers changed." : ".")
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
            Text("Gym settings").paper(26, .medium).accessibilityAddTraits(.isHeader).padding(.horizontal, 32).padding(.bottom, 16)
            SheetLines(room: room - (wrong == nil ? 200 : 290)) { VStack(alignment: .leading, spacing: 0) {
            AnswerLine(label: "Do not contact", wide: w) {
                VStack(alignment: .leading, spacing: 6) {
                    PaperField(name: "Someone who asked not to be contacted", text: $asked, prompt: "Type a name or email").uiTarget("desk:stop name")
                    let found = desk.find(asked)
                    ForEach(found) { m in
                        HStack {
                            Text(m.name).paper(15, .medium).lineLimit(1)
                            Text(m.email).paper(14.5, .regular, Paper.muted).lineLimit(1)
                            Spacer(minLength: 6)
                            Button("Don’t contact again") {
                                if desk.stop(m.name, keys: m.keys) { asked = ""; wrong = nil } else { wrong = desk.takeStuck() }
                            }
                            .buttonStyle(PaperLink()).fixedSize().uiTarget("desk:stop \(m.email.isEmpty ? m.name : m.email)")
                        }
                    }
                    if found.isEmpty, asked.trimmed.count >= 2 {
                        Text(desk.alreadyStopped(asked) ? "Already on your do-not-contact list." : "Nobody by that name. Type their full email address to add it.")
                            .paper(14.5, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
                    }
                    if asked.isEmpty { Text("Ignitris can’t read replies. Add anyone who replies “stop”." + (desk.book.stops.isEmpty ? "" : " \(Format.plural(desk.book.stops.count, "person", "people")) on the list.")).paper(14.5, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true) }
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
            AnswerLine(label: "Enrollment fee", wide: w) {
                HStack(spacing: 12) {
                    if ready { PaperMoney(name: "Enrollment fee", amount: Binding(get: { s.joiningFee ?? 0 }, set: { s.joiningFee = $0 > 0 ? $0 : nil })).frame(width: 120) }
                    Text("Leave blank if you don’t charge one").paper(15, .regular, Paper.muted).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            AnswerLine(label: "Emails signed by", wide: w) { PaperField(name: "Emails signed by", text: $s.signer, prompt: "Dana") }
            AnswerLine(label: "Sent from", wide: w) { PaperField(name: "Sent from", text: $s.from, prompt: "hello@yourgym.com") }
            AnswerLine(label: "Mailing address", wide: w) { PaperField(name: "Mailing address", text: $s.address, prompt: "Street, city, state and ZIP") }
            AnswerLine(label: "Send with", wide: w) {
                PaperPicker(name: "How emails are sent", options: [(DailyRoute.mail, "Mail on this Mac"), (.own, "My own email app, one at a time")], choice: $s.route)
            }
            AnswerLine(label: "Offers", wide: w) {
                OfferTicks(s: $s, today: desk.today, fromBefore: desk.settings.offersUnconfirmed)
            }
            AnswerLine(label: "Compare", wide: w) {
                PaperTick(text: "Leave out 1 in 5 people at random", on: $s.compare).padding(.vertical, 5)
            }
            if !desk.pool.clubs.isEmpty {
                AnswerLine(label: "Locations", wide: w) {
                    VStack(alignment: .leading, spacing: 8) {
                        Button(states ? "Hide" : "Set who signs and the state for each") { states.toggle() }.buttonStyle(PaperLink(size: 16))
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
            AnswerLine(label: "Security", wide: 150) { PaperTick(text: "Ask for Touch ID or your password to open", on: $signInOnOpen).padding(.vertical, 6) }
            if model.gymDesk != nil, model.signedIn {
                AnswerLine(label: "New lists", wide: 150) {
                    if let f = model.listFolder {
                        HStack { Text(f.lastPathComponent).paper(16).lineLimit(1); Spacer(); Button("Stop checking") { model.stopWatchingListFolder() }.buttonStyle(PaperLink()) }
                    } else {
                        Button("Check a folder automatically…") { model.chooseListFolder() }.buttonStyle(PaperLink(size: 16))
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
            Text("Your member data stays on this Mac.").paper(15, .regular, Paper.muted).padding(.top, 14)
        }
        .padding(28).frame(width: 540).background(Paper.sheet)
    }
}
