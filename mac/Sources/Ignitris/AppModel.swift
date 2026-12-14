import SwiftUI
import AppKit
import LocalAuthentication
import Observation
import IgnitrisCore
import IgnitrisStore

enum Screen: String, CaseIterable, Identifiable, Hashable {
    case overview, programs, people, approvals, data, report
    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .programs: "Programs"
        case .people: "People"
        case .approvals: "Approvals"
        case .data: "Data"
        case .report: "Report"
        }
    }

    var icon: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .programs: "square.3.layers.3d"
        case .people: "person.2"
        case .approvals: "checkmark.rectangle"
        case .data: "cylinder"
        case .report: "chart.bar.doc.horizontal"
        }
    }

    var key: KeyEquivalent { KeyEquivalent(Character(String((Screen.allCases.firstIndex(of: self) ?? 0) + 1))) }
}

struct PeopleFilter: Hashable {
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

/// App state and every user-initiated mutation. Mutations go to the ledger first; the UI updates only after the
/// ledger accepts them.
@MainActor
@Observable
final class AppModel {
    /// `welcome`: first launch with no workspace; the user picks own-gym setup or the sample.
    enum Phase { case loading, welcome, ready, failed(String) }

    var phase: Phase = .loading
    var screen: Screen = .overview
    var programID = "intro"
    var personID: Person.ID?
    var approvalsFilter: ActionStatus = .approval
    var peopleFilter = PeopleFilter()
    var problem: Problem?
    var toast: String?
    /// Undo action for the current toast, when the reported change is reversible.
    var toastUndo: (() -> Void)?
    /// Search panel (⌘K) is open.
    var searching = false
    var textSize: TextSize {
        // Snapshot runs cycle text sizes; never persist those over the user's choice.
        didSet { if !Self.isSnapshot { UserDefaults.standard.set(textSize.rawValue, forKey: "textSize") } }
    }

    var appearance: Appearance {
        didSet {
            if !Self.isSnapshot { UserDefaults.standard.set(appearance.rawValue, forKey: "appearance") }
            NSApp?.appearance = appearance.nsAppearance
        }
    }

    private(set) var store: Store?
    private(set) var record: WorkspaceRecord?
    private(set) var workspace: Workspace?
    private(set) var ledger: LedgerCheck?
    private(set) var allWorkspaces: [WorkspaceRecord] = []
    private var toastTask: Task<Void, Never>?

    // Imported (own-gym) workspace
    var liveScreen: LiveScreen = .start
    var membersQuietOnly = false
    /// Newest member list read for this workspace, with its storage time and fingerprint.
    private(set) var members: MemberRead?
    private(set) var membersStoredAt: Date?
    private(set) var membersSHA: String?
    /// Per job: each list as generated, as handed over, and as scored.
    private(set) var books: [ListJob: WinbackBook] = [:]
    /// Per job: who the newest member list puts on the next list, and who it excludes.
    private(set) var pools: [ListJob: WinbackPool] = [:]
    /// Selected list per job page; nil is the newest.
    var shownLists: [ListJob: Int] = [:]
    /// Win-back lists.
    var book: WinbackBook { book(.winback) }
    func book(_ job: ListJob) -> WinbackBook { books[job] ?? WinbackBook() }
    var winbackPool: WinbackPool? { pools[.winback] }
    var winbackRound: Int? {
        get { shownLists[.winback] }
        set { shownLists[.winback] = newValue }
    }
    /// Snapshot as stored; screens read a fresh derivation built on top of it.
    private var stored: Snapshot?

    // Non-nil while the setup assistant is open; answers persist to disk on change.
    var setup: GymSetup? { didSet { if setup != nil { draftChanged() } } }
    var setupTable: MemberTable?
    var setupPreview: MemberRead?
    var readingFile = false
    /// Watched folder for new member lists; nil until chosen.
    var listFolder: URL?
    /// Notify when a handed-over list is due for scoring and no newer member list has arrived. Opt-in.
    var remindWhenDue = false
    @ObservationIgnored var listWatch: Timer?
    @ObservationIgnored var listWatchActive: NSObjectProtocol?
    var draftExists = false
    var draftTask: Task<Void, Never>?
    var previewTask: Task<Void, Never>?

    var choosingNewerFile = false
    var reimportTable: MemberTable?
    var reimportMapping: [MemberField: Int] = [:]
    var reimportPreview: MemberRead?
    /// Files opened from Finder before load finished; ingested once ready.
    var fileFromFinder: [URL]?

    // Sign-in gate. A workspace may be loaded behind the sign-in page, but nothing renders and no menu command
    // reaches it until Touch ID or password authentication succeeds.
    var signedIn = false
    var signingIn = false
    /// Start of the Touch ID lean, so a fast authentication can let the clip finish before entering.
    private var touchSince: Date?
    /// Latest orb reaction; played by whichever character is visible.
    private(set) var orbCue: OrbCue?
    var signInMessage: String?
    @ObservationIgnored private var authContext: LAContext?
    /// A workspace is open but not yet authenticated.
    var locked: Bool {
        if case .ready = phase { return !signedIn }
        return false
    }
    /// `--preview-data` test data uses its own throwaway folder and skips sign-in.
    static let isSnapshot = CommandLine.arguments.contains("--snapshot")
    static let isPreview = CommandLine.arguments.contains("--preview-data") || isSnapshot
    /// Settings › require Touch ID or password on open. Defaults to on.
    var askToSignIn: Bool { UserDefaults.standard.object(forKey: "signInOnOpen") as? Bool ?? true }
    var signInMethod: SignInMethod {
        guard askToSignIn, !Self.isPreview else { return .open }
        let ctx = LAContext()
        var error: NSError?
        if ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error), ctx.biometryType == .touchID { return .touchID }
        if ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) { return .password }
        return .open
    }
    var firstName: String? {
        guard actor != "You", let f = actor.split(separator: " ").first else { return nil }
        return String(f)
    }

    /// Actor recorded on ledger entries.
    let actor: String = {
        if AppModel.isSnapshot { return "Jordan Pike" }
        let n = NSFullUserName().trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "You" : n
    }()

    init() {
        textSize = Self.isSnapshot ? .standard : TextSize(rawValue: UserDefaults.standard.integer(forKey: "textSize")) ?? .standard
        appearance = Self.isSnapshot ? .dark : Appearance(rawValue: UserDefaults.standard.integer(forKey: "appearance")) ?? .system
        draftExists = SetupDrafts.exists
        // Setup answers save on a debounce; flush the last one on quit.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.flushDraft() }
        }
    }

    var vertical: Vertical { Vertical.named(record?.vertical ?? "fitness") }
    var isSample: Bool { record?.isSample ?? true }
    /// Full screen set (sample only). Imported workspaces get their own reduced set until the rest support real data.
    var showsResults: Bool { isSample }
    /// Sample always has a report; imported workspaces once a list has gone to the front desk.
    var canReport: Bool {
        guard let ws = workspace else { return false }
        return isSample || (ws.lead.map { ws.standing($0) != .none } ?? false)
    }
    /// Most recent non-sample workspace.
    var newestLive: WorkspaceRecord? { allWorkspaces.last { !$0.isSample } }

    /// Wall clock for audit-trail timestamps. Sample data is shifted so its morning load is never later than this.
    var now: Date { Date().addingTimeInterval(Self.clockShift) }
    /// Debug snapshots only: advances time to render a list a month after hand-over.
    nonisolated(unsafe) static var clockShift: TimeInterval = 0

    /// Data root. `--preview-data <name>` uses a throwaway folder so first-launch flows can be tested safely.
    static let dataDirectory: URL = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--preview-data"), i + 1 < args.count {
            return FileManager.default.temporaryDirectory.appendingPathComponent("Ignitris preview", isDirectory: true)
                .appendingPathComponent(args[i + 1], isDirectory: true)
        }
        // Snapshot runs never touch real data either.
        if args.contains("--snapshot") {
            return FileManager.default.temporaryDirectory.appendingPathComponent("Ignitris preview", isDirectory: true)
                .appendingPathComponent("snapshot-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        }
        return Store.defaultDirectory
    }()
    static var backupsDirectory: URL { dataDirectory.appendingPathComponent("Backups", isDirectory: true) }

    // MARK: Loading

    /// Authenticates with Touch ID or the Mac password, then opens the workspace.
    func signIn() {
        guard locked, !signingIn else { return }
        guard signInMethod != .open else { enter(); return }
        signingIn = true
        signInMessage = nil
        touchSince = .now
        orb(.touchID, at: .signIn)
        let ctx = LAContext()
        ctx.localizedCancelTitle = "Not Now"
        authContext = ctx
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "open your gym’s data") { [weak self] ok, error in
            let code = (error as? LAError)?.code
            let cancelled = code == .userCancel || code == .appCancel || code == .systemCancel
            Task { @MainActor in self?.signInFinished(ok, cancelled: cancelled) }
        }
    }

    private func signInFinished(_ ok: Bool, cancelled: Bool) {
        signingIn = false
        authContext = nil
        let since = touchSince.map { Date.now.timeIntervalSince($0) } ?? 99
        touchSince = nil
        if ok && since < 3.2 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            // Still mid-lean: let it straighten up before entering.
            orb(.touchID, from: 3.3, at: .signIn)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.42))
                enter()
            }
        } else if ok { enter() }
        else if !cancelled { signInMessage = "That didn’t work. Try again, or use your Mac’s password." }
    }

    /// Completes sign-in and ingests any files opened from Finder while locked.
    func enter() {
        signInMessage = nil
        withAnimation(.spring(response: 0.55, dampingFraction: 0.9)) { signedIn = true }
        if let urls = fileFromFinder {
            fileFromFinder = nil
            openFromFinder(urls)
        }
    }

    /// Returns to the sign-in page; nothing is closed or discarded.
    func lock() {
        guard case .ready = phase, setup == nil else { return }
        personID = nil
        withAnimation(.spring(response: 0.5, dampingFraction: 0.9)) { signedIn = false }
        orb(.goodbye, at: .signIn)
    }

    /// Plays `clip` (then `next`) on the character at `spot`, or whichever is visible.
    func orb(_ clip: OrbClip, next: OrbClip? = nil, from: Double = 0, at spot: BrandSpot? = nil) {
        orbCue = OrbCue(clip: clip, from: from, next: next, spot: spot)
    }

    /// Opens the data store. With no workspace, shows welcome unless `sampleIfEmpty` (CLI exports).
    func load(sampleIfEmpty: Bool = false) {
        do {
            let store = try Store(url: Self.dataDirectory.appendingPathComponent("Ignitris.sqlite"))
            self.store = store
            allWorkspaces = try store.workspaces()
            if let rec = try store.activeWorkspace() {
                try open(rec, in: store)
            } else if sampleIfEmpty {
                try open(createSample(in: store), in: store)
            } else {
                phase = .welcome
            }
            store.backupIfDue(to: Self.backupsDirectory)
            if let urls = fileFromFinder {
                fileFromFinder = nil
                openFromFinder(urls)
            }
        } catch {
            phase = .failed(String(describing: error))
        }
    }

    func open(_ rec: WorkspaceRecord, in store: Store) throws {
        let snap = try store.snapshot(for: rec)
        let records = try store.records(for: rec)
        let latest = try store.latestRead(for: rec, source: "members")
        let dec = JSONDecoder()
        let read = try latest.map { try dec.decode(MemberRead.self, from: $0.1) }
        var books: [ListJob: WinbackBook] = [:]
        if !rec.isSample {
            for job in ListJob.allCases {
                var book = WinbackBook()
                book.rounds = try store.allReads(for: rec, source: job.listSource).map { try dec.decode(WinbackRound.self, from: $0.1) }
                book.numbered = book.rounds.map(\.round).max() ?? 0
                // A list discarded before hand-over stays stored but is no longer one of the gym's lists.
                let dropped = Set(records.compactMap { r -> Int? in
                    if case .listDropped(let p, let n) = r.event, p == job.programID { return n }
                    return nil
                })
                book.rounds.removeAll { dropped.contains($0.round) }
                for (_, d) in try store.allReads(for: rec, source: job.sentSource) {
                    let s = try dec.decode(WinbackSent.self, from: d)
                    book.sent[s.round] = s
                }
                // Oldest first so the newest score for each list wins.
                for (_, d) in try store.allReads(for: rec, source: job.countSource) {
                    let c = try dec.decode(WinbackCount.self, from: d)
                    book.counts[c.round] = c
                }
                books[job] = book
            }
        }
        self.store = store
        record = rec
        stored = snap
        members = read
        membersStoredAt = latest?.0.at
        membersSHA = latest?.0.sha256
        self.books = books
        shownLists = [:]
        build(records)
        ledger = try store.verify(rec)
        allWorkspaces = try store.workspaces()
        if workspace?.programs[programID] == nil { programID = snap.programs.first?.id ?? "" }
        phase = .ready
        startWatchingLists()
    }

    /// Derives screen state: stored snapshot plus the gym's win-back lists, with the ledger replayed on top.
    private func build(_ records: [Recorded]) {
        guard let rec = record, let snap = stored else { return }
        var ws: Workspace
        if rec.isSample {
            pools = [:]
            ws = Workspace(snapshot: snap, clock: WallClock(dayShift: WallClock.shift(asOf: snap.meta.asOf, now: Date())))
        } else {
            let on = Set(records.compactMap { r -> String? in
                if case .programTurnedOn(let p) = r.event { return p }
                return nil
            })
            let off = snap.setup?.noWinbackOffers ?? [:]
            let today = DateText.iso(now, calendar: WallClock.localCalendar)
            var made = snap
            var pools: [ListJob: WinbackPool] = [:]
            for job in ListJob.allCases {
                let book = book(job)
                let pool = members.map { job == .winback ? Winback.pool($0, today: today, book: book, offLimits: off) : Drifting.pool($0, today: today, book: book) }
                pools[job] = pool
                made = made.withWinbacks(book, pool: pool, turnedOn: on, now: now, job: job)
            }
            self.pools = pools
            ws = Workspace(snapshot: made, clock: WallClock(dayShift: rec.dayShift))
        }
        ws.replay(records)
        workspace = ws
    }

    /// Applies freshly stored records: ledger entries plus any new member list, generated list, hand-over or scores.
    func adopt(records: [Recorded], members read: (MemberRead, ReadRecord)? = nil, made: WinbackRound? = nil,
               dropped: (ListJob, Int)? = nil, sent: (ListJob, WinbackSent)? = nil, counts: [(ListJob, WinbackCount)] = []) throws {
        guard let store, let rec = record else { return }
        if let (m, r) = read {
            members = m
            membersStoredAt = r.at
            membersSHA = r.sha256
        }
        if let made { books[made.kind] = book(made.kind).with(made) }
        if let (job, round) = dropped { books[job]?.rounds.removeAll { $0.round == round } }
        if let (job, sent) = sent { books[job]?.sent[sent.round] = sent }
        for (job, c) in counts { books[job]?.counts[c.round] = c }
        build((workspace?.history ?? []) + records)
        ledger = try store.verify(rec)
    }

    /// Opens another workspace and makes it the default on next launch.
    func switchTo(_ rec: WorkspaceRecord) {
        guard let store else { return }
        do {
            try store.activate(rec)
            personID = nil
            try open(rec, in: store)
        } catch {
            problem = Problem(title: "Couldn’t open \(rec.name)", message: String(describing: error))
        }
    }

    /// Opens the newest sample, creating one if needed.
    func openSample() {
        guard let store else { return }
        signedIn = true
        if let s = allWorkspaces.last(where: \.isSample) { switchTo(s); return }
        do {
            personID = nil
            try open(createSample(in: store), in: store)
        } catch {
            problem = Problem(title: "Couldn’t open the sample", message: String(describing: error))
        }
    }

    private func createSample(in store: Store) throws -> WorkspaceRecord {
        let data = try Self.sampleData()
        let snap = try Snapshot.decode(data)
        return try store.createWorkspace(name: snap.meta.workspace, vertical: "fitness", kind: "sample", snapshot: data,
                                         dayShift: WallClock.shift(asOf: snap.meta.asOf, now: Date()))
    }

    static func sampleData() throws -> Data {
        if let url = Bundle.main.url(forResource: "sample_data", withExtension: "json") { return try Data(contentsOf: url) }
        // `swift run` during development: use the repository copy.
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf: repo.appendingPathComponent("demo/sample_data.json"))
    }

    /// Restarts the sample from day one. The previous workspace and its ledger are kept.
    func resetSample() {
        guard let store else { return }
        do {
            let rec = try createSample(in: store)
            personID = nil
            try open(rec, in: store)
            say("The sample gym is back to its first day.")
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
        if commit([.approvalDecided(person: p.id, approved: true)]) {
            orb(.gotIt, at: .topBar)
            say(isSample ? "Approved. \(firstName(p))’s offer goes out at \(Format.sendTime)." : "Approved. \(firstName(p))’s offer is on the list.",
                undo: { [weak self] in self?.reopen([p]) })
        }
    }

    /// Reverts decisions so the offers need approval again. Appended to the ledger after the originals.
    func reopen(_ people: [Person]) {
        guard !people.isEmpty, commit(people.map { .approvalReopened(person: $0.id) }) else { return }
        say(people.count == 1 ? "Taken back. \(firstName(people[0]))’s offer waits for a yes again."
                              : "Taken back. \(Format.plural(people.count, "offer waits", "offers wait")) for a yes again.")
    }

    func decline(_ p: Person) {
        guard commit([.approvalDecided(person: p.id, approved: false)]), let ws = workspace, let prog = ws.programs[p.program] else { return }
        let offer = prog.rungs[safe: ws.fallbackRung(p)]?.label.lowercased() ?? "no offer"
        orb(.understand, at: .topBar)
        say("Declined. \(firstName(p)) will get \(offer) instead.", undo: { [weak self] in self?.reopen([p]) })
    }

    /// Approves every pending offer, optionally scoped to one program.
    func approveAll(in program: String? = nil) {
        guard let ws = workspace else { return }
        let rows = ws.actionRows.filter { $0.status == .approval && (program == nil || $0.program.id == program) }
        guard !rows.isEmpty else { return }
        if commit(rows.map { .approvalDecided(person: $0.person.id, approved: true) }) {
            orb(.proud, at: .topBar)
            let people = rows.map(\.person)
            say("Approved \(Format.plural(rows.count, "offer", "offers"))." + (isSample ? " They go out at \(Format.sendTime)." : ""),
                undo: { [weak self] in self?.reopen(people) })
        }
    }

    func changeOffer(_ p: Person, to given: Int, reason: String) {
        if commit([.offerChanged(person: p.id, given: given, reason: reason)]) { orb(.noted, at: .topBar); say("Changed \(firstName(p))’s offer.") }
    }

    func setStage(_ prog: Program, to stage: Stage) {
        if commit([.stageChanged(program: prog.id, to: stage)]) { say("\(prog.name) is now \(stage.label.lowercased()).") }
    }

    func saveSettings(_ prog: Program, _ s: PolicySettings) {
        if commit([.settingsSaved(program: prog.id, settings: s)]) { orb(.noted, at: .topBar); say("Saved. \(prog.name) uses the new settings from the next decision.") }
    }

    // MARK: Navigation and messages

    func go(_ s: Screen, program: String? = nil, approvals: ActionStatus? = nil) {
        if let program { programID = program }
        if let approvals { approvalsFilter = approvals }
        screen = s
    }

    /// Toast at the window's foot. With `undo` it shows an Undo button and stays up longer.
    func say(_ message: String, undo: (() -> Void)? = nil) {
        toast = message
        toastUndo = undo
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(undo == nil ? 4 : 7))
            guard !Task.isCancelled else { return }
            self?.toast = nil
            self?.toastUndo = nil
        }
    }

    /// Single-use: performs the undo and dismisses the toast.
    func undoFromToast() {
        guard let undo = toastUndo else { return }
        toastUndo = nil
        undo()
    }

    func firstName(_ p: Person) -> String { p.name.split(separator: " ").first.map(String.init) ?? p.name }

    func biggerText() { textSize = TextSize(rawValue: min(textSize.rawValue + 1, TextSize.allCases.count - 1)) ?? textSize }
    func smallerText() { textSize = TextSize(rawValue: max(textSize.rawValue - 1, 0)) ?? textSize }
}
