import SwiftUI
import UniformTypeIdentifiers
import IgnitrisCore
import IgnitrisStore

// A gym that has just set up. Until its data reaches Ignitris every morning there are no offers or results
// to show, so it gets three honest screens: what's done and what's next, its members, and its setup.

struct LiveMainView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        @Bindable var model = model
        ConsoleShell(workspace: ws.meta.workspace,
                     summary: "Your gym · \(Format.plural(ws.meta.clubs.count, "location", "locations"))",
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

struct LiveFooter: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                StatusDot(color: Theme.signal, size: 6, hollow: true)
                Text("Daily data not connected").eyebrow(Theme.muted)
            }
            HStack(spacing: 7) {
                Image(systemName: "clock").font(.system(size: 10.5)).foregroundStyle(Theme.faint)
                Text(model.membersStoredAt.map { "Members read \(Format.when($0, now: .now))" } ?? "Set up \(Format.when(ws.asOf, now: .now))")
                    .textStyle(.small).foregroundStyle(Theme.faint)
            }
        }
    }
}

// MARK: Getting started

struct LiveStartView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        let m = ws.meta
        let setup = ws.snapshot.setup
        let system = m.system ?? "your system"
        let control = Int(((ws.snapshot.programs.first?.controlShare ?? 0.2) * 100).rounded())
        let first = (setup?.ownerName ?? m.director).split(separator: " ").first.map(String.init) ?? ""
        let done = model.members == nil ? 1 : 2
        Page(maxWidth: 1100) {
            PageHeader(title: first.isEmpty ? "Getting started" : "Welcome, \(first)",
                       lede: "\(m.workspace) is set up. Here is what’s done, and what comes next.",
                       eyebrow: "Getting started")
            Panel(title: "Launch sequence", index: "01") {
                Text("\(done) of 4 done").eyebrow(Theme.muted)
            } content: {
                VStack(spacing: 0) {
                    StartRow(number: 1, state: .done, title: "Your gym is set up",
                             detail: "\(Format.plural(m.clubs.count, "location", "locations")). Offers over \(Format.usd(m.approvalOver)) need \(m.approver ?? m.director)’s yes. \(control)% of people stay on today’s offers so the gain is proven.") {
                        Button("See Setup") { model.liveScreen = .setup }
                    }
                    if let r = model.members {
                        StartRow(number: 2, state: .done, title: "Your members are in",
                                 detail: "\(Format.plural(r.members.count, "member", "members")) from \(r.file), \(model.membersStoredAt.map { Format.when($0, now: .now) } ?? "today").") {
                            Button("Import a Newer List…") { model.choosingNewerFile = true }
                        }
                    } else {
                        StartRow(number: 2, state: .next, title: "Bring in your member list",
                                 detail: "Export it from \(system) as a CSV file, then choose it here or drop it on the Ignitris icon in the Dock. You’ll see your members by location, and who has gone quiet.") {
                            Button("Choose File…") { model.choosingNewerFile = true }.buttonStyle(.primaryAction)
                        }
                    }
                    StartRow(number: 3, state: .later, title: "Connect \(system) directly",
                             detail: m.system == MemberSystem.mindbody.name
                                ? "Site ID \(m.siteID ?? "not added yet"). The Ignitris team switches this on with you: you approve it once inside Mindbody, then new data reaches Ignitris every morning."
                                : "The Ignitris team connects \(system) with you. Until then, import a newer member list whenever you want fresh numbers.") {
                        EmptyView()
                    }
                    StartRow(number: 4, state: .later, title: "First offers", last: true,
                             detail: "Once data arrives every morning, Ignitris starts choosing \(programList) within your limits, and keeps \(control)% on today’s offers so every gain is measured.") {
                        EmptyView()
                    }
                }
            }
            if let r = model.members { MemberSummary(ws: ws, read: r) }
            HStack(spacing: 10) {
                Image(systemName: "testtube.2").font(.system(size: 12)).foregroundStyle(Theme.faint)
                Text("Want to see Ignitris with a year of results?").textStyle(.label).foregroundStyle(Theme.muted)
                Button("Open the Sample Gym") { model.openSample() }.buttonStyle(.quietAction)
            }
            .padding(.top, 2)
        }
    }

    private var programList: String {
        let names = ws.snapshot.programs.map { $0.name.lowercased() }
        switch names.count {
        case 0: return "offers"
        case 1: return names[0]
        default: return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        }
    }
}

/// One step of getting started: a numbered marker on a rail, what it is, and what to do.
struct StartRow<Action: View>: View {
    enum State { case done, next, later }
    let number: Int
    let state: State
    let title: String
    var last = false
    let detail: String
    @ViewBuilder var action: Action

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 0) {
                marker
                if !last {
                    Rectangle().fill(state == .done ? Theme.positive.opacity(0.35) : Theme.line).frame(width: 1).frame(maxHeight: .infinity)
                }
            }
            .frame(width: 26)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 10) {
                        Text(String(format: "%02d", number)).eyebrow(state == .later ? Theme.faint : Theme.accent)
                        Text(state == .done ? "Done" : state == .next ? "Next" : "Later")
                            .eyebrow(state == .done ? Theme.positive : state == .next ? Theme.accent : Theme.faint)
                    }
                    Text(title).textStyle(.heading).foregroundStyle(state == .later ? Theme.muted : Theme.text)
                    Text(detail.keepAmountsTogether).textStyle(.label).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                action.fixedSize()
            }
            .padding(.bottom, last ? 0 : 20)
        }
    }

    @ViewBuilder private var marker: some View {
        ZStack {
            switch state {
            case .done:
                Circle().fill(Theme.positive.opacity(0.14))
                Circle().strokeBorder(Theme.positive.opacity(0.8), lineWidth: 1)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.positive)
            case .next:
                Circle().fill(Theme.ember.opacity(0.14))
                Circle().strokeBorder(Theme.ember, lineWidth: 1)
                StatusDot(color: Theme.ember, size: 7)
            case .later:
                Circle().strokeBorder(Theme.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
            }
        }
        .frame(width: 26, height: 26)
    }
}

/// What the member list shows, before any offers: how many, where, and who has gone quiet.
struct MemberSummary: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let read: MemberRead

    var body: some View {
        let now = Date()
        let cutoff = MemberRead.cutoff(now, days: 14)
        let byClub = read.byClub
        let quiet = read.quietCount(asOf: now)
        Panel(title: "Member list", index: "02") {
            Text(read.file).eyebrow(Theme.faint).lineLimit(1)
        } content: {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 0) {
                    Metric(label: "Active", value: Format.int(Double(read.count(.active))),
                           detail: read.count(.unknown) > 0 ? "Plus \(Format.int(Double(read.count(.unknown)))) Ignitris isn’t sure about" : "Paying members today")
                    Divider().padding(.horizontal, 18)
                    Metric(label: "Frozen", value: Format.int(Double(read.count(.frozen))), detail: "Paused, still members")
                    Divider().padding(.horizontal, 18)
                    Metric(label: "Left", value: Format.int(Double(read.count(.ended))), detail: "Past members in the list")
                    Divider().padding(.horizontal, 18)
                    if read.hasVisits {
                        Metric(label: "Gone quiet", value: Format.int(Double(quiet)),
                               detail: "No visit in 14 days or more. Visits usually drop weeks before someone cancels.",
                               tone: quiet > 0 ? Theme.caution : nil)
                    } else {
                        Metric(label: "Gone quiet", value: "—", detail: "Needs a list with last visits")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Rectangle().fill(Theme.line).frame(height: 1)
                Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 0) {
                    GridRow {
                        Text("Location").eyebrow(Theme.faint)
                        Text("Members").eyebrow(Theme.faint).gridColumnAlignment(.trailing)
                        Text("Gone quiet").eyebrow(Theme.faint).gridColumnAlignment(.trailing)
                        Text("Share quiet").eyebrow(Theme.faint)
                    }
                    .padding(.bottom, 8)
                    ForEach(byClub, id: \.club) { row in
                        let q = read.members.reduce(0) { $0 + ($1.club == row.club || (row.club == "No location" && $1.club.isEmpty) ? (MemberRead.isQuiet($1, cutoff: cutoff) ? 1 : 0) : 0) }
                        let share = row.count > 0 ? Double(q) / Double(row.count) : 0
                        GridRow {
                            HStack(spacing: 8) {
                                StatusDot(color: Theme.signal.opacity(0.8), size: 5)
                                Text(row.club).textStyle(.body).foregroundStyle(Theme.text)
                                if row.club != "No location", !ws.meta.clubs.contains(where: { $0.caseInsensitiveCompare(row.club) == .orderedSame }) {
                                    Text("Not in your setup").eyebrow(Theme.caution)
                                }
                            }
                            Text(Format.int(Double(row.count))).textStyle(.data).foregroundStyle(Theme.text)
                            Text(read.hasVisits ? Format.int(Double(q)) : "—").textStyle(.data).foregroundStyle(q > 0 ? Theme.caution : Theme.text)
                            HStack(spacing: 10) {
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.06))
                                    Capsule().fill(Theme.caution.opacity(0.85))
                                        .frame(width: max(2, 140 * min(1, share * 2.5)))
                                        .shadow(color: Theme.caution.opacity(0.5), radius: 3)
                                }
                                .frame(width: 140, height: 4)
                                Text(read.hasVisits && row.count > 0 ? Format.pct(share) : "—").textStyle(.data).foregroundStyle(Theme.muted)
                                    .frame(width: 54, alignment: .trailing)
                            }
                        }
                        .padding(.vertical, 8)
                        if row.club != byClub.last?.club {
                            Rectangle().fill(Theme.line).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                        }
                    }
                }
                HStack(spacing: 10) {
                    if read.hasVisits && quiet > 0 {
                        Button("See Who’s Gone Quiet") { model.membersQuietOnly = true; model.liveScreen = .members }
                            .buttonStyle(.primaryAction)
                    }
                    Button("See All Members") { model.membersQuietOnly = false; model.liveScreen = .members }
                }
                .controlSize(.large)
            }
        }
    }
}

// MARK: Members

/// What the Members page shows before a list is brought in: how to get one, in three plain steps.
private struct NoMembersYet: View {
    let system: String
    let choose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(Theme.brand.opacity(0.14)).frame(width: 120, height: 120).blur(radius: 30)
                Image(systemName: "person.2.fill").font(.system(size: 26, weight: .medium))
                    .foregroundStyle(LinearGradient(colors: [Theme.brandLight, Theme.brand], startPoint: .top, endPoint: .bottom))
                    .frame(width: 64, height: 64)
                    .background(Theme.brand.opacity(0.12), in: Circle())
                    .overlay(Circle().strokeBorder(Theme.brandLight.opacity(0.3)))
            }
            .frame(height: 96)
            Text("No member list yet").textStyle(.title).foregroundStyle(Theme.text).padding(.top, 8)
            Text("Once it’s in, you’ll see everyone by location, and who hasn’t been in for a while.")
                .textStyle(.body).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            VStack(alignment: .leading, spacing: 12) {
                HowTo(n: 1, text: "In \(system), export your client list as a CSV file.")
                HowTo(n: 2, text: "Choose it below, or drop it on the Ignitris icon in the Dock.")
                HowTo(n: 3, text: "Check the columns Ignitris matched, then import.")
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
            .padding(.top, 22)
            Button(action: choose) {
                HStack(spacing: 8) { Image(systemName: "doc.badge.plus"); Text("Choose Your Member List…") }
                    .frame(minWidth: 240)
            }
            .buttonStyle(.primaryAction).controlSize(.large)
            .padding(.top, 22)
            Note(text: "Ignitris keeps only the columns it matches. Card details and notes are never kept.", icon: "lock")
                .padding(.top, 16)
        }
        .padding(32)
        .frame(maxWidth: 560)
        .panel(radius: 18)
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    private struct HowTo: View {
        let n: Int
        let text: String
        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("0\(n)").eyebrow(Theme.signal)
                Text(text).textStyle(.body).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct MemberRow: Identifiable, Hashable {
    let id: Int
    let name: String
    let contact: String
    let club: String
    let status: String
    let plan: String
    let joined: String
    let joinedSort: String
    let lastVisit: String
    let lastVisitSort: String
    let daysSince: String
    let daysSinceSort: Int
    let quiet: Bool
}

struct LiveMembersView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    @State private var query = ""
    @State private var club = "all"
    @State private var status = "all"
    @State private var sort = [KeyPathComparator(\MemberRow.name)]

    var body: some View {
        @Bindable var model = model
        if let read = model.members {
            let rows = self.rows(read)
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 18) {
                    PageHeader(title: "Members", lede: "From \(read.file), imported \(model.membersStoredAt.map { Format.when($0, now: .now) } ?? "earlier"). Ignitris keeps only the columns it matched.",
                               eyebrow: "Member list") {
                        Button("Import a Newer List…") { model.choosingNewerFile = true }.controlSize(.large)
                    }
                    HStack(spacing: 12) {
                        ConsoleField(prompt: "Search by name, email or phone", text: $query, icon: "magnifyingglass")
                            .frame(maxWidth: 300)
                        Picker("Location", selection: $club) {
                            Text("All locations").tag("all")
                            ForEach(read.byClub, id: \.club) { Text($0.club).tag($0.club) }
                        }
                        .labelsHidden().frame(width: 180)
                        Picker("Status", selection: $status) {
                            Text("Any status").tag("all")
                            ForEach(MemberStatus.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
                        }
                        .labelsHidden().frame(width: 150)
                        if read.hasVisits {
                            Tick(isOn: $model.membersQuietOnly, label: "Gone quiet only").fixedSize()
                        }
                        Spacer()
                        Text(Format.plural(rows.count, "member", "members")).eyebrow(Theme.muted)
                    }
                }
                .padding(.horizontal, 32).padding(.top, 26).padding(.bottom, 16)
                Table(rows, sortOrder: $sort) {
                    TableColumn("Name", value: \.name) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).textStyle(.bodyStrong).foregroundStyle(Theme.text)
                            if !r.contact.isEmpty { Text(r.contact).textStyle(.small).foregroundStyle(Theme.faint) }
                        }
                        .padding(.vertical, 3)
                    }
                    .width(min: 200, ideal: 260)
                    TableColumn("Location", value: \.club) { r in Text(r.club).textStyle(.body).foregroundStyle(Theme.text) }
                    TableColumn("Status", value: \.status) { r in
                        HStack(spacing: 7) {
                            StatusDot(color: r.status == MemberStatus.active.label ? Theme.positive : r.status == MemberStatus.frozen.label ? Theme.signal : Theme.faint, size: 6)
                            Text(r.status).textStyle(.body).foregroundStyle(Theme.text)
                        }
                    }
                    .width(min: 80, ideal: 100)
                    TableColumn("Membership", value: \.plan) { r in Text(r.plan).textStyle(.body).foregroundStyle(Theme.muted).lineLimit(1) }
                    TableColumn("Joined", value: \.joinedSort) { r in Text(r.joined).textStyle(.data).foregroundStyle(Theme.muted) }
                        .width(min: 90, ideal: 110)
                    TableColumn("Last visit", value: \.lastVisitSort) { r in
                        Text(r.lastVisit).textStyle(.data).foregroundStyle(r.quiet ? Theme.caution : Theme.text)
                    }
                    .width(min: 90, ideal: 110)
                    TableColumn("Days since", value: \.daysSinceSort) { r in
                        Text(r.daysSince).textStyle(.data).foregroundStyle(r.quiet ? Theme.caution : Theme.text)
                    }
                    .width(min: 70, ideal: 90)
                }
                .consoleTable()
            }
        } else {
            Page {
                PageHeader(title: "Members", lede: "Bring in your member list to see your members here.", eyebrow: "Member list")
                NoMembersYet(system: ws.meta.system ?? "your member system") { model.choosingNewerFile = true }
            }
        }
    }

    private func rows(_ read: MemberRead) -> [MemberRow] {
        let now = Date()
        let clock = WallClock(dayShift: 0)
        let cutoff = MemberRead.cutoff(now, days: 14)
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        func shown(_ iso: String?) -> String { iso.flatMap { clock.parse($0) }.map { Format.dayMaybeYear($0, now: now) } ?? "" }
        let out = read.members.compactMap { m -> MemberRow? in
            if club != "all", (m.club.isEmpty ? "No location" : m.club) != club { return nil }
            if status != "all", m.status.rawValue != status { return nil }
            let quiet = MemberRead.isQuiet(m, cutoff: cutoff)
            if model.membersQuietOnly, !quiet { return nil }
            if !q.isEmpty, !m.name.lowercased().contains(q), !m.email.lowercased().contains(q), !m.phone.contains(q) { return nil }
            let days = m.lastVisit.flatMap { clock.parse($0) }.map { clock.daysBetween($0, now) }
            return MemberRow(id: m.id, name: m.name, contact: [m.email, m.phone].filter { !$0.isEmpty }.joined(separator: " · "),
                             club: m.club.isEmpty ? "—" : m.club, status: m.status.label, plan: m.plan,
                             joined: shown(m.joined), joinedSort: m.joined ?? "", lastVisit: shown(m.lastVisit), lastVisitSort: m.lastVisit ?? "",
                             daysSince: days.map { Format.int(Double($0)) } ?? "", daysSinceSort: days ?? -1, quiet: quiet)
        }
        return out.sorted(using: sort)
    }
}

// MARK: Your setup

struct LiveSetupView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        let m = ws.meta
        let s = ws.snapshot.setup
        Page(maxWidth: 1100) {
            PageHeader(title: "Your setup",
                       lede: "Saved \(Format.dayYear(ws.asOf)) at \(Format.clock(ws.asOf)). It is part of your audit trail and can’t be changed without it showing.",
                       eyebrow: "Configuration") {
                Button("Run Setup Again…") { model.startSetup(from: s) }.controlSize(.large)
                    .help("Starts a new workspace from these answers. This one, and its audit trail, are kept.")
            }
            HStack(alignment: .top, spacing: 16) {
                Panel(title: "Your gym", index: "01") {
                    Fact(label: "Business", value: m.workspace)
                    Fact(label: "Set up by", value: s.map { "\($0.ownerName), \($0.role)" } ?? m.director)
                    Fact(label: m.clubs.count == 1 ? "Location" : "Locations", value: m.clubs.joined(separator: ", "))
                    Fact(label: "Members", value: "About \(Format.int(Double(m.members)))")
                    Fact(label: "Monthly dues", value: Format.price(m.dues))
                    Fact(label: "Joining fee", value: Format.price(m.joiningFee))
                    if let s { Fact(label: "A member usually stays", value: Format.plural(s.stayMonths, "month", "months")) }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                Panel(title: "Your data", index: "02") {
                    Fact(label: "Member records", value: m.system ?? "—")
                    if let id = m.siteID { Fact(label: "Mindbody Site ID", value: id) }
                    if let r = model.members {
                        Fact(label: "Member list", value: r.file)
                        ForEach(MemberField.allCases.filter { r.columns[$0.rawValue] != nil }) { f in
                            Fact(label: f.label, value: "from “\(r.columns[f.rawValue] ?? "")”")
                        }
                    } else {
                        Fact(label: "Member list", value: "Not added yet")
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .fixedSize(horizontal: false, vertical: true)
            Panel(title: "Offers and limits", index: "03") {
                ForEach(ws.snapshot.programs) { p in
                    let budget = m.budgets?[p.id]
                    Fact(label: p.name,
                         value: "Today: \(p.rungs[safe: p.current]?.label.lowercased() ?? "no offer"). May choose: \(p.rungs.map { $0.label.lowercased() }.joined(separator: ", ")). \(budget.map { "Up to \(Format.usd($0)) a month." } ?? "No monthly limit.")")
                    Rectangle().fill(Theme.line).frame(height: 1)
                }
                Fact(label: "Bigger offers", value: "Over \(Format.usd(m.approvalOver)) need \(m.approver ?? m.director)’s yes")
                Fact(label: "Kept on today’s offers", value: "\(Int(((ws.snapshot.programs.first?.controlShare ?? 0.2) * 100).rounded()))% of people, chosen at random")
                Fact(label: "Ignitris’s fee", value: "\(Format.pct(m.feeShare, 0)) of the extra money it proves")
            }
            Panel(title: "Change log", index: "04") {
                if let rec = model.record {
                    Text("Fingerprint \(rec.snapshotSHA256.prefix(12))").eyebrow(Theme.faint).textSelection(.enabled)
                }
            } content: {
                ForEach(Array(ws.state.log.reversed().enumerated()), id: \.element.id) { i, e in
                    if i > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(Format.when(e.at, now: .now)).textStyle(.data).foregroundStyle(Theme.faint).frame(width: 150, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(e.what.keepAmountsTogether).textStyle(.body).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                            Text(e.who).textStyle(.small).foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(.vertical, 10)
                }
            }
        }
    }
}

// MARK: A newer member list

struct ReimportSheet: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Member list").eyebrow(Theme.accent)
                Text("Import a newer member list").textStyle(.title).foregroundStyle(Theme.text)
                Text("Your earlier lists are kept. Ignitris shows the newest one.").textStyle(.body).foregroundStyle(Theme.muted)
            }
            .padding(24)
            Rectangle().fill(Theme.line).frame(height: 1)
            ScrollView {
                if let t = model.reimportTable {
                    MemberFileCard(table: t, mapping: model.reimportMapping, preview: model.reimportPreview, locations: ws.meta.clubs,
                                   setColumn: { model.setReimportColumn($0, $1) },
                                   chooseAnother: { model.cancelReimport(); model.choosingNewerFile = true })
                        .padding(24)
                }
            }
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack(spacing: 10) {
                Spacer()
                Button("Cancel") { model.cancelReimport() }.keyboardShortcut(.cancelAction)
                Button(model.reimportPreview.map { "Import \(Format.plural($0.members.count, "Member", "Members"))" } ?? "Import") { model.confirmReimport() }
                    .buttonStyle(.primaryAction)
                    .disabled(model.reimportPreview == nil)
            }
            .controlSize(.large)
            .padding(20)
        }
        .frame(width: 820, height: 680)
        .background(ConsoleGround(glow: false))
    }
}
