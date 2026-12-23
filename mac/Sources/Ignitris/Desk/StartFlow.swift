import SwiftUI
import UniformTypeIdentifiers
import IgnitrisCore

/// Before there is a gym: bring in the member list, answer the three things a list doesn't say, and see who's leaving.
struct StartFlow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Paper.ground.ignoresSafeArea()
            switch model.intake.step {
            case .start: StartPage().transition(.opacity)
            case .reading(let words): ReadingPage(words: words).transition(.opacity)
            case .columns: ColumnsPage().transition(.opacity)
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
                VStack(spacing: 28) {
                    EyesMark(size: 52, glow: 0, spot: .welcome)
                    Text("See which members are about to leave, and win them back.")
                        .paper(42, leading: 2).multilineTextAlignment(.center).frame(maxWidth: 720).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 14) {
                        Text("Drop your member list here").paper(24, .medium)
                        Text("The file your gym system gives you, for all your locations. It stays on this Mac.")
                            .paper(17, .regular, Paper.muted, leading: 4).multilineTextAlignment(.center).frame(maxWidth: 430).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 12) {
                            Button("Choose a file") { model.chooseLists() }.buttonStyle(PaperButton()).keyboardShortcut(.defaultAction)
                            Button("Try a practice gym") { model.openPractice() }.buttonStyle(PaperButton(kind: .alt)).uiTarget("desk:practice")
                        }
                        .padding(.top, 12)
                    }
                    .padding(.vertical, 44).padding(.horizontal, 36).frame(maxWidth: 680)
                    .sheet()
                    .overlay { if over { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Paper.blue, lineWidth: 3) } }
                    WhereIsMyList()
                }
                .padding(.vertical, 40).padding(.horizontal, 24)
                .frame(maxWidth: .infinity, minHeight: g.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .takesLists($over)
    }
}

/// "Where do I get my list? I use …" and how to export it from there.
struct WhereIsMyList: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var intake = model.intake
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Text("Where do I get my list? I use").paper(17, .regular, Paper.muted)
                PaperPicker(name: "Your gym system", options: MemberSystem.allCases.map { (Optional($0), $0.name) }, choice: $intake.system, placeholder: "choose your system", fill: false)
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
                        Button(number == 3 ? "Show me who’s leaving" : "Continue") { go() }.buttonStyle(PaperButton()).keyboardShortcut(.defaultAction).disabled(!canGo).uiTarget("desk:continue")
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
            title("What’s your gym called?", "Members see this name on every email.")
            PaperField(name: "Gym name", text: $intake.settings.gym, prompt: "Riverside Strength", size: 21).focused($typing).uiTarget("desk:gym")
        }
    }

    private var price: some View {
        @Bindable var intake = model.intake
        return VStack(alignment: .leading, spacing: 22) {
            title("What does a membership cost a month?", "Your list doesn’t say. It lets us show what the people who stopped coming are still paying you.")
            HStack(spacing: 14) {
                PaperMoney(name: "Membership price a month", amount: Binding(get: { intake.settings.dues }, set: { intake.settings.dues = $0 }), size: 21).frame(width: 170).focused($typing).uiTarget("desk:price")
                Text("a month").paper(17, .regular, Paper.muted)
            }
            PaperTick(text: "Everyone pays this price. Leave it unticked if prices differ, and type about what most people pay.", on: $intake.settings.samePrice)
        }
    }

    private var state: some View {
        @Bindable var intake = model.intake
        let clubs = intake.pool?.clubs ?? []
        return VStack(alignment: .leading, spacing: 22) {
            title("Which state are you in?", "A few states have rules about gym discounts. We keep to them for you.")
            PaperPicker(name: "State", options: Self.states, choice: $intake.state, placeholder: "Choose your state", fill: false)
            if clubs.count > 1 {
                PaperTick(text: "Some of our locations are in another state", on: $apart)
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
        (.lastVisit, "Last visit", "The last day they came in"), (.status, "Status", "Whether they are still a member"), (.ended, "Date they quit", ""),
        (.email, "Email", ""), (.phone, "Phone", ""), (.club, "Location", ""), (.joined, "Date they joined", ""),
    ]

    private var canGo: Bool { MemberTable.canName(model.intake.mapping) && model.intake.mapping[.lastVisit] != nil }

    var body: some View {
        let table = model.intake.table
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Which column is which?").paper(30).accessibilityAddTraits(.isHeader)
                    Text("We couldn’t tell from the headings in \(table?.fileName ?? "your file"). We need at least a name and a last visit.")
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
                        Button("Read this list") { model.readList() }.buttonStyle(PaperButton()).keyboardShortcut(.defaultAction).disabled(!canGo)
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
