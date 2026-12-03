import SwiftUI
import IgnitrisCore

struct PersonRow: Identifiable {
    let id: String
    let person: Person
    let name: String
    let club: String
    let program: String
    let offer: String
    let chance: Double
    let status: PersonStatus
    let statusLabel: String
    let last: Date
}

struct PeopleView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    @State private var sort = [KeyPathComparator(\PersonRow.last, order: .reverse)]

    var body: some View {
        @Bindable var model = model
        let rows = filtered.sorted(using: sort)
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 16) {
                    PageHeader(title: "People", lede: "Everyone Ignitris has decided for or is about to, and the control group kept on today’s rule. Select a person to see their offer and why.",
                               eyebrow: "Everyone in play")
                    FilterBar(ws: ws, filter: $model.peopleFilter, count: rows.count)
                }
                .padding(.horizontal, 32).padding(.top, 26).padding(.bottom, 16)

                Table(rows, selection: $model.personID, sortOrder: $sort) {
                    TableColumn("Name", value: \.name) { r in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.name).textStyle(.bodyStrong)
                            Text(r.person.contact).textStyle(.small).foregroundStyle(Theme.muted)
                        }
                        .padding(.vertical, 4)
                    }
                    .width(min: 170, ideal: 200)
                    TableColumn(model.vertical.site.upperFirst, value: \.club) { r in Text(r.club).textStyle(.body) }
                        .width(min: 86, ideal: 100)
                    TableColumn("Program", value: \.program) { r in Text(r.program).textStyle(.body) }
                        .width(min: 90, ideal: 106)
                    TableColumn("Offer", value: \.offer) { r in
                        Text(r.offer).textStyle(.body).foregroundStyle(r.person.isIgnitris ? .primary : Theme.muted)
                    }
                    .width(min: 140, ideal: 180)
                    TableColumn("Chance", value: \.chance) { r in Text(Format.pct(r.chance / 100, 0)).textStyle(.body) }
                        .width(min: 54, ideal: 60)
                    TableColumn("Status", value: \.statusLabel) { r in Chip(text: r.status.label, color: Theme.statusColor(r.status.kind)) }
                        .width(min: 130, ideal: 150)
                    TableColumn("Last activity", value: \.last) { r in Text(Format.when(r.last, now: .now)).textStyle(.label).foregroundStyle(Theme.muted) }
                        .width(min: 100, ideal: 120)
                }
                .tableStyle(.inset(alternatesRowBackgrounds: false))
                .consoleTable()
                .overlay {
                    if rows.isEmpty {
                        ContentUnavailableView("No one matches", systemImage: "person.crop.circle.badge.questionmark",
                                               description: Text("Try a different search or clear the filters."))
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)

            // The selected person, in a plain side panel. (SwiftUI's .inspector mislays this screen on macOS 26.)
            if let id = model.personID, let p = ws.people[id] {
                Rectangle().fill(Theme.line).frame(width: 1)
                VStack(spacing: 0) {
                    HStack {
                        Text("Person").eyebrow(Theme.faint)
                        Spacer()
                        Button { model.personID = nil } label: { Label("Close", systemImage: "xmark") }
                            .keyboardShortcut(.cancelAction)
                            .help("Close (Esc)")
                    }
                    .padding(.horizontal, 16).padding(.top, 12)
                    PersonDetail(ws: ws, person: p).id(p.id)
                }
                .frame(width: 420)
                .frame(maxHeight: .infinity, alignment: .top)
                .glassColumn()
            }
        }
    }

    private var filtered: [PersonRow] {
        let f = model.peopleFilter
        let q = f.query.trimmingCharacters(in: .whitespaces).lowercased()
        return ws.snapshot.people.compactMap { p -> PersonRow? in
            guard let prog = ws.programs[p.program] else { return nil }
            let st = ws.status(p)
            if f.program != "all", p.program != f.program { return nil }
            if f.group != "all", p.group != f.group { return nil }
            if f.status != "all", st.kind.rawValue != f.status { return nil }
            if f.club != "all", p.club != f.club { return nil }
            if !q.isEmpty, !(p.name.lowercased().contains(q) || p.club.lowercased().contains(q) || p.contact.contains(q)) { return nil }
            let g = ws.given(p)
            return PersonRow(id: p.id, person: p, name: p.name, club: p.club, program: prog.name,
                             offer: prog.rungs[safe: g]?.label ?? "—", chance: p.chances[safe: g] ?? p.p0,
                             status: st, statusLabel: st.label, last: ws.clock.at(p.last))
        }
    }
}

struct FilterBar: View {
    let ws: Workspace
    @Binding var filter: PeopleFilter
    let count: Int
    @Environment(AppModel.self) private var model

    // The search box sits in a row whose layout never changes, so typing (which brings up Clear Filters) can't
    // rebuild it and take the cursor away mid-word.
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ConsoleField(prompt: "Search by name, \(model.vertical.site) or phone", text: $filter.query, icon: "magnifyingglass")
                    .frame(maxWidth: 340)
                Spacer(minLength: 14)
                Text(Format.plural(count, "person", "people")).eyebrow(Theme.muted)
                Button("Clear Filters") { filter = PeopleFilter() }
                    .opacity(filter != PeopleFilter() ? 1 : 0)
                    .disabled(filter == PeopleFilter())
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { pickers }
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10) { pickers } }
            }
        }
        .labelsHidden()
        .controlSize(.large)
    }

    @ViewBuilder private var pickers: some View {
        Picker("Program", selection: $filter.program) {
            Text("All programs").tag("all")
            ForEach(ws.snapshot.programs) { p in Text(p.name).tag(p.id) }
        }
        .fixedSize()
        Picker("Group", selection: $filter.group) {
            Text("Both groups").tag("all")
            Text("Decided by Ignitris").tag("ignitris")
            Text("Today’s rule").tag("control")
        }
        .fixedSize()
        Picker("Status", selection: $filter.status) {
            Text("Any status").tag("all")
            Text("Not decided yet").tag("waiting")
            Text("In progress").tag("open")
            Text("Succeeded").tag("won")
            Text("Didn’t").tag("lost")
        }
        .fixedSize()
        Picker(model.vertical.site.upperFirst, selection: $filter.club) {
            Text("All \(model.vertical.sites)").tag("all")
            ForEach(ws.meta.clubs, id: \.self) { Text($0).tag($0) }
        }
        .fixedSize()
    }

}

// MARK: One person

struct PersonDetail: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let person: Person
    @State private var changing = false

    var body: some View {
        let p = person
        let prog = ws.programs[p.program]
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(p.name).textStyle(.title)
                    Text("\(p.contact) · \(p.club) · \(prog?.name ?? p.program)").textStyle(.label).foregroundStyle(Theme.muted)
                    HStack(spacing: 8) {
                        Chip(text: ws.status(p).label, color: Theme.statusColor(ws.status(p).kind))
                        Chip(text: p.isIgnitris ? "Decided by Ignitris" : "Today’s rule (comparison)", color: p.isIgnitris ? Theme.accent : Theme.neutral)
                    }
                    .padding(.top, 4)
                }

                if let prog { OfferBlock(ws: ws, person: p, prog: prog, changing: $changing) }
                if let prog { Ladder(ws: ws, person: p, prog: prog) }
                Reasons(person: p)
                VStack(alignment: .leading, spacing: 6) {
                    Text("How sensitive to price").textStyle(.heading)
                    Text(p.sens.level).textStyle(.bodyStrong)
                    ForEach(p.sens.why, id: \.self) { Text("• \($0)").textStyle(.body).foregroundStyle(Theme.muted) }
                }
                Timeline(ws: ws, person: p)
            }
            .padding(22)
        }
        .sheet(isPresented: $changing) {
            if let prog { ChangeOfferSheet(ws: ws, person: p, prog: prog) }
        }
    }
}

struct OfferBlock: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    let person: Person
    let prog: Program
    @Binding var changing: Bool

    var body: some View {
        let g = ws.given(person)
        let rung = prog.rungs[safe: g]
        let ap = ws.approval(of: person)
        VStack(alignment: .leading, spacing: 10) {
            Text("Offer").textStyle(.heading)
            HStack(alignment: .firstTextBaseline) {
                Text(rung?.label ?? "—").textStyle(.bodyStrong)
                Spacer()
                Text(Format.price(rung?.cost ?? 0)).textStyle(.bodyStrong)
            }
            if let dest = ws.actionByPerson[person.id]?.dest {
                Text(where_(dest)).textStyle(.label).foregroundStyle(Theme.muted)
            }
            if let o = ws.state.overrides[person.id] {
                Note(text: "Changed by \(o.by): \(o.reason)", icon: "pencil.circle")
            }
            if ap == "pending" {
                VStack(alignment: .leading, spacing: 10) {
                    Text("This offer is over \(Format.usd(ws.meta.approvalOver)), so it waits for a manager’s yes. If nobody decides by 10:00, \(prog.rungs[safe: ws.fallbackRung(person)]?.label.lowercased() ?? "the best smaller offer") goes out instead.")
                        .textStyle(.label).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button("Approve") { model.approve(person) }.buttonStyle(.primaryAction)
                        Button("Decline") { model.decline(person) }
                    }
                    .controlSize(.large)
                }
                .padding(14)
                .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            } else if let ap, let d = ws.state.approvals[person.id] {
                Note(text: "\(ap == "approved" ? "Approved" : "Declined") by \(d.by), \(Format.when(d.at, now: .now)).", icon: ap == "approved" ? "checkmark.circle" : "xmark.circle")
            } else if ap == "approved" || ap == "declined" {
                Note(text: ap == "approved" ? "Approved." : "Declined.", icon: "checkmark.circle")
            }
            if ws.canChange(person) {
                Button("Change Offer…") { changing = true }.controlSize(.large)
            } else if !person.isIgnitris {
                Note(text: "People in the comparison group always get today’s offer. That’s what makes the result fair.")
            }
        }
    }

    private func where_(_ dest: String) -> String {
        ["text": "Sent by text at 10:00", "email": "Sent by email at 10:00", "desk": "Shown at the front desk",
         "phone": "Offered on the phone", "call": "On the call list, by 12:00"][dest] ?? dest
    }
}

/// Every offer, the chance under it, and what it's worth after its cost.
struct Ladder: View {
    let ws: Workspace
    let person: Person
    let prog: Program

    var body: some View {
        let s = ws.settings(prog)
        let given = ws.given(person)
        VStack(alignment: .leading, spacing: 10) {
            Text("Chance under each offer").textStyle(.heading)
            Text("Worth after cost = chance × (\(Format.usd(s.value)) − the offer’s cost). Ignitris picks the highest.")
                .textStyle(.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                    let c = person.chances[safe: k] ?? 0
                    let worth = c / 100 * (s.value - r.cost)
                    GridRow {
                        Image(systemName: k == given ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(k == given ? Theme.accent : Theme.faint)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.label).textStyle(k == given ? .bodyStrong : .body)
                            if k == person.best { Text("Best value").textStyle(.small).foregroundStyle(Theme.positive) }
                        }
                        Text(Format.pct(c / 100, 1)).textStyle(.body).gridColumnAlignment(.trailing)
                        Text(Format.usd(worth, 2)).textStyle(.body).foregroundStyle(Theme.muted).gridColumnAlignment(.trailing)
                    }
                }
            }
        }
    }
}

struct Reasons: View {
    let person: Person
    var body: some View {
        let maxPts = max(1, person.signals.map { abs($0.points) }.max() ?? 1)
        VStack(alignment: .leading, spacing: 10) {
            Text("Why").textStyle(.heading)
            Text("What moved the chance with no offer to \(Format.pct(person.p0 / 100, 0)), in points.").textStyle(.small).foregroundStyle(Theme.muted)
            ForEach(person.signals, id: \.self) { s in
                HStack(spacing: 10) {
                    Text(s.text).textStyle(.body).frame(maxWidth: .infinity, alignment: .leading)
                    GeometryReader { g in
                        Capsule().fill(s.points >= 0 ? Theme.positive.opacity(0.7) : Theme.negative.opacity(0.7))
                            .frame(width: max(3, g.size.width * abs(s.points) / maxPts), height: 7)
                            .frame(maxHeight: .infinity, alignment: .center)
                    }
                    .frame(width: 70, height: 16)
                    Text((s.points > 0 ? "+" : s.points < 0 ? Format.minus : "") + Format.num(abs(s.points)))
                        .textStyle(.bodyStrong).frame(width: 36, alignment: .trailing)
                }
            }
        }
    }
}

struct Timeline: View {
    let ws: Workspace
    let person: Person
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Timeline").textStyle(.heading)
            ForEach(Array(person.timeline.enumerated()), id: \.offset) { _, e in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(Format.when(ws.clock.at(e.t), now: .now)).textStyle(.small).foregroundStyle(Theme.muted).frame(width: 110, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e.text.keepAmountsTogether).textStyle(.body).fixedSize(horizontal: false, vertical: true)
                        Text(e.source).textStyle(.small).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
    }
}

struct ChangeOfferSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let ws: Workspace
    let person: Person
    let prog: Program
    @State private var choice: Int
    @State private var reason = ""

    init(ws: Workspace, person: Person, prog: Program) {
        self.ws = ws; self.person = person; self.prog = prog
        _choice = State(initialValue: ws.given(person))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Change \(person.name)’s offer").textStyle(.title)
            Text("Staff know things Ignitris doesn’t. Your change and your reason go in the audit trail.").textStyle(.body).foregroundStyle(Theme.muted)
            Picker("", selection: $choice) {
                ForEach(Array(prog.rungs.enumerated()), id: \.offset) { k, r in
                    Text("\(r.label) · \(Format.price(r.cost)) · \(Format.pct((person.chances[safe: k] ?? 0) / 100, 0)) chance").textStyle(.body).tag(k)
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            VStack(alignment: .leading, spacing: 6) {
                Text("Reason").textStyle(.bodyStrong)
                TextField("For example: already agreed this at the desk", text: $reason).textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Change Offer") {
                    model.changeOffer(person, to: choice, reason: reason.trimmingCharacters(in: .whitespaces))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.primaryAction)
                .disabled(reason.trimmingCharacters(in: .whitespaces).isEmpty || choice == ws.given(person))
            }
            .controlSize(.large)
        }
        .padding(28)
        .frame(width: 520)
    }
}
