import SwiftUI
import AppKit
import UniformTypeIdentifiers
import IgnitrisCore
import IgnitrisStore

// A gym that has just set up. Until its data reaches Ignitris every morning there are no offers or results
// to show, so it gets three honest screens: what's done and what's next, its members, and its setup.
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
                     summary: Format.plural(ws.meta.clubs.count, model.vertical.site, model.vertical.sites),
                     items: LiveScreen.allCases.map { NavItem(id: $0.rawValue, title: $0.title, icon: $0.icon) },
                     selected: model.liveScreen.rawValue,
                     select: { if let s = LiveScreen(rawValue: $0) { model.liveScreen = s } }) {
            LiveFooter(ws: ws)
        } detail: {
            switch model.liveScreen {
            case .start: LiveStartView(ws: ws)
            case .members: LiveMembersView(ws: ws)
            case .setup: LiveSetupView(ws: ws)
            }
        }
        .fileImporter(isPresented: $model.choosingNewerFile, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, .text]) { result in
            if case .success(let url) = result { model.chooseMemberFile(url, forSetup: false) }
        }
        .sheet(isPresented: Binding(get: { model.reimportTable != nil }, set: { if !$0 { model.cancelReimport() } })) {
            ReimportSheet(ws: ws)
        }
    }
}

/// At the foot of the sidebar on every screen: how far along the gym is, what comes next, and that its data does
/// not arrive on its own yet. Plain white throughout: the sheen stays with the one lit thing on the page.
struct LiveFooter: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace

    var body: some View {
        let steps = LaunchStep.all(ws, model)
        let done = steps.filter { $0.state == .done }.count
        let next = steps.first { $0.state == .next }
        VStack(alignment: .leading, spacing: 0) {
            Button { model.liveScreen = .start } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        EyebrowTick(height: 10).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                        Text("Next steps").eyebrow(Theme.text)
                        Spacer(minLength: 4)
                        Text("\(done) of \(steps.count)").eyebrow(Theme.muted).fixedSize()
                    }
                    LaunchTrack(steps: steps).frame(height: 30)
                    if let next {
                        (Text("Next: ").foregroundStyle(Theme.muted) + Text(next.title.lowerFirst).foregroundStyle(Theme.text))
                            .textStyle(.small)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open Getting started")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Getting started: \(done) of \(steps.count) done." + (next.map { " Next: \($0.title.lowerFirst)." } ?? ""))
            .accessibilityAddTraits(.isButton)
            Rectangle().fill(Theme.line).frame(height: 1)
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    StatusDot(color: Theme.caution, size: 6, hollow: true)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 0.5 }
                    Text("Daily data not connected").eyebrow(Theme.text.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: "clock").font(.system(size: 10.5 * scale)).foregroundStyle(Theme.muted)
                    Text(model.membersStoredAt.map { "Member list brought in \(Format.when($0, now: .now))" } ?? "Set up \(Format.when(ws.asOf, now: .now))")
                        .textStyle(.small).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(LinearGradient(colors: [.white.opacity(0.17), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom)))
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
                       detail: "\(Format.plural(m.clubs.count, model.vertical.site, model.vertical.sites)). Offers over \(Format.usd(m.approvalOver)) need \(m.approver ?? m.director)’s yes. \(control)% of people stay on today’s offer, so every gain is proven.",
                       action: .init(title: "See Setup") { model.liveScreen = .setup }),
        ]
        if let r = model.members {
            out.append(LaunchStep(id: 2, state: .done, glyph: "person.2.fill", title: "Your members are in",
                                  detail: "\(Format.plural(r.members.count, "member", "members")) from \(r.file), brought in \(model.membersStoredAt.map { Format.when($0, now: .now) } ?? "today").",
                                  action: .init(title: "Import a Newer List…") { model.choosingNewerFile = true }))
        } else {
            out.append(LaunchStep(id: 2, state: .next, glyph: "person.2.fill", title: "Bring in your member list",
                                  detail: "Export it from \(system) as a CSV file, then choose it here or drop it on the Ignitris icon in the Dock. You’ll see your members by \(model.vertical.site), and who has gone quiet.",
                                  action: .init(title: "Choose File…", primary: true) { model.choosingNewerFile = true }))
        }
        // Once the list is in, the connection is what comes next. It is the Ignitris team's to switch on.
        out.append(LaunchStep(id: 3, state: model.members == nil ? .later : .next, glyph: "link", title: "Connect \(system) directly",
                              detail: m.system == MemberSystem.mindbody.name
                                ? "Site ID \(m.siteID ?? "not added yet"). The Ignitris team switches this on with you: you approve it once inside Mindbody, then new data reaches Ignitris every morning."
                                : "The Ignitris team connects \(system) with you. Until then, import a newer member list whenever you want fresh numbers."))
        out.append(LaunchStep(id: 4, state: .later, glyph: "gift.fill", title: "First offers",
                              detail: "Once data arrives every morning, Ignitris starts choosing offers for \(audience(ws)), within your limits. It keeps \(control)% on today’s offer so every gain is proven."))
        return out
    }

    /// Who the gym's programs make offers to, as the end of a sentence.
    private static func audience(_ ws: Workspace) -> String {
        let names = ws.snapshot.programs.map { p -> String in
            switch p.id {
            case "intro": "new people"
            case "saves": "members who ask to cancel"
            case "winback": "former members"
            default: p.people
            }
        }
        switch names.count {
        case 0: return "your members"
        case 1: return names[0]
        default: return names.dropLast().joined(separator: ", for ") + " and for " + names[names.count - 1]
        }
    }
}

struct LiveStartView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    let ws: Workspace

    var body: some View {
        let m = ws.meta
        let setup = ws.snapshot.setup
        let first = (setup?.ownerName ?? m.director).split(separator: " ").first.map(String.init) ?? ""
        let steps = LaunchStep.all(ws, model)
        let done = steps.filter { $0.state == .done }.count
        GeometryReader { geo in
            let width = max(560, min(geo.size.width, 1240) - 56)
            let narrow = width < 860 * min(scale, 1.25)
            // Under the steps: the gym's own numbers on tiles, or its members once a list is in.
            let below = (model.members == nil ? (narrow ? 300 : 148) : (narrow ? 250 : 196)) * scale + 18
            // The steps take whatever height is left, so the whole page is on one screen when the window has room.
            let spare = (geo.size.height - 24 - 24 - 18 - 96 * scale - below - LaunchSequence.head - LaunchSequence.foot) / CGFloat(max(steps.count, 1))
            let rowHeight = min(132 * scale, max(0, spare))
            let compact = spare < (narrow ? 132 : 112) * scale
            Page {
                HStack(alignment: .center, spacing: 24) {
                    PageHeader(title: first.isEmpty ? "You’re set up" : "You’re set up, \(first)",
                               lede: "\(m.workspace) is ready for its data. Here is what’s done, and what comes next.",
                               eyebrow: "Getting started")
                    LaunchGauge(done: done, of: steps.count)
                }
                LaunchSequence(steps: steps, width: width, rowHeight: rowHeight, compact: compact) { model.openSample() }
                if let r = model.members {
                    MemberSummary(ws: ws, read: r, width: width)
                } else {
                    LiveRuleTiles(ws: ws, columns: narrow ? 2 : 4)
                }
            }
        }
    }
}

/// How far along the gym is: a ring, the count set large, and what it counts.
private struct LaunchGauge: View {
    let done: Int
    let of: Int
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 13) {
            RingGauge(share: Double(done) / Double(max(of, 1)), size: 48 * min(scale, 1.2), line: 4.5, tone: Theme.positive) {
                Image(systemName: "flag.checkered").font(.system(size: 13 * min(scale, 1.2), weight: .semibold)).foregroundStyle(Theme.muted)
            }
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Numeral("\(done)", style: .bigMetric, rigid: true)
                Text("of \(of) done").textStyle(.body).foregroundStyle(Theme.muted).fixedSize()
            }
        }
        .padding(.leading, 10).padding(.trailing, 18).padding(.vertical, 6)
        .glass(radius: 20)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) of \(of) done")
    }
}

/// The steps in the sidebar, very small: four slabs in a row. Done is solid with a green edge, the next has a
/// bright white edge, and the ones that come later are outlines.
private struct LaunchTrack: View {
    let steps: [LaunchStep]

    var body: some View {
        Canvas { ctx, size in
            let n = steps.count
            guard n > 0 else { return }
            let pitch = min(size.width / CGFloat(n), 50)
            let side = min(pitch * 0.5, (size.height - 6) / 1.24)
            let thick = side * 0.24
            let y = (size.height + thick) / 2
            func centre(_ i: Int) -> CGPoint { CGPoint(x: pitch * (CGFloat(i) + 0.5), y: y) }
            var link = Path()
            for i in 1..<max(n, 1) { link.move(to: centre(i - 1)); link.addLine(to: centre(i)) }
            ctx.stroke(link, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            for (i, step) in steps.enumerated() {
                Iso.draw(IsoSlab(center: centre(i), side: side, height: thick, look: step.state == .later ? .wire : .solid,
                                 edge: step.state == .done ? Theme.positive : step.state == .next ? .white : nil, vents: false), in: &ctx)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The steps: a stack of slabs, one per step, with each step written out on a note beside its slab. A step that
/// is done is solid, the next one is lit, and the ones that come later are outlines.
private struct LaunchSequence: View {
    let steps: [LaunchStep]
    /// The width of the card.
    let width: CGFloat
    /// Rows are at least this tall, so the card can fill the window.
    var rowHeight: CGFloat = 0
    /// Each step's number, name and state on one line, and less room around the rows.
    var compact = false
    let openSample: () -> Void
    @Environment(\.textScale) private var scale

    /// The strips above and below the rows. The stack needs both to stand in.
    static let head: CGFloat = 46
    static let foot: CGFloat = 50

    var body: some View {
        let narrow = width < 860 * min(scale, 1.25)
        let stackWidth = narrow ? max(170, width * 0.26) : compact ? min(320, max(230, width * 0.28)) : min(372, max(240, width * 0.33))
        let head = (compact ? Self.head - 6 : Self.head) * scale, foot = (compact ? Self.foot - 6 : Self.foot) * scale
        HStack(spacing: 0) {
            LaunchStack(steps: steps, head: head, foot: foot)
                .frame(width: stackWidth)
                .frame(maxHeight: .infinity)
                .background {
                    ZStack {
                        Theme.well.opacity(0.5)
                        DrawingGrid(pitch: 40, strength: 0.9)
                    }
                }
            VStack(spacing: 0) {
                HStack(spacing: 9) {
                    EyebrowTick()
                    Text("Next steps").eyebrow(Theme.muted)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 14).padding(.trailing, 22)
                .frame(height: head)
                ForEach(steps) { step in
                    // Every row is as tall as the tallest, so the slabs can stand level with their rows.
                    ZStack {
                        ForEach(steps) { LaunchRow(step: $0, narrow: narrow, compact: compact).hidden() }
                        LaunchRow(step: step, narrow: narrow, compact: compact)
                    }
                    .frame(minHeight: rowHeight)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { sample; Spacer(minLength: 0) }
                    VStack(alignment: .leading, spacing: 2) { sample }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 14).padding(.trailing, 22)
                .frame(minHeight: foot)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .panel()
    }

    @ViewBuilder private var sample: some View {
        HStack(spacing: 8) {
            Image(systemName: "testtube.2").font(.system(size: 12 * scale)).foregroundStyle(Theme.muted)
            Text("Want to see Ignitris with a year of results?").textStyle(.label).foregroundStyle(Theme.muted).fixedSize()
        }
        Button("Open the Sample Gym", action: openSample).buttonStyle(.quietAction).fixedSize()
    }
}

/// One step, written out on a note: its number and state, what it is, and its button. The next step's note is
/// lighter than the rest and carries the sheen bar.
private struct LaunchRow: View {
    let step: LaunchStep
    var narrow = false
    /// Less room above and below, for when the steps share the screen with other things.
    var compact = false

    var body: some View {
        let next = step.state == .next, later = step.state == .later
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        HStack(alignment: .center, spacing: 0) {
            // The end of the hairline that runs in from the step's slab.
            Rectangle().fill(.white.opacity(next ? 0.8 : later ? 0.2 : 0.4)).frame(width: 14, height: 1)
            HStack(alignment: .center, spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 1.5).fill(.white.opacity(later ? 0.12 : 0.3))
                    if next { SheenBar(width: 3) }
                }
                .frame(width: 3)
                .padding(.vertical, compact ? 12 : 15)
                VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                    // Done steps tick themselves off in order, one after the next.
                    let number = HStack(spacing: 8) {
                        CheckRing(mark: step.state == .done ? .done : next ? .next : .later, size: 17, delay: Double(step.id - 1) * 0.16)
                        Text(String(format: "%02d", step.id)).eyebrow(Theme.muted)
                    }
                    let chip = Chip(text: step.state == .done ? "Done" : next ? "Next" : "Later",
                                    color: step.state == .done ? Theme.positive : next ? Theme.text : Theme.neutral, hollow: later)
                    let title = Text(step.title).textStyle(.title).foregroundStyle(later ? Theme.text.opacity(0.78) : Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if compact && !narrow {
                        // One line: the number, what it is, and its state.
                        HStack(alignment: .center, spacing: 10) { number; title; chip }
                    } else {
                        HStack(spacing: 10) { number; chip }
                        title
                    }
                    Text(step.detail.keepAmountsTogether).textStyle(narrow ? .label : .body).foregroundStyle(Theme.muted)
                        .frame(maxWidth: 640, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if narrow, let a = step.action { button(a).padding(.top, 4) }
                }
                .padding(.leading, 14).padding(.vertical, compact ? 10 : 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !narrow, let a = step.action { button(a).padding(.leading, 16) }
            }
            .padding(.leading, 12).padding(.trailing, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(shape.fill(.white.opacity(next ? 0.085 : 0.032)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(next ? 0.24 : 0.1), .white.opacity(0.035)], startPoint: .top, endPoint: .bottom)))
        }
        .padding(.trailing, 14).padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private func button(_ a: LaunchStep.Action) -> some View {
        Button(a.title, action: a.run)
            .buttonStyle(a.primary ? ConsoleButtonStyle.primaryAction : ConsoleButtonStyle.secondaryAction)
            .controlSize(.large)
            .fixedSize()
    }
}

/// The picture of the steps: one slab per step, each standing level with its row, with a hairline running from
/// the slab to the row.
private struct LaunchStack: View {
    let steps: [LaunchStep]
    let head: CGFloat
    let foot: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let n = steps.count
            guard n > 0 else { return }
            let row = (size.height - head - foot) / CGFloat(n)
            let left: CGFloat = 18, lead: CGFloat = 30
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
                               look: step.state == .done ? .solid : step.state == .next ? .lit : .wire,
                               glyph: .symbol(step.glyph), edge: step.state == .done ? Theme.positive : nil)
            }
            // Furthest first: the lowest slab is drawn first so the ones above overlap it.
            for i in stride(from: n - 1, through: 0, by: -1) {
                Iso.draw(slabs[i], in: &ctx)
                if i > 0 { Iso.connect(IsoSlab(center: slabs[i - 1].center, side: s, height: 0), slabs[i], in: &ctx) }
            }
            for (i, step) in steps.enumerated() {
                let mid = head + row * (CGFloat(i) + 0.5)
                let from = x + s * Iso.cx + 5
                let alpha: Double = step.state == .next ? 0.8 : step.state == .later ? 0.2 : 0.4
                ctx.stroke(Path(roundedRect: CGRect(x: from, y: mid - 3.5, width: 7, height: 7), cornerRadius: 1),
                           with: .color(.white.opacity(min(1, alpha + 0.3))), lineWidth: 1)
                var line = Path()
                line.move(to: CGPoint(x: from + 7, y: mid)); line.addLine(to: CGPoint(x: size.width, y: mid))
                ctx.stroke(line, with: .color(.white.opacity(alpha)), lineWidth: 1)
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

    var body: some View {
        let m = ws.meta
        let s = ws.snapshot.setup
        let control = Int(((ws.snapshot.programs.first?.controlShare ?? 0.2) * 100).rounded())
        let months = s?.stayMonths ?? 12
        let worth = StatTile(label: "A new member is worth", value: Format.usd(s?.newMemberValue ?? (m.joiningFee + m.dues * Double(months))),
                             detail: m.joiningFee > 0 ? "\(Format.price(m.joiningFee)) joining fee, then \(Format.plural(months, "month", "months")) at \(Format.price(m.dues))."
                                                      : "\(Format.plural(months, "month", "months")) at \(Format.price(m.dues)).",
                             tone: Theme.butter, icon: "person.badge.plus") {
            LiveWorthBar(fee: m.joiningFee, dues: m.dues, months: months).padding(.top, 10)
        }
        let yes = StatTile(label: "Needs a yes", value: "Over \(Format.usd(m.approvalOver))",
                           detail: "\(m.approver ?? m.director) decides before a bigger offer goes out.", tone: Theme.tangerine, icon: "checkmark.seal")
        let kept = StatTile(label: "Kept on today’s offer", value: "\(control)%",
                            detail: "Of people, chosen at random, so every gain is proven.", tone: Theme.lime, icon: "dice") {
            InkBar(share: Double(control) / 100).padding(.top, 10)
        }
        let fee = StatTile(label: "Ignitris’s fee", value: Format.pct(m.feeShare, 0),
                           detail: "Of the extra money it proves. Nothing is owed until a gain is proven.", tone: Theme.lilac, icon: "creditcard")
        Group {
            if columns >= 4 {
                HStack(spacing: 14) { worth; yes; kept; fee }
            } else {
                VStack(spacing: 14) {
                    HStack(spacing: 14) { worth; yes }.fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 14) { kept; fee }.fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What a new member is worth, as blocks of ink on its tile: one for the joining fee, then one for each month
/// of dues a member usually stays.
private struct LiveWorthBar: View {
    let fee: Double
    let dues: Double
    let months: Int

    var body: some View {
        Canvas { ctx, size in
            let total = fee + dues * Double(months)
            guard dues > 0, total > 0, months > 0 else { return }
            let gap: CGFloat = months > 36 ? 1 : 2
            let blocks = months + (fee > 0 ? 1 : 0)
            let usable = size.width - gap * CGFloat(blocks - 1)
            var x: CGFloat = 0
            if fee > 0 {
                let w = max(2, usable * CGFloat(fee / total))
                ctx.fill(Path(roundedRect: CGRect(x: x, y: 0, width: w, height: size.height), cornerRadius: 2), with: .color(Theme.ink.opacity(0.85)))
                x += w + gap
            }
            let w = (size.width - x - gap * CGFloat(months - 1)) / CGFloat(months)
            for _ in 0..<months {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: 0, width: max(1, w), height: size.height), cornerRadius: 2), with: .color(Theme.ink.opacity(0.3)))
                x += w + gap
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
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
            let new = m.status != .ended && (m.joined.map { $0 >= freshCut } ?? false)
            if gone { quiet += 1 }
            if new { fresh += 1 }
            if m.status != .ended {
                let name = m.club.isEmpty ? "No location" : m.club
                var p = by[name] ?? Place(name: name, known: m.club.isEmpty || clubs.contains { $0.caseInsensitiveCompare(name) == .orderedSame })
                p.members += 1
                if gone { p.quiet += 1 }
                if new { p.fresh += 1 }
                by[name] = p
            }
            if m.status == .active || m.status == .unknown, let d = m.lastVisit.flatMap({ clock.parse($0) }) {
                bands[Self.band(max(0, clock.daysBetween(d, now)))] += 1
            }
        }
        places = by.values.sorted { $0.members != $1.members ? $0.members > $1.members : $0.name < $1.name }
    }

    /// "Riverside 117 · Old Mill 67", with the rest counted when there are many.
    var placesLine: String {
        let shown = places.prefix(3).map { "\($0.name) \(Format.int(Double($0.members)))" }
        let more = places.count - shown.count
        return (shown + (more > 0 ? ["\(more) more"] : [])).joined(separator: " · ")
    }
}

/// A count on a tile: solid colour in black ink for the numbers that matter most, graphite glass for the rest.
/// Laid out like the shared StatTile, so tiles of both kinds line up in a row; `compact` sets the caption and
/// the number on one line, for a strip that must stay short.
private struct LiveTile<Extra: View>: View {
    let label: String
    let value: String
    var detail: String? = nil
    /// nil is graphite glass.
    var tone: Color? = Theme.butter
    var icon: String? = nil
    var compact = false
    /// Chosen: a plain white edge.
    var on = false
    @ViewBuilder var extra: Extra
    @Environment(\.textScale) private var scale

    var body: some View {
        let radius: CGFloat = compact ? 18 : 20
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let ink = tone == nil ? Theme.text : Theme.ink
        let soft = tone == nil ? Theme.muted : Theme.ink.opacity(0.76)
        let caption = Text(label).textStyle(.eyebrow).textCase(.uppercase).foregroundStyle(tone == nil ? Theme.muted : Theme.ink.opacity(0.78))
            .fixedSize(horizontal: false, vertical: true)
        let words = detail.map {
            Text($0.keepAmountsTogether).font(.system(size: 11.5 * scale, weight: .medium)).foregroundStyle(soft)
                .fixedSize(horizontal: false, vertical: true)
        }
        let mark = icon.map {
            Image(systemName: $0).font(.system(size: 11.5 * min(scale, 1.2), weight: .bold)).foregroundStyle(on ? (tone ?? Theme.ink) : ink.opacity(0.8))
                .frame(width: 26 * min(scale, 1.2), height: 26 * min(scale, 1.2))
                .background(on ? ink.opacity(0.9) : ink.opacity(0.1), in: Circle())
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
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: compact ? .leading : .topLeading)
        .background {
            if let tone {
                shape.fill(tone)
                    .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0)], startPoint: .topLeading, endPoint: .center)))
                    .shadow(color: tone.opacity(on ? 0.3 : 0.16), radius: on ? 22 : 18, y: 8)
            }
        }
        .modifier(LiveTileGlass(glass: tone == nil, radius: radius))
        .overlay(shape.strokeBorder(.white.opacity(on ? 0.95 : tone == nil ? 0 : 0.35), lineWidth: on ? 2 : 0.75))
        .contentShape(shape)
    }
}

extension LiveTile where Extra == EmptyView {
    init(label: String, value: String, detail: String? = nil, tone: Color? = Theme.butter, icon: String? = nil, compact: Bool = false, on: Bool = false) {
        self.init(label: label, value: value, detail: detail, tone: tone, icon: icon, compact: compact, on: on) { EmptyView() }
    }
}

private struct LiveTileGlass: ViewModifier {
    let glass: Bool
    let radius: CGFloat
    func body(content: Content) -> some View {
        if glass { content.panel(radius: radius) } else { content }
    }
}

/// A thin bar filled to `share` (0…1), in white or in a status colour.
private struct LiveHairBar: View {
    let share: Double
    var tone: Color = Theme.text.opacity(0.8)
    var height: CGFloat = 4
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.1))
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
        LiveTile(label: "In your member list", value: Format.int(Double(facts.total)), detail: facts.placesLine, tone: nil, compact: compact)
            .accessibilityElement(children: .combine)
    }
}

/// Gone quiet, on the butter tile. It is a button: it shows only those members, and again shows everyone.
private struct LiveQuietTile: View {
    let count: Int
    /// The members it is counted among: active, or not sure.
    let of: Int
    var on = false
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            LiveTile(label: "Gone quiet", value: Format.int(Double(count)),
                     detail: on ? "Shown in the list. Click to show everyone." : "No visit in \(MemberFacts.quietDays) days or more.",
                     tone: Theme.butter, icon: on ? "checkmark" : "line.3.horizontal.decrease", compact: compact, on: on) {
                if !compact { InkBar(share: of > 0 ? Double(count) / Double(of) : 0).padding(.top, 10) }
            }
        }
        .buttonStyle(.plain)
        .help(on ? "Show every member" : "Show only members who have gone quiet")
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

    var body: some View {
        let facts = MemberFacts(read: read, clubs: ws.meta.clubs, now: Date())
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                EyebrowTick()
                Text("Your members").eyebrow(Theme.muted)
                Rectangle().fill(Theme.line).frame(height: 1)
                Text(read.file).textStyle(.small).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                    .layoutPriority(1)
            }
            .padding(.top, 6)
            LiveMemberBand(facts: facts, compact: false) { model.membersQuietOnly = true; model.liveScreen = .members }
            HStack(spacing: 10) {
                Button("See All Members") { model.membersQuietOnly = false; model.liveScreen = .members }
                if facts.hasVisits && facts.quiet > 0 {
                    Button("See Who’s Gone Quiet") { model.membersQuietOnly = true; model.liveScreen = .members }
                }
            }
            .controlSize(.large)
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
                    ctx.stroke(pads, with: .color(.white.opacity(0.08)), lineWidth: 1)
                    ctx.stroke(link, with: .color(.white.opacity(0.18)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    if let hub = plan.hub {
                        ctx.stroke(Iso.footprint(side: side * 1.4, corner: side * 0.32, at: hub), with: .color(.white.opacity(0.2)), lineWidth: 1)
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
                    ctx.stroke(pads, with: .color(.white.opacity(0.09)), lineWidth: 1)
                    ctx.stroke(link, with: .color(.white.opacity(hasFile ? 0.5 : 0.3)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    for sp in spots { Iso.draw(sp.slab, in: &ctx) }
                    // A small square where each line crosses from one part to the next, as on a wiring drawing.
                    for i in 1..<3 {
                        let a = spots[i - 1].slab.center, b = spots[i].slab.center
                        let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                        ctx.fill(Path(CGRect(x: m.x - 3.5, y: m.y - 3.5, width: 7, height: 7)), with: .color(Theme.page))
                        ctx.stroke(Path(roundedRect: CGRect(x: m.x - 3.5, y: m.y - 3.5, width: 7, height: 7), cornerRadius: 1),
                                   with: .color(.white.opacity(0.7)), lineWidth: 1)
                    }
                    for sp in spots {
                        Iso.leader(from: CGPoint(x: sp.slab.center.x, y: sp.plate.y + plate / 2),
                                   to: CGPoint(x: sp.slab.center.x, y: sp.slab.center.y - sp.slab.height), in: &ctx)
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
            let width = max(520, min(geo.size.width, 1240) - 56)
            let wide = width >= 860 * min(scale, 1.25)
            // The card takes most of the window; what is left shows the first rows of the list to come.
            let card = min(470, max(340 * min(scale, 1.2), geo.size.height - 96 * scale - 24 - 18 - 18 - 196))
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
        LiveDataPath(system: .init(name: system, caption: "Member records"), file: .init(name: "CSV file", caption: "Not chosen yet"),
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
            LiveStepRail(steps: ["In \(system), export your client list as a CSV file.",
                                 "Choose it below, or drop it on the Ignitris icon in the Dock.",
                                 "Check the columns Ignitris matched, then import."])
                .padding(.top, 8)
            Button(action: choose) {
                HStack(spacing: 8) { Image(systemName: "doc.badge.plus"); Text("Choose Your Member List…") }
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
                .background(.white.opacity(0.022))
                Rectangle().fill(Theme.line).frame(height: 1)
                Canvas { ctx, size in
                    let bar = Color.white.opacity(0.085)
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
                                ctx.fill(box(x, y - 8, w * vary(k) * 0.8, 8), with: .color(.white.opacity(0.13)))
                                ctx.fill(box(x, y + 8, w * vary(k + 3), 5), with: .color(.white.opacity(0.06)))
                            case "Status":
                                ctx.stroke(Path(roundedRect: CGRect(x: x, y: y - 10, width: min(w * 0.8, 74), height: 20), cornerRadius: 10),
                                           with: .color(.white.opacity(0.1)), lineWidth: 1)
                                ctx.fill(Path(ellipseIn: CGRect(x: x + 8, y: y - 3, width: 6, height: 6)), with: .color(.white.opacity(0.16)))
                            case "Days since":
                                ctx.fill(box(x, y, 16, 8), with: .color(.white.opacity(0.13)))
                                ctx.fill(box(x + 26, y, min(w - 30, 60), 4), with: .color(.white.opacity(0.06)))
                                ctx.fill(box(x + 26, y, min(w - 30, 60) * (vary(k) - 0.4), 4), with: .color(.white.opacity(0.18)))
                            default:
                                ctx.fill(box(x, y, w * vary(k), 7), with: .color(bar))
                            }
                            x += w + 12
                        }
                        var rule = Path()
                        rule.move(to: CGPoint(x: 14, y: CGFloat(r + 1) * row)); rule.addLine(to: CGPoint(x: size.width - 14, y: CGFloat(r + 1) * row))
                        ctx.stroke(rule, with: .color(.white.opacity(0.06)), lineWidth: 1)
                        r += 1
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .panel()
        .mask(LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white.opacity(0.7), location: 0.45), .init(color: .clear, location: 1)],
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
            HStack(alignment: .top, spacing: 14) {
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
                    filters(facts, filter: filter, count: rows.count, oneRow: (beside ? geo.size.width - panel - 14 : geo.size.width) - 56 >= 700 * scale)
                    list(rows, facts: facts)
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                if beside {
                    LiveMemberRead(facts: facts, picked: chosen, quietOnly: $model.membersQuietOnly)
                        .frame(width: panel)
                        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                }
            }
            .padding(.leading, 28).padding(.trailing, beside ? 14 : 28).padding(.top, 24).padding(.bottom, 14)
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
        let total = StatChip(value: Format.int(Double(count)),
                             label: filter.isOn ? "of \(Format.plural(facts.total, "member", "members"))" : (count == 1 ? "member" : "members"))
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
                Image(systemName: "magnifyingglass").font(.system(size: 20 * scale, weight: .light)).foregroundStyle(Theme.muted)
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
                Text(Format.int(Double(days))).textStyle(.bodyStrong).foregroundStyle(quiet ? Theme.butter : Theme.text)
                    .frame(minWidth: 26 * scale, alignment: .trailing).fixedSize()
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.1))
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

/// A menu that reads as a soft pill, the same as the filters on People. What it filters by is its accessibility name.
private struct LiveMenuChip<Content: View>: View {
    let title: String
    let value: String
    let on: Bool
    @ViewBuilder var content: Content
    @State private var hover = false
    @Environment(\.textScale) private var scale

    var body: some View {
        Menu {
            content.pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 7) {
                if on { Circle().fill(Theme.text).frame(width: 5, height: 5) }
                Text(value).textStyle(.label).foregroundStyle(on ? Theme.text : Theme.text.opacity(0.82)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8 * scale, weight: .bold)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 12).padding(.vertical, 7.5)
            .background(Capsule().fill(.white.opacity(on ? 0.14 : hover ? 0.1 : 0.055)))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(on ? 0.34 : 0.17), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom)))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hover = $0 }
        .accessibilityLabel("\(title): \(value)")
    }
}

/// A filter that is on or off, as the same soft pill.
private struct LiveToggleChip: View {
    let title: String
    @Binding var isOn: Bool
    @State private var hover = false
    @Environment(\.textScale) private var scale

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 7) {
                ZStack {
                    Circle().strokeBorder(.white.opacity(isOn ? 0 : 0.4), lineWidth: 1)
                    if isOn {
                        Circle().fill(Theme.text)
                        Image(systemName: "checkmark").font(.system(size: 6.5 * scale, weight: .black)).foregroundStyle(Theme.ink)
                    }
                }
                .frame(width: 12 * scale, height: 12 * scale)
                Text(title).textStyle(.label).foregroundStyle(isOn ? Theme.text : Theme.text.opacity(0.82)).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 7.5)
            .background(Capsule().fill(.white.opacity(isOn ? 0.14 : hover ? 0.1 : 0.055)))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(isOn ? 0.34 : 0.17), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom)))
            .contentShape(Capsule())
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
                        InkBar(share: facts.total > facts.left ? Double(facts.fresh) / Double(facts.total - facts.left) : 0).padding(.top, 10)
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
                Text(facts.hasVisits ? "Taller means more members. The yellow top is the share gone quiet."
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
                Numeral(Format.int(Double(facts.total)), style: .hero, rigid: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(facts.total == 1 ? "member in your list" : "members in your list").textStyle(.label).foregroundStyle(Theme.text)
                    Text("across \(Format.plural(facts.places.count, site, sites))").textStyle(.small).foregroundStyle(Theme.muted)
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
                     Part(label: "Frozen", count: facts.frozen, tone: Theme.text, hollow: true),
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
                        Capsule().fill(p.hollow ? p.tone.opacity(p.label == "Frozen" ? 0.4 : 0.22) : p.tone.opacity(0.9))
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
        .panel(radius: 18)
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
        .panel(radius: 18)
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
            let width = max(560, min(geo.size.width, 1240) - 56)
            // Bigger text needs the room sooner.
            let narrow = width < 900 * scale
            let left = ((width - 16) * 0.52).rounded()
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
                        offers(narrow: false).frame(width: ((width - 16) * 0.66).rounded())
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
                Numeral(Format.int(Double(read.members.count)), style: .bigMetric, rigid: true).padding(.top, 2)
                if m.members > 0, m.members != read.members.count {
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
            Text(m.clubs.count == 1 ? site : sites).eyebrow(Theme.muted)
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
                    HStack(alignment: .top, spacing: 14) {
                        numbers.frame(width: 190 * min(scale, 1.2), alignment: .leading)
                        field.frame(maxWidth: .infinity, minHeight: 210, maxHeight: .infinity)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background { DrawingGrid(pitch: 40, strength: 0.8) }
            .well(radius: 16)
            .padding(.top, 16)
        }
    }

    // 02

    private func data(width: CGFloat) -> some View {
        let m = ws.meta
        let r = model.members
        return LivePanel(title: "Your data", index: "02") {
            Chip(text: "Daily data not connected", color: Theme.caution, hollow: true)
        } content: {
            LiveDataPath(system: .init(name: m.system ?? "Your system", caption: "Member records"),
                         file: .init(name: "Member list", caption: r.map { Format.plural($0.members.count, "member", "members") } ?? "Not added yet"),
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
                        Image(systemName: "arrow.left").font(.system(size: 9 * scale, weight: .bold)).foregroundStyle(Theme.muted)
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
                    Text("Today’s offer").eyebrow(Theme.muted).padding(.top, 14)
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
            steps = all.map { .init(label: $0.label, cost: $0.cost, note: $0.id == todayID ? "Today’s offer" : allowed.contains($0.id) ? nil : "Switched off") }
            off = Set(all.indices.filter { !allowed.contains(all[$0].id) })
            today = setup.todayOffer(ps).label.lowercased()
        } else {
            steps = p.rungs.enumerated().map { i, r in .init(label: r.label, cost: r.cost, note: i == p.current ? "Today’s offer" : nil) }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 9) {
                        EyebrowTick()
                        Text("Member list").eyebrow(Theme.muted)
                    }
                    Text("Import a newer member list").textStyle(.pageTitle).foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Your earlier lists are kept. Ignitris shows the newest one.").textStyle(.body).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                if let now = model.members {
                    HStack(alignment: .center, spacing: 14) {
                        ReimportCount(label: "In your list now", value: Format.int(Double(now.members.count)))
                        Image(systemName: "arrow.right").font(.system(size: 12 * scale, weight: .semibold)).foregroundStyle(Theme.muted)
                        ReimportCount(label: "In this file", value: model.reimportPreview.map { Format.int(Double($0.members.count)) } ?? "…", lit: true)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .glass(radius: 18)
                    .fixedSize()
                }
            }
            .padding(.horizontal, 26).padding(.top, 26).padding(.bottom, 20)
            Rectangle().fill(Theme.line).frame(height: 1)
            ScrollView {
                if let t = model.reimportTable {
                    MemberFileCard(table: t, mapping: model.reimportMapping, preview: model.reimportPreview, locations: ws.meta.clubs,
                                   setColumn: { model.setReimportColumn($0, $1) },
                                   chooseAnother: { model.cancelReimport(); model.choosingNewerFile = true })
                        .padding(20)
                        .panel()
                        .padding(.horizontal, 22).padding(.vertical, 20)
                }
            }
            .scrollContentBackground(.hidden)
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack(spacing: 10) {
                Image(systemName: "lock").font(.system(size: 11 * scale)).foregroundStyle(Theme.muted)
                Text("Ignitris keeps only the columns it matches.").textStyle(.label).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Cancel") { model.cancelReimport() }.keyboardShortcut(.cancelAction).fixedSize()
                Button(model.reimportPreview.map { "Import \(Format.plural($0.members.count, "Member", "Members"))" } ?? "Import") { model.confirmReimport() }
                    .buttonStyle(.primaryAction)
                    .disabled(model.reimportPreview == nil)
                    .fixedSize()
            }
            .controlSize(.large)
            .padding(.horizontal, 22).padding(.vertical, 16)
            .background(.white.opacity(0.025))
        }
        .frame(width: 820, height: 680)
        .background(ConsoleGround(glow: true, grid: 40))
    }
}

/// A count in the sheet's heading: how many members now, and how many in the file being read.
private struct ReimportCount: View {
    let label: String
    let value: String
    var lit = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).eyebrow(lit ? Theme.text.opacity(0.9) : Theme.muted)
            Numeral(value, style: .metric, tone: lit ? Theme.text : Theme.muted, rigid: true)
        }
        .accessibilityElement(children: .combine)
    }
}
