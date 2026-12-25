import SwiftUI
import UniformTypeIdentifiers
import IgnitrisCore

/// Before there is a gym: bring in the member list, answer the three things a list doesn't say, and see who is inactive.
struct StartFlow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Paper.ground.ignoresSafeArea()
            switch model.intake.step {
            case .start: StartPage().transition(.opacity)
            case .reading(let words): ReadingPage(words: words).transition(.opacity)
            case .columns: ColumnsPage().transition(.opacity)
            case .check: CheckPage().transition(.opacity)
            case .name, .price, .state: AskPage().transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: model.intake.step)
    }
}

/// Takes a member list dropped anywhere on the page.
private struct TakesLists: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var over: Bool
    func body(content: Content) -> some View {
        content.dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            model.takeLists(files)
            return true
        } isTargeted: { over = $0 }
    }
}

extension View {
    func takesLists(_ over: Binding<Bool>) -> some View { modifier(TakesLists(over: over)) }
}

private struct StartPage: View {
    @Environment(AppModel.self) private var model
    @State private var over = false

    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(spacing: 20) {
                    EyesMark(size: 48, glow: 0, spot: .welcome)
                    Text("See your inactive members, and reach out to them.")
                        .paper(38, leading: 1).multilineTextAlignment(.center).frame(maxWidth: 720).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 14) {
                        Text("Drop your member list here").paper(24, .medium)
                        Text("Export it from your gym software, with every location included. It stays on this Mac.")
                            .paper(17, .regular, Paper.muted, leading: 4).multilineTextAlignment(.center).frame(maxWidth: 430).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 12) {
                            Button("Choose a file") { model.chooseLists() }.buttonStyle(PaperButton()).keyboardShortcut(.defaultAction)
                            Button("Try a demo") { model.openPractice() }.buttonStyle(PaperButton(kind: .alt)).uiTarget("desk:practice")
                        }
                        .padding(.top, 12)
                    }
                    .padding(.vertical, 32).padding(.horizontal, 36).frame(maxWidth: 680)
                    .sheet()
                    .overlay { if over { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Paper.blue, lineWidth: 3) } }
                    HStack(spacing: 20) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Find a gym’s locations").paper(17, .medium)
                            Text("Click one to see the others. No member list needed.").paper(15, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Button("Find locations") { model.openFinder() }.buttonStyle(PaperButton(kind: .alt)).fixedSize().uiTarget("desk:find")
                    }
                    .padding(.vertical, 16).padding(.leading, 28).padding(.trailing, 18).frame(maxWidth: 680)
                    .sheet(radius: 22)
                    WhereIsMyList()
                }
                .padding(.vertical, 28).padding(.horizontal, 24)
                .frame(maxWidth: .infinity, minHeight: g.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .takesLists($over)
    }
}

/// "Need help getting it? Pick your gym software" and how to export it from there.
struct WhereIsMyList: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var intake = model.intake
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Text("Need help getting it? Pick your gym software").paper(17, .regular, Paper.muted)
                PaperPicker(name: "Your gym software", options: MemberSystem.allCases.map { (Optional($0), $0.name) }, choice: $intake.system, placeholder: "Choose", fill: false)
            }
            Text(intake.system?.exportStep() ?? " ").paper(16, .regular, Paper.ink, leading: 4).multilineTextAlignment(.center)
                .frame(maxWidth: 620, minHeight: 72, alignment: .top).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ReadingPage: View {
    let words: String
    @State private var full = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: 26) {
            Text(words.isEmpty ? " " : words).paper(31).multilineTextAlignment(.center).contentTransition(.opacity)
            ZStack(alignment: .leading) {
                Capsule().fill(Paper.lineStrong)
                Capsule().fill(Paper.blue).frame(width: full || AppModel.isSnapshot ? 320 : 6)
            }
            .frame(width: 320, height: 6)
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 1.6)) { full = true } }
        .accessibilityElement(children: .combine)
    }
}

/// What is on the list that was just read, what it changes, and what is missing in it. Nothing is stored until the button.
struct CheckPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GeometryReader { g in
            if let c = model.intake.check, let read = model.intake.read {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Check your list before you use it").paper(27).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Text("\(read.file). " + (model.gymDesk == nil ? "Nothing is saved yet." : "Your current list stays in use until you press the button.")).paper(15, .regular, Paper.muted, leading: 3).fixedSize(horizontal: false, vertical: true)
                    }
                    // The buttons are always in view: only what is between them and the title scrolls, when it has to.
                    ViewThatFits(in: .vertical) {
                        columns(c)
                        ScrollView { columns(c) }
                    }
                    HStack(spacing: 12) {
                        Button("Choose another file") { model.intake.reset(); model.chooseLists() }.buttonStyle(PaperButton(kind: .alt, small: true))
                        Button("Cancel") { model.intake.reset() }.buttonStyle(PaperButton(kind: .alt, small: true)).keyboardShortcut(.cancelAction).uiTarget("desk:check cancel")
                        Spacer(minLength: 0)
                        Button("Use this list") { model.useList() }.buttonStyle(PaperButton(small: true)).keyboardShortcut(.defaultAction).uiTarget("desk:use list")
                    }
                    .padding(.top, 14).overlay(alignment: .top) { Hair() }
                }
                .padding(32).frame(maxWidth: 940, alignment: .leading).sheet(radius: 20)
                .padding(.horizontal, 28).padding(.vertical, 24).frame(width: g.size.width, height: g.size.height)
            }
        }
    }

    private func columns(_ c: ListCheck) -> some View {
        HStack(alignment: .top, spacing: 40) {
            found(c).frame(maxWidth: .infinity, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 22) { issues(c); changed(c) }.frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func found(_ c: ListCheck) -> some View {
        let t = c.record.all
        return Section_(title: "On this list") {
            VStack(spacing: 0) {
                line(t.members, "members" + (c.record.clubs.count > 1 ? " at \(c.record.clubs.filter { !$0.club.isEmpty }.count) locations" : ""))
                ForEach(DailySays.groups(t), id: \.name) { g in line(g.count, g.name, part: true) }
                line(t.former, "former members, canceled in the past year")
                Hair()
            }
            Text([DailySays.share(t), DailySays.whoIsInactive, t.overAYear > 0 ? DailySays.whyAYear : nil].compactMap { $0 }.joined(separator: " "))
                .paper(13.5, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func changed(_ c: ListCheck) -> some View {
        if let earlier = c.record.earlier {
            Section_(title: "Since \(DailyWords.long(earlier))") {
                VStack(spacing: 0) {
                    ForEach(ListRecord.Kind.allCases, id: \.self) { k in
                        let n = c.record.count(k)
                        if n > 0 { line(n, DailySays.change(k).name.lowercasedFirst).help(DailySays.change(k).means) }
                    }
                    Hair()
                }
            }
        }
    }

    /// - Parameter part: one of the groups the line above it is made of.
    private func line(_ n: Int, _ text: String, part: Bool = false) -> some View {
        VStack(spacing: 0) {
            Hair().padding(.leading, part ? 70 : 0)
            HStack(spacing: 14) { Text(Format.int(Double(n))).paper(15, part ? .regular : .medium).frame(width: 56, alignment: .trailing); Text(text).paper(14.5, .regular, Paper.second); Spacer(minLength: 0) }
                .padding(.leading, part ? 28 : 0).frame(minHeight: part ? 30 : 34)
        }
        .accessibilityElement(children: .combine)
    }

    private func issues(_ c: ListCheck) -> some View {
        Section_(title: c.issues.isEmpty ? "Nothing missing" : "Worth knowing") {
            VStack(alignment: .leading, spacing: 0) {
                if c.issues.isEmpty { Text("Every member has a visit date, a join date and a clear status.").paper(14.5, .regular, Paper.second, leading: 3).fixedSize(horizontal: false, vertical: true) }
                ForEach(c.issues) { i in
                    Hair()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i.title).paper(14.5, .medium, i.serious ? Paper.caution : Paper.ink).fixedSize(horizontal: false, vertical: true)
                        Text(i.meaning).paper(14, .regular, Paper.second, leading: 2).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 9).accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Three short questions, one at a time, with how far along they are above.
struct AskPage: View {
    @Environment(AppModel.self) private var model
    @State private var apart = false
    @FocusState private var typing: Bool
    @Environment(\.textScale) private var scale

    private var number: Int { switch model.intake.step { case .price: 2; case .state: 3; default: 1 } }
    private var canGo: Bool {
        let i = model.intake
        switch i.step {
        case .name: return !i.settings.gym.trimmed.isEmpty
        case .price: return i.settings.dues > 0
        default: return !i.state.isEmpty
        }
    }

    var body: some View {
        @Bindable var intake = model.intake
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        ForEach(1...3, id: \.self) { n in Capsule().fill(n <= number ? Paper.blue : Paper.lineStrong).frame(width: 44, height: 5) }
                    }
                    .accessibilityElement(children: .ignore).accessibilityLabel("Question \(number) of 3")
                    Group {
                        switch intake.step {
                        case .price: price
                        case .state: state
                        default: name
                        }
                    }
                    .padding(.top, 28)
                    HStack(spacing: 12) {
                        Button("Back") { back() }.buttonStyle(PaperButton(kind: .alt))
                        Spacer(minLength: 0)
                        Button(number == 3 ? "Show my inactive members" : "Continue") { go() }.buttonStyle(PaperButton()).keyboardShortcut(.defaultAction).disabled(!canGo).uiTarget("desk:continue")
                    }
                    .padding(.top, 34)
                }
                .padding(40).frame(width: 600, alignment: .leading)
                .sheet()
                .padding(.vertical, 36).frame(maxWidth: .infinity, minHeight: g.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear { typing = true }
        .onChange(of: intake.step) { typing = true }
    }

    private func title(_ t: String, _ under: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).paper(30, leading: 1).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(under).paper(16, .regular, Paper.muted, leading: 4).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var name: some View {
        @Bindable var intake = model.intake
        return VStack(alignment: .leading, spacing: 22) {
            title("What’s your gym’s name?", "It goes at the bottom of every email.")
            PaperField(name: "Gym name", text: $intake.settings.gym, prompt: "Riverside Strength", size: 21).focused($typing).uiTarget("desk:gym")
        }
    }

    private var price: some View {
        @Bindable var intake = model.intake
        return VStack(alignment: .leading, spacing: 22) {
            title("How much is a membership?", "Your list doesn’t include prices. Ignitris uses this one to estimate monthly dues.")
            HStack(spacing: 14) {
                PaperMoney(name: "Membership price a month", amount: Binding(get: { intake.settings.dues }, set: { intake.settings.dues = $0 }), size: 21).frame(width: 170).focused($typing).uiTarget("desk:price")
                Text("a month").paper(17, .regular, Paper.muted)
            }
            PaperTick(text: "Everyone pays this price. If prices vary, leave this off and enter what most people pay.", on: $intake.settings.samePrice)
        }
    }

    private var state: some View {
        @Bindable var intake = model.intake
        let clubs = intake.pool?.clubs ?? []
        return VStack(alignment: .leading, spacing: 22) {
            title("What state are you in?", "Discount rules differ by state. Ignitris leaves out former members in Washington, Texas and Kentucky, and adds a notice to New York offers. Check your state’s other rules.")
            PaperPicker(name: "State", options: Self.states, choice: $intake.state, placeholder: "Choose your state", fill: false)
            if clubs.count > 1 {
                PaperTick(text: "Some locations are in another state", on: $apart)
                if apart {
                    VStack(spacing: 8) {
                        ForEach(clubs, id: \.self) { c in
                            HStack(spacing: 14) {
                                Text(c).paper(16).lineLimit(1)
                                Spacer(minLength: 8)
                                PaperPicker(name: "State for \(c)", options: Self.states, choice: Binding(get: { intake.settings.states[c] ?? intake.state }, set: { intake.settings.states[c] = $0 }), placeholder: "Choose", fill: false)
                            }
                        }
                    }
                    .padding(.leading, 36)
                }
            }
        }
    }

    static let states: [(String, String)] = StateRules.names.sorted { $0.value < $1.value }.map { ($0.key, $0.value) } + [("--", "Outside the United States")]

    private func go() {
        guard canGo else { return }
        switch model.intake.step {
        case .name: model.intake.step = .price
        case .price: model.intake.step = .state
        default:
            if !apart { model.intake.settings.states = [:] }
            model.finishIntake()
        }
    }

    private func back() {
        switch model.intake.step {
        case .state: model.intake.step = .price
        case .price: model.intake.step = .name
        default: model.cancelIntake()
        }
    }
}

/// A box for dollars. Only a number can be typed.
struct PaperMoney: View {
    let name: String
    @Binding var amount: Double
    var size: CGFloat = 16
    @State private var typed = ""
    @State private var ready = false
    var body: some View {
        PaperField(name: name, text: $typed, prompt: "$59", size: size)
            .onAppear { typed = amount > 0 ? DailyWords.money(amount) : ""; ready = true }
            .onChange(of: typed) { _, t in
                guard ready else { return }
                let digits = t.filter { $0.isNumber || $0 == "." }
                amount = min(10_000, Double(digits) ?? 0)
                let shown = digits.isEmpty ? "" : "$" + digits
                if shown != t { typed = shown }
            }
    }
}

/// When a file's headings don't say which column is which.
private struct ColumnsPage: View {
    @Environment(AppModel.self) private var model
    private static let asked: [(MemberField, String, String)] = [
        (.fullName, "Name", "Or first and last name below"), (.firstName, "First name", ""), (.lastName, "Last name", ""),
        (.lastVisit, "Last visit", "The last day they came in"), (.status, "Status", "Active or canceled"), (.ended, "Cancel date", ""),
        (.email, "Email", ""), (.phone, "Phone", ""), (.club, "Location", ""), (.joined, "Join date", ""),
    ]

    private var canGo: Bool { MemberTable.canName(model.intake.mapping) && model.intake.mapping[.lastVisit] != nil }

    var body: some View {
        let table = model.intake.table
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Match your columns").paper(30).accessibilityAddTraits(.isHeader)
                    Text("The headings in \(table?.fileName ?? "your file") weren’t clear. Pick at least a name and a last visit.")
                        .paper(16, .regular, Paper.muted, leading: 4).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                    VStack(spacing: 0) {
                        ForEach(Self.asked, id: \.0) { f, label, hint in
                            HStack(spacing: 16) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(label).paper(16, .medium)
                                    if !hint.isEmpty { Text(hint).paper(14, .regular, Paper.muted) }
                                }
                                Spacer(minLength: 8)
                                PaperPicker(name: label, options: [(-1, "Not in this file")] + (table?.headers.enumerated().map { ($0.offset, heading($0.element, $0.offset)) } ?? []),
                                            choice: Binding(get: { model.intake.mapping[f] ?? -1 }, set: { model.intake.mapping[f] = $0 < 0 ? nil : $0 }))
                                    .frame(width: 270)
                            }
                            .padding(.vertical, 6)
                            .overlay(alignment: .top) { Rectangle().fill(Paper.line).frame(height: 1) }
                        }
                    }
                    .padding(.top, 22)
                    HStack(spacing: 12) {
                        Button("Back") { model.cancelIntake() }.buttonStyle(PaperButton(kind: .alt))
                        Spacer(minLength: 0)
                        Button("Use this list") { model.readList() }.buttonStyle(PaperButton()).keyboardShortcut(.defaultAction).disabled(!canGo)
                    }
                    .padding(.top, 24)
                }
                .padding(.horizontal, 40).padding(.vertical, 32).frame(width: 640, alignment: .leading)
                .sheet()
                .padding(.vertical, 24).frame(maxWidth: .infinity, minHeight: g.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func heading(_ h: String, _ i: Int) -> String { h.isEmpty ? "Column \(i + 1)" : h }
}

/// The door to a real gym's data: the Mac asks for Touch ID or its password.
struct LockPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let method = model.signInMethod
        VStack(spacing: 0) {
            EyesMark(size: 64, glow: 0, spot: .signIn)
            Text(model.firstName.map { "Welcome back, \($0)." } ?? "Welcome back.").paper(36).padding(.top, 26).accessibilityAddTraits(.isHeader)
            Text(method == .touchID ? "Use Touch ID to open \(gym)." : method == .password ? "Use your Mac’s password to open \(gym)." : "Open \(gym).")
                .paper(17, .regular, Paper.muted).padding(.top, 8)
            Button("Open") { model.signIn() }.buttonStyle(PaperButton(wide: 180)).keyboardShortcut(.defaultAction).disabled(model.signingIn).padding(.top, 28)
            Text(model.signInMessage ?? " ").paper(15, .regular, Paper.caution).padding(.top, 16)
        }
        .multilineTextAlignment(.center).padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Paper.ground.ignoresSafeArea())
    }
    private var gym: String { model.record?.name ?? "your gym" }
}
