import SwiftUI
import UniformTypeIdentifiers
import IgnitrisCore

// Setting up a gym: four steps, one screen each. Every answer is saved as it's given, so setup can be
// closed and picked up later. Continue is never greyed out: pressing it says plainly what's still missing.

struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var showMissing = false

    var body: some View {
        let s = model.setup ?? GymSetup()
        VStack(spacing: 0) {
            SetupTopBar(step: s.step, reached: s.reached)
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Rectangle().fill(Theme.ember).frame(width: 14, height: 2)
                            Text("Step \(String(format: "%02d", s.step.rawValue + 1)) of \(String(format: "%02d", SetupStep.allCases.count))")
                                .eyebrow(Theme.accent)
                        }
                        Text(s.step.title).textStyle(.pageTitle).foregroundStyle(Theme.text)
                        Text(lede(s.step)).textStyle(.body).foregroundStyle(Theme.muted)
                            .frame(maxWidth: 640, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    }
                    switch s.step {
                    case .gym: GymStep()
                    case .members: MembersStep()
                    case .offers: OffersStep()
                    case .review: ReviewStep()
                    }
                }
                .padding(.horizontal, 40).padding(.top, 30).padding(.bottom, 40)
                .frame(maxWidth: 880, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            // A new scroll view for each step, so every step opens at its top.
            .id(s.step)
            .scrollContentBackground(.hidden)
            .onChange(of: s.step) { _, _ in showMissing = false }
            SetupBottomBar(showMissing: $showMissing)
        }
        .background(ConsoleGround())
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    private func lede(_ step: SetupStep) -> String {
        switch step {
        case .gym: "A few facts about your business. Ignitris uses them to price offers and to show results in your own words."
        case .members: "Where your member records live, and your member list if you have it to hand."
        case .offers: "Ignitris only ever chooses from the offers you allow here, and never goes past your limits."
        case .review: "Check your answers. You can change any of them now, or later by running setup again."
        }
    }
}

// MARK: Frame

struct SetupTopBar: View {
    @Environment(AppModel.self) private var model
    let step: SetupStep
    let reached: SetupStep

    var body: some View {
        VStack(spacing: 0) {
            // The window's close, minimise and zoom buttons sit at the left of this row.
            HStack(spacing: 12) {
                Spacer().frame(width: 72)
                BrandMark(size: 22)
                Text("/").eyebrow(Theme.faint)
                Text("Gym setup").eyebrow(Theme.muted)
                Spacer()
                HStack(spacing: 7) {
                    StatusDot(color: Theme.positive, size: 6)
                    Text("Saved on this Mac").eyebrow(Theme.faint)
                }
            }
            .padding(.trailing, 24)
            .frame(height: 44)
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack(spacing: 0) {
                ForEach(SetupStep.allCases) { s in
                    let done = s.rawValue < step.rawValue
                    let current = s == step
                    let canGo = s.rawValue <= reached.rawValue
                    Button { if canGo { model.setupGo(s) } } label: {
                        HStack(spacing: 10) {
                            ZStack {
                                Circle()
                                    .fill(current ? AnyShapeStyle(LinearGradient(colors: [Theme.brandLight, Theme.brand], startPoint: .top, endPoint: .bottom))
                                          : AnyShapeStyle(done ? Theme.positive.opacity(0.14) : Color.clear))
                                Circle()
                                    .strokeBorder(current ? .white.opacity(0.3) : done ? Theme.positive.opacity(0.7) : Theme.lineStrong, lineWidth: 1)
                                if done {
                                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.positive)
                                } else {
                                    Text("\(s.rawValue + 1)").font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                                        .foregroundStyle(current ? .white : Theme.faint)
                                }
                            }
                            .frame(width: 26, height: 26)
                            .shadow(color: current ? Theme.brand.opacity(0.6) : .clear, radius: 8)
                            Text(s.title).textStyle(current ? .bodyStrong : .body)
                                .foregroundStyle(current ? Theme.text : done ? Theme.muted : Theme.faint)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canGo)
                    .accessibilityLabel("Step \(s.rawValue + 1), \(s.title)\(current ? ", current" : done ? ", done" : "")")
                    if s != .review {
                        Rectangle().fill(done ? Theme.positive.opacity(0.45) : Theme.lineStrong).frame(height: 1)
                            .frame(minWidth: 16, maxWidth: 56).padding(.horizontal, 12)
                    }
                }
                Spacer(minLength: 20)
                Button("Save and Close") { model.closeSetup() }
                    .help("Your answers are kept. Open setup again from the File menu to carry on.")
            }
            .padding(.horizontal, 24).frame(height: 58)
            Rectangle().fill(Theme.line).frame(height: 1)
        }
        .glassColumn()
    }
}

struct SetupBottomBar: View {
    @Environment(AppModel.self) private var model
    @Binding var showMissing: Bool

    var body: some View {
        let s = model.setup ?? GymSetup()
        let missing = s.problems(s.step)
        VStack(spacing: 0) {
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack(alignment: .center, spacing: 12) {
                if showMissing && !missing.isEmpty {
                    HStack(alignment: .top, spacing: 12) {
                        Rectangle().fill(Theme.caution).frame(width: 2).shadow(color: Theme.caution.opacity(0.6), radius: 3)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Before you go on").eyebrow(Theme.caution)
                            ForEach(missing, id: \.self) {
                                Text($0).textStyle(.label).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 8) {
                        StatusDot(color: Theme.positive, size: 6)
                        Text("Your answers are saved as you go").eyebrow(Theme.faint)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let back = SetupStep(rawValue: s.step.rawValue - 1) {
                    Button("Back") { model.setupGo(back) }
                }
                Button {
                    if !missing.isEmpty { showMissing = true; return }
                    if s.step == .review { model.finishSetup() }
                    else if let next = SetupStep(rawValue: s.step.rawValue + 1) { model.setupGo(next) }
                } label: {
                    HStack(spacing: 8) {
                        Text(s.step == .review ? "Start Ignitris" : "Continue")
                        Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold))
                    }
                }
                .buttonStyle(.primaryAction)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(.horizontal, 24).padding(.vertical, 14)
        }
        .glassColumn()
    }
}

// MARK: Building blocks

/// One question: a heading, an optional plain explanation, and the control that answers it.
struct Question<Content: View>: View {
    let title: String
    var help: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).textStyle(.heading).foregroundStyle(Theme.text)
            if let help {
                Text(help).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            content.padding(.top, 4)
        }
    }
}

struct WordsField: View {
    let prompt: String
    @Binding var text: String
    var width: CGFloat = 420
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.faint))
            .focused($focused)
            .fieldWell($focused)
            .frame(maxWidth: width)
    }
}

/// A number typed as words are: it accepts "2,400" or "$39.50", and says so when it can't read what's typed.
struct AmountField: View {
    @Binding var value: Double?
    var prompt = ""
    var dollars = true
    var width: CGFloat = 130
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let unreadable = !text.trimmingCharacters(in: .whitespaces).isEmpty && value == nil
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if dollars { Text("$").textStyle(.data).foregroundStyle(focused ? Theme.signal : Theme.faint) }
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

    var body: some View {
        AmountField(value: Binding(get: { value.map(Double.init) },
                                   set: { value = $0.map { Int($0.rounded()) } }),
                    prompt: prompt, dollars: false, width: 140)
    }
}

/// A number changed one step at a time with − and +.
struct StepperField: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let label: (Int) -> String

    var body: some View {
        HStack(spacing: 0) {
            step("minus", enabled: value > range.lowerBound) { value -= 1 }
            Text(label(value)).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                .frame(minWidth: 110)
            step("plus", enabled: value < range.upperBound) { value += 1 }
        }
        .padding(3)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.lineStrong))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(value))
        .accessibilityAdjustableAction { d in
            if d == .increment, value < range.upperBound { value += 1 }
            if d == .decrement, value > range.lowerBound { value -= 1 }
        }
    }

    private func step(_ icon: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold))
                .foregroundStyle(enabled ? Theme.text : Theme.faint)
                .frame(width: 30, height: 26)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

struct LocationsEditor: View {
    @Binding var locations: [String]
    @State private var newName = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(locations.enumerated()), id: \.element) { i, name in
                HStack(spacing: 12) {
                    Text(String(format: "%02d", i + 1)).eyebrow(Theme.faint)
                    StatusDot(color: Theme.signal, size: 6)
                    Text(name).textStyle(.body).foregroundStyle(Theme.text)
                    Spacer()
                    Button { locations.removeAll { $0 == name } } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.faint)
                            .frame(width: 22, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Remove \(name)")
                    .accessibilityLabel("Remove \(name)")
                }
                .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6)
                .frame(maxWidth: 420)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.line))
            }
            HStack(spacing: 8) {
                TextField("", text: $newName, prompt: Text(locations.isEmpty ? "First location, for example Riverside" : "Another location").foregroundStyle(Theme.faint))
                    .focused($focused)
                    .onSubmit(add)
                    .fieldWell($focused)
                Button("Add", action: add)
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .frame(maxWidth: 420)
            .padding(.top, locations.isEmpty ? 0 : 2)
        }
    }

    private func add() {
        let n = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { newName = ""; focused = true }
        guard !n.isEmpty, !locations.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) else { return }
        locations.append(n)
    }
}

// MARK: Step 1

struct GymStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let s = model.setupBinding
        let v = s.wrappedValue
        VStack(alignment: .leading, spacing: 16) {
            Panel(title: "Business", index: "A") {
                VStack(alignment: .leading, spacing: 22) {
                    Question(title: "What is your business called?", help: "The name your members know.") {
                        WordsField(prompt: "For example, Larkhill Fitness", text: s.business)
                    }
                    HStack(alignment: .top, spacing: 32) {
                        Question(title: "Your name") { WordsField(prompt: "Your full name", text: s.ownerName, width: 300) }
                        Question(title: "Your role") {
                            Segments(options: [("owner", "Owner"), ("manager", "Manager")], selection: s.role)
                        }
                    }
                }
            }
            Panel(title: "Locations", index: "B") {
                Text(Format.plural(v.locations.count, "location", "locations")).eyebrow(Theme.faint)
            } content: {
                Question(title: "Your locations", help: "Add each club or studio by the name your staff use. Press Return after each one.") {
                    LocationsEditor(locations: s.locations)
                }
            }
            Panel(title: "Members and money", index: "C") {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .top, spacing: 32) {
                        Question(title: "Members in total", help: "Roughly is fine.") { CountField(value: s.members, prompt: "2,400") }
                        Question(title: "Monthly dues", help: "Your most common membership.") { AmountField(value: s.dues, prompt: "39") }
                        Question(title: "Joining fee", help: "0 if you don’t charge one.") { AmountField(value: s.joiningFee, prompt: "49") }
                    }
                    Question(title: "How long does a member usually stay?",
                             help: "Your best guess. Ignitris uses it to work out what a new member is worth to you.") {
                        HStack(alignment: .center, spacing: 22) {
                            StepperField(value: s.stayMonths, range: 1...60) { Format.plural($0, "month", "months") }
                            if (v.dues ?? 0) > 0 {
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text("New member worth").eyebrow(Theme.faint)
                                    Text(Format.usd(v.newMemberValue)).textStyle(.metric).foregroundStyle(Theme.accent)
                                        .shadow(color: Theme.ember.opacity(0.35), radius: 8)
                                }
                            }
                        }
                        if (v.dues ?? 0) > 0 {
                            Text(v.valueNote("intro")).textStyle(.label).foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                        }
                    }
                }
            }
        }
    }
}

// MARK: Step 2

struct MembersStep: View {
    @Environment(AppModel.self) private var model
    @State private var choosing = false

    var body: some View {
        let s = model.setupBinding
        let v = s.wrappedValue
        VStack(alignment: .leading, spacing: 16) {
            Panel(title: "Member records", index: "A") {
                VStack(alignment: .leading, spacing: 22) {
                    Question(title: "Which system holds your member records?") {
                        HStack(spacing: 10) {
                            ForEach(MemberSystem.allCases) { sys in
                                SystemChoice(system: sys, selected: v.system == sys) { s.wrappedValue.system = sys }
                            }
                        }
                    }
                    if v.system == .mindbody {
                        Question(title: "Your Mindbody Site ID",
                                 help: "It’s shown at the bottom of most Mindbody screens. One Site ID can cover several locations. Leave it empty if you don’t have it to hand.") {
                            WordsField(prompt: "For example, 123456", text: s.siteID, width: 220)
                        }
                    }
                    if v.system == .other {
                        Question(title: "What is it called?") { WordsField(prompt: "The name of your system", text: s.otherSystem, width: 300) }
                    }
                }
            }
            if v.system != nil {
                Panel(title: "Member list", index: "B") {
                    Text("Optional").eyebrow(Theme.faint)
                } content: {
                    Text("Bring in your member list").textStyle(.title).foregroundStyle(Theme.text)
                    Text("Export your member list from \(v.systemName) as a CSV file, then choose it here. You’ll see your members and who has gone quiet as soon as you start. You can also skip this and add it later.")
                        .textStyle(.body).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                    Group {
                        if model.readingFile {
                            HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Reading the file").eyebrow(Theme.signal) }
                        } else if let t = model.setupTable {
                            MemberFileCard(table: t, mapping: v.fieldMapping, preview: model.setupPreview, locations: v.locations,
                                           setColumn: { model.setSetupColumn($0, $1) },
                                           addLocations: { model.addLocations($0) },
                                           chooseAnother: { choosing = true },
                                           remove: { model.removeMemberFile() })
                        } else {
                            DropZone { choosing = true }
                        }
                    }
                    .padding(.top, 18)
                    Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 16)
                    Note(text: "Ignitris keeps only the columns matched to its fields. Card details, notes and anything else in the file are never kept. Everything stays on this Mac.", icon: "lock")
                }
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, .text]) { result in
            if case .success(let url) = result { model.chooseMemberFile(url) }
        }
    }
}

/// Where a member file goes in: a framed target with one button.
struct DropZone: View {
    let choose: () -> Void

    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.signal.opacity(0.08))
                Image(systemName: "tablecells").font(.system(size: 18, weight: .light)).foregroundStyle(Theme.signal)
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 4) {
                Text("A CSV or tab-separated file").textStyle(.bodyStrong).foregroundStyle(Theme.text)
                Text("From Excel, use File › Save As and pick CSV. You can also drop the file on the Ignitris icon in the Dock.")
                    .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button("Choose File…", action: choose).buttonStyle(.primaryAction).controlSize(.large)
        }
        .padding(16)
        .background(Theme.well.opacity(0.6), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
    }
}

struct SystemChoice: View {
    let system: MemberSystem
    let selected: Bool
    let choose: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    ZStack {
                        Circle().strokeBorder(selected ? Theme.signal : Theme.lineStrong, lineWidth: 1)
                        if selected { StatusDot(color: Theme.signal, size: 7) }
                    }
                    .frame(width: 16, height: 16)
                    Spacer()
                    if selected { Text("Selected").eyebrow(Theme.signal) }
                }
                Text(system.name).textStyle(.bodyStrong).foregroundStyle(selected ? Theme.text : Theme.muted)
            }
            .padding(14)
            .frame(width: 168, alignment: .leading)
            .background(selected ? Theme.signal.opacity(0.08) : hover ? Theme.raised : Theme.well.opacity(0.6),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(selected ? Theme.signal.opacity(0.7) : Theme.line, lineWidth: 1))
            .shadow(color: selected ? Theme.signal.opacity(0.18) : .clear, radius: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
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

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.ember.opacity(0.12))
                    Image(systemName: "doc.text").font(.system(size: 15)).foregroundStyle(Theme.accent)
                }
                .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(table.fileName).textStyle(.bodyStrong).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
                    Text("\(Format.plural(table.rows.count, "row", "rows")) · \(Format.plural(table.headers.count, "column", "columns"))")
                        .eyebrow(Theme.faint)
                }
                Spacer()
                Button("Choose Another File…", action: chooseAnother)
                if let remove { Button("Remove", action: remove) }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("How Ignitris reads it").textStyle(.heading).foregroundStyle(Theme.text)
                Text("Ignitris matched these columns by their headings. Fix any that are wrong. A name is all it needs; the rest makes it more useful.")
                    .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 0) {
                GridRow {
                    Text("Ignitris field").eyebrow(Theme.faint)
                    Text("Column in your file").eyebrow(Theme.faint)
                    Text("First value").eyebrow(Theme.faint)
                }
                .padding(.bottom, 8)
                ForEach(MemberField.allCases) { f in
                    Rectangle().fill(Theme.line).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        HStack(spacing: 8) {
                            StatusDot(color: mapping[f] != nil ? Theme.positive : Theme.faint, size: 5, hollow: mapping[f] == nil)
                            Text(f.label).textStyle(.body).foregroundStyle(mapping[f] != nil ? Theme.text : Theme.muted)
                        }
                        Picker(f.label, selection: Binding(get: { mapping[f] ?? -1 }, set: { setColumn(f, $0 < 0 ? nil : $0) })) {
                            Text("Not in this file").tag(-1)
                            ForEach(table.headers.indices, id: \.self) { i in
                                Text(table.headers[i].isEmpty ? "Column \(i + 1)" : table.headers[i]).tag(i)
                            }
                        }
                        .labelsHidden().frame(width: 230, alignment: .leading)
                        Text(mapping[f].map { table.example($0) }.flatMap { $0.isEmpty ? nil : $0 } ?? "—")
                            .textStyle(.data).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.tail)
                            .frame(maxWidth: 220, alignment: .leading)
                    }
                    .padding(.vertical, 5)
                }
            }
            .padding(14)
            .background(Theme.well.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.line))
            findings
        }
    }

    @ViewBuilder private var findings: some View {
        if !MemberTable.canName(mapping) {
            Finding(kind: .problem, text: "Choose the column that holds your members’ names: a full name, or a first or last name.")
        } else if let p = preview {
            VStack(alignment: .leading, spacing: 10) {
                let unsure = p.count(.unknown)
                Finding(kind: .good, text: "\(Format.plural(p.members.count, "member", "members")) read: \(Format.int(Double(p.count(.active)))) active, \(Format.int(Double(p.count(.frozen)))) frozen, \(Format.int(Double(p.count(.ended)))) left\(unsure > 0 ? ", \(Format.int(Double(unsure))) not sure" : "").")
                if p.skippedNoName > 0 {
                    Finding(kind: .warning, text: "\(Format.plural(p.skippedNoName, "row was", "rows were")) skipped because \(p.skippedNoName == 1 ? "it has" : "they have") no name.")
                }
                if p.unreadableDates > 0 {
                    Finding(kind: .warning, text: "\(Format.plural(p.unreadableDates, "date", "dates")) couldn’t be read and \(p.unreadableDates == 1 ? "was" : "were") left empty.")
                }
                if p.hasVisits {
                    let quiet = p.quietCount(asOf: Date())
                    Finding(kind: .good, text: "Last visits found. \(Format.plural(quiet, "member hasn’t", "members haven’t")) been in for 14 days or more.")
                } else {
                    Finding(kind: .info, text: "No last-visit column, so Ignitris can’t yet see who has gone quiet. A list that includes last visits is worth the extra minute.")
                }
                let unknown = p.unknownClubs(locations)
                if !unknown.isEmpty {
                    HStack(alignment: .center, spacing: 12) {
                        Finding(kind: .warning, text: "\(Format.plural(unknown.count, "home location in the file isn’t", "home locations in the file aren’t")) in your list: \(unknown.prefix(4).map { "\($0.club) (\(Format.int(Double($0.count))))" }.joined(separator: ", "))\(unknown.count > 4 ? " and more" : "").")
                        if let addLocations {
                            Button(unknown.count == 1 ? "Add It to My Locations" : "Add Them to My Locations") { addLocations(unknown.map(\.club)) }
                                .fixedSize()
                        }
                    }
                }
            }
        } else {
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Reading your members").eyebrow(Theme.signal) }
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

struct OffersStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let s = model.setupBinding
        let v = s.wrappedValue
        VStack(alignment: .leading, spacing: 16) {
            ForEach(v.programs.indices, id: \.self) { i in
                ProgramSetupCard(program: s.programs[i], setup: v, index: ["A", "B", "C"][safe: i] ?? "\(i + 1)")
            }
            Panel(title: "Bigger offers", index: "D") {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("Offers that cost more than").textStyle(.body).foregroundStyle(Theme.text)
                    AmountField(value: s.approvalOver, prompt: "100", width: 80)
                    Text("need a yes from").textStyle(.body).foregroundStyle(Theme.text)
                    WordsField(prompt: "Name", text: s.approver, width: 240)
                }
                Text("They wait in Approvals. If nobody says yes before the morning send, the best offer under the limit goes out instead.")
                    .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            }
            Panel(title: "Proving the gain", index: "E") {
                Text("A random share of people keep getting today’s offer. Comparing them with everyone else shows exactly what Ignitris added.")
                    .textStyle(.body).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                Segments(options: GymSetup.controlChoices.map { ($0, "\($0)%") }, selection: s.control)
                    .padding(.top, 14)
                    .accessibilityLabel("Share kept on today’s offers")
                Text("A bigger share proves the result sooner. A smaller one gives Ignitris’s offers to more people. Ignitris is paid 20% of the extra money it proves, and nothing if there is none.")
                    .textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            }
            Panel(title: "Two rules", index: "F") {
                Text(v.textsConsent && v.easyCancel ? "Confirmed" : "Needed").eyebrow(v.textsConsent && v.easyCancel ? Theme.positive : Theme.caution)
            } content: {
                Text("Gyms are often sued over marketing texts and memberships that are hard to cancel. Tick both to confirm how your gym works.")
                    .textStyle(.body).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 12) {
                    Tick(isOn: s.textsConsent, label: "Texts go only to people who agreed to get texts from us.")
                    Tick(isOn: s.easyCancel, label: "An offer never makes it harder to cancel. Members can always cancel the usual way.")
                }
                .padding(.top, 14)
            }
        }
    }
}

struct ProgramSetupCard: View {
    @Binding var program: ProgramSetup
    let setup: GymSetup
    let index: String

    var body: some View {
        let info = GymSetup.info(program.id)
        let offers = setup.offers(program.id)
        let today = setup.todayOffer(program).id
        Panel(title: info.name, index: index) {
            HStack(spacing: 8) {
                Text(program.on ? "On" : "Off").eyebrow(program.on ? Theme.positive : Theme.faint)
                Toggle("Use Ignitris for \(info.name.lowercased())", isOn: $program.on)
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
        } content: {
            Text(info.who).textStyle(.heading).foregroundStyle(program.on ? Theme.text : Theme.muted)
            if program.on {
                Text("Decides: \(info.decides)").textStyle(.label).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 16)
                VStack(alignment: .leading, spacing: 20) {
                    Question(title: "What do most people get today?", help: "The comparison group keeps getting this.") {
                        Picker("What most people get today", selection: Binding(get: { today }, set: { id in program.today = id; program.off.removeAll { $0 == id } })) {
                            ForEach(offers) { o in Text(o.cost > 0 ? "\(o.label) (\(Format.price(o.cost)))" : o.label).tag(o.id) }
                        }
                        .labelsHidden().fixedSize().frame(minWidth: 260, alignment: .leading)
                    }
                    Question(title: "Offers Ignitris may choose from", help: "No offer and today’s offer are always allowed.") {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(offers.enumerated()), id: \.element.id) { i, o in
                                let locked = o.id == "none" || o.id == today
                                let on = locked || !program.off.contains(o.id)
                                if i > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                                HStack {
                                    Tick(isOn: Binding(get: { on },
                                                       set: { new in
                                                           guard !locked else { return }
                                                           if new { program.off.removeAll { $0 == o.id } }
                                                           else if !program.off.contains(o.id) { program.off.append(o.id) }
                                                       }), label: o.label)
                                        .opacity(locked ? 0.55 : 1)
                                        .disabled(locked)
                                    Spacer()
                                    if locked { Text("Always allowed").eyebrow(Theme.faint) }
                                    Text(o.cost > 0 ? Format.price(o.cost) : "Free").textStyle(.data)
                                        .foregroundStyle(o.cost > 0 ? Theme.text : Theme.muted).frame(width: 70, alignment: .trailing)
                                }
                                .padding(.vertical, 8)
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 4)
                        .background(Theme.well.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.line))
                        .frame(maxWidth: 520)
                    }
                    HStack(alignment: .top, spacing: 36) {
                        Question(title: "Monthly limit on offers", help: "The most to give away each month. Leave empty for no limit.") {
                            AmountField(value: $program.budget, prompt: "No limit", width: 110)
                        }
                        .frame(maxWidth: 260, alignment: .leading)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(info.valueLabel).eyebrow(Theme.faint)
                            Text(Format.usd(setup.value(program.id))).textStyle(.bigMetric).foregroundStyle(Theme.accent)
                                .shadow(color: Theme.ember.opacity(0.35), radius: 10)
                            Text(setup.valueNote(program.id)).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: 300, alignment: .leading)
                    }
                    if program.id == "saves" {
                        Note(text: "Ignitris suggests one offer when a member asks to cancel. If they still want to go, they can, straight away.", icon: "hand.raised")
                    }
                }
            }
        }
    }
}

// MARK: Step 4

struct ReviewStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let v = model.setup ?? GymSetup()
        VStack(alignment: .leading, spacing: 16) {
            if let step = v.firstUnfinished {
                Card(padding: 18) {
                    Finding(kind: .problem, text: "\(step.title) isn’t finished: \(v.problems(step).joined(separator: " "))")
                    Button("Go to \(step.title)") { model.setupGo(step) }.padding(.top, 10)
                }
            }
            ReviewCard(title: "Your gym", index: "01", step: .gym) {
                Fact(label: "Business", value: v.business)
                Fact(label: "You", value: "\(v.ownerName), \(v.role == "owner" ? "owner" : "manager")")
                Fact(label: v.locations.count == 1 ? "Location" : "Locations", value: v.locations.joined(separator: ", "))
                Fact(label: "Members", value: "About \(Format.int(Double(v.members ?? 0)))")
                Fact(label: "Monthly dues", value: Format.price(v.dues ?? 0))
                Fact(label: "Joining fee", value: Format.price(v.joiningFee ?? 0))
                Fact(label: "A new member is worth", value: "About \(Format.usd(v.newMemberValue))")
            }
            ReviewCard(title: "Your members", index: "02", step: .members) {
                Fact(label: "Member records", value: v.system == nil ? "Not chosen" : v.systemName)
                if v.system == .mindbody { Fact(label: "Mindbody Site ID", value: v.siteNumber.isEmpty ? "Not added" : v.siteNumber) }
                if let p = model.setupPreview, v.importFile != nil {
                    Fact(label: "Member list", value: "\(Format.plural(p.members.count, "member", "members")) from \(p.file)")
                } else {
                    Fact(label: "Member list", value: "Not added. You can add it after you start.")
                }
            }
            ReviewCard(title: "Offers and limits", index: "03", step: .offers) {
                ForEach(v.programs) { p in
                    let info = GymSetup.info(p.id)
                    if p.on {
                        Fact(label: info.name, value: "Today: \(v.todayOffer(p).label.lowercased()). May choose: \(v.allowedOffers(p).map { $0.label.lowercased() }.joined(separator: ", ")). \(p.budget.map { "Up to \(Format.usd($0)) a month." } ?? "No monthly limit.")")
                    } else {
                        Fact(label: info.name, value: "Off")
                    }
                }
                Fact(label: "Bigger offers", value: "Over \(Format.usd(v.approvalOver ?? 0)) need \(v.approver.isEmpty ? "someone" : v.approver)’s yes")
                Fact(label: "Kept on today’s offers", value: "\(v.control)% of people, chosen at random")
                Fact(label: "Rules", value: v.textsConsent && v.easyCancel ? "Both confirmed" : "Not both confirmed yet")
            }
            Panel(title: "When you start", index: "04") {
                VStack(alignment: .leading, spacing: 12) {
                    NumberedLine(n: 1, text: "Ignitris saves this setup in your audit trail, sealed so it can’t be changed without it showing.")
                    NumberedLine(n: 2, text: v.importFile == nil
                                 ? "You add your member list, and see your members and who has gone quiet."
                                 : "You see your members by location, and who has gone quiet.")
                    NumberedLine(n: 3, text: "When your data reaches Ignitris every morning, it starts choosing offers within these limits, with \(v.control)% kept on today’s offers to prove the gain.")
                    NumberedLine(n: 4, text: "Ignitris is paid 20% of the extra money it proves, and nothing if there is none.")
                }
            }
        }
    }
}

struct ReviewCard<Content: View>: View {
    @Environment(AppModel.self) private var model
    let title: String
    let index: String
    let step: SetupStep
    @ViewBuilder var content: Content

    var body: some View {
        Panel(title: title, index: index, padding: 18) {
            Button("Change") { model.setupGo(step) }.buttonStyle(.quietAction)
        } content: {
            VStack(spacing: 0) { content }
        }
    }
}

struct NumberedLine: View {
    let n: Int
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(String(format: "%02d", n)).eyebrow(Theme.accent).frame(width: 20, alignment: .leading)
            Text(text).textStyle(.body).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
