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

/// Everything the window shows, and every change a person can make. Changes go to the ledger first;
/// the screen only updates once the ledger has them.
@MainActor
@Observable
final class AppModel {
    /// `welcome` is the first launch: no workspace yet, so the person chooses between setting up their gym
    /// and looking around the sample.
    enum Phase { case loading, welcome, ready, failed(String) }

    var phase: Phase = .loading
    var screen: Screen = .overview
    var programID = "intro"
    var personID: Person.ID?
    var approvalsFilter: ActionStatus = .approval
    var peopleFilter = PeopleFilter()
    var problem: Problem?
    var toast: String?
    /// What the Undo button on the message does, when the change it reports can be taken back.
    var toastUndo: (() -> Void)?
    /// True while the search panel (⌘K) is open.
    var searching = false
    var textSize: TextSize {
        // A snapshot run tries other text sizes; it must not change the size the person chose.
        didSet { if !Self.isSnapshot { UserDefaults.standard.set(textSize.rawValue, forKey: "textSize") } }
    }

    /// Dark, light, or whatever the Mac is set to.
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

    // A gym's own workspace
    var liveScreen: LiveScreen = .start
    var membersQuietOnly = false
    /// The newest member list read for the open workspace, when it was stored, and its fingerprint.
    private(set) var members: MemberRead?
    private(set) var membersStoredAt: Date?
    private(set) var membersSHA: String?
    /// A gym's lists, for each job: each as made, as handed over, and as counted.
    private(set) var books: [ListJob: WinbackBook] = [:]
    /// For each job, who the newest member list puts on the next list, and who it leaves out.
    private(set) var pools: [ListJob: WinbackPool] = [:]
    /// The list on screen on each job's page. None: the newest.
    var shownLists: [ListJob: Int] = [:]
    /// The come-back lists.
    var book: WinbackBook { book(.winback) }
    func book(_ job: ListJob) -> WinbackBook { books[job] ?? WinbackBook() }
    var winbackPool: WinbackPool? { pools[.winback] }
    var winbackRound: Int? {
        get { shownLists[.winback] }
        set { shownLists[.winback] = newValue }
    }
    /// The open workspace's snapshot exactly as stored. What the screens read is built on it afresh.
    private var stored: Snapshot?

    // The three pages: inactive members, today's outreach, results (see Desk).
    /// The practice gym, while it is open.
    var practiceDesk: GymDesk?
    /// The person's own gym, once a member list has come in.
    var gymDesk: GymDesk?
    /// A member list on its way in.
    let intake = Intake()

    // Find locations (see FindPage): a page of its own, over whichever page it was opened from.
    var finderOpen = false
    /// The locations saved on it. Apart from the member list, the outreach and the setup answers, none of which it touches.
    var finding: GymSetup? { didSet { findingChanged() } }
    /// As last read from or written to its own file.
    @ObservationIgnored var findingKept: GymSetup?
    @ObservationIgnored var findingTask: Task<Void, Never>?
    /// What Clear took out, until the page is left.
    var findingCleared: GymSetup?
    /// How many of its locations came from the setup answers of an earlier Ignitris.
    var findingCarried = 0
    /// The list is the demo's: empty to begin with, never saved, and gone with the demo.
    @ObservationIgnored var findingIsDemo = false

    // Setup. `setup` is non-nil while the setup assistant is open; its answers are saved to disk as they change.
    var setup: GymSetup? { didSet { if setup != nil { draftChanged() } } }
    var setupTable: MemberTable?
    var setupPreview: MemberRead?
    var readingFile = false
    /// The folder the open gym's new member lists are picked up from; nil until the person chooses one.
    var listFolder: URL?
    /// Whether the open gym gets a Mac notification when a handed-over list can be counted and no newer member
    /// list has come in. Off until the person turns it on.
    var remindWhenDue = false
    @ObservationIgnored var listWatch: Timer?
    @ObservationIgnored var listWatchActive: NSObjectProtocol?
    var draftExists = false
    var draftTask: Task<Void, Never>?
    var previewTask: Task<Void, Never>?

    // Importing a newer member list into a gym's workspace.
    var choosingNewerFile = false
    var reimportTable: MemberTable?
    var reimportMapping: [MemberField: Int] = [:]
    var reimportPreview: MemberRead?
    /// Member files opened from Finder before the data was ready; taken in once it is.
    var fileFromFinder: [URL]?

    // Signing in. A workspace opens behind the sign-in page; nothing in it shows, and no menu command reaches it,
    // until the person has signed in with the Mac's Touch ID or password.
    var signedIn = false
    var signingIn = false
    /// When the character started leaning toward the Touch ID key, so a quick yes can let it straighten up first.
    private var touchSince: Date?
    /// The latest thing the character should react to; whichever character is showing plays it.
    private(set) var orbCue: OrbCue?
    var signInMessage: String?
    @ObservationIgnored private var authContext: LAContext?
    /// True while a workspace is open but the person hasn't signed in yet.
    var locked: Bool {
        if case .ready = phase { return !signedIn }
        return false
    }
    /// Test data opened with `--preview-data` lives in its own throwaway folder and needs no sign-in.
    /// Finds the gym's locations by its name on "Where are your gyms?". Kept here so going back and forth in setup
    /// doesn't start it again.
    let locationFinder = LocationFinder()

    static let isSnapshot = CommandLine.arguments.contains("--snapshot")
    static let isPreview = CommandLine.arguments.contains("--preview-data") || isSnapshot
    /// Settings › Ask for Touch ID or your Mac password when Ignitris opens. On unless turned off.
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

    /// Who changes are recorded as.
    let actor: String = {
        if AppModel.isSnapshot { return "Jordan Pike" }
        let n = NSFullUserName().trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "You" : n
    }()

    init() {
        textSize = Self.isSnapshot ? .standard : TextSize(rawValue: UserDefaults.standard.integer(forKey: "textSize")) ?? .standard
        appearance = Self.isSnapshot ? .dark : Appearance(rawValue: UserDefaults.standard.integer(forKey: "appearance")) ?? .system
        draftExists = SetupDrafts.exists
        // Setup answers are saved a moment after each change; make sure the last one lands when the app quits.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.flushDraft(); self?.flushFinding() }
        }
    }

    var vertical: Vertical { Vertical.named(record?.vertical ?? "fitness") }
    var isSample: Bool { record?.isSample ?? true }
    /// True when the open workspace shows the full set of screens: the sample gym. A gym's own workspace has its
    /// own screens (getting started, overview, win-backs, members, report, setup) until each of the others is
    /// ready for real data.
    var showsResults: Bool { isSample }
    /// Whether there is a report to save or print: always for the sample; for a gym's own lists, once one of them
    /// has gone to the front desk.
    var canReport: Bool {
        guard let ws = workspace else { return false }
        return isSample || (ws.lead.map { ws.standing($0) != .none } ?? false)
    }
    /// The newest of the person's own gyms, if they have set one up.
    var newestLive: WorkspaceRecord? { allWorkspaces.last { !$0.isSample } }

    /// The real time. Everything written to the audit trail is stamped with it. A sample workspace's data is
    /// moved so its morning load is never later than this.
    var now: Date { Date().addingTimeInterval(Self.clockShift) }
    /// Only ever moved by the development build's pictures, to draw a list a month after it was handed over.
    nonisolated(unsafe) static var clockShift: TimeInterval = 0

    /// Where Ignitris keeps its data. `--preview-data <name>` uses a separate, throwaway folder instead, so the
    /// first-launch screens can be tried without touching real data.
    static let dataDirectory: URL = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--preview-data"), i + 1 < args.count {
            return FileManager.default.temporaryDirectory.appendingPathComponent("Ignitris preview", isDirectory: true)
                .appendingPathComponent(args[i + 1], isDirectory: true)
        }
        // Drawing the screens into pictures (development builds) never touches real data either.
        if args.contains("--snapshot") {
            return FileManager.default.temporaryDirectory.appendingPathComponent("Ignitris preview", isDirectory: true)
                .appendingPathComponent("snapshot-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        }
        return Store.defaultDirectory
    }()
    static var backupsDirectory: URL { dataDirectory.appendingPathComponent("Backups", isDirectory: true) }

    // MARK: Loading

    /// Opens the data. With no workspace yet, shows the welcome screen, unless `sampleIfEmpty` (for exports
    /// run from the command line).
    /// Asks the Mac to confirm it is the person (Touch ID, or the Mac's password), then opens the workspace.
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
            // Still leaning toward the key: it straightens up, then the door opens.
            orb(.touchID, from: 3.3, at: .signIn)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.42))
                enter()
            }
        } else if ok { enter() }
        else if !cancelled { signInMessage = "That didn’t work. Try again, or use your Mac’s password." }
    }

    /// In, and anything opened from Finder while the door was shut is taken in now.
    func enter() {
        signInMessage = nil
        withAnimation(.spring(response: 0.55, dampingFraction: 0.9)) { signedIn = true }
        // Midnight may have passed while it was locked.
        gymDesk?.newDay()
        if let urls = fileFromFinder {
            fileFromFinder = nil
            openFromFinder(urls)
        }
    }

    /// Shuts the door: back to the sign-in page. Nothing is closed or lost.
    func lock() {
        guard case .ready = phase, setup == nil else { return }
        if finderOpen { closeFinder() }
        personID = nil
        withAnimation(.spring(response: 0.5, dampingFraction: 0.9)) { signedIn = false }
        orb(.goodbye, at: .signIn)
    }

    /// The character reacts: `clip` (then `next`), on the character at `spot`, or any that is showing.
    func orb(_ clip: OrbClip, next: OrbClip? = nil, from: Double = 0, at spot: BrandSpot? = nil) {
        orbCue = OrbCue(clip: clip, from: from, next: next, spot: spot)
    }

    func load(sampleIfEmpty: Bool = false) {
        do {
            let store = try Store(url: Self.dataDirectory.appendingPathComponent("Ignitris.sqlite"))
            self.store = store
            allWorkspaces = try store.workspaces()
            let active = try store.activeWorkspace()
            if let rec = active, sampleIfEmpty || !rec.isSample {
                try open(rec, in: store)
            } else if sampleIfEmpty {
                try open(createSample(in: store), in: store)
            } else if let live = newestLive {
                try open(live, in: store)
            } else {
                // No gym of their own yet. A sample gym from an earlier Ignitris stays stored and isn't opened.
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
                // A list set aside before it was handed over stays stored, and is no longer one of the gym's lists.
                let dropped = Set(records.compactMap { r -> Int? in
                    if case .listDropped(let p, let n) = r.event, p == job.programID { return n }
                    return nil
                })
                book.rounds.removeAll { dropped.contains($0.round) }
                for (_, d) in try store.allReads(for: rec, source: job.sentSource) {
                    let s = try dec.decode(WinbackSent.self, from: d)
                    book.sent[s.round] = s
                }
                // Oldest first, so the newest count of each list is the one kept.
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
        try openDesk(rec, in: store, snapshot: snap, read: read)
        phase = .ready
        startWatchingLists()
    }

    /// Builds what the screens read: the stored snapshot, with a gym's come-back lists added to it, and the
    /// ledger replayed on top.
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

    /// Shows what was just stored: ledger entries, and with them any of a newer member list, a list just made,
    /// its hand-over, or lists counted.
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

    /// Opens another workspace, such as the sample or the person's own gym, and makes it the one Ignitris
    /// opens next time.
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

    /// Opens the newest sample, making one if there is none.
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

    /// Takes decisions back, so the offers wait for a yes again. Added to the ledger after the decisions.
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

    /// Says yes to every offer waiting for one: all of them, or one program's only.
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

    /// A short message at the foot of the window. With `undo`, it carries an Undo button and stays a little longer.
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

    /// The Undo button on the message: once only, then the message goes.
    func undoFromToast() {
        guard let undo = toastUndo else { return }
        toastUndo = nil
        undo()
    }

    func firstName(_ p: Person) -> String { p.name.split(separator: " ").first.map(String.init) ?? p.name }

    func biggerText() { textSize = TextSize(rawValue: min(textSize.rawValue + 1, TextSize.allCases.count - 1)) ?? textSize }
    func smallerText() { textSize = TextSize(rawValue: max(textSize.rawValue - 1, 0)) ?? textSize }
}
