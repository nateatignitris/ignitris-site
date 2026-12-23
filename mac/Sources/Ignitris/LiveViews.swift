import SwiftUI
import AppKit
import UniformTypeIdentifiers
import IgnitrisCore
import IgnitrisStore

extension UTType {
    /// What a member list can come as: CSV or other text, or a spreadsheet such as an Excel workbook.
    static let memberFiles: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText, .text, .spreadsheet]
        + ["xlsx", "xls"].compactMap { UTType(filenameExtension: $0) }
}

// A gym's own screens: what's done and what's next, its win-backs (see WinbackViews.swift), its members, and its
// setup. Until its data reaches Ignitris every morning it works from member lists the gym imports.
//
// Each screen has one picture drawn from the gym's own answers and members: the next steps as a stack of slabs,
// the path a member list takes into Ignitris, the locations as slabs as tall as their members, the offers as
// steps. One thing on each screen is lit: the next step, or Ignitris itself.

struct LiveMainView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        @Bindable var model = model
        ConsoleShell(workspace: ws.meta.workspace,
                     items: LiveScreen.allCases.map { NavItem(id: $0.rawValue, title: $0.title, icon: $0.icon) },
                     selected: model.liveScreen.rawValue,
                     select: { if let s = LiveScreen(rawValue: $0) { model.liveScreen = s } }) {
            LiveFooter(ws: ws)
        } detail: {
            switch model.liveScreen {
            case .start: LiveStartView(ws: ws)
            case .overview: OverviewView(ws: ws)
            case .report: ReportView(ws: ws)
            case .winbacks: LiveWinbacksView(ws: ws)
            case .drifting: LiveWinbacksView(ws: ws, job: .drifting).id("drifting")
            case .members: LiveMembersView(ws: ws)
            case .setup: LiveSetupView(ws: ws)
            }
        }
        .fileImporter(isPresented: $model.choosingNewerFile, allowedContentTypes: UTType.memberFiles, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.chooseMemberFiles(urls, forSetup: false) }
        }
        .sheet(isPresented: Binding(get: { model.reimportTable != nil }, set: { if !$0 { model.cancelReimport() } })) {
            ReimportSheet(ws: ws)
        }
    }
}

/// In the top bar on every screen: how far along the gym is, and that its daily data does not arrive on its own
/// yet. Click it to open Getting started. As the window narrows the words go first, then the data note.
struct LiveFooter: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    @State private var hover = false

    var body: some View {
        let steps = LaunchStep.all(ws, model)
        let done = steps.filter { $0.state == .done }.count
        let next = steps.first { $0.state == .next }
        Button { model.liveScreen = .start } label: {
            ViewThatFits(in: .horizontal) {
                row(steps, done: done, data: true, words: true)
                row(steps, done: done, data: true, words: false)
                row(steps, done: done, data: false, words: false)
            }
            .padding(.horizontal, 12).frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(hover ? Ov.control : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Open Getting started")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Getting started: \(done) of \(steps.count) done." + (next.map { " Next: \($0.title.lowerFirst)." } ?? "")
                            + " Daily data not connected.")
        .accessibilityAddTraits(.isButton)
    }

    private func row(_ steps: [LaunchStep], done: Int, data: Bool, words: Bool) -> some View {
        HStack(spacing: 10) {
            if data {
                HStack(spacing: 7) {
                    StatusDot(color: Theme.caution, size: 6, hollow: true)
                    Text("Daily data not connected").ov(13).foregroundStyle(Ov.text2).lineLimit(1).fixedSize()
                }
                Rectangle().fill(Ov.hair).frame(width: 1, height: 18).padding(.horizontal, 4)
            }
            if words { Text("Next steps").ov(13).foregroundStyle(Ov.text2).fixedSize() }
            HStack(spacing: 3) {
                ForEach(steps) { step in
                    Capsule()
                        .fill(step.state == .done ? Ov.text.opacity(0.85) : Color.fg.opacity(0.1))
                        .overlay(Capsule().strokeBorder(step.state == .next ? Ov.text.opacity(0.85) : .clear, lineWidth: 1))
                        .frame(width: 14 * min(scale, 1.3), height: 5)
                }
            }
            Text("\(done) of \(steps.count)").ov(13).foregroundStyle(Ov.text).monospacedDigit().fixedSize()
        }
    }
}

// MARK: Getting started

private enum LaunchState { case done, next, later }

/// One step of getting started: where it stands, its symbol on the stack, what it is, and what to do about it.
private struct LaunchStep: Identifiable {
    struct Action {
        let title: String
        var primary = false
        let run: @MainActor () -> Void
    }
    let id: Int
    let state: LaunchState
    let glyph: String
    let title: String
    let detail: String
    var action: Action? = nil

    /// The four steps for this gym, as they stand now. The first one not done is the next.
    @MainActor static func all(_ ws: Workspace, _ model: AppModel) -> [LaunchStep] {
        let m = ws.meta
        let system = m.system ?? "your system"
        let control = Int(((ws.snapshot.programs.first?.controlShare ?? 0.2) * 100).rounded())
        var out = [
            LaunchStep(id: 1, state: .done, glyph: "building.2.fill", title: "Your gym is set up",
                       detail: "\(Format.plural(m.clubs.count, model.vertical.site, model.vertical.sites)). Offers over \(Format.usd(m.approvalOver)) need \(m.approver ?? m.director)’s yes. \(control)% of people stay on your usual offer, so every gain is proven.",
                       action: .init(title: "See Setup") { model.liveScreen = .setup }),
        ]
        if let r = model.members {
            out.append(LaunchStep(id: 2, state: .done, glyph: "person.2.fill", title: "Your members are in",
                                  detail: "\(r.countWords.upperFirst) from \(r.file), brought in \(model.membersStoredAt.map { Format.when($0, now: .now) } ?? "today").",
                                  action: .init(title: "Import a Newer List…") { model.choosingNewerFile = true }))
        } else {
            out.append(LaunchStep(id: 2, state: .next, glyph: "person.2.fill", title: "Bring in your member list",
                                  detail: "\((MemberSystem.named(m.system) ?? .other).exportStep(named: system)) \((MemberSystem.named(m.system)?.files ?? 1) > 1 ? "Then choose them here, or drop them" : "Then choose it here, or drop it") on the Ignitris icon in the Dock. You’ll see your members by \(model.vertical.site), and who has gone quiet.",
                                  action: .init(title: "Choose File…", primary: true) { model.choosingNewerFile = true }))
        }
        // Once the list is in, the first list is what comes next: it needs nothing but the list. Come-back lists,
        // unless the gym has switched on drifting members alone.
        let drifting = model.program(.drifting) != nil && model.program(.winback) == nil
        let job: ListJob = drifting ? .drifting : .winback
        let open = Action(title: drifting ? "Open Drifting members" : "Open Win-backs") { model.liveScreen = drifting ? .drifting : .winbacks }
        // The first list handed over, of either job.
        let firstOut = ListJob.allCases.compactMap { j -> (ListJob, WinbackRound, WinbackSent)? in
            let b = model.book(j)
            guard let r = b.rounds.first(where: { b.sent[$0.round] != nil }), let sent = b.sent[r.round] else { return nil }
            return (j, r, sent)
        }.min { $0.2.sentAt < $1.2.sentAt }
        let out1 = firstOut?.1
        if let (j, r, sent) = firstOut {
            let book = model.book(j)
            let n = r.entries.count
            let verb = j == .drifting ? "stayed" : "came back"
            let result = book.stage(r) == .settled
                ? "\(book.back(r).count) of them \(verb)."
                : "Import a newer member list on or after \(WinbackWords.day(book.settlesOn(r) ?? "")) to see who \(verb)."
            out.append(LaunchStep(id: 3, state: .done, glyph: "gift.fill", title: "Your first list is out",
                                  detail: "List \(r.round) went to your front desk on \(WinbackWords.day(sent.sentDay)), with an offer for each of \(j == .drifting ? Format.plural(n, "member", "members") : Format.plural(n, "former member", "former members")). \(result)",
                                  action: Action(title: j == .drifting ? "Open Drifting members" : "Open Win-backs") { model.liveScreen = j == .drifting ? .drifting : .winbacks }))
        } else if job == .drifting, model.members != nil {
            let can = model.pool(.drifting)?.candidates.count ?? 0
            out.append(LaunchStep(id: 3, state: .next, glyph: "gift.fill", title: "Reach members who have stopped coming in",
                                  detail: (can > 0 ? "\(Format.plural(can, "member has", "members have")) stopped coming in."
                                                   : "Nobody in your list has stopped coming in yet.")
                                    + " Ignitris chooses what to offer each one, within your limits, and keeps \(control)% on your usual offer so every gain is proven. You hand the list to your front desk.",
                                  action: open))
        } else if model.members == nil {
            out.append(LaunchStep(id: 3, state: .later, glyph: "gift.fill", title: "Ask former members back",
                                  detail: "Once your member list is in, Ignitris picks the people who left between 30 days and a year ago and chooses an offer for each one, within your limits. It keeps \(control)% on your usual offer so every gain is proven."))
        } else {
            let can = model.winbackPool?.candidates.count ?? 0
            out.append(LaunchStep(id: 3, state: .next, glyph: "gift.fill", title: "Ask former members back",
                                  detail: (can > 0 ? "\(Format.plural(can, "former member", "former members")) in your list can be asked back."
                                                   : "Your list has no former members who can be asked back yet.")
                                    + " Ignitris chooses an offer for each one, within your limits, and keeps \(control)% on your usual offer so every gain is proven. You hand the list to your front desk.",
                                  action: open))
        }
        // A direct connection isn't built: Mindbody's terms don't allow keeping member history, and other systems
        // are unchecked. So this says what it would bring, and what to do meanwhile, without promising a date.
        let also = audience(ws)
        out.append(LaunchStep(id: 4, state: out1 == nil ? .later : .next, glyph: "link", title: "Connect \(system) directly",
                              detail: "Not ready yet. A direct connection would bring new data every morning, with no files to import"
                                + (also.isEmpty ? "." : ", and let offers for \(also) start.")
                                + " Until then, import a newer member list from \(system) each month."))
        return out
    }

    /// Who the gym's programs that wait for daily data make offers to, as the end of a sentence.
    private static func audience(_ ws: Workspace) -> String {
        let names = ws.snapshot.programs.compactMap { p -> String? in
            switch p.id {
            case "intro": "new people"
            case "saves": "members who ask to cancel"
            case "winback", "drifting": nil
            default: p.people
            }
        }
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        default: return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        }
    }
}

struct LiveStartView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    /// The step opened on the track. Nil: the next one to do.
    @State private var picked: Int? = nil

    var body: some View {
        let m = ws.meta
        let setup = ws.snapshot.setup
        let first = (setup?.ownerName ?? m.director).split(separator: " ").first.map(String.init) ?? ""
        let steps = LaunchStep.all(ws, model)
        let next = steps.firstIndex { $0.state == .next } ?? max(0, steps.count - 1)
        let shown = min(picked ?? next, steps.count - 1)
        GeometryReader { geo in
            let width = max(560, min(geo.size.width, PageSize.widest) - 56)
            let narrow = width < 860 * min(scale, 1.25)
            // One fixed height, enough for the longest step's words: the card is a card, not a hall. (Stretched to
            // fill the window it held three lines of words in 450 points of nothing.)
            let band = (336 * min(scale, 1.25)).rounded()
            Page {
                PageHeader(title: first.isEmpty ? "You’re set up" : "You’re set up, \(first)",
                           lede: "\(m.workspace) is ready for its data. Here is what’s done, and what comes next.",
                           eyebrow: "Getting started")
                HStack(alignment: .top, spacing: 16) {
                    LaunchCard(steps: steps, shown: shown, next: next) { picked = $0 == next ? nil : $0 } openSample: { model.openSample() }
                    if !narrow {
                        // One column of the four the rules under it stand in, so its left edge is the last rule's.
                        LaunchStack(steps: steps, shown: shown, head: 34, foot: 34)
                            .padding(.horizontal, 8)
                            .frame(width: ((width - 48) / 4).rounded())
                            .frame(maxHeight: .infinity)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: StepLook.radius, style: .continuous).strokeBorder(Theme.edge, lineWidth: 1))
                    }
                }
                .frame(minHeight: band)
                .fixedSize(horizontal: false, vertical: true)
                if let r = model.members {
                    MemberSummary(ws: ws, read: r, width: width)
                } else {
                    LiveRuleTiles(ws: ws, columns: narrow ? 2 : 4, joined: true)
                }
            }
        }
    }
}

/// The steps in the stepper card: the track, the open step written out, and what to do about it.
private struct LaunchCard: View {
    let steps: [LaunchStep]
    let shown: Int
    /// The first step not done.
    let next: Int
    let open: (Int) -> Void
    let openSample: () -> Void
    @Environment(\.textScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var last = 0

    var body: some View {
        let step = steps[shown]
        let forward = shown >= last
        let state = step.state == .done ? "Done" : step.state == .next ? "Next" : "Later"
        StepCard {
            VStack(alignment: .leading, spacing: 0) {
                StepTrack(names: steps.map(short), current: shown, reached: steps.count - 1,
                          done: Set(steps.indices.filter { steps[$0].state == .done }), go: open)
                // The open step starts at one height under the track, as a question does in gym setup, whichever step
                // it is and however long its words.
                ZStack(alignment: .topLeading) {
                    StepHeading(count: "Step \(shown + 1) of \(steps.count) · \(state)", title: step.title, sub: step.detail.keepAmountsTogether, size: 24)
                        .padding(.horizontal, 16).padding(.top, 28).padding(.bottom, 12)
                        .id(shown)
                        .transition(reduceMotion ? .opacity : .asymmetric(
                            insertion: .offset(x: forward ? 30 : -30).combined(with: .opacity),
                            removal: .opacity.animation(.easeOut(duration: 0.1))))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
                HStack(spacing: 12) {
                    Button(action: openSample) {
                        HStack(spacing: 7) { Glyph("testtube.2", size: 12 * scale); Text("Open the Sample Gym") }
                    }
                    .buttonStyle(StepQuietStyle(leads: true))
                    .help("See Ignitris with a year of results")
                    .fixedSize()
                    Spacer(minLength: 0)
                    if shown != next {
                        Button("Next Step") { open(next) }.buttonStyle(StepQuietStyle()).fixedSize()
                    }
                    action(step)
                }
                // 24 from the card's edge: 16 here and the card's own 8.
                .padding(.horizontal, 16).padding(.bottom, 16)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.16) : StepLook.spring, value: shown)
        .onChange(of: shown) { _, new in last = new }
    }

    /// The step's button: the dark pill for the one to do next, a light one otherwise. A step only the Ignitris
    /// team can take says so instead.
    @ViewBuilder private func action(_ step: LaunchStep) -> some View {
        if let a = step.action {
            if a.primary || step.state == .next {
                StepGoButton(title: a.title, action: a.run)
            } else {
                Button(a.title, action: a.run).buttonStyle(StepBackStyle()).fixedSize()
            }
        } else {
            Text(step.id == 4 && step.state == .next ? "The Ignitris team does this with you" : "Comes after the steps before it")
                .font(.ig(12.5 * scale)).foregroundStyle(StepLook.faint).lineLimit(1)
        }
    }

    /// The step's name on the track.
    private func short(_ step: LaunchStep) -> String {
        switch step.id {
        case 1: "Your gym"
        case 2: "Your members"
        case 3: "First list"
        default: "Connect"
        }
    }
}

/// The picture of the steps beside the card: one slab per step, stacked. Done ones are solid, the one open in the
/// card is lit, and the ones still to come are outlines.
private struct LaunchStack: View {
    let steps: [LaunchStep]
    /// The step open in the card: its slab is lit.
    var shown: Int? = nil
    let head: CGFloat
    let foot: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let n = steps.count
            guard n > 0 else { return }
            let row = (size.height - head - foot) / CGFloat(n)
            let left: CGFloat = 18, lead: CGFloat = 18
            // As big as the strips above and below the rows, and the width, allow.
            // As well, a slab stops short of the mark on the one below it.
            let s = max(40, min((head + row / 2 - 12) / 0.6, (row / 2 + foot - 12) / 0.6, (row - 15) / 0.7,
                                (size.width - left - lead) / (2 * Iso.cx)))
            let thick = s * 0.2
            let x = left + (size.width - left - lead) / 2
            let slabs: [IsoSlab] = steps.enumerated().map { i, step in
                // The middle of the slab's right-hand wall is level with the middle of its row.
                let mid = head + row * (CGFloat(i) + 0.5)
                return IsoSlab(center: CGPoint(x: x, y: mid + thick / 2), side: s, height: thick,
                               look: i == (shown ?? -1) || (shown == nil && step.state == .next) ? .lit : step.state == .done ? .solid : .wire,
                               glyph: .symbol(step.glyph), edge: step.state == .done ? Theme.positive : nil)
            }
            // Furthest first: the lowest slab is drawn first so the ones above overlap it.
            for i in stride(from: n - 1, through: 0, by: -1) {
                Iso.draw(slabs[i], in: &ctx)
                if i > 0 { Iso.connect(IsoSlab(center: slabs[i - 1].center, side: s, height: 0), slabs[i], in: &ctx) }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The gym's own numbers, on colour tiles: what a new member is worth, which offers wait for a yes, how many
/// people stay on today's offer, and what Ignitris is paid. They are the rules every offer will be chosen within.
private struct LiveRuleTiles: View {
    let ws: Workspace
    /// Four in a row, or two rows of two in a narrow window.
    var columns = 4
    /// Under the stepper card on Getting started: the four on tiles with that card's corners, so the page is one
    /// family of shapes.
    var joined = false

    var body: some View {
        let m = ws.meta
        let s = ws.snapshot.setup
        let control = Int(((ws.snapshot.programs.first?.controlShare ?? 0.2) * 100).rounded())
        let months = s?.stayMonths ?? 12
        // Each tile is the same three lines, a caption, a number and a sentence, so the four end level. (Two of
        // them used to carry a small bar as well, of two different heights.) No colour dots: here the four colours
        // stood for nothing, and two of them were not the colours the same limits have in Gym setup.
        let all: [(label: String, value: String, detail: String)] = [
            ("A new member is worth", Format.usd(s?.newMemberValue ?? (m.joiningFee + m.dues * Double(months))),
             m.joiningFee > 0 ? "\(Format.price(m.joiningFee)) joining fee, then \(Format.plural(months, "month", "months")) at \(Format.price(m.dues))."
                              : "\(Format.plural(months, "month", "months")) at \(Format.price(m.dues))."),
            ("Needs a yes", "Over \(Format.usd(m.approvalOver))", "\(m.approver ?? m.director) decides before a bigger offer goes out."),
            ("Kept on your usual offer", "\(control)%", "Of people, chosen at random, so every gain is proven."),
            ("Ignitris’s fee", Format.pct(m.feeShare, 0), "Of the extra money it proves. Nothing is owed until a gain is proven."),
        ]
        let tiles = all.map { t in
            StatTile(label: t.label, value: t.value, detail: t.detail, tone: nil, radius: joined ? StepLook.radius : nil)
        }
        Group {
            if columns >= 4 {
                HStack(spacing: 16) { ForEach(0..<4, id: \.self) { tiles[$0] } }
            } else {
                VStack(spacing: 16) {
                    HStack(spacing: 16) { tiles[0]; tiles[1] }.fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 16) { tiles[2]; tiles[3] }.fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: What the member list shows

/// Everything the screens draw from a member list, counted once: how many, in what state, where, who has gone
/// quiet, who is new, and how long it has been since members last came in.
private struct MemberFacts {
    struct Place: Identifiable {
        let name: String
        /// Members still with the gym whose home it is.
        var members = 0
        var quiet = 0
        var fresh = 0
        /// Whether it is one of the locations named in setup.
        var known = true
        var id: String { name }
        var share: Double { members > 0 ? Double(quiet) / Double(members) : 0 }
    }

    /// No visit in this many days or more is "gone quiet".
    static let quietDays = 14
    /// Joined within this many days is "new".
    static let freshDays = 90
    /// Time since the last visit, in five plain ranges. From the third on, a member has gone quiet.
    static let bandNames = ["Under a week", "1 to 2 weeks", "2 to 4 weeks", "1 to 3 months", "Over 3 months"]
    static let firstQuietBand = 2
    static func band(_ days: Int) -> Int { days < 7 ? 0 : days < 14 ? 1 : days < 28 ? 2 : days < 90 ? 3 : 4 }

    var total = 0
    var active = 0, frozen = 0, left = 0, unsure = 0
    /// Members still with the gym: active or frozen. Someone the file doesn't mark as a member isn't one.
    var members: Int { active + frozen }
    var quiet = 0
    var fresh = 0
    var hasVisits = false
    var hasJoined = false
    var places: [Place] = []
    var bands = [Int](repeating: 0, count: 5)
    /// Members who would count as gone quiet if they stayed away: active, or not sure.
    var watched: Int { active + unsure }

    init() {}

    init(read: MemberRead, clubs: [String], now: Date) {
        let clock = WallClock(dayShift: 0)
        let quietCut = MemberRead.cutoff(now, days: Self.quietDays), freshCut = MemberRead.cutoff(now, days: Self.freshDays)
        hasVisits = read.hasVisits
        hasJoined = read.columns[MemberField.joined.rawValue] != nil
        total = read.members.count
        var by: [String: Place] = [:]
        for m in read.members {
            switch m.status {
            case .active: active += 1
            case .frozen: frozen += 1
            case .ended: left += 1
            case .unknown: unsure += 1
            }
            let gone = MemberRead.isQuiet(m, cutoff: quietCut)
            let member = m.status == .active || m.status == .frozen
            let new = member && (m.joined.map { $0 >= freshCut } ?? false)
            if gone { quiet += 1 }
            if new { fresh += 1 }
            if member {
                let name = m.club.isEmpty ? "No location" : m.club
                var p = by[name] ?? Place(name: name, known: m.club.isEmpty || clubs.contains { $0.caseInsensitiveCompare(name) == .orderedSame })
                p.members += 1
                if gone { p.quiet += 1 }
                if new { p.fresh += 1 }
                by[name] = p
            }
            if m.status == .active, let d = m.lastVisit.flatMap({ clock.parse($0) }) {
                bands[Self.band(max(0, clock.daysBetween(d, now)))] += 1
            }
        }
        places = by.values.sorted { $0.members != $1.members ? $0.members > $1.members : $0.name < $1.name }
    }

    /// "Riverside 117 · Old Mill 67", with the rest counted when there are many. The people who left are said
    /// apart: the number above this line is the members.
    var placesLine: String {
        let shown = places.prefix(3).map { "\($0.name) \(Format.int(Double($0.members)))" }
        let more = places.count - shown.count
        return (shown + (more > 0 ? ["\(more) more"] : [])).joined(separator: " · ") + (left > 0 ? ". \(Format.int(Double(left))) more have left." : "")
    }
}

/// A count on a tile: a charcoal panel, with a small dot of its colour by the caption for the numbers that matter
/// most.
/// Laid out like the shared StatTile, so tiles of both kinds line up in a row; `compact` sets the caption and
/// the number on one line, for a strip that must stay short.
private struct LiveTile<Extra: View>: View {
    let label: String
    let value: String
    var detail: String? = nil
    /// The dot beside the label. Nil: none.
    var tone: Color? = Theme.butter
    var icon: String? = nil
    var compact = false
    /// Chosen: a plain white edge.
    var on = false
    /// The corners of the cards it stands among: 15 on a page of plain cards, the stepper card's 28 on Getting
    /// started. (It had corners of its own, 18 or 20, that matched nothing beside it.)
    var radius: CGFloat = 15
    @ViewBuilder var extra: Extra
    @Environment(\.textScale) private var scale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let ink = Theme.text
        let soft = Theme.muted
        let caption = HStack(alignment: .firstTextBaseline, spacing: 7) {
            if let tone { StatusDot(color: tone, size: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 } }
            Text(label).textStyle(.eyebrow).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        let words = detail.map {
            Text($0.keepAmountsTogether).textStyle(.small).foregroundStyle(soft)
                .fixedSize(horizontal: false, vertical: true)
        }
        let mark = icon.map {
            Glyph($0, size: 11 * min(scale, 1.2)).foregroundStyle(on ? StepLook.doneInk : Theme.muted)
                .frame(width: 26 * min(scale, 1.2), height: 26 * min(scale, 1.2))
                // The rounded square every other small mark in the app sits in (a program's, a system's).
                .background(on ? StepLook.done : Color.fg.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        Group {
            if compact {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        caption
                        words
                        extra
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Numeral(value, style: .tile, tone: ink, rigid: true)
                    mark
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 8) {
                        caption
                        Spacer(minLength: 4)
                        mark
                    }
                    .frame(minHeight: 30 * scale, alignment: .top)
                    Numeral(value, style: .tile, tone: ink, rigid: true).padding(.top, 8)
                    words.padding(.top, 3)
                    extra
                    Spacer(minLength: 0)
                }
                // Beside a stepper card, 24: where that card's own words start (its 8 and their 16).
                .padding(radius > 20 ? 24 : 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: compact ? .leading : .topLeading)
        // Every tile is the same plain card as its neighbours, whether or not it has a colour dot. The chosen one
        // gets a firm edge.
        .panel(radius: radius)
        .overlay(shape.strokeBorder(Theme.text.opacity(on ? 0.9 : 0), lineWidth: 1.5))
        .contentShape(shape)
    }
}

extension LiveTile where Extra == EmptyView {
    init(label: String, value: String, detail: String? = nil, tone: Color? = Theme.butter, icon: String? = nil, compact: Bool = false, on: Bool = false,
         radius: CGFloat = 15) {
        self.init(label: label, value: value, detail: detail, tone: tone, icon: icon, compact: compact, on: on, radius: radius) { EmptyView() }
    }
}

/// A thin bar filled to `share` (0…1), in white or in a status colour.
struct LiveHairBar: View {
    let share: Double
    var tone: Color = Theme.text.opacity(0.8)
    var height: CGFloat = 4
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.fg.opacity(0.1))
                // Nothing at all for none: a stub would read as a few.
                if share > 0 { Capsule().fill(tone).frame(width: max(3, geo.size.width * min(share, 1))) }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The three counts that matter before any offers: who has gone quiet, who is new, and how many members there
/// are. Gone quiet is a button: on the Members page it filters the list, elsewhere it opens that list.
private struct LiveMemberBand: View {
    let facts: MemberFacts
    var quietOn = false
    var compact = true
    let quiet: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { quietTile; freshTile; totalTile }
            VStack(spacing: 12) {
                HStack(spacing: 12) { quietTile; freshTile }.fixedSize(horizontal: false, vertical: true)
                totalTile
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var quietTile: some View {
        if facts.hasVisits {
            LiveQuietTile(count: facts.quiet, of: facts.watched, on: quietOn, compact: compact, action: quiet)
        } else {
            LiveTile(label: "Gone quiet", value: "Not known", detail: "Needs a list with last visits.", tone: nil, compact: compact)
        }
    }

    @ViewBuilder private var freshTile: some View {
        if facts.hasJoined {
            LiveTile(label: "New", value: Format.int(Double(facts.fresh)), detail: "Joined in the last \(MemberFacts.freshDays) days.", tone: Theme.lime,
                     icon: compact ? nil : "sparkles", compact: compact)
                .accessibilityElement(children: .combine)
        } else {
            LiveTile(label: "New", value: "Not known", detail: "Needs a list with join dates.", tone: nil, compact: compact)
                .accessibilityElement(children: .combine)
        }
    }

    private var totalTile: some View {
        LiveTile(label: "In your member list", value: Format.int(Double(facts.members)), detail: facts.placesLine, tone: nil, compact: compact)
            .accessibilityElement(children: .combine)
    }
}

/// Gone quiet. It is a button: it shows only those members, and again shows everyone.
private struct LiveQuietTile: View {
    let count: Int
    /// The members it is counted among: active, or not sure.
    let of: Int
    var on = false
    var compact = false
    var radius: CGFloat = 15
    /// It leads to the Members page (from Getting started) and doesn't filter a list in sight: an arrow, not the
    /// filter mark.
    var leads = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            LiveTile(label: "Gone quiet", value: Format.int(Double(count)),
                     detail: on ? "Shown in the list. Click to show everyone." : "No visit in \(MemberFacts.quietDays) days or more.",
                     tone: Theme.butter, icon: on ? "checkmark" : leads ? "chevron.right" : "line.3.horizontal.decrease", compact: compact, on: on,
                     radius: radius) {
                if !compact { InkBar(share: of > 0 ? Double(count) / Double(of) : 0).padding(.top, 10) }
            }
        }
        .buttonStyle(.plain)
        .help(on ? "Show every member" : leads ? "See the members who have gone quiet" : "Show only members who have gone quiet")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Gone quiet only, \(Format.plural(count, "member", "members"))")
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}

/// On Getting started, once a list is in: the same three counts as the Members page, and the way to the list.
struct MemberSummary: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let read: MemberRead
    /// The width it has to lay itself out in.
    var width: CGFloat = 1000

    @Environment(\.textScale) private var scale

    var body: some View {
        let facts = MemberFacts(read: read, clubs: ws.meta.clubs, now: Date())
        let narrow = width < 860 * min(scale, 1.25)
        // One of the page's four columns, as the drawing above is.
        let column = ((width - 48) / 4).rounded()
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                EyebrowTick()
                Text("Your members").eyebrow(Theme.muted)
                Rectangle().fill(Theme.line).frame(height: 1)
                Text(read.file).textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                    .layoutPriority(1)
            }
            .padding(.top, 6)
            if narrow {
                VStack(spacing: 16) {
                    total(facts)
                    HStack(spacing: 16) { quiet(facts); fresh(facts) }.fixedSize(horizontal: false, vertical: true)
                }
            } else {
                // The list's count across the first two columns, then a column each: the last tile stands under
                // the drawing, and the gap before it under the gap above. (Three equal tiles lined up with nothing,
                // with two loose buttons under them.)
                HStack(spacing: 16) {
                    total(facts)
                    quiet(facts).frame(width: column)
                    fresh(facts).frame(width: column)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// How many are in the list, where, and the way to the list.
    private func total(_ facts: MemberFacts) -> some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text("In your member list").textStyle(.eyebrow).foregroundStyle(Theme.muted)
                    .frame(minHeight: 30 * scale, alignment: .top)
                Numeral(Format.int(Double(facts.members)), style: .tile, tone: Theme.text, rigid: true).padding(.top, 8)
                Text(facts.placesLine.keepAmountsTogether).textStyle(.small).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button("See All Members") { model.membersQuietOnly = false; model.liveScreen = .members }
                .buttonStyle(StepBackStyle()).fixedSize()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel(radius: StepLook.radius)
    }

    @ViewBuilder private func quiet(_ facts: MemberFacts) -> some View {
        if facts.hasVisits {
            LiveQuietTile(count: facts.quiet, of: facts.watched, radius: StepLook.radius, leads: true) {
                model.membersQuietOnly = true; model.liveScreen = .members
            }
        } else {
            LiveTile(label: "Gone quiet", value: "Not known", detail: "Needs a list with last visits.", tone: nil, radius: StepLook.radius)
                .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private func fresh(_ facts: MemberFacts) -> some View {
        if facts.hasJoined {
            LiveTile(label: "New", value: Format.int(Double(facts.fresh)), detail: "Joined in the last \(MemberFacts.freshDays) days.",
                     tone: Theme.lime, icon: "sparkles", radius: StepLook.radius) {
                InkBar(share: facts.members > 0 ? Double(facts.fresh) / Double(facts.members) : 0).padding(.top, 10)
            }
            .accessibilityElement(children: .combine)
        } else {
            LiveTile(label: "New", value: "Not known", detail: "Needs a list with join dates.", tone: nil, radius: StepLook.radius)
                .accessibilityElement(children: .combine)
        }
    }
}

// MARK: Drawings

/// A gym's locations as slabs, each as tall as its number (members, when there is a list), with a name plate on
/// a leader above it. The share of a location that has gone quiet is the top of its slab, edged in yellow. With
/// `hub`, Ignitris stands in front as the one lit slab, joined to every location.
private struct LivePlacesField: View {
    struct Item: Identifiable {
        let name: String
        /// Sets the height. Equal numbers draw equal slabs.
        let value: Double
        /// The share of the slab that is its yellow-edged top, 0…1.
        var quiet: Double = 0
        /// A line under the name on the plate, such as a count.
        var caption: String? = nil
        var id: String { name }
    }
    let items: [Item]
    /// The one whose plate is brighter.
    var strong: String? = nil
    var hub = false
    /// All the same low height: there is nothing to tell the slabs apart by yet.
    var flat = false
    /// Set to say whether every slab carries a name plate, when the caller needs to know. Left alone, plates
    /// show whenever they fit.
    var plates: Bool? = nil
    @Environment(\.textScale) private var scale

    private struct Spot: Identifiable {
        let item: Item
        let index: Int
        let center: CGPoint
        let height: CGFloat
        var id: String { item.name }
    }

    private struct Plan {
        var spots: [Spot] = []
        var side: CGFloat = 0
        var plates = false
        /// How far every second plate is raised, so that neighbours never overlap.
        var lift: CGFloat = 0
        /// The height of a plate, and about how wide each one is.
        var plate: CGFloat = 0
        var widths: [CGFloat] = []
        var hub: CGPoint? = nil
    }

    /// How tall the tallest slab is, in slab sides.
    private static let tall: CGFloat = 1.2

    /// Whether a field this wide has room for a name plate over every slab.
    static func platesFit(count n: Int, width: CGFloat) -> Bool { n <= 5 && (n <= 1 || min(width / (CGFloat(n) + 0.25), 200) >= 58) }

    /// With a plate over each, the slabs stand in one row. Without, they stand in as many rows as makes them
    /// biggest in the room there is, each row behind the last and set half a step across.
    private func layout(_ size: CGSize) -> Plan {
        let n = items.count
        guard n > 0, size.width > 40, size.height > 40 else { return Plan() }
        let named = plates ?? Self.platesFit(count: n, width: size.width)
        let plate: CGFloat = (items.contains { $0.caption != nil } ? 40 : 25) * scale + 2
        // About how wide each plate is, to see whether two side by side would touch.
        let widths = items.map { max(CGFloat($0.name.count) * 9.2, CGFloat($0.caption?.count ?? 0) * 6.8) * scale + 22 }
        let tallest: CGFloat = flat ? 0.3 : Self.tall

        struct Fit { var rows: [[Int]]; var pitch: CGFloat; var side: CGFloat; var lift: CGFloat; var room: CGFloat }
        func fit(_ cols: Int) -> Fit {
            var rows: [[Int]] = []
            var i = 0
            while i < n {
                let take = cols >= n ? n : max(1, rows.count % 2 == 0 ? cols : cols - 1)
                rows.append(Array(i..<min(n, i + take)))
                i += take
            }
            let pitch = min(size.width / (CGFloat(cols) + 0.25), 200)
            let touching = zip(widths, widths.dropFirst()).contains { ($0 + $1) / 2 + 6 > pitch }
            let lift: CGFloat = named && touching ? plate + 5 : 0
            let room: CGFloat = named ? plate + 14 + lift : strong != nil ? plate + 14 : 6
            let deep = 0.62 * CGFloat(rows.count - 1) + (hub ? 0.92 : 0)
            let side = max(14, min(pitch * 0.5, 92, (size.height - room - 10) / (tallest + 1 + deep)))
            return Fit(rows: rows, pitch: pitch, side: side, lift: lift, room: room)
        }
        let fits = named || n <= 2 ? [fit(n)] : (2...min(n, 5)).map(fit)
        let biggest = fits.map(\.side).max() ?? 0
        // The widest arrangement that is nearly as big as the biggest.
        let best = fits.last { $0.side >= biggest * 0.88 } ?? fits[0]

        let side = best.side
        let pitchY = side * 0.62
        let deep = pitchY * CGFloat(best.rows.count - 1) + (hub ? side * 0.92 : 0)
        let used = best.room + side / 2 + side * tallest + deep + side / 2
        let back = (size.height - used) / 2 + best.room + side / 2 + side * tallest
        let top = max(items.map(\.value).max() ?? 1, 1e-9)
        // One location alone stands beside Ignitris, not behind it.
        let alone = hub && n == 1
        var out: [Spot] = []
        for (r, row) in best.rows.enumerated() {
            for (k, i) in row.enumerated() {
                let x = size.width / 2 + (CGFloat(k) - CGFloat(row.count - 1) / 2) * best.pitch - (alone ? side * 0.66 : 0)
                // Straight in proportion: a location with half the members stands half as tall.
                let share = max(items[i].value, 0) / top
                out.append(Spot(item: items[i], index: i, center: CGPoint(x: x, y: back + CGFloat(r) * pitchY),
                                height: flat ? side * tallest : 6 + CGFloat(share) * (side * tallest - 6)))
            }
        }
        let hubAt = hub ? CGPoint(x: size.width / 2 + (alone ? side * 0.66 : 0), y: back + pitchY * CGFloat(best.rows.count - 1) + (alone ? side * 0.3 : side * 0.92)) : nil
        return Plan(spots: out, side: side, plates: named, lift: best.lift, plate: plate, widths: widths, hub: hubAt)
    }

    /// Where a slab's plate stands, and where its leader leaves it.
    private func place(_ s: Spot, _ plan: Plan, in size: CGSize) -> (centre: CGPoint, foot: CGPoint) {
        let raise = plan.plates && s.index % 2 == 1 ? plan.lift : 0
        let y = s.center.y - s.height - plan.side * Iso.cy - 10 - plan.plate / 2 - raise
        let half = (s.index < plan.widths.count ? plan.widths[s.index] : 80) / 2
        let x = min(max(s.center.x, half + 2), max(half + 2, size.width - half - 2))
        return (CGPoint(x: x, y: y), CGPoint(x: min(max(s.center.x, x - half + 8), x + half - 8), y: y + plan.plate / 2))
    }

    var body: some View {
        GeometryReader { geo in
            let plan = layout(geo.size)
            let spots = plan.spots, side = plan.side
            let named = spots.filter { plan.plates || $0.item.name == strong }
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    // The floor: a pad under every slab, and dashed lines: from Ignitris to each location, or
                    // along each row.
                    var pads = Path(), link = Path()
                    for (i, s) in spots.enumerated() {
                        pads.addPath(Iso.footprint(side: side * 1.34, corner: side * 0.3, at: s.center))
                        if let hub = plan.hub {
                            link.move(to: hub); link.addLine(to: s.center)
                        } else if i > 0, abs(spots[i - 1].center.y - s.center.y) < 0.5 {
                            link.move(to: spots[i - 1].center); link.addLine(to: s.center)
                        }
                    }
                    ctx.stroke(pads, with: .color(Color.fg.opacity(0.08)), lineWidth: 1)
                    ctx.stroke(link, with: .color(Color.fg.opacity(0.18)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    if let hub = plan.hub {
                        ctx.stroke(Iso.footprint(side: side * 1.4, corner: side * 0.32, at: hub), with: .color(Color.fg.opacity(0.2)), lineWidth: 1)
                    }
                    for s in spots { tower(s, side: side, in: &ctx) }
                    if let hub = plan.hub {
                        Iso.draw(IsoSlab(center: hub, side: side * 1.04, height: side * 0.27, look: .lit, glyph: .eyes, vents: false), in: &ctx)
                    }
                    for s in named {
                        Iso.leader(from: place(s, plan, in: size).foot, to: CGPoint(x: s.center.x, y: s.center.y - s.height), in: &ctx)
                    }
                }
                ForEach(named) { s in
                    SlabPlate(title: s.item.name, detail: s.item.caption, strong: s.item.name == strong)
                        .position(place(s, plan, in: geo.size).centre)
                        .allowsHitTesting(false)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(items.map { [$0.name, $0.caption].compactMap { $0 }.joined(separator: ": ") }.joined(separator: ". "))
    }

    /// One location: a slab as tall as its number. The share gone quiet is its top, set off by a yellow edge.
    private func tower(_ s: Spot, side: CGFloat, in ctx: inout GraphicsContext) {
        let quiet = min(max(s.item.quiet, 0), 1)
        let upper = (s.height * quiet).rounded()
        let lower = s.height - upper
        guard upper >= 3 else {
            Iso.draw(IsoSlab(center: s.center, side: side, height: s.height, look: .solid, vents: side >= 56), in: &ctx)
            return
        }
        if lower >= 3 {
            Iso.draw(IsoSlab(center: s.center, side: side, height: lower, look: .solid, vents: side >= 56), in: &ctx)
        }
        let base = lower >= 3 ? CGPoint(x: s.center.x, y: s.center.y - lower) : s.center
        let height = lower >= 3 ? upper : s.height
        Iso.draw(IsoSlab(center: base, side: side, height: height, look: .solid, edge: Theme.butter, vents: false), in: &ctx)
        // A wash of the same yellow over the quiet part, walls and top.
        let foot = Iso.footprint(side: side, corner: side * 0.2, at: base)
        let top = Iso.footprint(side: side, corner: side * 0.2, at: CGPoint(x: base.x, y: base.y - height))
        let box = foot.cgPath.boundingBoxOfPath
        let shape = foot.union(Path(CGRect(x: box.minX, y: base.y - height, width: box.width, height: height))).union(top)
        ctx.fill(shape, with: .color(Theme.butter.opacity(0.11)))
        // The seam where the quiet part begins.
        var front = ctx
        front.clip(to: Path(CGRect(x: box.minX - 2, y: base.y, width: box.width + 4, height: box.height)))
        front.stroke(foot, with: .color(Theme.butter.opacity(lower >= 3 ? 0.7 : 0.4)), lineWidth: 1)
    }
}

/// How members reach Ignitris, as three parts joined by dashed lines: the system that holds the records, the
/// member file, and Ignitris. The file is an outline until one has been brought in. Each part's name plate
/// stands above it on a leader.
private struct LiveDataPath: View {
    struct Part {
        let name: String
        var caption: String? = nil
    }
    let system: Part
    let file: Part
    /// False draws the file as an outline: there isn't one yet.
    let hasFile: Bool
    var ignitris = Part(name: "Ignitris")
    /// Set along the slope of the drawing instead of in a row.
    var sloped = false
    @Environment(\.textScale) private var scale

    private struct Spot { let part: Part; let slab: IsoSlab; let plate: CGPoint }

    /// A tall room is filled better by the sloped drawing.
    private func slopes(_ size: CGSize) -> Bool { sloped || size.height > size.width * 0.62 }

    private func layout(_ size: CGSize) -> [Spot] {
        guard size.width > 60, size.height > 60 else { return [] }
        let parts = [system, file, ignitris]
        let plate: CGFloat = (parts.contains { $0.caption != nil } ? 40 : 25) * scale + 2
        let widths = parts.map { max(CGFloat($0.name.count) * 9.2, CGFloat($0.caption?.count ?? 0) * 6.8) * scale + 22 }
        let centers: [CGPoint]
        let s: CGFloat
        var plateY: [CGFloat] = []
        func slabs(_ s: CGFloat, _ c: [CGPoint]) -> [IsoSlab] {
            [IsoSlab(center: c[0], side: s, height: s * 0.24, look: .solid, glyph: .symbol("calendar")),
             IsoSlab(center: c[1], side: s * 0.8, height: s * 0.09, look: hasFile ? .solid : .wire, glyph: .symbol("doc.text.fill"), vents: false),
             IsoSlab(center: c[2], side: s * 1.12, height: s * 0.26, look: .lit, glyph: .eyes)]
        }
        // Down the slope of the drawing, 1.75 slabs apart. Each plate stands over its own slab.
        let d: CGFloat = 1.75
        let sloping = max(30, min(112, (size.width - 40 - widths[0] / 2) / (Iso.cx * (2 * d + 1.6)), (size.height - plate - 30) / (d + 1.36)))
        // In a short room with large text the slabs come too close for their plates, which would stand on one
        // another. Then the row is used, where every plate has its own place.
        let apart = zip(widths, widths.dropFirst()).allSatisfy { d * sloping * Iso.cx >= ($0 + $1) / 2 + 6 } || d * sloping * Iso.cy >= plate + 4
        if slopes(size) && apart {
            s = sloping
            let step = CGPoint(x: d * s * Iso.cx, y: d * s * Iso.cy)
            let mid = CGPoint(x: size.width / 2, y: size.height / 2 + (0.2 * s + plate) / 2)
            centers = [CGPoint(x: mid.x - step.x, y: mid.y - step.y), mid, CGPoint(x: mid.x + step.x, y: mid.y + step.y)]
            plateY = slabs(s, centers).map { $0.center.y - $0.height - $0.side * Iso.cy - 12 - plate / 2 }
        } else {
            // In a row, with the plates on one line above. The middle plate stands higher when they would touch.
            let inset: CGFloat = 10
            let pitch = (size.width - inset * 2) / 3
            let touching = zip(widths, widths.dropFirst()).contains { ($0 + $1) / 2 + 6 > pitch }
            let lift: CGFloat = touching ? plate + 5 : 0
            let room = plate + 12 + lift
            s = max(26, min((pitch / 2 - 3) / 0.97, 78, (size.height - room - 12) / 1.38))
            let y = room + 6 + s * 0.82 + max(0, size.height - room - 12 - s * 1.38) / 2
            centers = (0..<3).map { CGPoint(x: inset + pitch * (CGFloat($0) + 0.5), y: y) }
            let line = y - s * 0.82 - 12 - plate / 2
            plateY = [line, line - lift, line]
        }
        let made = slabs(s, centers)
        return (0..<3).map { i in
            let half = widths[i] / 2
            let x = min(max(made[i].center.x, half + 2), max(half + 2, size.width - half - 2))
            return Spot(part: parts[i], slab: made[i], plate: CGPoint(x: x, y: max(plateY[i], plate / 2 + 2)))
        }
    }

    var body: some View {
        GeometryReader { geo in
            let spots = layout(geo.size)
            let plate: CGFloat = ([system, file, ignitris].contains { $0.caption != nil } ? 40 : 25) * scale + 2
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    guard spots.count == 3 else { return }
                    var pads = Path(), link = Path()
                    for (i, sp) in spots.enumerated() {
                        pads.addPath(Iso.footprint(side: sp.slab.side * 1.36, corner: sp.slab.side * 0.3, at: sp.slab.center))
                        if i > 0 { link.move(to: spots[i - 1].slab.center); link.addLine(to: sp.slab.center) }
                    }
                    ctx.stroke(pads, with: .color(Color.fg.opacity(0.09)), lineWidth: 1)
                    ctx.stroke(link, with: .color(Color.fg.opacity(hasFile ? 0.5 : 0.3)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    for sp in spots { Iso.draw(sp.slab, in: &ctx) }
                    // A small square where each line crosses from one part to the next, as on a wiring drawing.
                    for i in 1..<3 {
                        let a = spots[i - 1].slab.center, b = spots[i].slab.center
                        let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                        ctx.fill(Path(CGRect(x: m.x - 3.5, y: m.y - 3.5, width: 7, height: 7)), with: .color(Theme.page))
                        ctx.stroke(Path(roundedRect: CGRect(x: m.x - 3.5, y: m.y - 3.5, width: 7, height: 7), cornerRadius: 1),
                                   with: .color(Color.fg.opacity(0.7)), lineWidth: 1)
                    }
                    for sp in spots {
                        // On the slab that carries the Ignitris mark the line stops at the back corner, so its
                        // square doesn't sit between the eyes.
                        var land = sp.slab.center.y - sp.slab.height
                        if case .eyes = sp.slab.glyph { land -= sp.slab.side * Iso.cy * 0.74 }
                        Iso.leader(from: CGPoint(x: sp.slab.center.x, y: sp.plate.y + plate / 2),
                                   to: CGPoint(x: sp.slab.center.x, y: land.rounded()), in: &ctx)
                    }
                }
                ForEach(Array(spots.enumerated()), id: \.offset) { i, sp in
                    SlabPlate(title: sp.part.name, detail: sp.part.caption, strong: i == 2)
                        .opacity(i == 1 && !hasFile ? 0.8 : 1)
                        .position(sp.plate)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel([system, file, ignitris].map { [$0.name, $0.caption].compactMap { $0 }.joined(separator: ": ") }.joined(separator: ", then "))
    }
}

// MARK: Members, before a list

/// What the Members page shows before a list is brought in: the path a list takes into Ignitris and how to start
/// it, in three plain steps, with the outline of the list to come underneath.
private struct NoMembersYet: View {
    let system: String
    let choose: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        GeometryReader { geo in
            let width = max(520, min(geo.size.width, PageSize.widest) - 56)
            let wide = width >= 860 * min(scale, 1.25)
            // The card takes most of the window; what is left shows the first rows of the list to come.
            let card = min(470, max(340 * min(scale, 1.2), geo.size.height - 96 * scale - 24 - 16 - 16 - 196))
            Page {
                PageHeader(title: "No member list yet",
                           lede: "Once it’s in, you’ll see everyone by location, who has gone quiet and who is new.",
                           eyebrow: "Member list")
                if wide {
                    HStack(spacing: 0) {
                        picture
                        Rectangle().fill(Theme.line).frame(width: 1)
                        steps.padding(30).frame(width: min(440 * min(scale, 1.2), width * 0.46), alignment: .leading)
                    }
                    .frame(minHeight: card)
                    .fixedSize(horizontal: false, vertical: true)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .panel()
                } else {
                    VStack(spacing: 0) {
                        picture.frame(height: 230)
                        Rectangle().fill(Theme.line).frame(height: 1)
                        steps.padding(22).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .panel()
                }
                LiveListGhost().frame(height: 300)
            }
        }
    }

    private var picture: some View {
        LiveDataPath(system: .init(name: system, caption: "Member records"), file: .init(name: "Member file", caption: "Not chosen yet"),
                     hasFile: false, ignitris: .init(name: "Ignitris", caption: "Reads it here"), sloped: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    Theme.well.opacity(0.5)
                    DrawingGrid(pitch: 40, strength: 1.0)
                }
            }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                EyebrowTick()
                Text("Three steps").eyebrow(Theme.muted)
            }
            let sys = MemberSystem.named(system) ?? .other
            LiveStepRail(steps: [sys.exportStep(named: system),
                                 // The last three words stay together, so "the Dock." is never left on a line alone.
                                 sys.files > 1 ? "Choose them together below, or drop them on the Ignitris icon in\u{00A0}the\u{00A0}Dock."
                                               : "Choose it below, or drop it on the Ignitris icon in\u{00A0}the\u{00A0}Dock.",
                                 "Check the columns Ignitris matched, then import."])
                .padding(.top, 8)
            Button(action: choose) {
                HStack(spacing: 8) { Glyph("doc.badge.plus", size: 13); Text((MemberSystem.named(system)?.files ?? 1) > 1 ? "Choose Your Member Files…" : "Choose Your Member List…") }
            }
            .buttonStyle(.primaryAction).controlSize(.large)
            .fixedSize()
            .padding(.top, 20)
            Note(text: "Ignitris keeps only the columns it matches. Card details and notes are never kept.", icon: "lock")
                .padding(.top, 18)
        }
    }
}

/// Numbered steps, each number set large and light with its sentence beside it and a hairline between: on
/// this page the steps are the page.
private struct LiveStepRail: View {
    let steps: [String]
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, text in
                if i > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                HStack(alignment: .center, spacing: 14) {
                    Numeral("\(i + 1)", style: .bigMetric, rigid: true)
                        .frame(width: 34 * scale, alignment: .leading)
                    Text(text).textStyle(.body).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 7)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(i + 1). \(text)")
            }
        }
    }
}

/// The outline of the member list to come: its real headings, and bars where the names, dates and days will be.
/// Whole rows only, fading out towards the foot.
private struct LiveListGhost: View {
    @Environment(\.textScale) private var scale

    var body: some View {
        GeometryReader { geo in
            let all = ["Name", "Location", "Status", "Membership", "Joined", "Last visit", "Days since"]
            let few = ["Name", "Location", "Status", "Days since"]
            let titles = (geo.size.width - 28) / 7.6 >= 100 * scale ? all : few
            let unit = (geo.size.width - 28 - 12 * CGFloat(titles.count - 1)) / (CGFloat(titles.count) + 0.9)
            let head = 26 + 14 * scale
            let row: CGFloat = 40 + 18 * scale
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ForEach(Array(titles.enumerated()), id: \.offset) { i, t in
                        Text(t).eyebrow(Theme.muted).lineLimit(1)
                            .frame(width: i == 0 ? unit * 1.9 : unit, alignment: .leading)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: head)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.fg.opacity(0.022))
                Rectangle().fill(Theme.line).frame(height: 1)
                Canvas { ctx, size in
                    let bar = Color.fg.opacity(0.085)
                    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                        Path(roundedRect: CGRect(x: x, y: y - h / 2, width: max(w, 4), height: h), cornerRadius: h / 2)
                    }
                    var r = 0
                    while CGFloat(r) * row < size.height {
                        let y = CGFloat(r) * row + row / 2
                        // Widths that differ from row to row, the same every time.
                        func vary(_ k: Int) -> CGFloat { 0.5 + 0.34 * CGFloat((r * 37 + k * 53) % 17) / 16 }
                        var x: CGFloat = 14
                        for (k, t) in titles.enumerated() {
                            let w = k == 0 ? unit * 1.9 : unit
                            switch t {
                            case "Name":
                                ctx.fill(box(x, y - 8, w * vary(k) * 0.8, 8), with: .color(Color.fg.opacity(0.13)))
                                ctx.fill(box(x, y + 8, w * vary(k + 3), 5), with: .color(Color.fg.opacity(0.06)))
                            case "Status":
                                ctx.stroke(Path(roundedRect: CGRect(x: x, y: y - 10, width: min(w * 0.8, 74), height: 20), cornerRadius: 10),
                                           with: .color(Color.fg.opacity(0.1)), lineWidth: 1)
                                ctx.fill(Path(ellipseIn: CGRect(x: x + 8, y: y - 3, width: 6, height: 6)), with: .color(Color.fg.opacity(0.16)))
                            case "Days since":
                                ctx.fill(box(x, y, 16, 8), with: .color(Color.fg.opacity(0.13)))
                                ctx.fill(box(x + 26, y, min(w - 30, 60), 4), with: .color(Color.fg.opacity(0.06)))
                                ctx.fill(box(x + 26, y, min(w - 30, 60) * (vary(k) - 0.4), 4), with: .color(Color.fg.opacity(0.18)))
                            default:
                                ctx.fill(box(x, y, w * vary(k), 7), with: .color(bar))
                            }
                            x += w + 12
                        }
                        var rule = Path()
                        rule.move(to: CGPoint(x: 14, y: CGFloat(r + 1) * row)); rule.addLine(to: CGPoint(x: size.width - 14, y: CGFloat(r + 1) * row))
                        ctx.stroke(rule, with: .color(Color.fg.opacity(0.06)), lineWidth: 1)
                        r += 1
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .panel()
        .mask(LinearGradient(stops: [.init(color: .white, location: 0), .init(color: Color.fg.opacity(0.7), location: 0.45), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: Members

/// One member as the list shows them. Everything a cell draws and everything the list is sorted or searched by is
/// worked out once, when the list is read.
struct MemberRow: Identifiable, Hashable {
    let id: Int
    let name: String
    let email: String
    let phone: String
    /// The home location, or "No location".
    let club: String
    let status: MemberStatus
    let statusLabel: String
    /// The membership, or "Not known".
    let plan: String
    let joined: String
    let joinedSort: String
    let lastVisit: String
    let lastVisitSort: String
    /// Days since the last visit. −1 when there is none.
    let days: Int
    let quiet: Bool
    /// Joined in the last 90 days.
    let fresh: Bool
    /// What a search looks through, in lower case.
    let search: String
    /// What VoiceOver reads for the row.
    let spoken: String

    var contact: String { [email, phone].filter { !$0.isEmpty }.joined(separator: " · ") }

    @MainActor static func all(_ read: MemberRead, now: Date) -> [MemberRow] {
        let clock = WallClock(dayShift: 0)
        let quietCut = MemberRead.cutoff(now, days: MemberFacts.quietDays), freshCut = MemberRead.cutoff(now, days: MemberFacts.freshDays)
        return read.members.map { m in
            let joined = m.joined.flatMap { clock.parse($0) }
            let visit = m.lastVisit.flatMap { clock.parse($0) }
            let days = visit.map { max(0, clock.daysBetween($0, now)) }
            let club = m.club.isEmpty ? "No location" : m.club
            let plan = m.plan.isEmpty ? "Not known" : m.plan
            let joinedText = joined.map(MemberDates.long) ?? "Not known"
            let visitText = visit.map(MemberDates.long) ?? "Not known"
            let spoken = [m.name, club, m.status.label, plan == "Not known" ? "" : plan, joined == nil ? "" : "Joined \(joinedText)",
                          days.map { "Last visit \(visitText), \(Format.plural($0, "day", "days")) ago" } ?? ""]
                .filter { !$0.isEmpty }.joined(separator: ". ") + "."
            return MemberRow(id: m.id, name: m.name, email: m.email, phone: m.phone, club: club, status: m.status, statusLabel: m.status.label,
                             plan: plan, joined: joinedText, joinedSort: m.joined ?? "", lastVisit: visitText, lastVisitSort: m.lastVisit ?? "",
                             days: days ?? -1, quiet: MemberRead.isQuiet(m, cutoff: quietCut),
                             fresh: m.status != .ended && (m.joined.map { $0 >= freshCut } ?? false),
                             search: "\(m.name)\n\(m.email)\n\(m.phone)".lowercased(), spoken: spoken)
        }
    }
}

/// Dates in the member list: always with the year, so "Mar 26" is never read as March 2026.
@MainActor private enum MemberDates {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = .current
        f.setLocalizedDateFormatFromTemplate("yMMMd")
        return f
    }()
    static func long(_ d: Date) -> String { formatter.string(from: d) }
}

private struct MemberFilter: Equatable {
    var query = ""
    var club = "all"
    var status = "all"
    var quietOnly = false

    var isOn: Bool { self != MemberFilter() }

    func matches(_ r: MemberRow, query q: String) -> Bool {
        if club != "all", r.club != club { return false }
        if status != "all", r.status.rawValue != status { return false }
        if quietOnly, !r.quiet { return false }
        return q.isEmpty || r.search.contains(q)
    }
}

/// The member list, worked out once for this file, these filters and this order: a click or an arrow key changes
/// who is picked, not who is listed.
@MainActor private final class MemberListing {
    private var stamp: String?
    private var filter = MemberFilter()
    private var sort: [KeyPathComparator<MemberRow>] = []
    private(set) var everyone: [MemberRow] = []
    private(set) var rows: [MemberRow] = []
    private(set) var facts = MemberFacts()

    nonisolated init() {}

    func bring(read: MemberRead, storedAt: Date?, clubs: [String], filter: MemberFilter, sort: [KeyPathComparator<MemberRow>]) {
        let now = Date()
        // Gone quiet and new are counted from today, so a new day is a new reading.
        let stamp = "\(read.file)/\(read.readAt)/\(read.members.count)/\(storedAt?.timeIntervalSinceReferenceDate ?? 0)/\(MemberRead.cutoff(now, days: 0))/\(clubs.joined(separator: "|"))"
        let fresh = stamp != self.stamp
        if fresh {
            self.stamp = stamp
            everyone = MemberRow.all(read, now: now)
            facts = MemberFacts(read: read, clubs: clubs, now: now)
        }
        guard fresh || filter != self.filter || sort != self.sort else { return }
        self.filter = filter
        self.sort = sort
        let q = filter.query.trimmingCharacters(in: .whitespaces).lowercased()
        rows = everyone.filter { filter.matches($0, query: q) }.sorted(using: sort)
    }
}

private enum MemberColumn: Hashable { case name, club, status, plan, joined, lastVisit, days }

struct LiveMembersView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        if let read = model.members {
            LiveMemberList(ws: ws, read: read)
        } else {
            NoMembersYet(system: ws.meta.system ?? "your member system") { model.choosingNewerFile = true }
        }
    }
}

/// The Members page once a list is in: the list itself, and beside it (above it, in a narrow window) what the
/// list shows at a glance.
private struct LiveMemberList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    let read: MemberRead
    @State private var query = ""
    @State private var club = "all"
    @State private var status = "all"
    @State private var sort = [KeyPathComparator(\MemberRow.name)]
    @State private var picked: MemberRow.ID?
    @State private var listing = MemberListing()

    var body: some View {
        @Bindable var model = model
        // A location that the newest list no longer has is no filter at all.
        let known = read.byClub.map(\.club)
        let filter = MemberFilter(query: query, club: known.contains(club) ? club : "all", status: status, quietOnly: model.membersQuietOnly)
        listing.bring(read: read, storedAt: model.membersStoredAt, clubs: ws.meta.clubs, filter: filter, sort: sort)
        let rows = listing.rows, facts = listing.facts
        let chosen = picked.flatMap { id in rows.first { $0.id == id } }
        return GeometryReader { geo in
            // With room, what the list shows stands beside it. Bigger text needs more room for that.
            let beside = geo.size.width >= 1000 + (scale - 1) * 640
            let panel = min(410, max(360, geo.size.width * 0.33)) * min(scale, 1.12)
            let short = geo.size.height < 700 * scale
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(title: "Members",
                               lede: "From \(read.file), brought in \(model.membersStoredAt.map { Format.when($0, now: .now) } ?? "earlier")."
                                   + (short ? "" : " Ignitris keeps only the columns it matched."),
                               eyebrow: "Member list") {
                        Button("Import a Newer List…") { model.choosingNewerFile = true }.controlSize(.large).fixedSize()
                    }
                    if !beside {
                        LiveMemberBand(facts: facts, quietOn: model.membersQuietOnly) { model.membersQuietOnly.toggle() }
                    }
                    filters(facts, filter: filter, count: rows.count, oneRow: (beside ? geo.size.width - panel - 16 : geo.size.width) - 56 >= 700 * scale)
                    list(rows, facts: facts)
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                if beside {
                    // In a short window the readings scroll, so the top of the first card is never cut.
                    ScrollView {
                        LiveMemberRead(facts: facts, picked: chosen, quietOnly: $model.membersQuietOnly)
                            .frame(width: panel)
                            .frame(minHeight: geo.size.height - 40, alignment: .top)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.automatic)
                    .frame(width: panel)
                    .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                }
            }
            .padding(.horizontal, PageSize.side).padding(.top, PageSize.top).padding(.bottom, 16)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        }
        .onChange(of: model.membersStoredAt) {
            // A newer list: a filter for a location it no longer has would hide everyone without saying so.
            if !(model.members?.byClub.map(\.club) ?? []).contains(club) { club = "all" }
            picked = nil
        }
    }

    private func clear() {
        query = ""
        club = "all"
        status = "all"
        model.membersQuietOnly = false
    }

    // MARK: Filters

    /// The search box sits in a row whose layout depends only on the window, so typing can't rebuild it and take
    /// the cursor away mid-word.
    private func filters(_ facts: MemberFacts, filter: MemberFilter, count: Int, oneRow: Bool) -> some View {
        @Bindable var model = model
        let field = ConsoleField(prompt: "Search by name, email or phone", text: $query, icon: "magnifyingglass")
        // With people who left in the list, the rows are not all members.
        let one = facts.left > 0 ? "person" : "member", many = facts.left > 0 ? "people" : "members"
        let total = StatChip(value: Format.int(Double(count)),
                             label: filter.isOn ? "of \(Format.plural(facts.total, one, many))" : (count == 1 ? one : many))
        return Group {
            if oneRow {
                HStack(spacing: 8) {
                    field.frame(minWidth: 150, maxWidth: 300 * scale)
                    chips(facts, filter: filter)
                    Spacer(minLength: 4)
                    total
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        field.frame(maxWidth: 340 * scale)
                        Spacer(minLength: 4)
                        total
                    }
                    ChipFlow(spacing: 8) { chips(facts, filter: filter) }
                }
            }
        }
        .controlSize(.large)
    }

    @ViewBuilder private func chips(_ facts: MemberFacts, filter: MemberFilter) -> some View {
        @Bindable var model = model
        let site = self.model.vertical.site.upperFirst
        LiveMenuChip(title: site, value: filter.club == "all" ? "All \(self.model.vertical.sites)" : filter.club, on: filter.club != "all") {
            Picker(site, selection: $club) {
                Text("All \(self.model.vertical.sites)").tag("all")
                ForEach(facts.places) { Text("\($0.name) (\(Format.int(Double($0.members))))").tag($0.name) }
            }
        }
        LiveMenuChip(title: "Status", value: MemberStatus(rawValue: filter.status)?.label ?? "Any status", on: filter.status != "all") {
            Picker("Status", selection: $status) {
                Text("Any status").tag("all")
                ForEach(MemberStatus.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
            }
        }
        if facts.hasVisits {
            LiveToggleChip(title: "Gone quiet only", isOn: $model.membersQuietOnly)
        }
        Button("Clear Filters") { clear() }
            .buttonStyle(.quietAction)
            .opacity(filter.isOn ? 1 : 0)
            .disabled(!filter.isOn)
            .accessibilityHidden(!filter.isOn)
    }

    // MARK: The list

    private func columns(_ facts: MemberFacts) -> [ConsoleColumn<MemberRow, MemberColumn>] {
        var out: [ConsoleColumn<MemberRow, MemberColumn>] = [
            ConsoleColumn(.name, "Name", width: .flexible(min: 186 * scale, weight: 2.2), sort: KeyPathComparator(\.name)),
            ConsoleColumn(.club, model.vertical.site.upperFirst, width: .flexible(min: 98 * scale, max: 200 * scale), sort: KeyPathComparator(\.club),
                          foldsInto: .name, foldOrder: 3),
            ConsoleColumn(.status, "Status", width: .flexible(min: 96 * scale, max: 150 * scale, weight: 0.8), sort: KeyPathComparator(\.statusLabel)),
        ]
        if read.columns[MemberField.plan.rawValue] != nil {
            out.append(ConsoleColumn(.plan, "Membership", width: .flexible(min: 102 * scale, max: 190 * scale), sort: KeyPathComparator(\.plan),
                                     foldsInto: .status, foldOrder: 0))
        }
        if facts.hasJoined {
            out.append(ConsoleColumn(.joined, "Joined", width: .fixed(100 * scale), sort: KeyPathComparator(\.joinedSort),
                                     foldsInto: .status, foldOrder: 2))
        }
        if facts.hasVisits {
            out.append(ConsoleColumn(.lastVisit, "Last visit", width: .fixed(100 * scale), sort: KeyPathComparator(\.lastVisitSort),
                                     foldsInto: .days, foldOrder: 1))
            out.append(ConsoleColumn(.days, "Days since", width: .fixed(26 * scale + 86), sort: KeyPathComparator(\.days)))
        }
        return out
    }

    private func list(_ rows: [MemberRow], facts: MemberFacts) -> some View {
        ConsoleList(rows, columns: columns(facts), selection: $picked, sort: $sort, label: "Members", rowLabel: { $0.spoken }) { r, cell in
            LiveMemberCell(row: r, cell: cell)
        }
        .rowMenu { r in
            if !r.email.isEmpty { Button("Copy Email") { Self.copy(r.email) } }
            if !r.phone.isEmpty { Button("Copy Phone") { Self.copy(r.phone) } }
            Button("Copy Name") { Self.copy(r.name) }
        }
        .emptyState {
            VStack(spacing: 10) {
                Glyph("magnifyingglass", size: 20 * scale).foregroundStyle(Theme.muted)
                Text("No members match").textStyle(.title).foregroundStyle(Theme.text)
                Text("Try a different search, or clear the filters.").textStyle(.body).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Button("Clear Filters") { clear() }.controlSize(.large).padding(.top, 4)
            }
            .padding(24)
        }
    }

    private static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// What one member's row shows in one column. It reads nothing from the model.
private struct LiveMemberCell: View {
    let row: MemberRow
    let cell: ConsoleCell<MemberColumn>

    var body: some View {
        switch cell.column {
        case .name:
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.name).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if row.fresh { Chip(text: "New", color: Theme.lime) }
                }
                // The contact gives way when other facts fold under the name. It stays in the tip and for VoiceOver.
                if cell.holds.isEmpty, !row.contact.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        Text(row.contact).textStyle(.small).foregroundStyle(Theme.muted).fixedSize()
                        VStack(alignment: .leading, spacing: 1) {
                            if !row.email.isEmpty { Text(row.email).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
                            if !row.phone.isEmpty { Text(row.phone).textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }
            }
            .help(row.contact.isEmpty ? row.name : "\(row.name) · \(row.contact)")
        case .club:
            Text(row.club).textStyle(cell.folded ? .small : .body)
                .foregroundStyle(cell.folded || row.club == "No location" ? Theme.muted : Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        case .status:
            Chip(text: row.statusLabel,
                 color: row.status == .active ? Theme.positive : row.status == .frozen ? Theme.text : row.status == .unknown ? Theme.caution : Theme.neutral,
                 hollow: row.status != .active)
        case .plan:
            Text(row.plan).textStyle(cell.folded ? .small : .body).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        case .joined:
            Text(cell.folded ? (row.joinedSort.isEmpty ? "Join date not known" : "Joined \(row.joined)") : row.joined)
                .textStyle(cell.folded ? .small : .body).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        case .lastVisit:
            Text(row.lastVisit).textStyle(cell.folded ? .small : .body)
                .foregroundStyle(row.days < 0 ? Theme.muted : row.quiet ? Theme.butter : cell.folded ? Theme.muted : Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        case .days:
            LiveDaysBar(days: row.days, quiet: row.quiet)
        }
    }
}

/// Days since a member last came in: the number and a thin bar, yellow once they have gone quiet.
private struct LiveDaysBar: View {
    /// −1 when there is no last visit.
    let days: Int
    let quiet: Bool
    private let longest = 90.0
    @Environment(\.textScale) private var scale

    var body: some View {
        if days >= 0 {
            HStack(spacing: 10) {
                // The number starts where the column's heading starts, as the chance does on People.
                Text(Format.int(Double(days))).textStyle(.bodyStrong).monospacedDigit().foregroundStyle(quiet ? Theme.butter : Theme.text)
                    .fixedSize().frame(width: 26 * scale, alignment: .leading)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.fg.opacity(0.1))
                    if days > 0 {
                        Capsule().fill(quiet ? Theme.butter : Theme.text.opacity(0.75))
                            .frame(width: max(3, 60 * min(Double(days), longest) / longest))
                    }
                }
                .frame(width: 60, height: 4)
            }
            .accessibilityElement()
            .accessibilityLabel(Format.plural(days, "day", "days"))
        }
    }
}

/// A menu that looks like a small field, the same box as the filters on People and the search field beside it.
/// (It was a grey pill here and a white box there.) What it filters by is its accessibility name.
struct LiveMenuChip<Content: View>: View {
    let title: String
    let value: String
    let on: Bool
    @ViewBuilder var content: Content
    @State private var hover = false
    @Environment(\.textScale) private var scale
    private let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    var body: some View {
        Menu {
            content.pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 7) {
                if on { Circle().fill(Theme.text).frame(width: 5, height: 5) }
                Text(value).textStyle(.label).foregroundStyle(on ? Theme.text : Theme.text.opacity(0.82)).lineLimit(1)
                Glyph("chevron.down", size: 10 * scale).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .padding(.horizontal, 12).padding(.vertical, 7.5)
            .background(hover || on ? Ov.controlHover : Ov.control, in: shape)
            .overlay(shape.strokeBorder(on ? Color.fg.opacity(0.34) : hover ? Ov.controlEdgeHover : Ov.controlEdge))
            .contentShape(shape)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hover = $0 }
        .accessibilityLabel("\(title): \(value)")
    }
}

/// A filter that is on or off, in the same box.
struct LiveToggleChip: View {
    let title: String
    @Binding var isOn: Bool
    @State private var hover = false
    @Environment(\.textScale) private var scale
    private let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 7) {
                ZStack {
                    Circle().strokeBorder(Color.fg.opacity(isOn ? 0 : 0.4), lineWidth: 1)
                    if isOn {
                        Circle().fill(Theme.text)
                        Glyph("checkmark", size: 6.5 * scale).foregroundStyle(Theme.ink)
                    }
                }
                .frame(width: 12 * scale, height: 12 * scale)
                Text(title).textStyle(.label).foregroundStyle(isOn ? Theme.text : Theme.text.opacity(0.82)).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 7.5)
            .background(hover || isOn ? Ov.controlHover : Ov.control, in: shape)
            .overlay(shape.strokeBorder(isOn ? Color.fg.opacity(0.34) : hover ? Ov.controlEdgeHover : Ov.controlEdge))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hover = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: Members, at a glance

/// Beside the list: the locations as slabs around Ignitris, the two counts to act on, how the list splits by
/// status, and how long it has been since members last came in. Pick a member in the list and the picture and
/// the bars point at them.
private struct LiveMemberRead: View {
    let facts: MemberFacts
    let picked: MemberRow?
    @Binding var quietOnly: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        // Everything in sight when the window has the height; otherwise the column scrolls.
        ViewThatFits(in: .vertical) {
            column(picture: nil)
            ScrollView { column(picture: 250 * min(scale, 1.2)) }
                .scrollContentBackground(.hidden)
        }
    }

    private func column(picture: CGFloat?) -> some View {
        VStack(spacing: 12) {
            LiveMemberPicture(facts: facts, pickedPlace: picked?.club)
                .frame(minHeight: picture ?? 230 * min(scale, 1.2), maxHeight: picture ?? .infinity)
            HStack(spacing: 12) {
                if facts.hasVisits {
                    LiveQuietTile(count: facts.quiet, of: facts.watched, on: quietOnly) { quietOnly.toggle() }
                } else {
                    LiveTile(label: "Gone quiet", value: "Not known", detail: "Needs a list with last visits.", tone: nil)
                        .accessibilityElement(children: .combine)
                }
                if facts.hasJoined {
                    LiveTile(label: "New", value: Format.int(Double(facts.fresh)), detail: "Joined in the last \(MemberFacts.freshDays) days.",
                             tone: Theme.lime, icon: "sparkles") {
                        InkBar(share: facts.members > 0 ? Double(facts.fresh) / Double(facts.members) : 0).padding(.top, 10)
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    LiveTile(label: "New", value: "Not known", detail: "Needs a list with join dates.", tone: nil)
                        .accessibilityElement(children: .combine)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            LiveStatusSplit(facts: facts)
            if facts.hasVisits { LiveVisitBars(facts: facts, picked: picked) }
        }
    }
}

/// The picture of the member list: every location as a slab as tall as its members, with the share gone quiet
/// as its yellow top, around the lit Ignitris slab. The count of the whole list stands at the foot.
private struct LiveMemberPicture: View {
    @Environment(AppModel.self) private var model
    let facts: MemberFacts
    /// The home location of the member picked in the list.
    var pickedPlace: String? = nil
    @Environment(\.textScale) private var scale

    var body: some View {
        let sites = model.vertical.sites, site = model.vertical.site
        let strangers = facts.places.filter { !$0.known }.map(\.name)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 9) {
                    EyebrowTick()
                    Text("Members by \(site)").eyebrow(Theme.muted)
                }
                Text(facts.hasVisits ? "Taller means more members. The marked top is the share gone quiet."
                                     : "Taller means more members.")
                    .textStyle(.small).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LivePlacesField(items: facts.places.map { p in
                .init(name: p.name, value: Double(p.members), quiet: facts.hasVisits ? p.share : 0,
                      caption: facts.hasVisits ? "\(Format.int(Double(p.members))) · \(Format.int(Double(p.quiet))) quiet" : Format.plural(p.members, "member", "members"))
            }, strong: pickedPlace, hub: true)
            .frame(maxWidth: .infinity, minHeight: 120, maxHeight: .infinity)
            .padding(.horizontal, -8)
            if !strangers.isEmpty {
                Note(text: "\(strangers.joined(separator: ", ")) \(strangers.count == 1 ? "isn’t one of the \(sites)" : "aren’t \(sites)") in your setup.", icon: "exclamationmark.circle")
                    .padding(.bottom, 8)
            }
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                // People still with the gym. Those who left are in the list too, and counted apart.
                Numeral(Format.int(Double(facts.members)), style: .hero, rigid: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(facts.members == 1 ? "member in your list" : "members in your list").textStyle(.label).foregroundStyle(Theme.text)
                    Text("across \(Format.plural(facts.places.count, site, sites))" + (facts.left > 0 ? ", and \(Format.int(Double(facts.left))) who left" : ""))
                        .textStyle(.small).foregroundStyle(Theme.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .alignmentGuide(.lastTextBaseline) { $0[.lastTextBaseline] }
            }
            .accessibilityElement(children: .combine)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { DrawingGrid(pitch: 44, strength: 0.9) }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .panel()
    }
}

/// How the list splits by status: one bar in its parts, and each part counted.
private struct LiveStatusSplit: View {
    let facts: MemberFacts

    private struct Part: Identifiable {
        let label: String
        let count: Int
        let tone: Color
        let hollow: Bool
        var id: String { label }
    }

    var body: some View {
        let parts = [Part(label: "Active", count: facts.active, tone: Theme.positive, hollow: false),
                     // A filled grey dot, as its piece of the bar is filled. A ring is for what has gone (Left).
                     Part(label: "Frozen", count: facts.frozen, tone: Theme.faint, hollow: false),
                     Part(label: "Left", count: facts.left, tone: Theme.neutral, hollow: true)]
            + (facts.unsure > 0 ? [Part(label: "Not sure", count: facts.unsure, tone: Theme.caution, hollow: true)] : [])
        let total = max(facts.total, 1)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                EyebrowTick()
                Text("Status").eyebrow(Theme.muted)
            }
            GeometryReader { geo in
                let shown = parts.filter { $0.count > 0 }
                let room = geo.size.width - 2 * CGFloat(max(shown.count - 1, 0))
                HStack(spacing: 2) {
                    ForEach(shown) { p in
                        Capsule().fill(p.hollow ? p.tone.opacity(0.3) : p.tone.opacity(0.9))
                            .frame(width: max(4, room * CGFloat(p.count) / CGFloat(total)))
                    }
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
            ChipFlow(spacing: 16) {
                ForEach(parts) { p in
                    HStack(spacing: 6) {
                        StatusDot(color: p.tone, size: 6, hollow: p.hollow)
                        Text(Format.int(Double(p.count))).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                        Text(p.label).textStyle(.label).foregroundStyle(Theme.muted)
                    }
                    .fixedSize()
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }
}

/// How long it has been since members last came in, in five plain ranges. From two weeks on the bars are yellow:
/// gone quiet. The range the picked member is in is marked.
private struct LiveVisitBars: View {
    let facts: MemberFacts
    let picked: MemberRow?
    @Environment(\.textScale) private var scale

    var body: some View {
        let top = max(facts.bands.max() ?? 1, 1)
        let at = picked.flatMap { $0.days >= 0 && ($0.status == .active || $0.status == .unknown) ? MemberFacts.band($0.days) : nil }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                EyebrowTick()
                Text("Time since last visit").eyebrow(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                HStack(spacing: 6) {
                    StatusDot(color: Theme.butter, size: 6)
                    Text("Gone quiet").textStyle(.small).foregroundStyle(Theme.muted)
                }
                .fixedSize()
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                ForEach(Array(MemberFacts.bandNames.enumerated()), id: \.offset) { i, name in
                    let quiet = i >= MemberFacts.firstQuietBand
                    GridRow {
                        Text(name).textStyle(.label).foregroundStyle(i == at ? Theme.text : Theme.muted).fixedSize()
                        LiveHairBar(share: Double(facts.bands[i]) / Double(top), tone: quiet ? Theme.butter : Theme.text.opacity(0.78), height: 6)
                            .overlay(alignment: .leading) {
                                // The picked member's range: a small white mark at the start of its bar.
                                if i == at { Circle().fill(.white).frame(width: 5, height: 5).offset(x: -8) }
                            }
                        Text(Format.int(Double(facts.bands[i]))).textStyle(.bodyStrong).foregroundStyle(quiet ? Theme.butter : Theme.text)
                            .gridColumnAlignment(.trailing).fixedSize()
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(name): \(Format.plural(facts.bands[i], "member", "members"))")
                }
            }
            if let p = picked {
                Text(p.days < 0 ? "\(p.name): last visit not known." : "\(p.name): \(Format.plural(p.days, "day", "days")) since the last visit.")
                    .textStyle(.small).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }
}

// MARK: Your setup

/// A graphite card with a caption line across the top, which stretches to the height of the row it is in.
private struct LivePanel<Accessory: View, Content: View>: View {
    let title: String
    let index: String
    var padding: CGFloat = 18
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(index).eyebrow(Theme.faint)
                Text(title).eyebrow(Theme.muted).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                accessory
            }
            .padding(.horizontal, padding).padding(.vertical, 6).frame(minHeight: 30 + 14 * scale)
            Rectangle().fill(Theme.line).frame(height: 1)
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(padding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel()
    }
}

extension LivePanel where Accessory == EmptyView {
    init(title: String, index: String, padding: CGFloat = 18, @ViewBuilder content: () -> Content) {
        self.init(title: title, index: index, padding: padding, accessory: { EmptyView() }, content: content)
    }
}

struct LiveSetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace

    var body: some View {
        let s = ws.snapshot.setup
        GeometryReader { geo in
            let width = max(560, min(geo.size.width, PageSize.widest) - 56)
            // Bigger text needs the room sooner.
            let narrow = width < 900 * scale
            // Every row stands on the same four columns, 16 apart: two and two, then the four rules, then three
            // and one. (Each row used to split at a place of its own.)
            let column = ((width - 48) / 4).rounded(.down)
            let left = column * 2 + 16
            Page {
                PageHeader(title: "Your setup",
                           lede: "Saved \(Format.when(ws.asOf, now: .now)). It is part of your audit trail and can’t be changed without it showing.",
                           eyebrow: "Your answers") {
                    Button("Run Setup Again…") { model.startSetup(from: s) }.controlSize(.large).fixedSize()
                        .help("Starts a new gym from these answers. This one, and its audit trail, are kept.")
                }
                if narrow {
                    // One card to a row: side by side they would each be too cramped to read.
                    gym(width: width).fixedSize(horizontal: false, vertical: true)
                    data(width: width).fixedSize(horizontal: false, vertical: true)
                    LiveRuleTiles(ws: ws, columns: 2)
                    offers(narrow: true).fixedSize(horizontal: false, vertical: true)
                    auditTrail.frame(height: 320 * min(scale, 1.2))
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        gym(width: left).frame(width: left)
                        data(width: width - 16 - left)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    LiveRuleTiles(ws: ws)
                    HStack(alignment: .top, spacing: 16) {
                        offers(narrow: false).frame(width: column * 3 + 32)
                        // The audit trail is as tall as the offers beside it, and scrolls when it is longer.
                        Color.clear.frame(maxWidth: .infinity, minHeight: 260).overlay { auditTrail }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // 01

    private func gym(width: CGFloat) -> some View {
        let m = ws.meta
        let s = ws.snapshot.setup
        let read = model.members
        let site = model.vertical.site, sites = model.vertical.sites
        let counts = Dictionary((read?.byClub ?? []).map { ($0.club.lowercased(), $0.count) }, uniquingKeysWith: +)
        let hasCounts = m.clubs.contains { counts[$0.lowercased()] != nil }
        // Beside the picture when the card is wide enough for both; over it when it isn't.
        let stacked = width < 500 * scale
        let room = width - 36 - 28 - (stacked ? 0 : 190 * min(scale, 1.2))
        let named = LivePlacesField.platesFit(count: m.clubs.count, width: room)
        let numbers = VStack(alignment: .leading, spacing: 0) {
            if let read {
                // Counted from the list, and said so: the answer typed at setup is a line of its own.
                Text("In your member list").eyebrow(Theme.muted).fixedSize(horizontal: false, vertical: true)
                Numeral(Format.int(Double(read.staying)), style: .bigMetric, rigid: true).padding(.top, 2)
                if m.members > 0, m.members != read.staying {
                    Text("You said about \(Format.int(Double(m.members))) at setup.").textStyle(.small).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                }
            } else {
                Text("Members").eyebrow(Theme.muted)
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("About").textStyle(.body).foregroundStyle(Theme.muted)
                    Numeral(Format.int(Double(m.members)), style: .bigMetric, rigid: true)
                }
                .padding(.top, 2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("About \(Format.int(Double(m.members)))")
                Text("Your answer at setup.").textStyle(.small).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 2)
            }
            Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 12)
            // A label, so it starts with a capital as "Members" above it does.
            Text((m.clubs.count == 1 ? site : sites).prefix(1).uppercased() + (m.clubs.count == 1 ? site : sites).dropFirst()).eyebrow(Theme.muted)
            Numeral("\(m.clubs.count)", style: .metric, rigid: true).padding(.top, 2)
            if !named {
                // Too many to name each one on the drawing.
                Text(m.clubs.joined(separator: ", ")).textStyle(.label).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            }
        }
        let field = LivePlacesField(items: m.clubs.map { c in
            .init(name: c, value: hasCounts ? Double(counts[c.lowercased()] ?? 0) : 1,
                  caption: hasCounts ? "\(Format.int(Double(counts[c.lowercased()] ?? 0))) in your list" : nil)
        }, flat: !hasCounts, plates: named)
        return LivePanel(title: "Your gym", index: "01") {
            HStack(spacing: 14) {
                Initials(name: m.workspace, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Gym").eyebrow(Theme.muted)
                    Text(m.workspace).textStyle(.title).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Set up by").eyebrow(Theme.muted)
                    Text(s.map { "\($0.ownerName), \($0.role)" } ?? m.director).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                        .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                }
            }
            Group {
                if stacked {
                    VStack(alignment: .leading, spacing: 8) {
                        numbers
                        field.frame(maxWidth: .infinity, minHeight: 190 * min(scale, 1.2))
                    }
                } else {
                    // The numbers stand in the middle of the well's height, as the drawing beside them does. (From
                    // the top they left 17 points above and 60 below.)
                    HStack(alignment: .center, spacing: 14) {
                        numbers.frame(width: 190 * min(scale, 1.2), alignment: .leading)
                        field.frame(maxWidth: .infinity, minHeight: 210, maxHeight: .infinity)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: stacked ? .topLeading : .leading)
            .background { DrawingGrid(pitch: 40, strength: 0.8) }
            .well(radius: 16)
            .padding(.top, 16)
        }
    }

    // 02

    private func data(width: CGFloat) -> some View {
        let m = ws.meta
        let r = model.members
        // That daily data is not connected is said once, in the bar across the top of every page.
        return LivePanel(title: "Your data", index: "02") {
            LiveDataPath(system: .init(name: m.system ?? "Your system", caption: "Member records"),
                         file: .init(name: "Member list", caption: r.map { Format.plural($0.staying, "member", "members") } ?? "Not added yet"),
                         hasFile: r != nil)
                // Without a list there is no table of columns below, and the drawing takes the room.
                .frame(minHeight: 150 + 40 * scale, maxHeight: r == nil ? .infinity : 150 + 40 * scale)
                .frame(maxWidth: .infinity)
                .background { DrawingGrid(pitch: 40, strength: 0.8) }
                .well(radius: 16)
                .padding(.bottom, 8)
            if let id = m.siteID { Fact(label: "\(m.system ?? "System") Site ID", value: id) }
            if let r {
                Fact(label: "Member list", value: r.file)
                let fields = MemberField.allCases.filter { r.columns[$0.rawValue] != nil }
                // Two or three fields to a line, as the card has room.
                let per = width >= 700 * scale ? 3 : width >= 430 * scale ? 2 : 1
                let lines = stride(from: 0, to: fields.count, by: per).map { Array(fields[$0..<min($0 + per, fields.count)]) }
                VStack(alignment: .leading, spacing: 9) {
                    ChipFlow(spacing: 7) {
                        Text("What Ignitris reads").eyebrow(Theme.muted)
                        Glyph("arrow.left", size: 10 * scale).foregroundStyle(Theme.muted)
                        Text("Column in your file").eyebrow(Theme.muted)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("What Ignitris reads, and the column in your file it came from")
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            GridRow {
                                ForEach(Array(line.enumerated()), id: \.element) { k, f in
                                    Text(f.label).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                                        .padding(.leading, k > 0 ? 12 : 0)
                                    Text(r.columns[f.rawValue] ?? "").textStyle(.label).fontWeight(.semibold).foregroundStyle(Theme.text)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                }
                .padding(13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .well(radius: 12)
                .padding(.top, 8)
            } else {
                Fact(label: "Member list", value: "Not added yet")
            }
        }
    }

    // 03

    private func offers(narrow: Bool) -> some View {
        let m = ws.meta
        let s = ws.snapshot.setup
        let plans = ws.snapshot.programs.map { LiveOfferPlan(program: $0, setup: s) }
        // One scale for every row: a dollar is as tall in one program as in the next.
        let dearest = plans.flatMap { $0.steps.map(\.cost) }.max() ?? 1
        return LivePanel(title: "Offers and limits", index: "03") {
            ForEach(Array(zip(ws.snapshot.programs, plans).enumerated()), id: \.offset) { i, pair in
                let (p, plan) = pair
                let budget = m.budgets?[p.id]
                let about = VStack(alignment: .leading, spacing: 0) {
                    Text(p.name).textStyle(.title).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                    Text(p.who).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                    Text("Your usual offer").eyebrow(Theme.muted).padding(.top, 14)
                    Text(plan.today.upperFirst).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 3)
                    Text("Monthly limit").eyebrow(Theme.muted).padding(.top, 12)
                    Text(budget.map { "Up to \(Format.usd($0)) a month" } ?? "No monthly limit").textStyle(.bodyStrong).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 3)
                }
                let steps = VStack(alignment: .leading, spacing: 4) {
                    Text("Ignitris may choose from").eyebrow(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    OfferSteps(steps: plan.steps, off: plan.off, limit: m.approvalOver, limitLabel: "Needs a yes", height: 116,
                               scaleTop: dearest, reserveHead: true)
                }
                if i > 0 { Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 16) }
                Group {
                    if narrow {
                        VStack(alignment: .leading, spacing: 16) { about; steps }
                    } else {
                        HStack(alignment: .top, spacing: 18) {
                            about.frame(width: 200 * min(scale, 1.2), alignment: .leading)
                            steps.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }
    }

    // 04

    private var auditTrail: some View {
        LivePanel(title: "Audit trail", index: "04") {
            Text(Format.plural(ws.state.log.count, "change", "changes")).eyebrow(Theme.muted).fixedSize()
                .help(model.record.map { "Every change is written down in order. Fingerprint of this setup: \(String($0.snapshotSHA256.prefix(12)))." } ?? "")
        } content: {
            ScrollView {
                Rail(entries: ws.state.log.reversed().map { e in
                    Rail.Entry(when: Format.when(e.at, now: .now).upperFirst, text: e.what, detail: e.who)
                }, lead: false)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollContentBackground(.hidden)
        }
    }
}

/// A program's offers as the steps of the drawing: every offer the gym could make, the ones it switched off as
/// outlines, and which one most people get today.
private struct LiveOfferPlan {
    let steps: [OfferSteps.Step]
    let off: Set<Int>
    /// What most people get today, in lower case.
    let today: String

    init(program p: Program, setup: GymSetup?) {
        if let setup, let ps = setup.programs.first(where: { $0.id == p.id }) {
            let all = setup.offers(p.id)
            let allowed = Set(setup.allowedOffers(ps).map(\.id))
            let todayID = setup.todayOffer(ps).id
            steps = all.map { .init(label: $0.label, cost: $0.cost, note: $0.id == todayID ? "Your usual offer" : allowed.contains($0.id) ? nil : "Switched off") }
            off = Set(all.indices.filter { !allowed.contains(all[$0].id) })
            today = setup.todayOffer(ps).label.lowercased()
        } else {
            steps = p.rungs.enumerated().map { i, r in .init(label: r.label, cost: r.cost, note: i == p.current ? "Your usual offer" : nil) }
            off = []
            today = p.rungs[safe: p.current]?.label.lowercased() ?? "no offer"
        }
    }
}

// MARK: A newer member list

struct ReimportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace
    /// Your file, then Import.
    @State private var step: Int

    init(ws: Workspace, startAt: Int = 0) {
        self.ws = ws
        _step = State(initialValue: startAt)
    }

    var body: some View {
        StepSheet(steps: ["Your file", "Import"], current: step, width: 780) {
            if step == 0 { file } else { ready }
        } foot: {
            HStack(spacing: 10) {
                Button("Cancel") { model.cancelReimport() }
                    .buttonStyle(StepQuietStyle(leads: true))
                    .keyboardShortcut(.cancelAction)
                Spacer(minLength: 0)
                if step > 0 { StepBackButton { step = 0 } }
                if step == 0 {
                    StepGoButton { step = 1 }.disabled(model.reimportPreview == nil)
                } else {
                    StepGoButton(title: model.reimportPreview.map { "Import \(Format.plural($0.members.count, "Member", "Members"))" } ?? "Import") {
                        model.confirmReimport()
                    }
                    .disabled(model.reimportPreview == nil)
                }
            }
        }
    }

    private var file: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeading(title: "Import a newer member list", sub: "Check Ignitris has read each column the right way.")
            StepScroll(max: 470) {
                if let t = model.reimportTable {
                    // Straight on the sheet, with no panel of its own round it: the sheet is the card. (In a panel
                    // the fields sat four boxes deep, and its words wrapped 36 points early.)
                    MemberFileCard(table: t, mapping: model.reimportMapping, preview: model.reimportPreview, locations: ws.meta.clubs,
                                   knownNames: ws.snapshot.setup.map { Array($0.clubNames.keys) },
                                   setColumn: { model.setReimportColumn($0, $1) },
                                   chooseAnother: { model.cancelReimport(); model.choosingNewerFile = true })
                }
            }
        }
    }

    private var ready: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeading(title: "Ready to import", sub: "Your earlier lists are kept. Ignitris shows the newest one.")
            HStack(spacing: 10) {
                ReimportCount(label: "In your list now", value: model.members.map { Format.int(Double($0.members.count)) } ?? "None")
                Glyph("arrow.right", size: 12 * scale).foregroundStyle(Theme.muted)
                ReimportCount(label: "In this file", value: model.reimportPreview.map { Format.int(Double($0.members.count)) } ?? "…", lit: true)
            }
            HStack(spacing: 8) {
                Glyph("lock", size: 11 * scale).foregroundStyle(Theme.muted)
                Text("Ignitris keeps only the columns it matches, never card details or notes.").font(.ig(12.5 * scale)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A count in the sheet's heading: how many members now, and how many in the file being read.
private struct ReimportCount: View {
    let label: String
    let value: String
    var lit = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).eyebrow(lit ? Theme.text.opacity(0.9) : Theme.muted)
            Numeral(value, style: .metric, tone: lit ? Theme.text : Theme.muted, rigid: true)
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(lit ? StepLook.chosen : StepLook.field, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(lit ? StepLook.chosenEdge : StepLook.fieldEdge, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}
