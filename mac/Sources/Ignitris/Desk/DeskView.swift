import SwiftUI
import IgnitrisCore

/// A gym: its pages and the location they show down the left side, and the page that is open.
struct DeskView: View {
    @Environment(AppModel.self) private var model
    let desk: GymDesk
    @State private var over = false

    var body: some View {
        ZStack {
            Paper.ground.ignoresSafeArea()
            if model.intake.step != .start {
                StartFlow().transition(.opacity)
            } else {
                HStack(spacing: 0) {
                    SideBar(desk: desk)
                    Rectangle().fill(Paper.line).frame(width: 1).ignoresSafeArea()
                    VStack(spacing: 0) {
                        if desk.unkept != nil { UnkeptStrip(desk: desk) }
                        Group {
                            switch desk.page {
                            case .home: HomePage(desk: desk)
                            case .write: WritePage(desk: desk)
                            case .members: MembersPage(desk: desk)
                            case .playbooks: PlaybooksPage(desk: desk)
                            case .places: PlacesPage(desk: desk)
                            case .back: ResultsPage(desk: desk)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .background(Paper.sheet.ignoresSafeArea())
                    .overlay(alignment: .bottom) {
                        // Today's outreach says both beside its buttons.
                        if desk.page != .write {
                            VStack(spacing: 10) {
                                if let n = desk.note { NoteStrip(note: n) { desk.takeBack() }.uiTarget("desk:note").shadow(color: Paper.ink.opacity(0.14), radius: 12, y: 5).transition(.opacity) }
                                if let stuck = desk.stuck { StuckStrip(desk: desk, stuck: stuck).frame(maxWidth: 720).shadow(color: Paper.ink.opacity(0.14), radius: 12, y: 5) }
                            }
                            // Above the buttons at the foot of a playbook, never over them.
                            .padding(20).padding(.bottom, desk.page == .playbooks ? 84 : 0).animation(.easeOut(duration: 0.15), value: desk.note)
                        }
                    }
                }
                .overlay { if over { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Paper.blue, lineWidth: 4).padding(4).allowsHitTesting(false) } }
                .takesLists(desk.practice ? .constant(false) : $over)
                .disabled(desk.ask != nil)
            }
            if let ask = desk.ask { AskOver(desk: desk, ask: ask).transition(.opacity) }
        }
        // The side bar takes the title bar's place: the window's own three buttons sit above the gym's name.
        .ignoresSafeArea(.container, edges: .top)
        .animation(.easeOut(duration: 0.16), value: desk.ask)
        .animation(.easeOut(duration: 0.25), value: model.intake.step == .start)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in desk.newDay() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in desk.newDay() }
    }
}

/// Today's list couldn't be stored. Said on every page until it is: opening the app again could show other people.
private struct UnkeptStrip: View {
    let desk: GymDesk
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Today’s list couldn’t be saved").paper(14.5, .medium, Paper.caution)
                Text("Nothing is sent until it is. If you close Ignitris now, today’s list may have other people on it. \(desk.unkept ?? "")").paper(13.5, .regular, Paper.ink, leading: 2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("Try again") { if desk.keepList() { desk.say("Today’s list is saved") } }.buttonStyle(PaperButton(kind: .alt, small: true)).fixedSize().uiTarget("desk:keep list")
        }
        .padding(.horizontal, 28).padding(.top, 14).padding(.bottom, 10).background(Paper.cautionFill)
    }
}

// MARK: The side bar

private struct SideBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let desk: GymDesk

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                EyesMark(size: 28, glow: 0, spot: .topBar)
                VStack(alignment: .leading, spacing: 0) {
                    Text(desk.settings.gym).paper(15, .medium, leading: 1).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    if desk.practice { Text("Made-up members").paper(12.5, .regular, Paper.muted).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.bottom, 14)
            if desk.pool.clubs.count > 1 {
                PaperPicker(name: "Location", options: [("", "All locations")] + desk.pool.clubs.map { ($0, $0) }, choice: Binding(get: { desk.place }, set: { desk.show(at: $0) }), small: true)
                    .uiTarget("desk:location").padding(.bottom, 12)
            }
            VStack(spacing: 2) {
                ForEach(GymDesk.Page.allCases) { p in
                    Item(icon: p.icon, title: p.title, badge: badge(p), on: desk.page == p) { desk.go(p) }.uiTarget("desk:tab \(p.rawValue)")
                }
            }
            Spacer(minLength: 16)
            ListAge(desk: desk).padding(.horizontal, 8).padding(.bottom, 10)
            VStack(spacing: 2) {
                Item(icon: "search", title: "Find locations", small: true) { model.openFinder() }
                    .disabled(!model.canOpenFinder).help(desk.sendingCount > 0 ? "Ready once your email has gone" : "Look up any gym’s locations").uiTarget("desk:find")
                Item(icon: "settings", title: "Gym settings", small: true) { desk.ask = .details }.uiTarget("desk:details")
                if desk.practice { Item(icon: "left", title: "Exit demo", small: true) { model.leavePractice() }.uiTarget("desk:leave") }
            }
        }
        // Under the window's own three buttons.
        .padding(.top, 46).padding(.horizontal, 12).padding(.bottom, 14)
        .frame(width: 216 * min(1.2, max(1, scale)))
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Paper.ground)
    }

    private func badge(_ p: GymDesk.Page) -> String? {
        switch p {
        case .write: let n = desk.open.count; return n > 0 ? "\(n)" : nil
        case .playbooks: return PlaybookKind.allCases.contains { desk.waitingForOK($0) != (0, 0) } ? "•" : nil
        default: return nil
        }
    }

    private struct Item: View {
        let icon: String, title: String
        var badge: String? = nil, on = false, small = false
        let go: () -> Void
        @Environment(\.textScale) private var scale
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        @FocusState private var focused: Bool
        var body: some View {
            Button(action: go) {
                HStack(spacing: 9) {
                    IgIcon(name: icon, size: 18, on: on).foregroundStyle(on ? Paper.blue : Paper.muted)
                    Text(title).font(.ig((small ? 13.5 : 14.5) * scale, on ? .medium : .regular)).foregroundStyle(on ? Paper.ink : Paper.second).lineLimit(1).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    if let badge { Text(badge).font(.ig(13 * scale, .medium)).monospacedDigit().foregroundStyle(on ? Paper.blue : Paper.muted) }
                }
                .padding(.horizontal, 9).frame(minHeight: small ? 30 : 34)
                .background(on ? Paper.sheet : hover ? Paper.quietHover.opacity(0.7) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain).focused($focused).ring(focused, radius: 8).onHover { hover = $0 }.opacity(enabled ? 1 : 0.45)
            .accessibilityLabel(badge.map { "\(title), \($0 == "•" ? "needs your approval" : $0)" } ?? title)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

/// How old the member list is, and the way to a newer one.
private struct ListAge: View {
    @Environment(AppModel.self) private var model
    let desk: GymDesk
    var body: some View {
        let age = desk.listAge, old = age > 9
        VStack(alignment: .leading, spacing: 1) {
            Text(age <= 0 ? "Member list from today" : old ? "Member list is \(age) days old" : "Member list from \(DailyWords.short(desk.read.day))")
                .paper(12.5, old ? .medium : .regular, old ? Paper.caution : Paper.muted, leading: 1).fixedSize(horizontal: false, vertical: true)
            if !desk.practice { Button("Add a new list") { model.chooseLists() }.buttonStyle(PaperLink(size: 13)).padding(.vertical, -8).uiTarget("desk:new list") }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("Ignitris only knows what your newest member list says. Add one every week.")
    }
}

// MARK: What every page is made of

/// A page that scrolls: its name and what it shows, a place for its own buttons, and the rest under them.
struct DeskPage<T: View, C: View>: View {
    let title: String
    var under = ""
    @ViewBuilder var tools: T
    @ViewBuilder var content: C
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                PageHead(title: title, under: under) { tools }
                content
            }
            .padding(.horizontal, 32).padding(.top, 28).padding(.bottom, 72)
            .frame(maxWidth: 1240, alignment: .leading).frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

struct PageHead<T: View>: View {
    let title: String
    var under = ""
    @ViewBuilder var tools: T
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).paper(25).lineLimit(1).accessibilityAddTraits(.isHeader)
                if !under.isEmpty { Text(under).paper(14, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            tools
        }
    }
}

/// Part of a page, under a line and a short heading.
struct Section_<T: View, C: View>: View {
    let title: String
    var under = ""
    @ViewBuilder var tools: T
    @ViewBuilder var content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).paper(16, .medium).accessibilityAddTraits(.isHeader)
                if !under.isEmpty { Text(under).paper(13.5, .regular, Paper.muted).lineLimit(1) }
                Spacer(minLength: 0)
                tools
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
extension Section_ where T == EmptyView {
    init(title: String, under: String = "", @ViewBuilder content: () -> C) { self.init(title: title, under: under, tools: { EmptyView() }, content: content) }
}

/// One number that opens the people it counts.
struct CountFigure: View {
    let value: Int
    let label: String
    var under = ""
    let open: () -> Void
    @State private var hover = false
    @FocusState private var focused: Bool
    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Format.int(Double(value))).paper(28, .regular, value == 0 ? Paper.muted : hover ? Paper.blue : Paper.ink)
                Text(label).paper(14, .medium, Paper.second).lineLimit(1).minimumScaleFactor(0.85)
                if !under.isEmpty { Text(under).paper(13, .regular, Paper.muted).lineLimit(1).minimumScaleFactor(0.85) }
            }
            .padding(.vertical, 10).padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hover && value > 0 ? Paper.rowHover : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focused($focused).ring(focused, radius: 8).disabled(value == 0).onHover { hover = $0 }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(value) \(label). \(under)").accessibilityHint("Shows these people")
        .accessibilityAddTraits(.isButton)
    }
}

/// Two parts of a page: beside each other where both have room, the second no wider than it needs, or one under the other.
struct SideBySide: Layout {
    /// The least the first needs, and what the second gets.
    var first: CGFloat = 440
    var second: CGFloat = 300
    var gap: CGFloat = 36
    /// The two share the room there is, instead of the second keeping its width.
    var even = false
    private func widths(_ all: CGFloat, _ n: Int) -> [CGFloat]? {
        guard n == 2, all >= first + second + gap else { return nil }
        return even ? [(all - gap) / 2, (all - gap) / 2] : [all - gap - second, second]
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let all = proposal.width.map { $0.isFinite ? $0 : 1000 } ?? 1000
        if let w = widths(all, subviews.count) { return CGSize(width: all, height: zip(subviews, w).map { $0.sizeThatFits(.init(width: $1, height: nil)).height }.max() ?? 0) }
        return CGSize(width: all, height: subviews.map { $0.sizeThatFits(.init(width: all, height: nil)).height }.reduce(0, +) + CGFloat(max(0, subviews.count - 1)) * 26)
    }
    func placeSubviews(in r: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if let w = widths(r.width, subviews.count) {
            subviews[0].place(at: r.origin, proposal: .init(width: w[0], height: nil))
            subviews[1].place(at: CGPoint(x: r.minX + w[0] + gap, y: r.minY), proposal: .init(width: w[1], height: nil))
            return
        }
        var y = r.minY
        for v in subviews { v.place(at: CGPoint(x: r.minX, y: y), proposal: .init(width: r.width, height: nil)); y += v.sizeThatFits(.init(width: r.width, height: nil)).height + 26 }
    }
}

/// Figures side by side, with a hairline between them.
struct Figures<C: View>: View {
    @ViewBuilder var content: C
    var body: some View {
        HStack(alignment: .top, spacing: 8) { content }
            .padding(.vertical, 6).padding(.horizontal, -12)
            .overlay(alignment: .top) { Rectangle().fill(Paper.line).frame(height: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(Paper.line).frame(height: 1) }
    }
}

/// A number in a table that opens the people it counts. Plain text when there is nobody.
struct CountLink: View {
    let value: Int
    var text: String? = nil
    var strong = false
    let open: () -> Void
    @State private var hover = false
    var body: some View {
        let t = text ?? Format.int(Double(value))
        if value > 0 {
            Button(action: open) {
                Text(t).paper(14.5, strong ? .medium : .regular, hover ? Paper.blue : Paper.ink).underline(hover).lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .trailing).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }.help("Show these people")
        } else { Text(t).paper(14.5, .regular, Paper.muted).lineLimit(1).frame(maxWidth: .infinity, minHeight: 30, alignment: .trailing) }
    }
}

/// The headings of a table's columns.
struct ColumnHead: View {
    let text: String
    var right = false
    var body: some View { Text(text).paper(12.5, .regular, Paper.muted).lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth: .infinity, alignment: right ? .trailing : .leading) }
}

/// One of a few things to show, side by side.
struct ChipRow<T: Hashable>: View {
    let options: [(T, String)]
    let choice: T?
    var target: String? = nil
    let pick: (T) -> Void
    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(options.enumerated()), id: \.offset) { i, o in
                Chip(text: o.1, on: choice == o.0) { pick(o.0) }.uiTarget("desk:\(target ?? "chip") \(i)")
            }
        }
    }
    struct Chip: View {
        let text: String, on: Bool, go: () -> Void
        @Environment(\.textScale) private var scale
        @State private var hover = false
        @FocusState private var focused: Bool
        var body: some View {
            Button(action: go) {
                Text(text).font(.ig(13.5 * scale, on ? .medium : .regular)).monospacedDigit().foregroundStyle(on ? Paper.blue : Paper.second).lineLimit(1).fixedSize()
                    .padding(.horizontal, 11).frame(minHeight: 30)
                    .background(on ? Paper.chosen : hover ? Paper.quiet : Paper.rowHover, in: Capsule()).contentShape(Capsule())
            }
            .buttonStyle(.plain).focused($focused).ring(focused, radius: 14).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

struct Hair: View { var body: some View { Rectangle().fill(Paper.line).frame(height: 1).accessibilityHidden(true) } }
