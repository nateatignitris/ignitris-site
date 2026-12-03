import SwiftUI
import IgnitrisCore

struct ApprovalsView: View {
    @Environment(AppModel.self) private var model
    let ws: Workspace
    @State private var confirmAll = false
    @State private var selection: ActionRow.ID?

    var body: some View {
        @Bindable var model = model
        let all = ws.actionRows
        let rows = all.filter { $0.status == model.approvalsFilter }
        let pending = all.filter { $0.status == .approval }.count
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(title: "Approvals",
                           lede: "Today’s decisions. Offers over \(Format.usd(ws.meta.approvalOver)) need a manager’s yes before the 10:00 send. The call list is \(model.vertical.customers) who asked to cancel online, with the offer to make.",
                           eyebrow: "Before the 10:00 send")
                HStack(spacing: 14) {
                    Segments(options: ActionStatus.allCases.map { s in (s, "\(s.label) · \(all.filter { $0.status == s }.count)") },
                             selection: $model.approvalsFilter)
                        .fixedSize()
                    Spacer()
                    if model.approvalsFilter == .approval && pending > 0 {
                        Button("Approve All \(pending)…") { confirmAll = true }.buttonStyle(.primaryAction)
                    }
                    if model.approvalsFilter == .call {
                        Button("Export Call List…") { Exporter.saveCallList(model) }
                    }
                    Button("Export CSV…") { Exporter.saveActionsCSV(model, filter: model.approvalsFilter) }
                }
                .controlSize(.large)
                Text(explainer(model.approvalsFilter)).textStyle(.label).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 32).padding(.top, 26).padding(.bottom, 16)

            Table(rows, selection: $selection) {
                TableColumn("Person") { r in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.person.name).textStyle(.bodyStrong)
                        Text("\(r.person.club) · \(r.person.contact)").textStyle(.small).foregroundStyle(Theme.muted)
                    }
                    .padding(.vertical, 5)
                }
                .width(min: 180, ideal: 210)
                TableColumn("Program") { r in Text(r.program.name).textStyle(.body) }.width(min: 90, ideal: 106)
                TableColumn("Offer") { r in
                    let rung = r.program.rungs[safe: r.given]
                    VStack(alignment: .leading, spacing: 1) {
                        Text(rung?.label ?? "—").textStyle(.body)
                        Text(Format.price(rung?.cost ?? 0)).textStyle(.small).foregroundStyle(Theme.muted)
                    }
                }
                .width(min: 170, ideal: 210)
                TableColumn("Chance") { r in Text(Format.pct((r.person.chances[safe: r.given] ?? 0) / 100, 0)).textStyle(.body) }
                    .width(min: 54, ideal: 60)
                TableColumn("Goes out") { r in Text(destination(r.action.dest)).textStyle(.label).foregroundStyle(Theme.muted) }
                    .width(min: 100, ideal: 120)
                TableColumn("Decision") { r in DecisionCell(model: model, ws: ws, row: r) }
                    .width(min: 180, ideal: 196)
            }
            .tableStyle(.inset(alternatesRowBackgrounds: false))
            .consoleTable()
            .contextMenu(forSelectionType: ActionRow.ID.self) { ids in
                if let id = ids.first, let r = rows.first(where: { $0.id == id }) {
                    Button("Show \(r.person.name)") { open(r) }
                }
            } primaryAction: { ids in
                if let id = ids.first, let r = rows.first(where: { $0.id == id }) { open(r) }
            }
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView(model.approvalsFilter == .approval ? "Nothing waiting for approval" : "Nothing here today",
                                           systemImage: "checkmark.circle",
                                           description: Text(model.approvalsFilter == .approval ? "Every offer over \(Format.usd(ws.meta.approvalOver)) has a decision." : ""))
                }
            }
        }
        .confirmationDialog("Approve all \(pending) offers?", isPresented: $confirmAll, titleVisibility: .visible) {
            Button("Approve All \(pending)") { model.approveAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They go out at 10:00. Each approval is recorded in your name in the audit trail.")
        }
    }

    private func open(_ r: ActionRow) {
        model.peopleFilter = PeopleFilter()
        model.personID = r.person.id
        model.go(.people)
    }

    private func destination(_ d: String) -> String {
        ["text": "Text at 10:00", "email": "Email at 10:00", "desk": "At the desk", "phone": "On the phone", "call": "Call by 12:00"][d] ?? d
    }

    private func explainer(_ s: ActionStatus) -> String {
        switch s {
        case .approval: "If nobody decides by 10:00, the best offer under \(Format.usd(ws.meta.approvalOver)) goes out instead. Double-click a row to see the person."
        case .call: "Call these \(model.vertical.customers) this morning and make the offer shown. If the offer is none, ask why and confirm the cancel."
        case .scheduled: "Decided and approved where needed. These go out at 10:00."
        case .delivered: "Already given today, at the desk or on the phone."
        }
    }
}

/// Lives inside a table row, so the model is passed in, not read from the environment: AppKit can update a row
/// that is animating out of the table after its environment is gone, and reading a missing model there crashes.
struct DecisionCell: View {
    let model: AppModel
    let ws: Workspace
    let row: ActionRow

    var body: some View {
        if row.status == .approval {
            HStack(spacing: 8) {
                Button("Approve") { model.approve(row.person) }.buttonStyle(.primaryAction)
                Button("Decline") { model.decline(row.person) }
            }
            .controlSize(.regular)
        } else if let d = row.decision {
            Text("\(d.approved ? "Approved" : "Declined") by \(d.by)").textStyle(.label).foregroundStyle(d.approved ? Theme.positive : Theme.negative)
        } else if row.approval == "approved" {
            Text("Approved").textStyle(.label).foregroundStyle(Theme.positive)
        } else {
            Text(row.status == .delivered ? "Given" : row.status == .call ? "To call" : "Scheduled").textStyle(.label).foregroundStyle(Theme.muted)
        }
    }
}
