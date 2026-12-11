import SwiftUI
import UniformTypeIdentifiers
import IgnitrisCore

// Setting up a gym: four steps, asked a question at a time in the stepper card. Every answer is saved as it's
// given, so setup can be closed and picked up later. Continue is never greyed out: pressing it says plainly what's
// still missing, and opens the question that needs it.
//
// The card sits on the left. On the right, in a panel of its own, is a live drawing of what the owner is
// describing: slabs on a floor with name plates on hairline leaders, one slab lit (Ignitris itself), and under a
// rule the one number the drawing leads to. The part of the drawing a field changes brightens while that field has
// the cursor. The last step, the board of every answer, takes the whole width.

struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var showMissing = false
    /// The location being typed before it is added. The drawing shows it as an outline.
    @State private var draftLocation = ""
    /// Which question of the step is open.
    @State private var page = SetupDebug.page
    /// Set by Back on a step's first question, so the step before opens at its last one.
    @State private var enterPage: Int? = nil
    @State private var light = SetupLight()
    /// Where the form stood a moment ago, step and question, so a new question slides in from the side it lies on.
    @State private var lastPos = 0
    /// The heights of the card's track and foot, so the questions get the rest of the window.
    @State private var trackHeight: CGFloat = 56
    @State private var footHeight: CGFloat = 72
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.textScale) private var scale

    var body: some View {
        let s = model.setup ?? GymSetup()
        let n = SetupPages.count(s, s.step)
        let pg = min(page, n - 1)
        let pos = s.step.rawValue * 10 + pg
        ZStack {
            Theme.page.ignoresSafeArea()
            VStack(spacing: 0) {
                SetupTopBar()
                GeometryReader { geo in layout(s, page: pg, pos: pos, in: geo.size) }
            }
        }
        // The list of places that drops from the location box is drawn here, over the card and its foot.
        .floatHost()
        .environment(light)
        .onChange(of: s.step) { old, new in
            showMissing = false
            draftLocation = ""
            light.spot = nil
            // Coming forward, start at the first question. Coming back, open where something is still missing.
            let fresh = model.setup ?? GymSetup()
            page = enterPage ?? (old.rawValue > new.rawValue ? SetupPages.firstMissing(fresh, new) ?? 0 : 0)
            enterPage = nil
        }
        .onChange(of: page) { _, _ in light.spot = nil }
        .onChange(of: pos, initial: true) { _, new in lastPos = new }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    private func layout(_ s: GymSetup, page pg: Int, pos: Int, in size: CGSize) -> some View {
        let pad: CGFloat = 24, gap: CGFloat = 20
        let review = s.step == .review
        let width = min(size.width, 1760)
        let beside = min(max((width - pad * 2) * 0.42, 404), 700).rounded()
        let right = review ? 0 : beside
        // The card's width on the steps that have a drawing beside them.
        let split = width - pad * 2 - beside - gap
        let card = width - pad * 2 - (review ? 0 : right + gap)
        // The card's 8-point inset and the questions' own 16 on each side.
        let form = card - 16 - 32
        // The card stands as tall as the drawing beside it, so the two end level whatever the question holds. Its
        // track and foot stay where they are from one question to the next; only the middle changes.
        let tall = size.height - pad * 2
        let room = max(120, tall - trackHeight - footHeight - 16)
        return HStack(alignment: .top, spacing: gap) {
            StepCard {
                VStack(alignment: .leading, spacing: 0) {
                    StepTrack(names: SetupStep.allCases.map(\.title), current: s.step.rawValue, reached: s.reached.rawValue) { i in
                        if let step = SetupStep(rawValue: i) { showMissing = false; model.setupGo(step) }
                    }
                    // On the last step the card takes the whole width. The track keeps the width it had beside
                    // the drawing, so its steps don't stretch and jump as that step opens.
                    .frame(maxWidth: split - 16, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { trackHeight = $0 }
                    questions(s, page: pg, pos: pos, form: form, room: room)
                    foot(s, page: pg)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footHeight = $0 }
                }
            }
            .frame(width: card)
            if !review {
                picture(s, page: pg)
                    .frame(width: right, height: tall)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous).strokeBorder(Theme.edge, lineWidth: 1))
            }
        }
        .padding(pad)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// The open question, with its count and its fields. A new one slides in from the side it lies on; the old one
    /// just fades, softer than the entrance.
    private func questions(_ s: GymSetup, page pg: Int, pos: Int, form: CGFloat, room: CGFloat) -> some View {
        let n = SetupPages.count(s, s.step)
        let forward = pos >= lastPos
        return ZStack(alignment: .top) {
            // Every question starts at the same height under the track. Centred, the heading moved up and down by
            // as much as 200 points from one step to the next.
            StepScroll(max: room, fill: .topLeading) {
                // The last step is three columns of answers: a little closer to its heading, so all of it fits the
                // window without scrolling.
                VStack(alignment: .leading, spacing: s.step == .review ? 16 : 24) {
                    StepHeading(count: n > 1 ? "Question \(pg + 1) of \(n)" : "Step \(s.step.rawValue + 1) of \(SetupStep.allCases.count)",
                                title: SetupPages.title(s, s.step, pg), sub: SetupPages.sub(s, s.step, pg), size: 24)
                    Group {
                        switch s.step {
                        case .gym: GymStep(width: form, page: pg, draft: $draftLocation)
                        case .members: MembersStep(width: form, page: pg)
                        case .offers: OffersStep(width: form, part: pg)
                        case .review: ReviewStep(width: form)
                        }
                    }
                    .environment(\.flatPanels, s.step != .review)
                }
                .padding(.horizontal, 16).padding(.top, 28).padding(.bottom, 6)
            }
            .id(pos)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .offset(x: forward ? 30 : -30).combined(with: .opacity),
                removal: .opacity.animation(.easeOut(duration: 0.12))))
        }
        .clipped()
        .animation(reduceMotion ? .easeOut(duration: 0.18) : StepLook.spring, value: pos)
    }

    @ViewBuilder private func picture(_ s: GymSetup, page pg: Int) -> some View {
        switch s.step {
        case .gym: GymPicture(setup: s, draft: draftLocation, preview: model.setupTable == nil ? nil : model.setupPreview)
        case .members: MembersPicture(setup: s, table: model.setupTable, preview: model.setupPreview, reading: model.readingFile)
        default: OffersPicture(setup: s, part: pg)
        }
    }

    /// What is still missing, then Back and Continue.
    private func foot(_ s: GymSetup, page pg: Int) -> some View {
        let missing = SetupPages.missing(s, s.step, pg)
        let first = s.step == .gym && pg == 0
        return VStack(alignment: .leading, spacing: 0) {
            if showMissing && !missing.isEmpty {
                Group {
                    if missing.count > 4 {
                        // The last step lists what every step still needs, which can be long.
                        ScrollView { StepMissing(lines: missing) }.frame(height: 110)
                    } else {
                        StepMissing(lines: missing)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 14)
                .transition(.opacity)
            }
            HStack(spacing: 12) {
                if !first { StepBackButton { back(s, page: pg) } }
                Spacer(minLength: 0)
                if let next = nextName(s, page: pg) {
                    Text("Next: \(next)").font(.ig(12.5 * scale)).foregroundStyle(StepLook.faint)
                        .lineLimit(1)
                }
                StepGoButton(title: s.step == .review ? "Start Ignitris" : "Continue") { goOn(s, page: pg) }
            }
            // 24 from the card's edge on every side: 16 here and the card's own 8.
            .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 16)
        }
        .animation(.easeOut(duration: 0.16), value: showMissing)
    }

    /// What Continue leads to, for the line beside it.
    private func nextName(_ s: GymSetup, page pg: Int) -> String? {
        if s.step == .review { return nil }
        if pg < SetupPages.count(s, s.step) - 1 { return SetupPages.title(s, s.step, pg + 1) }
        return SetupStep(rawValue: s.step.rawValue + 1)?.title
    }

    private func back(_ s: GymSetup, page pg: Int) {
        showMissing = false
        if pg > 0 { page = pg - 1; return }
        guard let back = SetupStep(rawValue: s.step.rawValue - 1) else { return }
        // Back from a step's first question lands on the last question of the step before it.
        enterPage = SetupPages.count(s, back) - 1
        model.setupGo(back)
    }

    private func goOn(_ s: GymSetup, page pg: Int) {
        // A question at a time. Each says what it still needs; the step's last one also checks the ones before it.
        if !SetupPages.missing(s, s.step, pg).isEmpty { showMissing = true; return }
        showMissing = false
        if pg < SetupPages.count(s, s.step) - 1 { page = pg + 1; return }
        if let first = SetupPages.firstMissing(s, s.step) { showMissing = true; page = first; return }
        if s.step == .review { model.finishSetup() }
        else if let next = SetupStep(rawValue: s.step.rawValue + 1) { model.setupGo(next) }
    }
}

#if DEBUG
/// Set by a `--snapshot` scene to open setup at a question with something typed, as `--page` and `--typing` do.
@MainActor enum SetupScene {
    static var page: Int?
    static var typing: String?
    static var pick: Int?
}
#endif

/// For pictures drawn by `--snapshot` in a debug build: `--page 0…3` opens the step at that question, and
/// `--spot dues` (or fee, stay, members, locations, limit, share, file, system) draws the picture as it is while
/// that field has the cursor. `--typing River` draws the locations question with that in its box and the list of
/// places open, and `--pick 2` with the second place chosen. Does nothing anywhere else.
@MainActor private enum SetupDebug {
    static func argument(_ name: String) -> String? {
        #if DEBUG
        guard AppModel.isSnapshot else { return nil }
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
        return a[i + 1]
        #else
        return nil
        #endif
    }

    static var page: Int {
        #if DEBUG
        if let p = SetupScene.page { return p }
        #endif
        return (argument("--page") ?? argument("--part")).flatMap { Int($0) }.map { max(0, min($0, GymSetup.programIDs.count)) } ?? 0
    }

    static var typing: String? {
        #if DEBUG
        if let t = SetupScene.typing { return t }
        #endif
        return argument("--typing")
    }

    static var pick: Int? {
        #if DEBUG
        if let p = SetupScene.pick { return p }
        #endif
        return argument("--pick").flatMap { Int($0) }
    }

    static var spot: SetupSpot? {
        switch argument("--spot") {
        case "dues": .dues
        case "fee": .fee
        case "stay": .stay
        case "members": .members
        case "locations": .locations
        case "limit": .limit
        case "share": .share
        case "file": .file
        case "system": .system
        case "offer": .offer(program: "intro", id: "fee1")
        default: nil
        }
    }
}

// MARK: What the form points at

/// A field of the form, or a row of it. While one has the cursor (or the pointer rests on it), the drawing beside
/// the form brightens the part that field changes.
enum SetupSpot: Hashable {
    case business, owner, locations, members, dues, fee, stay
    case system, site, file
    case offer(program: String, id: String), today(String), budget(String)
    case limit, share, rules
}

/// Which field the form is pointing at now. Only the drawings read it, so typing never redraws the form.
@MainActor @Observable
final class SetupLight {
    var spot: SetupSpot? = SetupDebug.spot

    func set(_ s: SetupSpot?, on: Bool) {
        guard let s else { return }
        if on { spot = s } else if spot == s { spot = nil }
    }
}

private struct SpotReporter: ViewModifier {
    let spot: SetupSpot?
    let on: Bool
    @Environment(SetupLight.self) private var light: SetupLight?

    func body(content: Content) -> some View {
        content.onChange(of: on) { _, now in light?.set(spot, on: now) }
    }
}

private extension View {
    /// Tells the drawing that this field has the cursor.
    func lights(_ spot: SetupSpot?, when on: Bool) -> some View { modifier(SpotReporter(spot: spot, on: on)) }
}

/// Lights a spot while the pointer rests on a row.
private struct HoverSpot: ViewModifier {
    let spot: SetupSpot?
    @Environment(SetupLight.self) private var light: SetupLight?

    func body(content: Content) -> some View {
        content.onHover { inside in light?.set(spot, on: inside) }
    }
}

// MARK: The parts of "Offers and limits"

/// Step three is shown one part at a time: each program, then the limits and rules.
private enum OfferParts {
    static func count(_ s: GymSetup) -> Int { s.programs.count + 1 }

    static func name(_ s: GymSetup, _ i: Int) -> String {
        i < s.programs.count ? GymSetup.info(s.programs[i].id).name : "Limits and rules"
    }

    /// Everything the step still needs, each with the part that answers it.
    static func sorted(_ s: GymSetup) -> [(part: Int, text: String)] {
        let last = s.programs.count
        return s.problems(.offers).map { text in
            if let i = s.programs.firstIndex(where: { text.hasSuffix("for \(GymSetup.info($0.id).name.lowercased()).") }) { return (i, text) }
            // "Turn on at least one program" is asked once every program has been seen.
            if text.hasPrefix("Turn on") { return (max(0, last - 1), text) }
            return (last, text)
        }
    }

    static func missing(_ s: GymSetup, part: Int) -> [String] { sorted(s).filter { $0.part == part }.map(\.text) }

    static func firstMissing(_ s: GymSetup) -> Int? { sorted(s).map(\.part).min() }
}
// MARK: The questions

/// Each step is asked a question at a time: its title, one grey line, and the fields that answer it.
enum SetupPages {
    static func count(_ s: GymSetup, _ step: SetupStep) -> Int {
        switch step {
        case .gym: 3
        case .members: 2
        case .offers: OfferParts.count(s)
        case .review: 1
        }
    }

    static func title(_ s: GymSetup, _ step: SetupStep, _ page: Int) -> String {
        switch step {
        case .gym: ["Tell us about your gym", "Where are your gyms?", "Members and money"][safe: page] ?? ""
        case .members: page == 0 ? "Which system holds your member records?" : "Bring in your member list"
        case .offers: OfferParts.name(s, page)
        case .review: "Check your answers"
        }
    }

    static func sub(_ s: GymSetup, _ step: SetupStep, _ page: Int) -> String {
        switch step {
        case .gym:
            return ["The name your members know, and who you are.",
                    "Search for each one, or type the name your staff use. Press Return after each.",
                    "Rough numbers are fine. They set what a new member is worth to you."][safe: page] ?? ""
        case .members:
            return page == 0 ? "Ignitris reads your members from it. You can change this later."
                : "Optional. \(s.exportStep) You can also add \((s.system?.files ?? 1) > 1 ? "them" : "it") later."
        case .offers:
            return page < s.programs.count
                ? "Ignitris only ever chooses from the offers you allow here, and never goes past your limits."
                : "When an offer needs a yes, how the gain is proven, and two rules every offer keeps."
        case .review:
            return "You can change any of them now, or later by running setup again."
        }
    }

    /// What this question still needs, in plain words.
    static func missing(_ s: GymSetup, _ step: SetupStep, _ page: Int) -> [String] {
        switch step {
        case .gym: s.problems(.gym).filter { gymPage($0) == page }
        case .members: s.problems(.members).filter { ($0.hasPrefix("Match a column") ? 1 : 0) == page }
        case .offers: OfferParts.missing(s, part: page)
        case .review: s.problems(.review)
        }
    }

    /// The first question of the step that still needs something.
    static func firstMissing(_ s: GymSetup, _ step: SetupStep) -> Int? {
        (0..<count(s, step)).first { !missing(s, step, $0).isEmpty }
    }

    private static func gymPage(_ problem: String) -> Int {
        if problem.contains("gym’s name") || problem == "Add your name." { return 0 }
        if problem.hasPrefix("Add at least one location") { return 1 }
        return 2
    }
}

// MARK: Frame

/// The bar over setup: the mark, its name, that the answers are kept, and Save and Close.
struct SetupTopBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            // The window's close, minimise and zoom buttons sit at the left of this row.
            Spacer().frame(width: 74)
            SetupMark(size: 24)
            Text("Gym setup").textStyle(.bodyStrong).foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 7) {
                StatusDot(color: Theme.positive, size: 6)
                Text("Saved on this Mac").eyebrow(Theme.muted)
            }
            .padding(.leading, 6)
            Spacer(minLength: 12)
            Button("Save and Close") { model.closeSetup() }
                .help("Your answers are kept. Open setup again from the File menu to carry on.")
                .fixedSize()
        }
        // The button ends on the cards' right edge under it.
        .padding(.trailing, 24)
        .frame(height: 58)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.edge).frame(height: 1) }
    }
}

private struct FlatPanelsKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Inside the stepper card, a setup pane loses its frame: a caption and its fields on the card itself.
    var flatPanels: Bool {
        get { self[FlatPanelsKey.self] }
        set { self[FlatPanelsKey.self] = newValue }
    }
}

// MARK: Building blocks

/// The number before a caption: plain and faint, as on the cards of Your setup. (It used to sit in a small box,
/// which made the same 01 02 03 look like two different things on two pages.)
private struct IndexMark: View {
    let text: String

    var body: some View {
        Text(text).eyebrow(Theme.faint).accessibilityHidden(true)
    }
}

/// A pane with a caption line, that can also stretch to the height of its row.
private struct SetupPanel<Accessory: View, Content: View>: View {
    let title: String
    var index: String? = nil
    var fill = false
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content
    @Environment(\.flatPanels) private var flat

    var body: some View {
        if flat {
            // In the stepper card: a soft tile with its caption, no frame of its own.
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Text(title).textStyle(.heading).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    accessory
                }
                .frame(minHeight: 24)
                VStack(alignment: .leading, spacing: 0) { content }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(StepLook.field.opacity(0.5), in: shape)
            .overlay(shape.strokeBorder(StepLook.fieldEdge.opacity(0.8), lineWidth: 1))
        } else {
            framed
        }
    }

    private var framed: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if let index { IndexMark(text: index) }
                Text(title).eyebrow(Theme.text.opacity(0.84)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                accessory
            }
            .padding(.horizontal, 18).frame(minHeight: 42)
            Rectangle().fill(Theme.line).frame(height: 1)
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
        }
        .frame(maxHeight: fill ? .infinity : nil, alignment: .top)
        .panel()
    }
}

extension SetupPanel where Accessory == EmptyView {
    init(title: String, index: String? = nil, fill: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(title: title, index: index, fill: fill, accessory: { EmptyView() }, content: content)
    }
}

/// One question: a heading, an optional plain explanation, and the control that answers it.
struct Question<Content: View>: View {
    let title: String
    var help: String? = nil
    /// Keeps room for this many lines of help, so questions side by side line up.
    var helpLines: Int? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).textStyle(.heading).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            if let help {
                if let helpLines {
                    Text(help).textStyle(.label).foregroundStyle(Theme.muted).lineLimit(helpLines, reservesSpace: true)
                } else {
                    Text(help).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            content.padding(.top, 4)
        }
    }
}

struct WordsField: View {
    let prompt: String
    @Binding var text: String
    var width: CGFloat = 420
    /// What this field changes in the drawing beside the form.
    var spot: SetupSpot? = nil
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.faint))
            .focused($focused)
            .fieldWell($focused)
            .frame(maxWidth: width)
            .lights(spot, when: focused)
    }
}

/// A number typed as words are: it accepts "2,400" or "$39.50", and says so when it can't read what's typed.
struct AmountField: View {
    @Binding var value: Double?
    var prompt = ""
    var dollars = true
    var width: CGFloat = 130
    var spot: SetupSpot? = nil
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let unreadable = !text.trimmingCharacters(in: .whitespaces).isEmpty && value == nil
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if dollars { Text("$").textStyle(.body).foregroundStyle(focused ? Theme.text : Theme.muted) }
                TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.faint))
                    .focused($focused)
                    .textStyle(.body)
            }
            .fieldWell($focused, warning: unreadable)
            .frame(width: width + (dollars ? 16 : 0))
            if unreadable {
                Text("Numbers only, like \(dollars ? "39.50" : "2400").").textStyle(.small).foregroundStyle(Theme.caution)
            }
        }
        .onAppear { text = value.map(Self.show) ?? "" }
        .onChange(of: text) { _, t in
            let v = Self.read(t)
            if v != value { value = v }
        }
        .onChange(of: value) { _, v in
            if !focused, Self.read(text) != v { text = v.map(Self.show) ?? "" }
        }
        .lights(spot, when: focused)
    }

    static func read(_ t: String) -> Double? {
        let s = t.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "").trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, let d = Double(s), d.isFinite, d >= 0 else { return nil }
        return d
    }

    static func show(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v) }
}

/// A whole number, through AmountField.
struct CountField: View {
    @Binding var value: Int?
    var prompt = ""
    var width: CGFloat = 140
    var spot: SetupSpot? = nil

    var body: some View {
        AmountField(value: Binding(get: { value.map(Double.init) },
                                   set: { value = $0.map { Int($0.rounded()) } }),
                    prompt: prompt, dollars: false, width: width, spot: spot)
    }
}

/// A number changed one step at a time with − and +.
struct StepperField: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var spot: SetupSpot? = nil
    let label: (Int) -> String
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 0) {
            step("minus", enabled: value > range.lowerBound) { value -= 1 }
            Text(label(value)).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                .frame(minWidth: 104 * scale)
            step("plus", enabled: value < range.upperBound) { value += 1 }
        }
        // The same box as the ones to type in beside it.
        .frame(minHeight: 40)
        .padding(.horizontal, 3)
        .background(StepLook.input, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(StepLook.inputEdge))
        .fixedSize()
        .modifier(HoverSpot(spot: spot))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(value))
        .accessibilityAdjustableAction { d in
            if d == .increment, value < range.upperBound { value += 1 }
            if d == .decrement, value > range.lowerBound { value -= 1 }
        }
    }

    private func step(_ icon: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Glyph(icon, size: 11 * scale)
                .foregroundStyle(enabled ? Theme.text : Theme.muted.opacity(0.6))
                .frame(width: 30 * scale, height: 11 + 17 * scale)
                .background(Color.fg.opacity(enabled ? 0.09 : 0.04), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.fg.opacity(enabled ? 0.12 : 0.05)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// Two or three choices as pill tabs, exactly as tall as the text boxes beside them.
private struct ChoicePills<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options.indices, id: \.self) { i in
                let (value, label) = options[i]
                let on = value == selection
                Button { selection = value } label: {
                    Text(label).textStyle(on ? .bodyStrong : .body)
                        .foregroundStyle(on ? Theme.text : Theme.muted)
                        .padding(.horizontal, 15)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if on {
                                // The same raised piece as the current step on the track above.
                                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(StepLook.raised)
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(StepLook.raisedEdge, lineWidth: 1))
                                    .shadow(color: Color.shade.opacity(0.18), radius: 4, y: 2)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        // 40 tall with 12-point corners, as the boxes to type in beside it: a full pill next to them read as a
        // different kind of thing.
        .padding(3)
        .background(StepLook.track, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .animation(reduceMotion || AppModel.isSnapshot ? nil : .spring(response: 0.3, dampingFraction: 0.86), value: selection)
        .fixedSize()
    }
}

/// The small flat slab that marks a location in a list, as in the drawing beside it.
struct SlabMark: View {
    var color: Color = Color.fg.opacity(0.6)
    var size: CGFloat = 8
    var body: some View {
        RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(color)
            .frame(width: size, height: size)
            .rotationEffect(.degrees(45))
            .scaleEffect(x: 1.15, y: 0.66)
            .frame(width: size * 1.7, height: size)
            .accessibilityHidden(true)
    }
}

struct LocationsEditor: View {
    @Binding var setup: GymSetup
    /// What is being typed for the next location, for the drawing beside the form.
    var draft: Binding<String>? = nil
    @Environment(AppModel.self) private var model
    @State private var newName = SetupDebug.typing ?? ""
    @State private var search = PlaceSearch()
    /// The place Return adds. nil adds the name as typed.
    @State private var picked: String? = nil
    /// Escape puts the list away until the next letter.
    @State private var hidden = false
    /// The pointer is on the list, so a click there lands even if the box gives up the cursor first.
    @State private var onList = false
    /// Where the box is in the window, to tell a click in it from a click anywhere else.
    @State private var boxFrame: CGRect = .zero
    @FocusState private var focused: Bool
    @Environment(\.textScale) private var scale

    private var typed: String { newName.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// The places in the list: the first few found that are not among the gym's locations yet. Once one is added
    /// the next takes its row, so a group's gyms can be added one after the other from the same few letters.
    private var shown: [PlaceHit] {
        Array(search.hits.lazy.filter { setup.placeName(title: $0.title, address: $0.address) == nil }.prefix(PlaceSearch.most))
    }
    /// The list is out from the first letter, before any place has been found: it opens with the name as typed.
    private var open: Bool { !typed.isEmpty && !hidden && (focused || onList || SetupDebug.typing != nil) }

    var body: some View {
        // The box stays where it is as the list under it grows: type, Return, type, Return, without the box
        // moving down each time, and with the whole card under it for the list of places to drop into.
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                Glyph("magnifyingglass", size: 13 * scale).foregroundStyle(focused ? Theme.muted : Theme.faint)
                TextField("", text: $newName, prompt: Text(setup.locations.isEmpty ? "Search for your gym, or type its name" : "Search for another, or type its name").foregroundStyle(Theme.faint))
                    .focused($focused)
                    .onSubmit { choose(shown.first { $0.id == picked }) }
                    .onKeyPress(.downArrow) { move(1) }
                    .onKeyPress(.upArrow) { move(-1) }
                    .onKeyPress(.escape) {
                        guard open else { return .ignored }
                        hidden = true
                        return .handled
                    }
            }
            .fieldWell($focused)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { boxFrame = $0 }
            .floating(open) {
                PlaceList(typed: typed, taken: setup.hasLocation(typed), hits: shown, picked: picked, choose: choose)
                    .onHover { onList = $0 }
            }
            .padding(.bottom, setup.locations.isEmpty ? 0 : 6)
            ForEach(Array(setup.locations.enumerated()), id: \.element) { i, name in
                HStack(spacing: 10) {
                    Text(String(format: "%02d", i + 1)).eyebrow(Theme.muted)
                    SlabMark()
                    title(name)
                    Spacer(minLength: 4)
                    Button { setup.removeLocation(name) } label: {
                        Glyph("xmark", size: 10 * scale).foregroundStyle(Theme.muted)
                            .frame(width: 24 * scale, height: 24 * scale).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Remove \(name)")
                    .accessibilityLabel("Remove \(name)")
                }
                .padding(.leading, 12).padding(.trailing, 5).padding(.vertical, 5)
                .background(Color.fg.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))
            }
            if let law = Self.stateNote(setup) {
                Text(law).textStyle(.label).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: 460)
        .onChange(of: newName) { _, n in
            picked = nil
            hidden = false
            search.look(for: n)
            draft?.wrappedValue = n
        }
        // The drawing beside the form shows the place the arrows are on, before it is added.
        .onChange(of: picked) { _, id in draft?.wrappedValue = shown.first { $0.id == id }?.title ?? newName }
        // A new answer can drop the place the arrows were on. Return then goes back to the name as typed.
        .onChange(of: shown) { _, hits in
            if let p = picked, !hits.contains(where: { $0.id == p }) { picked = nil }
        }
        .onChange(of: open) { _, now in if !now { onList = false } }
        // A click anywhere but in the box puts the list away, so it never stays over Back and Continue. A click on
        // one of its rows has added that row by then.
        .onClickAnywhere(while: open) { at in
            if !boxFrame.contains(at) { hidden = true }
        }
        .onAppear {
            search.warm(near: centre)
            // The gym's own name, from the question before: its gyms are then there from the first letter typed.
            search.lookAhead(for: setup.business)
            if SetupDebug.typing != nil {
                draft?.wrappedValue = newName
                search.look(for: newName)
                if let k = SetupDebug.pick, shown.indices.contains(k - 1) { picked = shown[k - 1].id }
            }
        }
        .lights(.locations, when: focused)
    }

    /// What the states the locations are in change, in a sentence or two. Nil when nothing does.
    static func stateNote(_ s: GymSetup) -> String? {
        var lines: [String] = []
        let off = s.locations.filter { s.noWinbackOffers[$0.lowercased()] != nil }
        if !off.isEmpty {
            let states = Array(Set(off.compactMap { s.noWinbackOffers[$0.lowercased()] })).sorted()
            lines.append("In \(StateRules.list(states)), a gym’s discounts must be open to everyone, so Ignitris won’t choose come-back offers person by person at \(off.joined(separator: ", ")).")
        }
        let notice = s.locations.filter { s.offerNotices[$0.lowercased()] != nil }
        if !notice.isEmpty {
            lines.append("New York’s law requires a set sentence beside an offer chosen from a person’s data. Ignitris adds it for \(notice.joined(separator: ", ")).")
        }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    /// A location's name, with its address beside it when it was picked from the search. The address goes under the
    /// name when the two don't fit on one line.
    @ViewBuilder private func title(_ name: String) -> some View {
        let label = Text(name).textStyle(.body).foregroundStyle(Theme.text)
        if let address = setup.places?[name]?.address, !address.isEmpty {
            let detail = Text(address).textStyle(.label).foregroundStyle(Theme.muted)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { label.fixedSize(); detail.fixedSize() }
                VStack(alignment: .leading, spacing: 1) {
                    label.fixedSize(horizontal: false, vertical: true)
                    detail.fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            label.fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The middle of the places already picked, once Apple Maps has said where they stand.
    private var centre: (latitude: Double, longitude: Double)? {
        let spots = (setup.places ?? [:]).values.compactMap { p in p.latitude.flatMap { lat in p.longitude.map { (lat, $0) } } }
        guard !spots.isEmpty else { return nil }
        return (spots.map(\.0).reduce(0, +) / Double(spots.count), spots.map(\.1).reduce(0, +) / Double(spots.count))
    }

    /// Down and Up go through the rows: the name as typed, then each place.
    private func move(_ by: Int) -> KeyPress.Result {
        let places = shown
        guard open, !places.isEmpty else { return .ignored }
        let rows: [String?] = [nil] + places.map(\.id)
        let at = rows.firstIndex(of: picked) ?? 0
        picked = rows[(at + by + rows.count) % rows.count]
        return .handled
    }

    /// Adds a place from the list, or with nil the name as typed.
    private func choose(_ hit: PlaceHit?) {
        defer { focused = true }
        guard let hit else {
            // A name already in the list stays in the box, under the line that says so.
            if setup.addLocation(typed) || typed.isEmpty { newName = "" }
            return
        }
        setup.addPlace(title: hit.title, address: hit.address)
        newName = ""
        // Where it stands comes a moment later and is kept with it. The next search then looks around there first.
        Task {
            guard let spot = await search.locate(hit) else { return }
            model.placeLocated(title: hit.title, address: hit.address, latitude: spot.latitude, longitude: spot.longitude)
        }
    }
}

/// A tick box in the stepper look: filled like a done step when on, never blue. A locked one is always on and shows a lock.
private struct CheckMark: View {
    let on: Bool
    var locked = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let size = (18 * min(scale, 1.25)).rounded()
        ZStack {
            if locked {
                RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(Color.fg.opacity(0.14))
                RoundedRectangle(cornerRadius: 5.5, style: .continuous).strokeBorder(Color.fg.opacity(0.34), lineWidth: 1)
                Glyph("lock.fill", size: size * 0.5).foregroundStyle(Color.fg.opacity(0.8))
            } else {
                RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(on ? StepLook.done : Theme.well)
                if !on {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous).strokeBorder(Color.fg.opacity(0.45), lineWidth: 1.3)
                }
                if on { Glyph("checkmark", size: size * 0.55).foregroundStyle(StepLook.doneInk) }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A tick box with its sentence.
private struct SetupTick: View {
    @Binding var isOn: Bool
    let label: String

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 11) {
                CheckMark(on: isOn)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
                Text(label).textStyle(.body).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(HoverSpot(spot: .rules))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}

/// An on and off switch drawn for the dark page: a green light when on.
private struct LampSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { LampSwitch(configuration: configuration) }
}

private struct LampSwitch: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.textScale) private var scale

    var body: some View {
        let on = configuration.isOn
        let h = (24 * min(scale, 1.25)).rounded()
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 9) {
                Text(on ? "On" : "Off").eyebrow(on ? Theme.positive : Theme.muted)
                ZStack(alignment: on ? .trailing : .leading) {
                    // On is a solid green track with a white knob. A pale tint read as switched off in the light look.
                    Capsule().fill(on ? Color(dark: 0x22A355, light: 0x16A34A) : Theme.well)
                    Capsule().strokeBorder(on ? Color.clear : Color.fg.opacity(0.3), lineWidth: 1)
                    Circle().fill(on ? Color.white : Theme.muted)
                        .shadow(color: Color.shade.opacity(0.4), radius: 2, y: 1)
                        .padding(3)
                }
                .frame(width: h * 1.75, height: h)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion || AppModel.isSnapshot ? nil : .spring(response: 0.25, dampingFraction: 0.8), value: on)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// A menu drawn as a well with its choice in it, in place of the grey system pop-up button.
private struct ChoiceMenu<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, name: String)]
    @Binding var selection: Value
    /// Drawn quieter when nothing is chosen.
    var empty = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let current = options.first { $0.value == selection }?.name ?? ""
        Menu {
            ForEach(options.indices, id: \.self) { i in
                Button { selection = options[i].value } label: {
                    if options[i].value == selection { Label(options[i].name, systemImage: "checkmark") } else { Text(options[i].name) }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(current).textStyle(.body).foregroundStyle(empty ? Theme.muted : Theme.text)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Glyph("chevron.up.chevron.down", size: 9.5 * scale).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            // The same box as the ones to type in: their height, corners, fill and edge.
            .padding(.leading, 14).padding(.trailing, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .background(StepLook.input, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(StepLook.inputEdge))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(label)
        .accessibilityValue(current)
    }
}

// MARK: Step 1

struct GymStep: View {
    @Environment(AppModel.self) private var model
    /// The width of the form column.
    var width: CGFloat = 720
    /// Which question: the gym and its owner, the locations, or members and money.
    var page = 0
    var draft: Binding<String>? = nil
    @Environment(\.textScale) private var scale
    /// The width of the name-and-role row, which the gym's name matches.
    @State private var rowWide: CGFloat = 476

    var body: some View {
        let s = model.setupBinding
        switch page {
        case 0: business(s)
        case 1: LocationsEditor(setup: s, draft: draft)
        default: money(s)
        }
    }

    private func business(_ s: Binding<GymSetup>) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            // As wide as the row under it, so the two end on one line.
            Question(title: "Your gym’s name") {
                WordsField(prompt: "For example, Larkhill Fitness", text: s.business, width: rowWide, spot: .business)
            }
            let name = Question(title: "Your name") { WordsField(prompt: "Your full name", text: s.ownerName, width: 300, spot: .owner) }
            let role = Question(title: "Your role") {
                ChoicePills(options: [("owner", "Owner"), ("manager", "Manager")], selection: s.role)
                    .accessibilityLabel("Your role")
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) { name.frame(minWidth: 150); role }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWide = max(300, $0) }
                VStack(alignment: .leading, spacing: 18) { name; role }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWide = max(300, $0) }
            }
        }
    }

    private func money(_ s: Binding<GymSetup>) -> some View {
        let members = Question(title: "Members in total", help: "Across all your locations.") {
            CountField(value: s.members, prompt: "2,400", width: 118, spot: .members)
        }
        let dues = Question(title: "Monthly dues", help: "Your most common membership.") {
            AmountField(value: s.dues, prompt: "39", width: 102, spot: .dues)
        }
        let fee = Question(title: "Joining fee", help: "0 if you don’t charge one.") {
            AmountField(value: s.joiningFee, prompt: "49", width: 102, spot: .fee)
        }
        let stay = Question(title: "How long does a member usually stay?", help: "Your best guess.") {
            StepperField(value: s.stayMonths, range: 1...60, spot: .stay) { Format.plural($0, "month", "months") }
        }
        return Group {
            if width >= 470 * scale {
                Grid(alignment: .topLeading, horizontalSpacing: 24, verticalSpacing: 20) {
                    GridRow { members; dues }
                    GridRow { fee; stay }
                }
            } else {
                VStack(alignment: .leading, spacing: 18) { members; dues; fee; stay }
            }
        }
    }
}

// MARK: Step 2

struct MembersStep: View {
    @Environment(AppModel.self) private var model
    var width: CGFloat = 720
    /// Which question: the system, or the member list.
    var page = 0
    @State private var choosing = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let s = model.setupBinding
        let v = s.wrappedValue
        Group {
            if page == 0 { system(s, v) } else { list(v) }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: UTType.memberFiles, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.chooseMemberFiles(urls) }
        }
    }

    private func system(_ s: Binding<GymSetup>, _ v: GymSetup) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            // Three across where there's room, so the systems fit above the question that follows.
            let columns = width >= 700 * scale ? 3 : width >= 460 * scale ? 2 : 1
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 12) {
                ForEach(MemberSystem.allCases) { sys in
                    SystemChoice(system: sys, selected: v.system == sys) { s.wrappedValue.system = sys }
                }
            }
            if v.system == .mindbody {
                Question(title: "Your Mindbody Site ID",
                         help: "It’s at the bottom of most Mindbody screens. One Site ID can cover several locations. Leave it empty if you don’t have it to hand.") {
                    WordsField(prompt: "For example, 123456", text: s.siteID, width: 220, spot: .site)
                        .accessibilityLabel("Your Mindbody Site ID")
                }
            }
            if v.system == .other {
                Question(title: "What is it called?") { WordsField(prompt: "The name of your system", text: s.otherSystem, width: 300, spot: .system) }
            }
        }
    }

    private func list(_ v: GymSetup) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.readingFile {
                HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Reading the file").eyebrow(Theme.text) }
            } else if let t = model.setupTable {
                MemberFileCard(table: t, mapping: v.fieldMapping, preview: model.setupPreview, locations: v.locations,
                               setColumn: { model.setSetupColumn($0, $1) },
                               addLocations: { model.addLocations($0) },
                               chooseAnother: { choosing = true },
                               remove: { model.removeMemberFile() }, width: width, folded: true)
            } else {
                DropZone(many: (v.system?.files ?? 1) > 1) { choosing = true }
            }
            Note(text: "Only the columns matched to Ignitris fields are kept, never card details or notes. Everything stays on this Mac.", icon: "lock")
                .padding(.top, 16)
        }
        .modifier(HoverSpot(spot: .file))
    }
}
/// Where a member file goes in: a framed target with one button.
struct DropZone: View {
    /// The gym's system exports more than one file: they are chosen together.
    var many = false
    let choose: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        let words = VStack(alignment: .leading, spacing: 4) {
            Text(many ? "CSV or Excel files, chosen together" : "A CSV or Excel file").textStyle(.bodyStrong).foregroundStyle(Theme.text)
            Text(many ? "Press Command as you click to choose more than one. You can also drop them on the Ignitris icon in the Dock."
                      : "You can also drop the file on the Ignitris icon in the Dock.")
                .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        let button = Button(many ? "Choose Files…" : "Choose File…", action: choose).controlSize(.large).fixedSize()
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                icon
                words.frame(minWidth: 220 * scale, maxWidth: .infinity, alignment: .leading)
                button
            }
            VStack(alignment: .leading, spacing: 12) { words; button }
        }
        .padding(16)
        .background(Theme.well.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.fg.opacity(0.26), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
    }

    private var icon: some View {
        Glyph("tablecells", size: 18 * scale).foregroundStyle(Theme.text.opacity(0.85))
            .frame(width: 46, height: 46)
            .background(Color.fg.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.lineStrong))
            .accessibilityHidden(true)
    }
}

/// One of the systems, as a choice card in the stepper look: the chosen one is raised, edged and ticked.
struct SystemChoice: View {
    let system: MemberSystem
    let selected: Bool
    let choose: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        StepChoice(title: system.name, caption: system.who, on: selected, pick: choose) {
            Glyph(system == .other ? "doc.text.fill" : "externaldrive", size: 14 * scale).frame(width: 20)
        }
        .modifier(HoverSpot(spot: .system))
    }
}

/// A hairline joining the two sides of a match: solid with a square at each end when matched, dashed when not.
private struct MatchLine: View {
    let on: Bool
    var body: some View {
        Canvas { ctx, size in
            let y = (size.height / 2).rounded() + 0.5
            var p = Path()
            p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
            if on {
                // One plain line from box to box. (With a small square at each end it read as the letters "u—u".)
                ctx.stroke(p, with: .color(Color.fg.opacity(0.4)), lineWidth: 1)
            } else {
                ctx.stroke(p, with: .color(Color.fg.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

/// A chosen member file: which column holds what, and what Ignitris found when it read the file that way.
struct MemberFileCard: View {
    let table: MemberTable
    let mapping: [MemberField: Int]
    let preview: MemberRead?
    let locations: [String]
    let setColumn: (MemberField, Int?) -> Void
    var addLocations: (([String]) -> Void)? = nil
    let chooseAnother: () -> Void
    var remove: (() -> Void)? = nil
    /// The width the card has, when the screen knows it. A narrow card gets a tighter list.
    var width: CGFloat? = nil
    /// Folded, the matches are a short list of what was found, with a button that opens the full list to change
    /// them. Whenever no column holds a name, the full list is open.
    var folded = false
    @State private var changing = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let open = !folded || changing || !MemberTable.canName(mapping)
        VStack(alignment: .leading, spacing: folded ? 12 : 16) {
            fileRow
            if (width ?? 700) >= 500 * scale {
                HStack(alignment: .top, spacing: 14) {
                    readsTitle(open).frame(maxWidth: .infinity, alignment: .leading)
                    foldButton(open)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) { readsTitle(open); foldButton(open) }
            }
            if open { matches } else { summary }
            findings
        }
    }

    private var fileRow: some View {
        let name = HStack(spacing: 12) {
            Glyph("doc.text", size: 15 * scale).foregroundStyle(Theme.text.opacity(0.85))
                .frame(width: 38, height: 38)
                .background(Color.fg.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.lineStrong))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(table.fileName).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(Format.plural(table.rows.count, "row", "rows")) · \(Format.plural(table.headers.count, "column", "columns"))")
                    .eyebrow(Theme.muted)
            }
        }
        let buttons = HStack(spacing: 8) {
            Button("Choose Another File…", action: chooseAnother).fixedSize()
            if let remove { Button("Remove", action: remove).fixedSize() }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { name.fixedSize(); Spacer(minLength: 8); buttons }
            VStack(alignment: .leading, spacing: 10) { name; buttons }
        }
    }

    private func readsTitle(_ open: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("How Ignitris reads it").textStyle(.heading).foregroundStyle(Theme.text)
            Text(open ? "Ignitris matched these columns by their headings. Fix any that are wrong. A name is all it needs; the rest makes it more useful."
                      : "\(mapping.count) of \(MemberField.allCases.count) fields matched by their column headings. A name is all it needs; the rest makes it more useful.")
                .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func foldButton(_ open: Bool) -> some View {
        if folded, MemberTable.canName(mapping) {
            Button(open ? "Done" : "Change Columns") { changing.toggle() }.fixedSize()
        }
    }

    /// Name fields a file does not need, because the name is already found another way. They go last in the list.
    private func spare(_ f: MemberField) -> Bool {
        guard mapping[f] == nil else { return false }
        switch f {
        case .fullName: return mapping[.firstName] != nil || mapping[.lastName] != nil
        case .firstName, .lastName: return mapping[.fullName] != nil
        default: return false
        }
    }

    private var ordered: [MemberField] { MemberField.allCases.filter { !spare($0) } + MemberField.allCases.filter(spare) }

    /// Folded: each matched field with the column it reads, and the fields the file does not have.
    private var summary: some View {
        let found = ordered.filter { mapping[$0] != nil }
        let absent = ordered.filter { mapping[$0] == nil && !spare($0) }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 18, alignment: .topLeading), count: (width ?? 700) >= 640 * scale ? 3 : (width ?? 700) >= 400 * scale ? 2 : 1)
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                ForEach(found) { f in
                    // The column's own heading is given only where it differs from the field's name.
                    let from = heading(mapping[f])
                    let same = from.caseInsensitiveCompare(f.label) == .orderedSame
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        StatusDot(color: Theme.positive, size: 6)
                        Text("\(Text(f.label).foregroundStyle(Theme.text))\(Text(same ? "" : "  from \(from)").foregroundStyle(Theme.muted))")
                            .textStyle(.label).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(f.label): read from the column \(from)")
                }
            }
            if !absent.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    StatusDot(color: Theme.muted, size: 6, hollow: true)
                    Text("Not in this file: \(absent.map { $0.label.lowercased() }.joined(separator: ", ")).")
                        .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.well.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
    }

    private func heading(_ column: Int?) -> String {
        guard let i = column, table.headers.indices.contains(i) else { return "Not in this file" }
        return table.headers[i].isEmpty ? "Column \(i + 1)" : table.headers[i]
    }

    /// The two-sided list: an Ignitris field on the left, the column it reads on the right, joined when matched.
    private var matches: some View {
        let tight = (width ?? 800) < 620 * scale
        let fieldWidth = (tight ? 150 : 178) * scale, lineWidth: CGFloat = tight ? 18 : 34
        let menuWidth: CGFloat = (tight ? 168 : 216) * min(scale, 1.2)
        // In a narrow card the example goes, so the two sides of the match always fit.
        let examples = (width ?? 800) >= 560 * scale
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("Ignitris field").eyebrow(Theme.muted).frame(width: fieldWidth + lineWidth, alignment: .leading)
                Text("Column in your file").eyebrow(Theme.muted).frame(width: menuWidth, alignment: .leading)
                if examples { Text("Example from your file").eyebrow(Theme.muted).padding(.leading, 16) }
                Spacer(minLength: 0)
            }
            .padding(.bottom, 9)
            VStack(spacing: 6) {
                ForEach(ordered) { f in
                    let on = mapping[f] != nil
                    HStack(spacing: 0) {
                        HStack(spacing: 9) {
                            StatusDot(color: on ? Theme.positive : Theme.muted, size: 6, hollow: !on)
                            Text(f.label).textStyle(.body).foregroundStyle(on ? Theme.text : Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 11).padding(.vertical, 6).frame(width: fieldWidth).frame(minHeight: 34)
                        .background(Color.fg.opacity(on ? 0.06 : 0.025), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(on ? Theme.lineStrong : Theme.line))
                        MatchLine(on: on).frame(width: lineWidth)
                        ChoiceMenu(label: f.label,
                                   options: [(value: -1, name: "Not in this file")] + table.headers.indices.map { i in
                                       (value: i, name: table.headers[i].isEmpty ? "Column \(i + 1)" : table.headers[i])
                                   },
                                   selection: Binding(get: { mapping[f] ?? -1 }, set: { setColumn(f, $0 < 0 ? nil : $0) }),
                                   empty: !on)
                            .frame(width: menuWidth)
                        if examples {
                            Group {
                                if spare(f) {
                                    Text("Not needed: the name is matched.").textStyle(.label).foregroundStyle(Theme.muted)
                                } else {
                                    Text(mapping[f].map { table.example($0) } ?? "").textStyle(.data).foregroundStyle(Theme.muted)
                                }
                            }
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .accessibilityElement(children: .contain)
                }
            }
        }
        .padding(14)
        .background(Theme.well.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
    }

    @ViewBuilder private var findings: some View {
        if !MemberTable.canName(mapping) {
            Finding(kind: .problem, text: "Choose the column that holds your members’ names: a full name, or a first or last name.")
        } else if let p = preview {
            VStack(alignment: .leading, spacing: folded ? 7 : 9) {
                let unsure = p.count(.unknown)
                let counted = "\(Format.plural(p.members.count, "member", "members")) read: \(Format.int(Double(p.count(.active)))) active, \(Format.int(Double(p.count(.frozen)))) frozen, \(Format.int(Double(p.count(.ended)))) cancelled\(unsure > 0 ? ", \(Format.int(Double(unsure))) not sure" : "")."
                let quiet = p.hasVisits ? p.quietCount(asOf: Date()) : 0
                // Folded, the two good lines are one.
                Finding(kind: .good, text: folded && p.hasVisits ? "\(counted) \(Format.plural(quiet, "hasn’t", "haven’t")) been in for 14 days or more." : counted)
                if p.skippedNoName > 0 {
                    Finding(kind: .warning, text: "\(Format.plural(p.skippedNoName, "row was", "rows were")) skipped because \(p.skippedNoName == 1 ? "it has" : "they have") no name.")
                }
                if p.unreadableDates > 0 {
                    Finding(kind: .warning, text: "\(Format.plural(p.unreadableDates, "date", "dates")) couldn’t be read and \(p.unreadableDates == 1 ? "was" : "were") left empty.")
                }
                if p.hasVisits {
                    if !folded {
                        Finding(kind: .good, text: "Last visits found. \(Format.plural(quiet, "member hasn’t", "members haven’t")) been in for 14 days or more.")
                    }
                } else {
                    Finding(kind: .info, text: "No last-visit column, so Ignitris can’t yet see who has gone quiet. A list that includes last visits is worth the extra minute.")
                }
                let unknown = p.unknownClubs(locations)
                if !unknown.isEmpty {
                    let warning = Finding(kind: .warning, text: "\(Format.plural(unknown.count, "home location in the file isn’t", "home locations in the file aren’t")) in your list: \(unknown.prefix(4).map { "\($0.club) (\(Format.int(Double($0.count))))" }.joined(separator: ", "))\(unknown.count > 4 ? " and more" : "").")
                    if let addLocations {
                        let add = Button(unknown.count == 1 ? "Add It to My Locations" : "Add Them to My Locations") { addLocations(unknown.map(\.club)) }
                            .fixedSize()
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .center, spacing: 12) { warning.frame(minWidth: 240); add }
                            VStack(alignment: .leading, spacing: 8) { warning; add.padding(.leading, 17) }
                        }
                    } else {
                        warning
                    }
                }
            }
        } else {
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Reading your members").eyebrow(Theme.text) }
        }
    }
}

struct Finding: View {
    enum Kind { case good, warning, problem, info }
    let kind: Kind
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            StatusDot(color: color, size: 7, hollow: kind == .info)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            Text(text).textStyle(.body).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var color: Color {
        switch kind {
        case .good: Theme.positive
        case .warning: Theme.caution
        case .problem: Theme.negative
        case .info: Theme.muted
        }
    }
}

// MARK: Step 3

/// "Offers and limits", one part at a time: a program, or (after the last program) the limits and the two rules.
struct OffersStep: View {
    @Environment(AppModel.self) private var model
    var width: CGFloat = 720
    var part = 0
    @Environment(\.textScale) private var scale

    var body: some View {
        let s = model.setupBinding
        let v = s.wrappedValue
        let mark = ["A", "B", "C", "D", "E"][safe: part] ?? "\(part + 1)"
        if part < v.programs.count {
            ProgramSetupCard(program: s.programs[part], setup: v, index: mark, width: width)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                bigger(s, mark)
                proving(s, mark)
                rules(s, v, mark)
            }
        }
    }

    private func bigger(_ s: Binding<GymSetup>, _ mark: String) -> some View {
        SetupPanel(title: "Bigger offers", index: "\(mark)1") {
            let more = Text("Offers that cost more than").textStyle(.body).foregroundStyle(Theme.text).fixedSize()
            let amount = AmountField(value: s.approvalOver, prompt: "100", width: 80, spot: .limit)
            let yes = Text("need a yes from").textStyle(.body).foregroundStyle(Theme.text).fixedSize()
            let who = WordsField(prompt: "Name", text: s.approver, width: 240, spot: .limit).frame(width: 210)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) { more; amount; yes; who }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) { more; amount }
                    HStack(alignment: .firstTextBaseline, spacing: 10) { yes; who }
                }
                VStack(alignment: .leading, spacing: 8) { more; amount; yes; who }
            }
            Text("They wait in Approvals. If nobody says yes before the \(Format.sendTime) send, the best offer under the limit goes out instead.")
                .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
        }
        .modifier(HoverSpot(spot: .limit))
    }

    private func proving(_ s: Binding<GymSetup>, _ mark: String) -> some View {
        SetupPanel(title: "Proving the gain", index: "\(mark)2") {
            Question(title: "Share kept on your usual offer",
                     help: "These people are the comparison group. They are chosen at random and keep getting what you offer today.") {
                let share = Segments(options: GymSetup.controlChoices.map { ($0, "\($0)%") }, selection: s.control)
                    .accessibilityLabel("Share kept on your usual offer")
                let why = Text("A bigger share proves the result sooner: keeping half needs about a third fewer people than keeping one in five. A smaller one gives Ignitris’s offers to more people. Ignitris is paid 20% of the extra money it proves, and nothing if there is none.")
                    .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                if width >= 640 * scale {
                    HStack(alignment: .center, spacing: 20) { share; why }
                } else {
                    VStack(alignment: .leading, spacing: 10) { share; why }
                }
            }
        }
        .modifier(HoverSpot(spot: .share))
    }

    private func rules(_ s: Binding<GymSetup>, _ v: GymSetup, _ mark: String) -> some View {
        SetupPanel(title: "Two rules", index: "\(mark)3") {
            let ok = v.textsConsent && v.easyCancel
            HStack(spacing: 7) {
                StatusDot(color: ok ? Theme.positive : Theme.caution, size: 6)
                Text(ok ? "Confirmed" : "Needed").eyebrow(ok ? Theme.positive : Theme.caution)
            }
        } content: {
            Text("Gyms are often sued over marketing texts and memberships that are hard to cancel. Tick both to confirm how your gym works.")
                .textStyle(.body).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 12) {
                SetupTick(isOn: s.textsConsent, label: "Texts go only to people who agreed to get texts from us.")
                SetupTick(isOn: s.easyCancel, label: "An offer never makes it harder to cancel. Members can always cancel the usual way.")
            }
            .padding(.top, 14)
        }
    }
}

struct ProgramSetupCard: View {
    @Binding var program: ProgramSetup
    let setup: GymSetup
    let index: String
    var width: CGFloat = 720
    @Environment(\.textScale) private var scale
    @Environment(\.flatPanels) private var flat

    var body: some View {
        let info = GymSetup.info(program.id)
        let offers = setup.offers(program.id)
        let today = setup.todayOffer(program).id
        let limit = setup.approvalOver
        SetupPanel(title: flat ? "Use Ignitris for \(info.name.lowercased())" : info.name, index: index) {
            Toggle("Use Ignitris for \(info.name.lowercased())", isOn: $program.on)
                .toggleStyle(LampSwitchStyle())
        } content: {
            let who = VStack(alignment: .leading, spacing: 5) {
                Text(info.who).textStyle(.title).foregroundStyle(program.on ? Theme.text : Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Text(program.on ? "When Ignitris chooses: \(sentence(info.decides.lowerFirst))"
                                : "This program is off, so Ignitris makes no offers here. Turn it on to choose its offers and limits.")
                    .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            let value = VStack(alignment: .leading, spacing: 3) {
                Text(worthCaption(info.valueLabel)).eyebrow()
                Numeral(Format.usd(setup.value(program.id)), style: .bigMetric, tone: program.on ? Theme.text : Theme.muted, rigid: true)
                    .contentTransition(.numericText())
                Text(setup.valueNote(program.id)).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            if !program.on {
                who
                Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 16)
                // What turning it on would bring, from the same answers. Nothing here is in use yet.
                let would = VStack(alignment: .leading, spacing: 8) {
                    Text("If you turn it on").eyebrow()
                    Text("Ignitris would choose \(sentence(info.decides.lowerFirst)) It could choose from:")
                        .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    ChipFlow(spacing: 8) {
                        ForEach(offers) { o in
                            HStack(spacing: 7) {
                                Text(o.label).textStyle(.label).foregroundStyle(Theme.text.opacity(0.86))
                                Numeral(o.cost > 0 ? Format.price(o.cost) : "Free", style: .label, tone: Theme.muted)
                            }
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .overlay(Capsule().strokeBorder(Color.fg.opacity(0.16)))
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                if width >= 560 * scale {
                    HStack(alignment: .top, spacing: 20) {
                        would.frame(maxWidth: .infinity, alignment: .leading)
                        value.frame(width: min(250, max(170, width * 0.3)), alignment: .leading)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 14) { would; value }
                }
            } else if width >= 640 * scale {
                // The same two columns as the questions under the line, so "worth" starts where the offers do.
                HStack(alignment: .top, spacing: 24) {
                    who.frame(width: ((width - 36 - 24) * 0.42).rounded(), alignment: .leading)
                    value.frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if width >= 560 * scale {
                HStack(alignment: .top, spacing: 20) {
                    who.frame(maxWidth: .infinity, alignment: .leading)
                    value.frame(width: min(250, max(170, width * 0.3)), alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 14) { who; value }
            }
            if program.on {
                Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 16)
                let todayQuestion = Question(title: "What do most people get today?", help: "This is your usual offer. The comparison group keeps getting it.") {
                    ChoiceMenu(label: "What most people get today",
                               options: offers.map { (value: $0.id, name: $0.cost > 0 ? "\($0.label) (\(Format.price($0.cost)))" : $0.label) },
                               selection: Binding(get: { today }, set: { id in program.today = id; program.off.removeAll { $0 == id } }))
                        .frame(maxWidth: 320)
                        .modifier(HoverSpot(spot: .today(program.id)))
                }
                let limitQuestion = Question(title: "Monthly limit on offers", help: "The most to give away each month. Leave empty for no limit.") {
                    AmountField(value: $program.budget, prompt: "No limit", width: 110, spot: .budget(program.id))
                }
                let allowQuestion = Question(title: "Offers Ignitris may choose from", help: "Tick the ones you allow. No offer and your usual offer are always allowed.") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(offers) { o in
                            let locked = o.id == "none" || o.id == today
                            let on = locked || !program.off.contains(o.id)
                            OfferRow(offer: o, on: on, locked: locked, today: o.id == today,
                                     waits: limit.map { o.cost > $0 } ?? false,
                                     spot: .offer(program: program.id, id: o.id)) {
                                guard !locked else { return }
                                if on { if !program.off.contains(o.id) { program.off.append(o.id) } }
                                else { program.off.removeAll { $0 == o.id } }
                            }
                        }
                    }
                }
                if width >= 640 * scale {
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 20) { todayQuestion; limitQuestion }
                            .frame(width: ((width - 36 - 24) * 0.42).rounded(), alignment: .leading)
                        allowQuestion.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 20) { todayQuestion; allowQuestion; limitQuestion }
                }
                if program.id == "saves" {
                    Note(text: "Ignitris suggests one offer when a member asks to cancel. If they still want to go, they can, straight away.", icon: "hand.raised")
                        .padding(.top, 18)
                }
            }
        }
    }

    /// Ends a line with a full stop when it has none.
    private func sentence(_ s: String) -> String { s.hasSuffix(".") ? s : s + "." }

    /// "Value of a new member" said the one way the app says it: "A new member is worth".
    private func worthCaption(_ label: String) -> String {
        let lead = "Value of "
        return label.hasPrefix(lead) ? "\(String(label.dropFirst(lead.count)).upperFirst) is worth" : label
    }
}

/// One offer Ignitris may choose from: a tick, its name and what it costs. The whole row is the button. The two
/// that are always allowed stay at full strength and carry a lock in place of the tick.
private struct OfferRow: View {
    let offer: Offer
    let on: Bool
    let locked: Bool
    var today = false
    /// Costs more than the limit, so it waits for a yes.
    var waits = false
    var spot: SetupSpot? = nil
    let toggle: () -> Void
    @State private var hover = false

    var body: some View {
        Group {
            if locked { row } else { Button(action: toggle) { row }.buttonStyle(.plain) }
        }
        .onHover { hover = $0 }
        .modifier(HoverSpot(spot: spot))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(offer.label), \(offer.cost > 0 ? Format.price(offer.cost) : "free")\(locked ? ", always allowed" : "")\(waits && on ? ", needs a yes" : "")")
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(locked ? [] : .isButton)
    }

    private var row: some View {
        HStack(spacing: 11) {
            CheckMark(on: on, locked: locked)
            VStack(alignment: .leading, spacing: 2) {
                Text(offer.label).textStyle(.body).foregroundStyle(on ? Theme.text : Theme.muted)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                if locked {
                    Text(today ? "Always allowed: your usual offer" : "Always allowed").textStyle(.small).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else if waits, on {
                    HStack(spacing: 6) {
                        StatusDot(color: Theme.butter, size: 5)
                        Text("Needs a yes").textStyle(.small).foregroundStyle(Theme.text.opacity(0.86))
                    }
                }
            }
            Spacer(minLength: 8)
            Text(offer.cost > 0 ? Format.price(offer.cost) : "Free").textStyle(.bodyStrong).monospacedDigit()
                .foregroundStyle(on ? Theme.text : Theme.muted).fixedSize()
        }
        .padding(.horizontal, 11).padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(Color.fg.opacity(on ? (hover ? 0.085 : 0.05) : hover ? 0.04 : 0.015), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
            .strokeBorder(on ? (hover ? Color.fg.opacity(0.34) : Theme.lineStrong) : Theme.line, style: StrokeStyle(lineWidth: 1, dash: on ? [] : [3, 3])))
        .contentShape(Rectangle())
    }
}

// MARK: Step 4

/// Every answer on one board. Three cards carry the numbers of the three steps they come from: the gym with its
/// locations drawn around Ignitris and what a new member is worth; the members; the offers on one scale with the
/// rules written out. Beside them, what happens when the gym starts and the two limits that decide the most.
/// What has not been added yet is a dashed tile with a yellow dot and the button that adds it.
struct ReviewStep: View {
    @Environment(AppModel.self) private var model
    var width: CGFloat = 1200
    @Environment(\.textScale) private var scale

    var body: some View {
        let v = model.setup ?? GymSetup()
        VStack(alignment: .leading, spacing: 16) {
            if let step = v.firstUnfinished {
                let finding = Finding(kind: .problem, text: "\(step.title) isn’t finished: \(v.problems(step).joined(separator: " "))")
                let go = Button("Go to \(step.title)") { model.setupGo(step) }.fixedSize()
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 16) { finding.frame(minWidth: 320); go }
                    VStack(alignment: .leading, spacing: 10) { finding; go }
                }
                .padding(16)
                .background(Theme.negative.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.negative.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
            }
            if width >= 1180 * (scale > 1.26 ? 1.12 : 1) {
                // Three columns, each led by the card of one step: the gym; the members, then what happens next;
                // the offers, then the two limits that decide the most.
                let first = (width * 0.3).rounded(), second = (width * 0.27).rounded()
                let third = width - first - second - 32
                HStack(alignment: .top, spacing: 16) {
                    gym(v).frame(width: first)
                    VStack(spacing: 16) {
                        members(v).fixedSize(horizontal: false, vertical: true)
                        start(v, fill: true)
                    }
                    .frame(width: second)
                    offers(v, width: third).frame(width: third)
                }
                .frame(maxHeight: .infinity)
            } else {
                let first = ((width - 16) * 0.44).rounded()
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 16) {
                        gym(v)
                        members(v).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: first)
                    offers(v, width: width - 16 - first).frame(width: width - 16 - first)
                }
                .fixedSize(horizontal: false, vertical: true)
                start(v, fill: false)
            }
        }
    }

    private func change(_ step: SetupStep) -> some View {
        Button("Change") { model.setupGo(step) }.controlSize(.small)
            .accessibilityLabel("Change: \(step.title)")
    }

    // 01: who the gym is, its locations drawn around Ignitris, and what a new member is worth.
    private func gym(_ v: GymSetup) -> some View {
        SetupPanel(title: "Your gym", index: "01", fill: true) { change(.gym) } content: {
            VStack(alignment: .leading, spacing: 14) {
                business(v)
                LocationField(names: v.locations, counts: counts(v), showsNext: v.locations.isEmpty)
                    .frame(maxWidth: .infinity, minHeight: v.locations.isEmpty ? 110 : 140, maxHeight: .infinity)
                if v.locations.isEmpty {
                    Missing(label: "Locations", text: "Not added", button: "Add") { model.setupGo(.gym) }
                }
                let listed = model.setupPreview.flatMap { v.importFile != nil ? $0.members.count : nil }
                let total = answer("Members", (v.members ?? 0) > 0 ? "About \(Format.int(Double(v.members ?? 0)))" : nil,
                                   detail: listed.map { "\(Format.int(Double($0))) in your list so far" }, in: .gym)
                if v.locations.isEmpty {
                    total
                } else {
                    HStack(alignment: .top, spacing: 18) {
                        Answer(label: v.locations.count == 1 ? "Location" : "Locations", value: v.locations.joined(separator: ", "))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        total.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Rectangle().fill(Theme.line).frame(height: 1)
                worth(v)
            }
        }
    }

    /// An answer with its label above it, or, when it has not been given, the dashed tile that adds it.
    @ViewBuilder private func answer(_ label: String, _ value: String?, detail: String? = nil, in step: SetupStep) -> some View {
        if let value, !value.isBlank {
            Answer(label: label, value: value, detail: detail)
        } else {
            Missing(label: label, text: "Not added", button: "Add") { model.setupGo(step) }
        }
    }

    /// The gym's name beside its mark, and under it who is setting it up.
    private func business(_ v: GymSetup) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Initials(name: v.business.isBlank ? "Your gym" : v.business, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                if v.business.isBlank {
                    Missing(label: "Gym", text: "Not added", button: "Add") { model.setupGo(.gym) }
                } else {
                    Text("Gym").eyebrow()
                    Text(v.business).textStyle(.title).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if v.ownerName.isBlank {
                    Missing(label: "Your name", text: "Not added", button: "Add") { model.setupGo(.gym) }.padding(.top, 4)
                } else {
                    Text("\(v.ownerName), \(v.role == "owner" ? "owner" : "manager")").textStyle(.label).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func counts(_ v: GymSetup) -> [String: Int] {
        guard v.importFile != nil, let p = model.setupPreview else { return [:] }
        return Dictionary(p.byClub.map { ($0.club.lowercased(), $0.count) }, uniquingKeysWith: +)
    }

    // What a new member is worth, large, beside the answers it is worked out from.
    private func worth(_ v: GymSetup) -> some View {
        let value = VStack(alignment: .leading, spacing: 2) {
            Text("A new member is worth").eyebrow()
            if (v.dues ?? 0) > 0 {
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text("About").textStyle(.body).foregroundStyle(Theme.muted)
                    Numeral(Format.usd(v.newMemberValue), style: .bigMetric, rigid: true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("About \(Format.usd(v.newMemberValue))")
            } else {
                HStack(spacing: 8) {
                    StatusDot(color: Theme.caution, size: 6)
                    Text("Add your monthly dues.").textStyle(.body).foregroundStyle(Theme.text.opacity(0.85))
                }
                .padding(.vertical, 6)
            }
        }
        let parts = HStack(alignment: .top, spacing: 16) {
            answer("Monthly dues", (v.dues ?? 0) > 0 ? Format.price(v.dues ?? 0) : nil, in: .gym)
            answer("Joining fee", v.joiningFee.map { Format.price($0) }, in: .gym)
        }
        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .lastTextBaseline, spacing: 14) { value.fixedSize(); Spacer(minLength: 0); parts.fixedSize() }
                VStack(alignment: .leading, spacing: 10) { value; parts }
            }
            if (v.dues ?? 0) > 0 {
                Text(v.valueNote("intro")).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            ValueBar(fee: v.joiningFee ?? 0, dues: v.dues ?? 0, months: v.stayMonths, key: false)
        }
    }

    // 02: where the records live, and the list that has been read.
    private func members(_ v: GymSetup) -> some View {
        SetupPanel(title: "Your members", index: "02", fill: true) { change(.members) } content: {
            VStack(alignment: .leading, spacing: 14) {
                if v.system == nil {
                    Missing(label: "Member records", text: "Not chosen", button: "Choose") { model.setupGo(.members) }
                } else if v.system == .mindbody, v.siteNumber.isEmpty {
                    Answer(label: "Member records", value: v.systemName)
                    Missing(label: "Mindbody Site ID", text: "Not added", button: "Add") { model.setupGo(.members) }
                } else if v.system == .mindbody {
                    // Side by side when both fit on a line each, one under the other when they do not.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 24) {
                            Answer(label: "Member records", value: v.systemName).fixedSize()
                            Answer(label: "Mindbody Site ID", value: v.siteNumber, mono: true).fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 14) {
                            Answer(label: "Member records", value: v.systemName)
                            Answer(label: "Mindbody Site ID", value: v.siteNumber, mono: true)
                        }
                    }
                } else {
                    Answer(label: "Member records", value: v.systemName)
                }
                if let p = model.setupPreview, v.importFile != nil {
                    let typed = v.members ?? 0
                    Answer(label: "Member list",
                           value: "\(Format.plural(p.members.count, "member", "members")) from \(p.file)",
                           detail: typed > 0 && p.members.count != typed ? "Of about \(Format.int(Double(typed))) in total. That is fine to start." : nil)
                    StatusSplit(read: p)
                } else {
                    Missing(label: "Member list", text: "Not added. You can add it after you start.", button: "Add") { model.setupGo(.members) }
                }
            }
        }
    }

    // 03: each program that is on, its offers on one scale with the same in words, then the two rules.
    private func offers(_ v: GymSetup, width: CGFloat) -> some View {
        SetupPanel(title: "Offers and limits", index: "03", fill: true) { change(.offers) } content: {
            let top = OfferMarks.top(v)
            let drawing = min(270, max(170, (width - 36) * 0.44)).rounded()
            VStack(alignment: .leading, spacing: 14) {
                ForEach(v.programs) { p in
                    let info = GymSetup.info(p.id)
                    if p.on {
                        let words = VStack(alignment: .leading, spacing: 4) {
                            Text(info.name).eyebrow()
                            // A line never ends on a "+": it stays with the words either side of it.
                            Text("Your usual offer: \(v.todayOffer(p).label.lowerFirst). Ignitris may choose: \(v.allowedOffers(p).map { $0.label.lowerFirst }.joined(separator: ", ")). \(p.budget.map { "Up to \(Format.usd($0)) a month." } ?? "No monthly limit.")"
                                .replacingOccurrences(of: " + ", with: "\u{00A0}+\u{00A0}"))
                                .textStyle(.label).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                        }
                        Group {
                            if width >= 430 * scale {
                                HStack(alignment: .center, spacing: 16) {
                                    MiniOffers(setup: v, program: p, top: top).frame(width: drawing)
                                    words.frame(maxWidth: .infinity, alignment: .leading)
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 8) {
                                    words
                                    MiniOffers(setup: v, program: p, top: top).frame(maxWidth: 300)
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    } else {
                        HStack(spacing: 10) {
                            Text(info.name).eyebrow()
                            Text("Off").textStyle(.label).foregroundStyle(Theme.muted)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                        .accessibilityElement(children: .combine)
                    }
                }
                Rectangle().fill(Theme.line).frame(height: 1)
                // The two rules, written out, each with its own tick.
                let rules = [("Texts only to people who agreed", v.textsConsent), ("Cancelling stays easy", v.easyCancel)]
                let ticks = ForEach(rules, id: \.0) { rule in
                    HStack(spacing: 8) {
                        if rule.1 {
                            Glyph("checkmark", size: 10 * scale).foregroundStyle(Theme.positive)
                        } else {
                            StatusDot(color: Theme.caution, size: 6)
                        }
                        Text(rule.0).textStyle(.label).foregroundStyle(rule.1 ? Theme.text : Theme.text.opacity(0.85))
                    }
                    .fixedSize()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(rule.0): \(rule.1 ? "confirmed" : "not confirmed yet")")
                }
                let confirm = Button("Confirm") { model.setupGo(.offers) }.controlSize(.small).fixedSize()
                    .accessibilityLabel("Confirm: the two rules")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) {
                        Text("Rules").eyebrow()
                        ticks
                        Spacer(minLength: 0)
                        if !(v.textsConsent && v.easyCancel) { confirm }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Rules").eyebrow()
                        ticks
                        if !(v.textsConsent && v.easyCancel) { confirm }
                    }
                }
                Rectangle().fill(Theme.line).frame(height: 1)
                // The two limits that decide the most. In the card, not on tiles of their own under it: with the
                // tiles this column ran past the foot of the window and was cut.
                HStack(alignment: .top, spacing: 18) {
                    limit("Bigger offers", "Over \(Format.usd(v.approvalOver ?? 0))", OfferMarks.needs(v, verb: "needs"), Theme.butter)
                    limit("Kept on your usual offer", "\(v.control)%", "of people, chosen at random", Theme.lilac)
                }
            }
        }
    }

    private func limit(_ label: String, _ value: String, _ detail: String, _ tone: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                StatusDot(color: tone, size: 6)
                Text(label).eyebrow()
            }
            Numeral(value, style: .metric, tone: Theme.text)
            Text(detail.keepAmountsTogether).textStyle(.small).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func start(_ v: GymSetup, fill: Bool) -> some View {
        SetupPanel(title: "When you start", fill: fill) {
            Rail(entries: [
                .init(when: "Right away", text: "Ignitris saves this setup in your audit trail, sealed so it can’t be changed without it showing.", tone: Theme.muted),
                .init(when: "Then", text: v.importFile == nil
                      ? "You add your member list, and see your members and who has gone quiet."
                      : "You see your members by location, and who has gone quiet.", tone: Theme.muted),
                .init(when: "Every morning", text: "Once your data reaches Ignitris, it chooses offers within these limits before the \(Format.sendTime) send. \(v.control)% of people stay on your usual offer to prove the gain.", tone: Theme.muted),
                .init(when: "What you pay", text: "20% of the extra money Ignitris proves, and nothing if there is none.", tone: Theme.muted),
            ], lead: false, gap: 7)
        }
    }
}

/// A finished answer: its label right above its value, and sometimes a quieter line under it.
private struct Answer: View {
    let label: String
    let value: String?
    var detail: String? = nil
    var mono = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).eyebrow()
            if let value, !value.isBlank {
                // A number sits at the same size and on the same line as the words beside it, with even digits.
                Text(value).textStyle(.bodyStrong).monospacedDigit().foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(spacing: 7) {
                    StatusDot(color: Theme.caution, size: 6)
                    Text("Not added").textStyle(.bodyStrong).foregroundStyle(Theme.caution)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Something not added yet: a dashed tile with a yellow dot and the button that adds it.
private struct Missing: View {
    let label: String
    let text: String
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    StatusDot(color: Theme.caution, size: 6)
                    Text(label).eyebrow()
                }
                Text(text).textStyle(.label).foregroundStyle(Theme.text.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            Button(button, action: action).controlSize(.small).fixedSize()
                .accessibilityLabel("\(button): \(label)")
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color.fg.opacity(0.02), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.fg.opacity(0.24), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
    }
}

private extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

// MARK: The drawing sheet

/// The right half of a step, in its own rounded panel: a line about the gym, the drawing, and under a hairline
/// the one reading it leads to.
private struct Sheet<Top: View, Drawing: View, Reading: View>: View {
    @ViewBuilder var top: Top
    @ViewBuilder var drawing: Drawing
    @ViewBuilder var reading: Reading

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 20 from the panel's edge on every side, top line and reading alike.
            top.padding(.horizontal, 20).padding(.top, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            drawing.frame(maxWidth: .infinity, maxHeight: .infinity)
            Rectangle().fill(Theme.edge).frame(height: 1)
            reading.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The line across the top of a sheet: whose gym this is, and one or two readings.
private struct SheetTop<Trailing: View>: View {
    let setup: GymSetup
    let fallback: String
    /// The name is being typed: it stands at full strength.
    var lit = false
    /// When the two do not fit on one line: keep only the reading, instead of setting it under the name.
    var compact = false
    /// When the two do not fit on one line: keep only the name.
    var nameOnly = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            // One height on every step, the tallest reading's, so the gym's name does not move down a few points
            // on the step whose reading has two lines.
            HStack(alignment: .center, spacing: 10) { caption.fixedSize(); Spacer(minLength: 12); trailing }
                .frame(minHeight: 42)
            if compact {
                trailing
            } else if nameOnly {
                caption
            } else {
                VStack(alignment: .leading, spacing: 8) { caption; trailing }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var caption: some View {
        HStack(spacing: 9) {
            EyebrowTick()
            Text(setup.business.isBlank ? fallback : setup.business).eyebrow(lit ? Theme.text : Theme.muted).lineLimit(2)
        }
        .frame(minHeight: 30)
    }
}

/// A reading in the top line of a sheet: a number and what it counts, on clear glass.
private struct SheetChip: View {
    let value: String
    let label: String
    var lit = false

    var body: some View {
        HStack(spacing: 7) {
            Text(value).textStyle(.bodyStrong).monospacedDigit().foregroundStyle(Theme.text)
            Text(label).textStyle(.label).foregroundStyle(lit ? Theme.text : Theme.muted)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Color.fg.opacity(lit ? 0.1 : 0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.fg.opacity(lit ? 0.6 : 0.12)))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// The caption of a reading under the rule.
private struct ReadingCaption: View {
    let text: String
    var lit = false
    var body: some View {
        HStack(spacing: 9) {
            EyebrowTick()
            Text(text).eyebrow(lit ? Theme.text : Theme.text.opacity(0.84))
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// A rough width for a name plate, so plates can be kept on the sheet and clear of each other before they are laid out.
private func plateWidth(_ title: String, _ detail: String? = nil, scale: CGFloat) -> CGFloat {
    max(CGFloat(title.count) * 9.2, CGFloat(detail?.count ?? 0) * 6.6) * scale + 20
}

// MARK: Picture 1: the gym

/// A faint floor of square tiles seen from above, fading out from its middle. Slabs stand in the middle of tiles.
/// Near the lit slab the lines of the floor catch its light.
private func drawFloor(_ ctx: inout GraphicsContext, origin: CGPoint, pitch p: CGFloat, tiles n: Int, fade: CGFloat,
                       glow: CGPoint? = nil, glowRadius: CGFloat = 0) {
    var lines = Path()
    let far = (CGFloat(n) + 0.5) * p
    for k in -n...(n + 1) {
        let t = (CGFloat(k) - 0.5) * p
        lines.move(to: Iso.point(-far, t, origin: origin)); lines.addLine(to: Iso.point(far, t, origin: origin))
        lines.move(to: Iso.point(t, -far, origin: origin)); lines.addLine(to: Iso.point(t, far, origin: origin))
    }
    ctx.stroke(lines, with: .radialGradient(Gradient(colors: [Color.fg.opacity(0.11), Color.fg.opacity(0.05), .clear]),
                                            center: origin, startRadius: 0, endRadius: fade), lineWidth: 1)
    if let glow, glowRadius > 0 {
        var lit = ctx
        lit.opacity = 0.6
        lit.clipToLayer { layer in
            layer.fill(Path(ellipseIn: CGRect(x: glow.x - glowRadius, y: glow.y - glowRadius * 0.6, width: glowRadius * 2, height: glowRadius * 1.2)),
                       with: .radialGradient(Gradient(colors: [.white, Color.fg.opacity(0.45), .clear]), center: glow, startRadius: 0, endRadius: glowRadius))
        }
        lit.stroke(lines, with: .linearGradient(Gradient(colors: Theme.sheenColors), startPoint: CGPoint(x: glow.x - glowRadius, y: glow.y),
                                                endPoint: CGPoint(x: glow.x + glowRadius, y: glow.y)), lineWidth: 1)
    }
}

/// The gym's locations as slabs around Ignitris, one for each location in the list. Each has a name plate that
/// stands clear of it on a hairline leader: above the slabs at the back, below the ones in front. The next free
/// place is a dashed pad, and shows the name being typed. Once a member list has been read, a slab is as tall as
/// the members it has in the list.
private struct LocationField: View {
    let names: [String]
    var draft = ""
    /// Members by home location (lower case), once a list has been read.
    var counts: [String: Int] = [:]
    var showsNext = true
    /// The locations question has the cursor: the plates and the lines to them brighten.
    var bright = false
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far the location added last has risen from the floor: 0 to 1.
    @State private var rise: CGFloat = 1

    private struct Spot: Identifiable {
        enum Kind { case hub, location, next }
        let id: Int
        let kind: Kind
        var name = ""
        var caption: String? = nil
        let center: CGPoint
        let height: CGFloat
        let depth: CGFloat
        /// The name plate stands above the slab. Otherwise it hangs below.
        var above = true
        /// Where the middle of the plate goes, left to right.
        var plateX: CGFloat = 0
    }

    private struct Plan {
        var spots: [Spot]
        var side: CGFloat
        var pitch: CGFloat
        /// Whether plates carry names. With many locations they carry the number each has in the list.
        var named: Bool
        var plate: CGFloat
        var lead: CGFloat
    }

    /// Places around Ignitris, nearest first: the four beside it, the four corners, then wider rings from the back.
    private static let cells: [(i: Int, j: Int)] = {
        var out: [(i: Int, j: Int)] = [(-1, 0), (0, -1), (1, 0), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)]
        for r in 2...4 {
            var ring: [(i: Int, j: Int)] = []
            for i in -r...r { for j in -r...r where max(abs(i), abs(j)) == r { ring.append((i, j)) } }
            ring.sort { ($0.i + $0.j, $0.i) < ($1.i + $1.j, $1.i) }
            out += ring
        }
        return out
    }()

    private var typing: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func plan(_ size: CGSize) -> Plan {
        let shown = Array(names.prefix(Self.cells.count - 1))
        let used = shown.count + (showsNext ? 1 : 0)
        let named = used <= 4
        let top = shown.compactMap { counts[$0.lowercased()] }.max() ?? 0
        let captioned = named && top > 0
        // Everything is first laid out with one unit between places, to see how much room the drawing needs.
        struct Unit { let kind: Spot.Kind; let k: Int; let front: Bool; let x: CGFloat; let y: CGFloat; let h: CGFloat; let depth: CGFloat }
        var units: [Unit] = [Unit(kind: .hub, k: -1, front: false, x: 0, y: 0, h: 0.3, depth: 0.001)]
        for (k, name) in shown.enumerated() {
            let c = Self.cells[k]
            // Straight in proportion: a location with half the members stands half as tall above its foot.
            let share = top > 0 ? CGFloat(counts[name.lowercased()] ?? 0) / CGFloat(top) : 0
            let h: CGFloat = top > 0 ? 0.07 + 0.38 * share : 0.3
            units.append(Unit(kind: .location, k: k, front: named && c.i + c.j > 0, x: CGFloat(c.i - c.j) * Iso.cx, y: CGFloat(c.i + c.j) * Iso.cy, h: h, depth: CGFloat(c.i + c.j)))
        }
        if showsNext, shown.count < Self.cells.count {
            let c = Self.cells[shown.count]
            units.append(Unit(kind: .next, k: 1000, front: c.i + c.j > 0, x: CGFloat(c.i - c.j) * Iso.cx, y: CGFloat(c.i + c.j) * Iso.cy,
                              h: typing.isEmpty ? 0 : 0.3, depth: CGFloat(c.i + c.j)))
        }
        let plated: (Unit) -> Bool = { $0.kind == .location || ($0.kind == .next && !self.typing.isEmpty) }
        let plate = named ? ((captioned || !typing.isEmpty ? 41 : 25) * scale).rounded() : (23 * scale).rounded()
        let lead: CGFloat = named ? 12 : 5
        let roomTop = units.contains { plated($0) && !$0.front } ? plate + lead + 4 : 8
        let roomBottom = units.contains { plated($0) && $0.front } ? plate + lead + 4 : 8
        let half: (Unit) -> CGFloat = { $0.kind == .hub ? 0.62 : $0.kind == .next ? 0.64 : 0.5 }
        let minX = units.map { $0.x - half($0) }.min() ?? -1, maxX = units.map { $0.x + half($0) }.max() ?? 1
        let minY = units.map { $0.y - ($0.kind == .hub ? 0.32 : 0.27) - $0.h }.min() ?? -1
        let maxY = units.map { $0.y + ($0.kind == .hub ? 0.36 : 0.38) }.max() ?? 1
        let p = max(22, min((size.width - 12) / (maxX - minX), (size.height - roomTop - roomBottom) / (maxY - minY), 240))
        let side = p * 0.52
        let origin = CGPoint(x: size.width / 2 - (minX + maxX) / 2 * p,
                             y: roomTop + (size.height - roomTop - roomBottom - (maxY - minY) * p) / 2 - minY * p)
        var out: [Spot] = []
        for u in units {
            let center = CGPoint(x: origin.x + u.x * p, y: origin.y + u.y * p)
            switch u.kind {
            case .hub: out.append(Spot(id: -1, kind: .hub, center: center, height: p * u.h, depth: u.depth))
            case .location:
                let name = shown[u.k]
                out.append(Spot(id: u.k, kind: .location, name: named ? name : String(format: "%02d", u.k + 1),
                                caption: captioned ? "\(Format.int(Double(counts[name.lowercased()] ?? 0))) in your list" : nil,
                                center: center, height: p * u.h, depth: u.depth, above: !u.front, plateX: center.x))
            case .next:
                out.append(Spot(id: 1000, kind: .next, name: typing, caption: typing.isEmpty ? nil : "Press Return to add",
                                center: center, height: p * u.h, depth: u.depth, above: !u.front, plateX: center.x))
            }
        }
        // Plates on the same side are kept clear of each other and on the sheet.
        for above in [true, false] {
            let row = out.indices.filter { out[$0].kind != .hub && out[$0].above == above && !(out[$0].kind == .next && out[$0].name.isEmpty) }
                .sorted { out[$0].center.x < out[$1].center.x }
            guard named, !row.isEmpty else { continue }
            let widths = row.map { plateWidth(out[$0].name, out[$0].caption, scale: scale) }
            var xs = row.map { out[$0].center.x }
            for k in xs.indices { xs[k] = min(max(xs[k], widths[k] / 2 + 2), size.width - widths[k] / 2 - 2) }
            for k in xs.indices.dropFirst() {
                let need = (widths[k] + widths[k - 1]) / 2 + 6
                if xs[k] - xs[k - 1] < need {
                    let push = (need - (xs[k] - xs[k - 1])) / 2
                    xs[k - 1] = max(widths[k - 1] / 2 + 2, xs[k - 1] - push)
                    xs[k] = min(size.width - widths[k] / 2 - 2, xs[k - 1] + need)
                }
            }
            for (k, i) in row.enumerated() { out[i].plateX = xs[k] }
        }
        return Plan(spots: out.sorted { $0.depth < $1.depth }, side: side, pitch: p, named: named, plate: plate, lead: lead)
    }

    var body: some View {
        GeometryReader { geo in
            let plan = plan(geo.size)
            let spots = plan.spots, side = plan.side, p = plan.pitch
            let hub = spots.first { $0.kind == .hub }
            let newest = names.count - 1
            Rising(value: rise) { rise in
                // The height a slab stands at now: the one added last is still on its way up.
                let lift: (Spot) -> CGFloat = { $0.kind == .location && $0.id == newest ? $0.height * rise : $0.height }
                // Where a plate's leader leaves the plate, and where it lands on the slab.
                let ends: (Spot) -> (plate: CGPoint, slab: CGPoint, centre: CGPoint) = { s in
                    if s.above {
                        let bottom = s.center.y - lift(s) - side * Iso.cy - plan.lead
                        return (CGPoint(x: s.plateX, y: bottom), CGPoint(x: s.center.x, y: s.center.y - lift(s)), CGPoint(x: s.plateX, y: bottom - plan.plate / 2))
                    }
                    let topEdge = s.center.y + side * Iso.cy + plan.lead
                    return (CGPoint(x: s.plateX, y: topEdge), CGPoint(x: s.center.x, y: s.center.y + side * Iso.cy * 0.84), CGPoint(x: s.plateX, y: topEdge + plan.plate / 2))
                }
                let plated = spots.filter { $0.kind == .location || ($0.kind == .next && !$0.name.isEmpty) }
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, _ in
                        guard let hub else { return }
                        // The floor: its tiles, a dashed line from Ignitris to every location, and a pad under every slab.
                        let reach = Int((spots.map { max(abs($0.center.x - hub.center.x) / (p * Iso.cx), abs($0.center.y - hub.center.y) / (p * Iso.cy)) }.max() ?? 1).rounded(.up))
                        drawFloor(&ctx, origin: hub.center, pitch: p, tiles: max(2, min(reach + 1, 5)), fade: max(geo.size.width, geo.size.height) * 0.62,
                                  glow: hub.center, glowRadius: p * 1.5)
                        var links = Path()
                        for s in spots where s.kind == .location { links.move(to: hub.center); links.addLine(to: s.center) }
                        ctx.stroke(links, with: .color(Color.fg.opacity(bright ? 0.4 : 0.18)), style: StrokeStyle(lineWidth: 1, dash: [2, 5]))
                        for s in spots {
                            let pad = Iso.footprint(side: side * 1.42, corner: side * 0.34, at: s.center)
                            switch s.kind {
                            case .hub: ctx.stroke(pad, with: .color(Color.fg.opacity(0.2)), lineWidth: 1)
                            case .location: ctx.stroke(pad, with: .color(Color.fg.opacity(bright ? 0.26 : 0.09)), lineWidth: 1)
                            case .next:
                                ctx.stroke(pad, with: .color(Color.fg.opacity(bright ? 0.6 : 0.3)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                                if s.name.isEmpty {
                                    var plus = Path()
                                    let k = side * 0.16
                                    plus.move(to: CGPoint(x: s.center.x - k, y: s.center.y)); plus.addLine(to: CGPoint(x: s.center.x + k, y: s.center.y))
                                    plus.move(to: CGPoint(x: s.center.x, y: s.center.y - k * 0.6)); plus.addLine(to: CGPoint(x: s.center.x, y: s.center.y + k * 0.6))
                                    ctx.stroke(plus, with: .color(Color.fg.opacity(bright ? 0.8 : 0.45)), lineWidth: 1)
                                }
                            }
                        }
                        for s in spots {
                            switch s.kind {
                            case .hub:
                                Iso.draw(IsoSlab(center: s.center, side: side * 1.2, height: s.height, look: .lit, glyph: .eyes, vents: false), in: &ctx)
                            case .location:
                                Iso.draw(IsoSlab(center: s.center, side: side, height: max(1, lift(s)), look: .solid, edge: bright ? Color.fg : nil, vents: side >= 56), in: &ctx)
                            case .next:
                                if !s.name.isEmpty {
                                    Iso.draw(IsoSlab(center: s.center, side: side, height: s.height, look: .wire, vents: false), in: &ctx)
                                }
                            }
                            // The leader is drawn straight after its slab, so a slab nearer the eye hides it where it should.
                            if plated.contains(where: { $0.id == s.id }) {
                                let e = ends(s)
                                var c = ctx
                                c.opacity = s.kind == .location && s.id == newest ? min(1, max(0, rise)) : 1
                                Iso.leader(from: e.plate, to: e.slab, in: &c)
                            }
                        }
                    }
                    ForEach(plated) { s in
                        SlabPlate(title: s.name, detail: s.caption, strong: bright || s.kind == .next)
                            .frame(height: plan.plate, alignment: s.above ? .bottom : .top)
                            .opacity(s.kind == .location && s.id == newest ? min(1, max(0, rise)) : 1)
                            .position(ends(s).centre)
                    }
                }
            }
        }
        .onChange(of: names.count) { old, new in
            guard new > old, !reduceMotion, !AppModel.isSnapshot else { return }
            rise = 0
            Task { @MainActor in
                withAnimation(.spring(response: 0.55, dampingFraction: 0.68)) { rise = 1 }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(names.isEmpty ? "No locations yet" : "\(Format.plural(names.count, "location", "locations")): \(names.joined(separator: ", "))")
    }
}

/// Redraws its content on every frame while `value` is animating, so a drawing can follow the animation.
private struct Rising<Content: View>: View, Animatable {
    var value: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content

    nonisolated var animatableData: CGFloat {
        get { value }
        set { value = newValue }
    }

    var body: some View { content(value) }
}

/// What one new member is worth, as a bar: the joining fee, then one block for every month of dues.
private struct ValueBar: View {
    enum Part { case fee, months }
    let fee: Double
    let dues: Double
    let months: Int
    /// Whether to say under the bar what the two kinds of block are.
    var key = true
    /// The part whose answer is being typed: it brightens and the other steps back.
    var lit: Part? = nil

    private func alpha(_ part: Part) -> Double {
        switch (part, lit) {
        case (.fee, nil): 0.9
        case (.fee, .fee?): 1
        case (.fee, .months?): 0.4
        case (.months, nil): 0.3
        case (.months, .months?): 0.72
        case (.months, .fee?): 0.16
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Canvas { ctx, size in
                let total = fee + dues * Double(months)
                guard dues > 0, total > 0, months > 0 else {
                    ctx.stroke(Path(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5), cornerRadius: 3),
                               with: .color(Color.fg.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    return
                }
                let gap: CGFloat = months > 36 ? 1 : 2
                let blocks = months + (fee > 0 ? 1 : 0)
                let usable = size.width - gap * CGFloat(blocks - 1)
                var x: CGFloat = 0
                if fee > 0 {
                    let w = max(2, usable * CGFloat(fee / total))
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: 0, width: w, height: size.height), cornerRadius: 2), with: .color(Color.fg.opacity(alpha(.fee))))
                    x += w + gap
                }
                let w = (size.width - x - gap * CGFloat(months - 1)) / CGFloat(months)
                for _ in 0..<months {
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: 0, width: max(1, w), height: size.height), cornerRadius: 2), with: .color(Color.fg.opacity(alpha(.months))))
                    x += w + gap
                }
            }
            .frame(height: 10)
            if dues > 0, key {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { keys(plus: true) }
                    VStack(alignment: .leading, spacing: 4) { keys(plus: false) }
                }
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func keys(plus: Bool) -> some View {
        if fee > 0 {
            key(.fee, "\(Format.price(fee)) joining fee")
            if plus { Text("+").textStyle(.small).foregroundStyle(Theme.muted) }
        }
        key(.months, "\(Format.plural(months, "month", "months")) at \(Format.price(dues))")
    }

    private func key(_ part: Part, _ text: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(Color.fg.opacity(alpha(part))).frame(width: 8, height: 8)
            Text(text).textStyle(.small).foregroundStyle(lit == part ? Theme.text : Theme.muted).lineLimit(1)
        }
        .fixedSize()
    }
}

/// What a new member is worth, set large, with how it adds up.
private struct WorthBlock: View {
    let setup: GymSetup
    var style: TextStyle = .hero
    var lit: ValueBar.Part? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ReadingCaption(text: "A new member is worth", lit: lit != nil)
            if (setup.dues ?? 0) > 0 {
                Numeral(Format.usd(setup.newMemberValue), style: style, rigid: true)
                    .contentTransition(.numericText())
                Text(setup.valueNote("intro")).textStyle(.label).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 8) {
                    StatusDot(color: Theme.caution, size: 6)
                    Text("Add your monthly dues.").textStyle(.body).foregroundStyle(Theme.text.opacity(0.85))
                }
                .padding(.vertical, 6)
            }
            ValueBar(fee: setup.joiningFee ?? 0, dues: setup.dues ?? 0, months: setup.stayMonths, lit: lit).padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct GymPicture: View {
    let setup: GymSetup
    var draft = ""
    var preview: MemberRead? = nil
    @Environment(SetupLight.self) private var light: SetupLight?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.textScale) private var scale

    var body: some View {
        let spot = light?.spot
        let still = reduceMotion || AppModel.isSnapshot
        GeometryReader { geo in
            Sheet {
                SheetTop(setup: setup, fallback: "Your gym", lit: spot == .business) {
                    HStack(spacing: 8) {
                        SheetChip(value: "\(setup.locations.count)", label: setup.locations.count == 1 ? "location" : "locations", lit: spot == .locations)
                        if let m = setup.members, m > 0 {
                            SheetChip(value: Format.int(Double(m)), label: m == 1 ? "member" : "members", lit: spot == .members)
                        }
                    }
                }
            } drawing: {
                LocationField(names: setup.locations, draft: draft, counts: counts, bright: spot == .locations)
                    .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 8)
            } reading: {
                WorthBlock(setup: setup, style: geo.size.height < 520 * scale ? .bigMetric : .hero,
                           lit: spot == .fee ? .fee : spot == .dues || spot == .stay ? .months : nil)
            }
        }
        .animation(still ? nil : .easeOut(duration: 0.25), value: setup.newMemberValue)
        .animation(still ? nil : .easeOut(duration: 0.16), value: spot)
    }

    private var counts: [String: Int] {
        guard let preview, setup.importFile != nil else { return [:] }
        return Dictionary(preview.byClub.map { ($0.club.lowercased(), $0.count) }, uniquingKeysWith: +)
    }
}

// MARK: Picture 2: where the members come from

/// The gym's system, its member list and Ignitris on the floor: the system at the back on the left, the list in
/// front, Ignitris at the back on the right. A dashed line runs from the system to the list (the export the owner
/// makes by hand) and a line from the list into Ignitris, which turns solid with a point of light running along it
/// once the list has been read. Each has a name plate on a leader.
private struct SourceLink: View {
    let setup: GymSetup
    let table: MemberTable?
    let read: Bool
    let reading: Bool
    /// What the form is pointing at: the system, or the file.
    var spot: SetupSpot? = nil
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var windowState

    private struct Plan {
        let side: CGFloat
        let plate: CGFloat
        /// Whether the plates have room for their second line.
        let detailed: Bool
        let system: CGPoint, file: CGPoint, ignitris: CGPoint
    }

    /// How far apart the three stand, in slab sides.
    private static let reach: CGFloat = 1.72
    private static let lead: CGFloat = 16

    private func plan(_ size: CGSize) -> Plan {
        let wide = 1.1 + 2 * Self.reach * Iso.cx + 1.24
        let tall = 0.92 + Self.reach * Iso.cy + 0.43
        // Plates of two lines while the slabs stay a fair size beside them, and of one line when they would not.
        func fit(_ plate: CGFloat) -> CGFloat {
            min((size.width - 8) / wide, (size.height - 2 * (plate + Self.lead) - 12) / tall, 136)
        }
        let full = (41 * scale).rounded(), short = (25 * scale).rounded()
        let detailed = fit(full) >= 54
        let plate = detailed ? full : short
        let frame = 2 * (plate + Self.lead) + 12
        let s = max(30, fit(plate))
        let system = CGPoint(x: (size.width - wide * s) / 2 + 1.1 * s,
                             y: max(0, (size.height - tall * s - frame) / 2) + plate + Self.lead + 6 + 0.92 * s)
        return Plan(side: s, plate: plate, detailed: detailed, system: system,
                    file: CGPoint(x: system.x + Self.reach * s * Iso.cx, y: system.y + Self.reach * s * Iso.cy),
                    ignitris: CGPoint(x: system.x + 2 * Self.reach * s * Iso.cx, y: system.y))
    }

    private func along(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    /// A name that fits a plate, or the plain word for the thing when the name is too long for one.
    private func fits(_ name: String, or word: String, in width: CGFloat) -> String {
        name.count <= word.count || plateWidth(name, scale: scale) <= width ? name : word
    }

    var body: some View {
        GeometryReader { geo in
            let pl = plan(geo.size)
            let s = pl.side
            let chosen = setup.system != nil
            let flows = read && !reduceMotion && !AppModel.isSnapshot
            let state = (chosen ? 1 : 0) + (table != nil ? 2 : 0) + (read ? 4 : 0)
            let systemTop = CGPoint(x: pl.system.x, y: pl.system.y - s * 0.3)
            let hubTop = CGPoint(x: pl.ignitris.x, y: pl.ignitris.y - s * 0.34)
            let fileFoot = CGPoint(x: pl.file.x, y: pl.file.y + s * 0.43 * 0.84)
            // A leader lands near the back corner of a top face, clear of what is drawn in its middle.
            let systemLand = CGPoint(x: systemTop.x, y: systemTop.y - s * Iso.cy * 0.8)
            let hubLand = CGPoint(x: hubTop.x, y: hubTop.y - s * 1.12 * Iso.cy * 0.8)
            let systemPlate = CGPoint(x: pl.system.x, y: systemTop.y - s * Iso.cy - Self.lead)
            let hubPlate = CGPoint(x: pl.ignitris.x, y: hubTop.y - s * 1.12 * Iso.cy - Self.lead)
            let filePlate = CGPoint(x: pl.file.x, y: pl.file.y + s * 0.43 + Self.lead)
            let room = max(120, min(geo.size.width - 12, s * 2.6))
            let clampX: (CGFloat, CGFloat) -> CGFloat = { x, w in min(max(x, w / 2 + 2), geo.size.width - w / 2 - 2) }
            let systemTitle = chosen ? fits(setup.systemName, or: "Your system", in: room) : "Your system"
            let systemDetail = !chosen ? "Not chosen" : setup.system == .mindbody && !setup.siteNumber.isEmpty ? "Site ID \(setup.siteNumber)" : "Member records"
            let fileDetail = reading ? "Reading the file" : table.map { "\(Format.plural($0.rows.count, "row", "rows")) · \(Format.plural($0.headers.count, "column", "columns"))" } ?? "Not added yet"
            // The two plates at the back are kept clear of each other. A leader may lean to reach its slab.
            let systemW = plateWidth(systemTitle, pl.detailed ? systemDetail : nil, scale: scale)
            let hubW = 8 * 9.2 * scale + 32
            let lap = (systemW + hubW) / 2 + 8 - (clampX(hubPlate.x, hubW) - clampX(systemPlate.x, systemW))
            let systemX = clampX(systemPlate.x - max(0, lap) / 2, systemW)
            let hubX = max(clampX(hubPlate.x + max(0, lap) / 2, hubW), min(systemX + (systemW + hubW) / 2 + 8, geo.size.width - hubW / 2))
            ZStack(alignment: .topLeading) {
                // A new drawing for each state, so the change from outline to read fades in.
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !flows || windowState == .inactive)) { time in
                    let phase = flows ? CGFloat(time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.2) / 2.2) : 0.5
                    Canvas { ctx, _ in
                        // The floor: its tiles, a pad under each, the line by hand from the system to the list, and
                        // the line from the list into Ignitris.
                        drawFloor(&ctx, origin: pl.file, pitch: Self.reach * s, tiles: 2, fade: max(geo.size.width, geo.size.height) * 0.62,
                                  glow: pl.ignitris, glowRadius: s * 2.2)
                        for (c, k, a) in [(pl.system, 1.0, spot == .system ? 0.3 : 0.1), (pl.file, 0.86, spot == .file ? 0.3 : 0.11), (pl.ignitris, 1.12, 0.2)] {
                            ctx.stroke(Iso.footprint(side: s * k * 1.36, corner: s * k * 0.3, at: c), with: .color(Color.fg.opacity(a)), lineWidth: 1)
                        }
                        var hand = Path(); hand.move(to: pl.system); hand.addLine(to: pl.file)
                        ctx.stroke(hand, with: .color(Color.fg.opacity(chosen ? 0.5 : 0.22)), style: StrokeStyle(lineWidth: 1.2, dash: [3, 5]))
                        var wire = Path(); wire.move(to: pl.file); wire.addLine(to: pl.ignitris)
                        if read {
                            // Plain white: the sheen is kept for Ignitris itself.
                            ctx.stroke(wire, with: .color(Color.fg.opacity(0.6)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                        } else {
                            ctx.stroke(wire, with: .color(Color.fg.opacity(0.22)), style: StrokeStyle(lineWidth: 1.2, dash: [3, 5]))
                        }
                        Iso.draw(IsoSlab(center: pl.system, side: s, height: s * 0.3, look: chosen ? .solid : .wire,
                                         glyph: .symbol("cylinder.split.1x2"), edge: spot == .system ? Color.fg : nil), in: &ctx)
                        Iso.draw(IsoSlab(center: pl.ignitris, side: s * 1.12, height: s * 0.34, look: .lit, glyph: .eyes), in: &ctx)
                        Iso.draw(IsoSlab(center: pl.file, side: s * 0.86, height: 6, look: table != nil ? .solid : .wire,
                                         glyph: .symbol("tablecells"), edge: read ? Theme.positive : spot == .file ? Color.fg : nil, vents: false), in: &ctx)
                        if read {
                            // A point of light on its way in.
                            let dot = along(pl.file, pl.ignitris, 0.3 + 0.34 * phase)
                            ctx.fill(Path(ellipseIn: CGRect(x: dot.x - 8, y: dot.y - 8, width: 16, height: 16)),
                                     with: .radialGradient(Gradient(colors: [Color.fg.opacity(0.5), .clear]), center: dot, startRadius: 0, endRadius: 8))
                            ctx.fill(Path(ellipseIn: CGRect(x: dot.x - 3, y: dot.y - 3, width: 6, height: 6)), with: .color(Color.fg))
                        }
                        Iso.leader(from: CGPoint(x: systemX, y: systemPlate.y), to: systemLand, in: &ctx)
                        Iso.leader(from: CGPoint(x: hubX, y: hubPlate.y), to: hubLand, in: &ctx)
                        Iso.leader(from: filePlate, to: fileFoot, in: &ctx)
                    }
                }
                .id(state)
                .transition(.opacity)
                SlabPlate(title: systemTitle, detail: pl.detailed ? systemDetail : nil, strong: spot == .system || spot == .site)
                    .frame(height: pl.plate, alignment: .bottom)
                    .position(x: systemX, y: systemPlate.y - pl.plate / 2)
                // The lit thing and its caption: the only two places the sheen is used.
                HStack(spacing: 7) {
                    SheenBar(width: 3, height: 11 * scale)
                    Text("Ignitris").eyebrow(Theme.text)
                }
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Color(hex: 0x0C0D0E, opacity: 0.9), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.fg.opacity(0.3)))
                .fixedSize()
                .frame(height: pl.plate, alignment: .bottom)
                .position(x: hubX, y: hubPlate.y - pl.plate / 2)
                SlabPlate(title: "Member list", detail: pl.detailed ? fileDetail : nil, tone: read ? Theme.positive : nil, strong: spot == .file)
                    .frame(height: pl.plate, alignment: .top)
                    .position(x: clampX(filePlate.x, plateWidth("Member list", pl.detailed ? fileDetail : nil, scale: scale)), y: filePlate.y + pl.plate / 2)
                // What each line is.
                if s >= 56 {
                    WireWord(text: "Export", on: chosen)
                        .position(x: along(pl.system, pl.file, 0.5).x - 9 - 30 * scale, y: along(pl.system, pl.file, 0.5).y + 15 * scale)
                    WireWord(text: "Read", on: read)
                        .position(x: along(pl.file, pl.ignitris, 0.5).x + 9 + 24 * scale, y: along(pl.file, pl.ignitris, 0.5).y + 15 * scale)
                }
            }
            .animation(reduceMotion || AppModel.isSnapshot ? nil : .easeOut(duration: 0.35), value: state)
        }
        .accessibilityElement()
        .accessibilityLabel("\(setup.systemName), then \(table?.fileName ?? "a member list, not added yet"), then Ignitris")
    }
}

/// The word beside a line of the drawing, in wide capitals.
private struct WireWord: View {
    let text: String
    let on: Bool
    var body: some View {
        Text(text).eyebrow(on ? Theme.text.opacity(0.9) : Theme.muted).fixedSize()
            .accessibilityHidden(true)
    }
}

/// Active, frozen, cancelled and not sure, as one bar and its key.
private struct StatusSplit: View {
    let read: MemberRead

    private var parts: [(label: String, count: Int, color: Color)] {
        [("active", read.count(.active), Theme.positive), ("frozen", read.count(.frozen), Color.fg.opacity(0.55)),
         ("cancelled", read.count(.ended), Color.fg.opacity(0.24)), ("not sure", read.count(.unknown), Theme.caution)]
    }

    var body: some View {
        let parts = self.parts
        let total = max(1, parts.reduce(0) { $0 + $1.count })
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                // Only the gaps that are drawn are taken off, so the bar ends on the card's right edge whether it
                // has two parts or four. (With three always taken off, two parts stopped 4 points short.)
                let shown = parts.filter { $0.count > 0 }
                let room = geo.size.width - CGFloat(max(0, shown.count - 1)) * 2
                HStack(spacing: 2) {
                    ForEach(shown, id: \.label) { p in
                        RoundedRectangle(cornerRadius: 2.5).fill(p.color)
                            .frame(width: max(3, room * CGFloat(p.count) / CGFloat(total)))
                    }
                }
            }
            .frame(height: 8)
            ChipFlow(spacing: 14) { keys(parts) }
        }
        .accessibilityElement()
        .accessibilityLabel(parts.filter { $0.count > 0 || $0.label != "not sure" }.map { "\(Format.int(Double($0.count))) \($0.label)" }.joined(separator: ", "))
    }

    private func keys(_ parts: [(label: String, count: Int, color: Color)]) -> some View {
        ForEach(parts.filter { $0.count > 0 || $0.label != "not sure" }, id: \.label) { p in
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(p.color).frame(width: 8, height: 8)
                Text(Format.int(Double(p.count))).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                Text(p.label).textStyle(.label).foregroundStyle(Theme.muted)
            }
            .fixedSize()
        }
    }
}

/// Members by home location, as bars. Before a list is read, the gym's locations wait as empty tracks.
private struct LocationBars: View {
    let locations: [String]
    var read: MemberRead? = nil
    var rows = 4
    @Environment(\.textScale) private var scale

    var body: some View {
        let known = Set(locations.map { $0.lowercased() })
        let all: [(club: String, count: Int?)] = read.map { $0.byClub.map { ($0.club, Optional($0.count)) } } ?? locations.map { ($0, nil) }
        let top = max(1, all.compactMap(\.count).max() ?? 1)
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(all.prefix(rows).enumerated()), id: \.offset) { _, row in
                let strange = read != nil && row.club != "No location" && !known.contains(row.club.lowercased())
                HStack(spacing: 10) {
                    Text(row.club).textStyle(.label).foregroundStyle(strange ? Theme.caution : Theme.text).lineLimit(2)
                        .frame(width: 104 * scale, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.fg.opacity(0.08))
                            if let n = row.count {
                                Capsule().fill(strange ? AnyShapeStyle(Theme.caution.opacity(0.8))
                                               : AnyShapeStyle(LinearGradient(colors: [ChartInk.color(0).opacity(0.55), Color(hex: 0x8CC2FF)], startPoint: .leading, endPoint: .trailing)))
                                    .frame(width: max(4, geo.size.width * CGFloat(n) / CGFloat(top)))
                            }
                        }
                    }
                    .frame(height: 5)
                    Text(row.count.map { Format.int(Double($0)) } ?? "").textStyle(.bodyStrong).monospacedDigit().foregroundStyle(Theme.text)
                        .frame(width: 44 * scale, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
            if all.count > rows {
                Text("and \(Format.plural(all.count - rows, "more location", "more locations"))").textStyle(.small).foregroundStyle(Theme.muted)
            }
        }
    }
}

private struct MembersPicture: View {
    let setup: GymSetup
    let table: MemberTable?
    let preview: MemberRead?
    let reading: Bool
    @Environment(SetupLight.self) private var light: SetupLight?
    @Environment(\.textScale) private var scale

    var body: some View {
        let read = table != nil && setup.importFile != nil ? preview : nil
        let spot = light?.spot
        GeometryReader { geo in
            // How much the reading may say, by the height there is: the drawing keeps the room it needs.
            let rows = geo.size.height >= 700 * scale ? 3 : geo.size.height >= 590 * scale ? 2 : 0
            Sheet {
                SheetTop(setup: setup, fallback: "Your members", nameOnly: true) {
                    if table != nil {
                        let matched = setup.fieldMapping.count, all = MemberField.allCases.count
                        HStack(spacing: 10) {
                            RingGauge(share: Double(matched) / Double(all), size: 30 * min(scale, 1.2), line: 3.5) {
                                Text("\(matched)").textStyle(.small).fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.text)
                                    .lineLimit(1).minimumScaleFactor(0.7)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text("of \(all) fields").textStyle(.label).foregroundStyle(Theme.text)
                                Text("matched to your file").textStyle(.small).foregroundStyle(Theme.muted)
                            }
                        }
                        .padding(.leading, 8).padding(.trailing, 13).padding(.vertical, 5)
                        .background(Color.fg.opacity(0.055), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.fg.opacity(0.12)))
                        .fixedSize()
                        .accessibilityElement(children: .combine)
                    }
                }
            } drawing: {
                SourceLink(setup: setup, table: table, read: read != nil, reading: reading, spot: spot)
                    .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 8)
            } reading: {
                readout(read, rows: rows, calm: geo.size.height >= 520 * scale)
            }
        }
        .animation(AppModel.isSnapshot ? nil : .easeOut(duration: 0.16), value: spot)
    }

    @ViewBuilder private func readout(_ read: MemberRead?, rows: Int, calm: Bool) -> some View {
        let typed = setup.members ?? 0
        VStack(alignment: .leading, spacing: 4) {
            if let p = read {
                let n = p.members.count
                ReadingCaption(text: "Members in your list")
                let quiet: Int? = p.hasVisits ? p.quietCount(asOf: Date()) : nil
                let number = HStack(alignment: .lastTextBaseline, spacing: 10) {
                    Numeral(Format.int(Double(n)), style: rows == 0 ? .bigMetric : .hero, rigid: true)
                    if typed > 0, typed != n {
                        Text("of about \(Format.int(Double(typed)))").textStyle(.title).foregroundStyle(Theme.muted).fixedSize()
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(typed > 0 && typed != n ? "\(Format.int(Double(n))) of about \(Format.int(Double(typed)))" : Format.int(Double(n)))
                let gone = HStack(spacing: 6) {
                    StatusDot(color: Theme.caution, size: 6)
                    Text("\(Format.int(Double(quiet ?? 0))) gone quiet").textStyle(.label).foregroundStyle(Theme.text)
                }
                .fixedSize()
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .lastTextBaseline, spacing: 14) { number; Spacer(minLength: 0); if quiet != nil { gone } }
                    VStack(alignment: .leading, spacing: 2) { number; if quiet != nil { gone } }
                }
                StatusSplit(read: p).padding(.top, 6)
                // The owner typed one number and the list holds another. Say so once, calmly.
                if calm, typed > 0, abs(Double(typed - n)) > Double(typed) / 5 {
                    Text("Your list has \(Format.int(Double(n))) of about \(Format.int(Double(typed))) members. That is fine to start.")
                        .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                }
                if rows > 0, p.columns[MemberField.club.rawValue] != nil {
                    Text("Home location").eyebrow().padding(.top, 12).padding(.bottom, 4)
                    LocationBars(locations: setup.locations, read: p, rows: rows)
                }
            } else {
                ReadingCaption(text: "Members in total")
                if typed > 0 {
                    HStack(alignment: .lastTextBaseline, spacing: 9) {
                        Text("About").textStyle(.title).foregroundStyle(Theme.muted)
                        Numeral(Format.int(Double(typed)), style: rows == 0 ? .bigMetric : .hero, rigid: true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("About \(Format.int(Double(typed)))")
                } else {
                    HStack(spacing: 8) {
                        StatusDot(color: Theme.caution, size: 6)
                        Text("Add about how many members you have.").textStyle(.body).foregroundStyle(Theme.text.opacity(0.85))
                    }
                    .padding(.vertical, 6)
                }
                if rows > 0, !setup.locations.isEmpty {
                    Text("Home location").eyebrow().padding(.top, 12).padding(.bottom, 4)
                    LocationBars(locations: setup.locations, rows: rows)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Picture 3: offers and limits

/// How a program's offers stand: which are allowed, which is today's, and which wait for a yes.
private struct OfferMarks {
    struct Mark: Identifiable {
        let offer: Offer
        let allowed: Bool
        let today: Bool
        let waits: Bool
        var id: String { offer.id }
    }
    let program: ProgramSetup
    let marks: [Mark]

    init(_ setup: GymSetup, _ program: ProgramSetup) {
        let today = setup.todayOffer(program).id
        let allowed = Set(setup.allowedOffers(program).map(\.id))
        self.program = program
        marks = setup.offers(program.id).map { o in
            Mark(offer: o, allowed: allowed.contains(o.id), today: o.id == today, waits: setup.approvalOver.map { o.cost > $0 } ?? false)
        }
    }

    /// The dearest offer of any program that is on: the cost that stands at full height in every row on the
    /// screen, so a dollar is as tall in one row as in the next and at every window size.
    static func top(_ setup: GymSetup) -> Double {
        let on = setup.programs.filter(\.on)
        return max((on.isEmpty ? setup.programs : on).flatMap { setup.offers($0.id) }.map(\.cost).max() ?? 1, 1)
    }

    /// "needs your yes" when the person setting up says yes, otherwise "needs Dana’s yes".
    static func needs(_ setup: GymSetup, verb: String) -> String {
        let who = setup.approver.trimmingCharacters(in: .whitespacesAndNewlines)
        let me = setup.ownerName.trimmingCharacters(in: .whitespacesAndNewlines)
        if who.isEmpty { return "\(verb) a yes" }
        if who.caseInsensitiveCompare(me) == .orderedSame { return "\(verb) your yes" }
        return "\(verb) \(who.split(separator: " ").first.map(String.init) ?? who)’s yes"
    }
}

/// Where one row of offer slabs stands, and how tall a dollar is in it.
private struct OfferRowGeometry {
    var x0: CGFloat
    var colW: CGFloat
    /// Where the slabs' feet are centred, top to bottom.
    var base: CGFloat
    var side: CGFloat
    /// The height the dearest offer on the screen stands at.
    var room: CGFloat
    var top: Double

    func x(_ j: Int) -> CGFloat { x0 + colW * (CGFloat(j) + 0.5) }
    func centre(_ j: Int) -> CGPoint { CGPoint(x: x(j), y: base) }
    func tall(_ cost: Double) -> CGFloat { 5 + CGFloat(min(max(cost, 0) / max(top, 1), 1)) * max(0, room - 5) }
    func crown(_ j: Int, _ cost: Double) -> CGPoint { CGPoint(x: x(j), y: base - tall(cost)) }
    /// The height of the limit above the floor, when it lies within the scale.
    func level(_ limit: Double?) -> CGFloat? {
        guard let limit, limit >= 0, limit <= top else { return nil }
        return (base - tall(limit)).rounded() + 0.5
    }
}

private struct OfferRowStyle {
    /// Whether the program is on. An off program is drawn in outline.
    var on = true
    var limit: Double? = nil
    /// The offer the form is pointing at.
    var pointed: String? = nil
    /// The limit is being typed: its line brightens.
    var limitLit = false
    var span: ClosedRange<CGFloat>? = nil
}

/// One program's offers as a row of slabs, each as tall as what it costs. The limit is a dashed line at its own
/// height across the row; an offer that stands above it waits for a yes, and carries the line round its front.
/// Offers that are not allowed are outlines. Today's offer has a white edge.
private func drawOfferRow(_ ctx: inout GraphicsContext, _ g: OfferRowGeometry, _ marks: [OfferMarks.Mark], _ style: OfferRowStyle) {
    let n = marks.count
    guard n > 0 else { return }
    var link = Path()
    link.move(to: g.centre(0)); link.addLine(to: g.centre(n - 1))
    ctx.stroke(link, with: .color(Color.fg.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
    for j in 0..<n {
        let m = marks[j]
        let pad = Iso.footprint(side: g.side * 1.3, corner: g.side * 0.3, at: g.centre(j))
        ctx.stroke(pad, with: .color(Color.fg.opacity(m.offer.id == style.pointed ? 0.45 : m.today && style.on ? 0.22 : 0.08)), lineWidth: 1)
    }
    let level = style.on ? g.level(style.limit) : nil
    if let y = level {
        let span = style.span ?? (g.x0 + 2)...(g.x0 + g.colW * CGFloat(n) - 2)
        var line = Path()
        line.move(to: CGPoint(x: span.lowerBound, y: y)); line.addLine(to: CGPoint(x: span.upperBound, y: y))
        ctx.stroke(line, with: .color(Theme.butter.opacity(style.limitLit ? 1 : 0.62)), style: StrokeStyle(lineWidth: style.limitLit ? 1.6 : 1, dash: [4, 4]))
    }
    for j in 0..<n {
        let m = marks[j]
        let pointed = m.offer.id == style.pointed
        let solid = style.on && m.allowed
        let edge: Color? = pointed ? Color.fg : !style.on ? nil : m.today ? Color.fg : m.waits && m.allowed ? Theme.butter : nil
        Iso.draw(IsoSlab(center: g.centre(j), side: g.side, height: g.tall(m.offer.cost), look: solid ? .solid : .wire, edge: edge, vents: g.side >= 44), in: &ctx)
        if let y = level, m.waits, solid {
            // The limit carried round the front of the slab, as a waterline.
            var front = ctx
            front.clip(to: Path(CGRect(x: g.x(j) - g.side, y: y, width: g.side * 2, height: g.side)))
            front.stroke(Iso.footprint(side: g.side, corner: g.side * 0.2, at: CGPoint(x: g.x(j), y: y)),
                         with: .color(Theme.butter.opacity(style.limitLit ? 1 : 0.85)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
    }
}

/// The small hollow ring that marks today's offer.
private struct TodayRing: View {
    @Environment(\.textScale) private var scale
    var body: some View {
        Circle().strokeBorder(Theme.text, lineWidth: 1.2).frame(width: 7 * scale, height: 7 * scale)
            .accessibilityHidden(true)
    }
}

/// A program's offers on the review board: a short row of slabs on the shared scale, with each price under its slab.
/// Every row on the board is given the same height, so a dollar is as tall in one as in the next.
private struct MiniOffers: View {
    let setup: GymSetup
    let program: ProgramSetup
    let top: Double
    @Environment(\.textScale) private var scale

    var body: some View {
        let marks = OfferMarks(setup, program).marks
        // Every program is drawn four offers wide, so the columns of one stand under those of the next.
        let columns = max(marks.count, 4)
        VStack(spacing: 3) {
            Canvas { ctx, size in
                let colW = size.width / CGFloat(columns)
                let side = min(colW * 0.56, size.height > 100 ? 38 : 34)
                let base = size.height - side * Iso.cy - 3
                let g = OfferRowGeometry(x0: 0, colW: colW, base: base, side: side, room: base - side * Iso.cy - 4, top: top)
                drawOfferRow(&ctx, g, marks, OfferRowStyle(limit: setup.approvalOver))
            }
            .frame(minHeight: 84, idealHeight: 84, maxHeight: 116)
            .accessibilityHidden(true)
            HStack(alignment: .top, spacing: 0) {
                ForEach(0..<columns, id: \.self) { j in
                    Group {
                        if let m = marks[safe: j] {
                            HStack(spacing: 3) {
                                if m.today { TodayRing() }
                                Numeral(m.offer.cost > 0 ? Format.price(m.offer.cost) : "Free", style: .label, tone: m.allowed ? Theme.text : Theme.muted)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(m.offer.label), \(m.offer.cost > 0 ? Format.price(m.offer.cost) : "free")\(m.today ? ", your usual offer" : "")\(m.allowed ? "" : ", off")\(m.waits && m.allowed ? ", needs a yes" : "")")
                        } else {
                            Color.clear.frame(height: 1)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

/// The offers Ignitris chooses from, drawn on a floor. With one program and room to spare, Ignitris stands at the
/// back, lit, with a dashed line running to each offer it may choose; the offers stand in a row in front, each as
/// tall as what it costs. With less room, or with every program at once, Ignitris stands at the left of the rows.
/// Today's offer and the offers over the limit carry name plates on leaders.
private struct OfferBoard: View {
    let setup: GymSetup
    /// The programs to draw: the one that is open, or every one that is on.
    let programs: [ProgramSetup]
    var spot: SetupSpot? = nil
    @Environment(\.textScale) private var scale

    private enum Mode { case tall, row, stack }
    private enum Labels { case full, short, price, none }

    private struct Row: Identifiable {
        let program: ProgramSetup
        let marks: [OfferMarks.Mark]
        let g: OfferRowGeometry
        let captionY: CGFloat
        let labelsY: CGFloat
        var id: String { program.id }
    }

    private struct Plan {
        var mode: Mode
        var rows: [Row]
        var hub: CGPoint
        var hubSide: CGFloat
        var hubHeight: CGFloat
        var pitch: CGFloat = 0
        var labels: Labels
        var plates: Bool
        var plate: CGFloat
        var columns: Int
    }

    /// A name plate and the leaders that join it to its slabs.
    private struct Tag: Identifiable {
        let id: String
        let title: String
        var tone: Color? = nil
        var strong = false
        /// The middle of the plate's bottom edge.
        let foot: CGPoint
        /// Where its leaders land.
        let lands: [CGPoint]
    }

    private func plan(_ size: CGSize) -> Plan {
        let top = OfferMarks.top(setup)
        let all = programs.map { OfferMarks(setup, $0) }
        let W = size.width, H = size.height
        let plate = (25 * scale).rounded()
        if all.count == 1, let one = all.first {
            let n = max(one.marks.count, 1)
            // Ignitris at the back: an even row stands three and a half tiles in front of it, an odd row four,
            // so every slab sits in the middle of a tile.
            let back: CGFloat = n % 2 == 0 ? 3.5 : 4
            for labels in [Labels.full, .short] {
                let under = (labels == .full ? 70 : 40) * scale
                let p = min((W - 8) / (CGFloat(n) * 2 * Iso.cx), 86, (H - under - 12) / (0.8 + back + 0.56))
                guard p >= 52 else { continue }
                let side = p * 0.84, colW = 2 * p * Iso.cx
                let used = (0.8 + back + 0.56) * p + under
                let y0 = max(4, (H - used) / 2)
                let hub = CGPoint(x: W / 2, y: y0 + 0.8 * p)
                let base = hub.y + back * p
                let room = min(1.45 * p, back * p - 0.5 * p - 0.42 * p - plate - 30)
                let g = OfferRowGeometry(x0: (W - CGFloat(n) * colW) / 2, colW: colW, base: base, side: side, room: room, top: top)
                return Plan(mode: .tall, rows: [Row(program: one.program, marks: one.marks, g: g, captionY: y0, labelsY: base + 0.56 * p + 4)],
                            hub: hub, hubSide: side * 1.18, hubHeight: 0.3 * p, pitch: p, labels: labels, plates: true, plate: plate, columns: n)
            }
            // Ignitris at the left of one row.
            let hubW = min(max(W * 0.2, 70), 110)
            let colW = (W - hubW - 2) / CGFloat(n)
            let under = 40 * scale
            var side = min(colW * 0.5, 58)
            let plates = H - under - side - 14 - (plate + 26) >= 44
            let head: CGFloat = plates ? plate + 26 : 8
            var room = H - under - head - side - 12
            if room < 22 { side = max(26, side + room - 22); room = 22 }
            room = min(room, 120)
            let used = head + room + side + under + 6
            let y0 = max(2, (H - used) / 2)
            let base = y0 + head + room + side * Iso.cy
            let g = OfferRowGeometry(x0: hubW, colW: colW, base: base, side: side, room: room, top: top)
            return Plan(mode: .row, rows: [Row(program: one.program, marks: one.marks, g: g, captionY: y0, labelsY: base + side * Iso.cy + 8)],
                        hub: CGPoint(x: hubW / 2 + 1, y: base), hubSide: min(side * 1.12, (hubW + 4) / (2 * Iso.cx)), hubHeight: side * 0.3,
                        labels: .price, plates: plates, plate: plate, columns: n)
        }
        // Every program at once, one row each, with Ignitris at the left.
        let count = max(all.count, 1)
        let columns = max(all.map(\.marks.count).max() ?? 4, 1)
        let hubW = min(max(W * 0.2, 70), 110)
        let colW = (W - hubW - 2) / CGFloat(columns)
        let gap: CGFloat = 12
        let rowH = (H - gap * CGFloat(count - 1)) / CGFloat(count)
        let caption = 18 * scale
        let labels: Labels = rowH >= caption + 22 * scale + 86 ? .price : .none
        let under = labels == .price ? 22 * scale : 0
        var side = min(colW * 0.5, 52)
        var room = rowH - caption - under - side - 14
        if room < 18 { side = max(22, side + room - 18); room = 18 }
        room = min(room, 84)
        let used = (caption + 6 + room + side + 6 + under) * CGFloat(count) + gap * CGFloat(count - 1)
        let y0 = max(0, (H - used) / 2)
        var rows: [Row] = []
        for (k, one) in all.enumerated() {
            let t = y0 + CGFloat(k) * (caption + 6 + room + side + 6 + under + gap)
            let base = t + caption + 6 + room + side * Iso.cy
            rows.append(Row(program: one.program, marks: one.marks,
                            g: OfferRowGeometry(x0: hubW, colW: colW, base: base, side: side, room: room, top: top),
                            captionY: t, labelsY: base + side * Iso.cy + 6))
        }
        let hubRow = rows.isEmpty ? H / 2 : ((rows.first?.g.base ?? 0) + (rows.last?.g.base ?? 0)) / 2
        return Plan(mode: .stack, rows: rows, hub: CGPoint(x: hubW / 2 + 1, y: hubRow), hubSide: min(side * 1.12, (hubW + 4) / (2 * Iso.cx)),
                    hubHeight: side * 0.3, labels: labels, plates: false, plate: plate, columns: columns)
    }

    private func pointed(_ row: Row) -> String? {
        if case .offer(let program, let id)? = spot, program == row.program.id { return id }
        return nil
    }

    /// The plates of a row: today's offer, and the offers over the limit.
    private func tags(_ plan: Plan, in size: CGSize) -> [Tag] {
        guard plan.plates, let row = plan.rows.first, row.program.on else { return [] }
        let g = row.g
        var out: [Tag] = []
        let level = g.level(setup.approvalOver)
        let waiting = row.marks.indices.filter { row.marks[$0].waits && row.marks[$0].allowed }
        var todayTop: CGFloat? = nil
        if let j = row.marks.firstIndex(where: \.today) {
            let crown = g.crown(j, row.marks[j].offer.cost)
            var foot = crown.y - g.side * Iso.cy - 10
            // Kept clear of the limit's line, so the two never touch.
            if let level, level > foot - plan.plate - 6, level < foot + 6 { foot = level - 8 }
            let w = plateWidth("Your usual offer", scale: scale)
            out.append(Tag(id: "today", title: "Your usual offer", strong: spot == .today(row.program.id),
                           foot: CGPoint(x: min(max(crown.x, w / 2 + 2), size.width - w / 2 - 2), y: foot), lands: [crown]))
            if waiting.contains(j) { todayTop = foot - plan.plate }
        }
        let title = "Over \(Format.usd(setup.approvalOver ?? 0)): needs a yes"
        let w = plateWidth(title, scale: scale)
        if let a = waiting.first, let b = waiting.last {
            let crowns = waiting.map { g.crown($0, row.marks[$0].offer.cost) }
            var foot = (crowns.map(\.y).min() ?? g.base) - g.side * Iso.cy - 14
            if let todayTop { foot = min(foot, todayTop - 10) }
            let x = min(max((g.x(a) + g.x(b)) / 2, w / 2 + 2), size.width - w / 2 - 2)
            out.append(Tag(id: "over", title: title, tone: Theme.butter, strong: spot == .limit, foot: CGPoint(x: x, y: foot),
                           lands: waiting.filter { !row.marks[$0].today }.map { g.crown($0, row.marks[$0].offer.cost) }))
        } else if let level {
            // Nothing in this row costs more than the limit: the plate sits on the line itself.
            out.append(Tag(id: "over", title: title, tone: Theme.butter, strong: spot == .limit,
                           foot: CGPoint(x: size.width - w / 2 - 4, y: level - 5), lands: []))
        }
        return out
    }

    var body: some View {
        GeometryReader { geo in
            let plan = plan(geo.size)
            let tags = tags(plan, in: geo.size)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in draw(&ctx, plan, tags, size) }
                    .accessibilityHidden(true)
                ForEach(plan.rows) { row in
                    if plan.mode == .stack {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(GymSetup.info(row.program.id).name).eyebrow(Theme.text)
                            Spacer(minLength: 6)
                            Text(row.program.budget.map { "Up to \(Format.usd($0)) a month" } ?? "No monthly limit")
                                .textStyle(.small).foregroundStyle(spot == .budget(row.program.id) ? Theme.text : Theme.muted).lineLimit(1)
                        }
                        .frame(width: row.g.colW * CGFloat(plan.columns) - 8, alignment: .leading)
                        .offset(x: row.g.x0 + 4, y: row.captionY)
                    }
                    if plan.labels != .none {
                        labels(row, plan)
                            .frame(width: row.g.colW * CGFloat(row.marks.count), alignment: .top)
                            .offset(x: row.g.x0, y: row.labelsY)
                    }
                }
                if plan.mode == .tall, let row = plan.rows.first {
                    // Which program this is, in the corner the drawing leaves free.
                    VStack(alignment: .leading, spacing: 3) {
                        Text(GymSetup.info(row.program.id).name).eyebrow(Theme.text)
                        Text(!row.program.on ? "Off" : row.program.budget.map { "Up to \(Format.usd($0)) a month" } ?? "No monthly limit")
                            .textStyle(.small).foregroundStyle(spot == .budget(row.program.id) ? Theme.text : Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: max(60, plan.hub.x - plan.hubSide * Iso.cx - 22), alignment: .leading)
                    .offset(x: 6, y: max(2, plan.hub.y - plan.hubHeight - 14 * scale))
                    // The lit slab and its caption: the only two places the sheen is used.
                    HStack(alignment: .top, spacing: 0) {
                        Callout(length: 22).padding(.top, 4)
                        HStack(alignment: .top, spacing: 9) {
                            SheenBar(width: 3)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Ignitris").eyebrow(Theme.text)
                                Text(row.program.on ? "Chooses one of these for each person." : "Makes no offers here while this is off.")
                                    .textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.leading, 8)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: max(80, geo.size.width - (plan.hub.x + plan.hubSide * Iso.cx + 4) - 4), alignment: .leading)
                    .offset(x: plan.hub.x + plan.hubSide * Iso.cx + 4, y: plan.hub.y - plan.hubHeight / 2 - 7)
                }
                ForEach(tags) { tag in
                    SlabPlate(title: tag.title, tone: tag.tone, strong: tag.strong)
                        .frame(height: plan.plate, alignment: .bottom)
                        .position(x: tag.foot.x, y: tag.foot.y - plan.plate / 2)
                }
            }
        }
    }

    /// What stands under each slab: its price, and when there is room its name and how it stands.
    private func labels(_ row: Row, _ plan: Plan) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(row.marks) { m in
                let dim = !row.program.on || !m.allowed
                let hot = pointed(row) == m.offer.id
                VStack(spacing: 2) {
                    HStack(spacing: 4) {
                        if m.today, !plan.plates { TodayRing() }
                        Numeral(m.offer.cost > 0 ? Format.price(m.offer.cost) : "Free", style: .bodyStrong, tone: dim ? Theme.muted : Theme.text)
                    }
                    if plan.labels == .full {
                        Text(m.offer.label).textStyle(.small).foregroundStyle(hot ? Theme.text : dim ? Theme.muted : Theme.text.opacity(0.8))
                            .multilineTextAlignment(.center).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    }
                    if row.program.on, !m.allowed, plan.labels != .none {
                        Text("Off").eyebrow(Theme.muted).padding(.top, 1)
                    } else if row.program.on, m.waits, !plan.plates, plan.labels == .full || plan.labels == .short {
                        HStack(spacing: 5) {
                            StatusDot(color: Theme.butter, size: 5)
                            Text("Needs a yes").textStyle(.small).foregroundStyle(Theme.text.opacity(0.86))
                        }
                        .fixedSize().padding(.top, 1)
                    }
                }
                .frame(maxWidth: .infinity).padding(.horizontal, 2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(m.offer.label), \(m.offer.cost > 0 ? Format.price(m.offer.cost) : "free")\(m.today ? ", your usual offer" : "")\(m.allowed ? "" : ", off")\(m.waits && m.allowed ? ", needs a yes" : "")")
            }
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ plan: Plan, _ tags: [Tag], _ size: CGSize) {
        let hubSlab = IsoSlab(center: plan.hub, side: plan.hubSide, height: plan.hubHeight, look: .lit, glyph: .eyes, vents: false)
        if plan.mode == .tall, let row = plan.rows.first {
            drawFloor(&ctx, origin: plan.hub, pitch: plan.pitch, tiles: 6, fade: max(size.width, size.height) * 0.72,
                      glow: plan.hub, glowRadius: plan.pitch * 2.4)
            // A line from Ignitris to every offer it may choose. The one the form points at is drawn solid.
            for (j, m) in row.marks.enumerated() where row.program.on && m.allowed {
                var line = Path()
                line.move(to: plan.hub); line.addLine(to: row.g.centre(j))
                if pointed(row) == m.offer.id {
                    ctx.stroke(line, with: .color(Color.fg.opacity(0.85)), lineWidth: 1.2)
                } else {
                    ctx.stroke(line, with: .color(Color.fg.opacity(0.24)), style: StrokeStyle(lineWidth: 1, dash: [2, 5]))
                }
            }
            ctx.stroke(Iso.footprint(side: plan.hubSide * 1.3, corner: plan.hubSide * 0.3, at: plan.hub), with: .color(Color.fg.opacity(0.2)), lineWidth: 1)
            Iso.draw(hubSlab, in: &ctx)
        } else {
            // One line up and down from Ignitris, and a branch along the floor of each row.
            var bus = Path()
            if let a = plan.rows.first?.g.base, let b = plan.rows.last?.g.base, b > a {
                bus.move(to: CGPoint(x: plan.hub.x, y: a)); bus.addLine(to: CGPoint(x: plan.hub.x, y: b))
            }
            for row in plan.rows where row.program.on {
                bus.move(to: CGPoint(x: plan.hub.x, y: row.g.base)); bus.addLine(to: row.g.centre(0))
            }
            ctx.stroke(bus, with: .color(Color.fg.opacity(0.24)), style: StrokeStyle(lineWidth: 1, dash: [2, 5]))
        }
        for row in plan.rows {
            let width = row.g.colW * CGFloat(plan.mode == .stack ? plan.columns : row.marks.count)
            drawOfferRow(&ctx, row.g, row.marks,
                         OfferRowStyle(on: row.program.on, limit: setup.approvalOver, pointed: pointed(row), limitLit: spot == .limit,
                                       span: (row.g.x0 + 2)...(row.g.x0 + width - 2)))
        }
        if plan.mode != .tall { Iso.draw(hubSlab, in: &ctx) }
        for tag in tags {
            let tone = tag.tone ?? Color.fg
            if tag.lands.count > 1, let a = tag.lands.map(\.x).min(), let b = tag.lands.map(\.x).max() {
                // One plate for several slabs: a bar under the plate with a leader dropping to each.
                var bar = Path()
                bar.move(to: CGPoint(x: min(a, tag.foot.x), y: tag.foot.y + 0.5)); bar.addLine(to: CGPoint(x: max(b, tag.foot.x), y: tag.foot.y + 0.5))
                ctx.stroke(bar, with: .color(tone.opacity(0.5)), lineWidth: 1)
                for land in tag.lands { Iso.leader(from: CGPoint(x: land.x, y: tag.foot.y), to: land, tone: tone, in: &ctx) }
            } else if let land = tag.lands.first {
                Iso.leader(from: tag.foot, to: land, tone: tone, in: &ctx)
            }
        }
    }
}

/// A hundred people. The share kept on today's offer are hollow rings, scattered as chance would scatter them;
/// everyone else is a white dot.
private struct ShareMarks: View {
    let kept: Int
    var columns = 20
    var bright = false

    /// The hundred places in a fixed shuffled order, so a bigger share only adds rings.
    private static let order: [Int] = {
        var seed: UInt64 = 0x2545_F491_4F6C_DD1D
        var a = Array(0..<100)
        for i in stride(from: 99, to: 0, by: -1) {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            a.swapAt(i, Int((seed >> 33) % UInt64(i + 1)))
        }
        return a
    }()

    var body: some View {
        let rows = Int((100.0 / Double(columns)).rounded(.up))
        Canvas { ctx, size in
            let pitch = min(size.width / CGFloat(columns), size.height / CGFloat(rows))
            let d = pitch * 0.56
            // The first dot of a row touches the left edge and the last the right one, and the bottom row stands on
            // the floor, so the grid lines up with whatever is set beside and under it. (Centred in its cells, it
            // stopped a few points short of the card's edge.)
            let step = columns > 1 ? (size.width - d) / CGFloat(columns - 1) : 0
            let top = size.height - CGFloat(rows - 1) * step - d
            let hollow = Set(Self.order.prefix(min(max(kept, 0), 100)))
            var dots = Path(), rings = Path()
            for k in 0..<100 {
                let r = CGRect(x: CGFloat(k % columns) * step, y: top + CGFloat(k / columns) * step, width: d, height: d)
                if hollow.contains(k) { rings.addEllipse(in: r.insetBy(dx: 0.6, dy: 0.6)) } else { dots.addEllipse(in: r) }
            }
            // Those Ignitris decides for in its blue, as on every chart; the comparison group as plain rings.
            ctx.fill(dots, with: .color(Color(hex: 0x8CC2FF).opacity(bright ? 0.95 : 0.75)))
            ctx.stroke(rings, with: .color(Color.fg.opacity(bright ? 1 : 0.78)), lineWidth: 1.2)
        }
        .aspectRatio(CGFloat(columns) / CGFloat(rows), contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("\(kept) in every 100 people keep your usual offer")
    }
}

/// The share kept on today's offer: the number, a hundred people as rings and dots, and what each of them is.
private struct ShareReading: View {
    let setup: GymSetup
    var lit = false
    /// Less room: a smaller number and no last sentence.
    var tight = false
    /// Room for the number and the hundred people side by side.
    var wide = true
    @Environment(\.textScale) private var scale

    var body: some View {
        let kept = min(max(setup.control, 0), 100)
        let number = VStack(alignment: .leading, spacing: 3) {
            ReadingCaption(text: "Kept on your usual offer", lit: lit)
            Numeral("\(setup.control)%", style: tight ? .bigMetric : .hero, rigid: true)
                .contentTransition(.numericText())
        }
        VStack(alignment: .leading, spacing: 9) {
            if wide {
                HStack(alignment: .bottom, spacing: 20) {
                    number.fixedSize()
                    ShareMarks(kept: kept, columns: 20, bright: lit)
                        .frame(maxWidth: 320, alignment: .trailing).frame(height: tight ? 60 : 78, alignment: .bottomTrailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.bottom, tight ? 8 : 12)
                }
            } else {
                number
                ShareMarks(kept: kept, columns: 25, bright: lit).frame(maxWidth: 380)
            }
            ChipFlow(spacing: 14) {
                key(ring: true, "\(kept) in 100 keep your usual offer: the comparison group")
                key(ring: false, "\(100 - kept) get the offer Ignitris chooses")
            }
            if !tight {
                Text("People are assigned at random. Comparing the groups estimates the value Ignitris added.")
                    .textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func key(ring: Bool, _ text: String) -> some View {
        HStack(spacing: 6) {
            Group {
                if ring { Circle().strokeBorder(Color.fg.opacity(0.8), lineWidth: 1.2) } else { Circle().fill(Color(hex: 0x8CC2FF).opacity(0.85)) }
            }
            .frame(width: 8 * scale, height: 8 * scale)
            Text(text).textStyle(.small).foregroundStyle(Theme.text.opacity(0.86)).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct OffersPicture: View {
    let setup: GymSetup
    /// The part of the step that is open: a program, or (after the last) the limits and rules.
    var part = 0
    @Environment(SetupLight.self) private var light: SetupLight?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.textScale) private var scale

    var body: some View {
        let spot = light?.spot
        let still = reduceMotion || AppModel.isSnapshot
        let on = setup.programs.filter(\.on)
        let shown: [ProgramSetup] = part < setup.programs.count ? [setup.programs[part]] : on
        GeometryReader { geo in
            Sheet {
                SheetTop(setup: setup, fallback: "Offers and limits", compact: true) {
                    // With every program drawn at once there are no plates, so the limit is said here instead.
                    if part >= setup.programs.count, let limit = setup.approvalOver, !shown.isEmpty {
                        HStack(spacing: 8) {
                            StatusDot(color: Theme.butter, size: 6)
                            Text("Offers over \(Format.usd(limit)) \(OfferMarks.needs(setup, verb: "need"))")
                                .textStyle(.label).foregroundStyle(Theme.text).lineLimit(1)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color.fg.opacity(spot == .limit ? 0.1 : 0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.fg.opacity(spot == .limit ? 0.6 : 0.12)))
                        .fixedSize()
                    }
                }
            } drawing: {
                if shown.isEmpty {
                    HStack(spacing: 8) {
                        StatusDot(color: Theme.caution, size: 6)
                        Text("Turn on at least one program.").textStyle(.body).foregroundStyle(Theme.text.opacity(0.85))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    OfferBoard(setup: setup, programs: shown, spot: spot)
                        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 10)
                }
            } reading: {
                ShareReading(setup: setup, lit: spot == .share, tight: geo.size.height < 600 * scale, wide: geo.size.width - 58 >= 400 * scale)
            }
        }
        .animation(still ? nil : .easeOut(duration: 0.25), value: setup.control)
        .animation(still ? nil : .easeOut(duration: 0.16), value: spot)
    }
}
