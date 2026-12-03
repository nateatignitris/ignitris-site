import SwiftUI
import Observation
import IgnitrisCore
import IgnitrisStore

enum Screen: String, CaseIterable, Identifiable, Hashable {
    case today, programs, people, approvals, data, report
    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "Today"
        case .programs: "Programs"
        case .people: "People"
        case .approvals: "Approvals"
        case .data: "Data"
        case .report: "Report"
        }
    }

    var icon: String {
        switch self {
        case .today: "sun.horizon"
        case .programs: "chart.line.uptrend.xyaxis"
        case .people: "person.2"
        case .approvals: "checkmark.seal"
        case .data: "externaldrive.connected.to.line.below"
        case .report: "doc.text"
        }
    }

    var key: KeyEquivalent { KeyEquivalent(Character(String((Screen.allCases.firstIndex(of: self) ?? 0) + 1))) }
}

struct PeopleFilter: Equatable {
    var query = ""
    var program = "all"
    var group = "all"
    var status = "all"
    var club = "all"
}

struct Problem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// Everything the window shows, and every change a person can make. Changes go to the ledger first;
/// the screen only updates once the ledger has them.
@MainActor
@Observable
final class AppModel {
    enum Phase { case loading, ready, failed(String) }

    var phase: Phase = .loading
    var screen: Screen = .today
    var programID = "intro"
    var personID: Person.ID?
    var approvalsFilter: ActionStatus = .approval
    var peopleFilter = PeopleFilter()
    var problem: Problem?
    var toast: String?
    var textSize: TextSize {
        didSet { UserDefaults.standard.set(textSize.rawValue, forKey: "textSize") }
    }

    private(set) var store: Store?
    private(set) var record: WorkspaceRecord?
    private(set) var workspace: Workspace?
    private(set) var ledger: LedgerCheck?
    private var toastTask: Task<Void, Never>?

    /// Who changes are recorded as.
    let actor: String = {
        let n = NSFullUserName().trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "You" : n
    }()

    init() {
        textSize = TextSize(rawValue: UserDefaults.standard.integer(forKey: "textSize")) ?? .standard
    }

    var vertical: Vertical { Vertical.named(record?.vertical ?? "fitness") }
    var isSample: Bool { record?.isSample ?? true }

    /// The real time. Everything written to the audit trail is stamped with it. A sample workspace's data is
    /// moved so its morning load is never later than this.
    var now: Date { Date() }

    static var dataDirectory: URL { Store.defaultDirectory }
    static var backupsDirectory: URL { Store.defaultDirectory.appendingPathComponent("Backups", isDirectory: true) }

    // MARK: Loading

    func load() {
        do {
            let store = try Store(url: Self.dataDirectory.appendingPathComponent("Ignitris.sqlite"))
            let rec = try store.activeWorkspace() ?? createSample(in: store)
            try open(rec, in: store)
            store.backupIfDue(to: Self.backupsDirectory)
        } catch {
            phase = .failed(String(describing: error))
        }
    }

    private func open(_ rec: WorkspaceRecord, in store: Store) throws {
        let snap = try store.snapshot(for: rec)
        let shift = rec.isSample ? WallClock.shift(asOf: snap.meta.asOf, now: Date()) : rec.dayShift
        var ws = Workspace(snapshot: snap, clock: WallClock(dayShift: shift))
        ws.replay(try store.records(for: rec))
        self.store = store
        record = rec
        workspace = ws
        ledger = try store.verify(rec)
        if ws.programs[programID] == nil { programID = snap.programs.first?.id ?? "" }
        phase = .ready
    }

    private func createSample(in store: Store) throws -> WorkspaceRecord {
        let data = try Self.sampleData()
        let snap = try Snapshot.decode(data)
        return try store.createWorkspace(name: snap.meta.workspace, vertical: "fitness", kind: "sample", snapshot: data,
                                         dayShift: WallClock.shift(asOf: snap.meta.asOf, now: Date()))
    }

    static func sampleData() throws -> Data {
        if let url = Bundle.main.url(forResource: "sample_data", withExtension: "json") { return try Data(contentsOf: url) }
        // Running from `swift run` during development: use the repository copy.
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf: repo.appendingPathComponent("demo/sample_data.json"))
    }

    /// Starts the sample workspace again from its first day. The old one, and its ledger, are kept.
    func resetSample() {
        guard let store else { return }
        do {
            let rec = try createSample(in: store)
            personID = nil
            try open(rec, in: store)
            say("The sample workspace is back to its first day.")
        } catch {
            problem = Problem(title: "Couldn’t reset the sample", message: String(describing: error))
        }
    }

    // MARK: Changes

    @discardableResult
    private func commit(_ events: [Event]) -> Bool {
        guard let store, let rec = record, var ws = workspace else { return false }
        do {
            let recs = try store.append(events, actor: actor, at: now, workspace: rec)
            for r in recs { ws.apply(r) }
            workspace = ws
            ledger = try store.verify(rec)
            return true
        } catch {
            problem = Problem(title: "That change wasn’t saved", message: "Nothing was changed. \(error)")
            return false
        }
    }

    func approve(_ p: Person) {
        if commit([.approvalDecided(person: p.id, approved: true)]) { say("Approved. \(firstName(p))’s offer goes out at 10:00.") }
    }

    func decline(_ p: Person) {
        guard commit([.approvalDecided(person: p.id, approved: false)]), let ws = workspace, let prog = ws.programs[p.program] else { return }
        let offer = prog.rungs[safe: ws.fallbackRung(p)]?.label.lowercased() ?? "no offer"
        say("Declined. \(firstName(p)) will get \(offer) instead.")
    }

    func approveAll() {
        guard let ws = workspace else { return }
        let rows = ws.actionRows.filter { $0.status == .approval }
        guard !rows.isEmpty else { return }
        if commit(rows.map { .approvalDecided(person: $0.person.id, approved: true) }) {
            say("Approved \(Format.plural(rows.count, "offer", "offers")). They go out at 10:00.")
        }
    }

    func changeOffer(_ p: Person, to given: Int, reason: String) {
        if commit([.offerChanged(person: p.id, given: given, reason: reason)]) { say("Changed \(firstName(p))’s offer.") }
    }

    func setStage(_ prog: Program, to stage: Stage) {
        if commit([.stageChanged(program: prog.id, to: stage)]) { say("\(prog.name) is now \(stage.label.lowercased()).") }
    }

    func saveSettings(_ prog: Program, _ s: PolicySettings) {
        if commit([.settingsSaved(program: prog.id, settings: s)]) { say("Saved. \(prog.name) uses the new settings from the next decision.") }
    }

    // MARK: Navigation and messages

    func go(_ s: Screen, program: String? = nil, approvals: ActionStatus? = nil) {
        if let program { programID = program }
        if let approvals { approvalsFilter = approvals }
        screen = s
    }

    func say(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func firstName(_ p: Person) -> String { p.name.split(separator: " ").first.map(String.init) ?? p.name }

    func biggerText() { textSize = TextSize(rawValue: min(textSize.rawValue + 1, TextSize.allCases.count - 1)) ?? textSize }
    func smallerText() { textSize = TextSize(rawValue: max(textSize.rawValue - 1, 0)) ?? textSize }
}
