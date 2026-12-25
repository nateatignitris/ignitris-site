import SwiftUI
import Observation
import UniformTypeIdentifiers
import IgnitrisCore
import IgnitrisStore

/// A member list on its way in: the file as read, and the few things a list doesn't say.
@MainActor
@Observable
final class Intake {
    enum Step: Equatable {
        case start
        /// A file is being read; the words say what of.
        case reading(String)
        /// The file's headings didn't say which column is which.
        case columns
        /// What is on the list, what it changes and what is missing in it, before anything is stored.
        case check
        /// The gym's name, its price, its state.
        case name, price, state
    }
    var step = Step.start
    var system: MemberSystem?
    var table: MemberTable?
    var mapping: [MemberField: Int] = [:]
    var read: MemberRead?
    var pool: DailyPool?
    var check: ListCheck?
    var settings = DailySettings()
    /// The state most of the gym's locations are in, before any are set apart.
    var state = ""

    func reset() { step = .start; table = nil; mapping = [:]; read = nil; pool = nil; check = nil; settings = DailySettings(); state = "" }
}

extension AppModel {
    /// The gym on screen: the practice one while it is open, otherwise the person's own.
    var desk: GymDesk? { practiceDesk ?? gymDesk }
    /// The three pages, the way in to them and Find locations are light, whatever the Mac is set to.
    var onPaper: Bool { setup == nil && (finderOpen || desk != nil || locked || workspace == nil || record?.isSample == false) }
    var day: String { DateText.iso(now, calendar: WallClock.localCalendar) }

    // MARK: The practice gym

    func openPractice() {
        guard practiceDesk == nil, !locked, setup == nil, intake.step == .start, gymDesk?.sendingCount ?? 0 == 0 else { return }
        let today = day, who = actor
        intake.step = .reading("")
        Task {
            let started = Date()
            let fresh = Self.freshDemo
            let (read, pool, book) = await Task.detached(priority: .userInitiated) {
                if fresh {
                    let r = PracticeGym.list(today: today)
                    return (r, DailyPool(r, states: PracticeGym.settings.states), DailyBook([DailyBatch(at: today, by: who, settings: PracticeGym.settings)]))
                }
                return PracticeGym.opened(today: today, seed: "practice")
            }.value
            intake.step = .reading("Reading \(Format.plural(pool.members, "member", "members")) at \(pool.clubs.count) locations")
            if !Self.isSnapshot { try? await Task.sleep(for: .seconds(max(0, 1.5 - Date().timeIntervalSince(started)))) }
            practiceDesk = GymDesk(practice: true, seed: "practice", today: today, read: read, pool: pool,
                                book: book, actor: who,
                                mailer: nil, clock: { today }, save: { _ in })
            intake.reset()
        }
    }

    /// Under test only: the made-up gym on its first day, with nobody approved or contacted.
    static var freshDemo = CommandLine.arguments.contains("--fresh-demo") && CommandLine.arguments.contains("--preview-data")

    func leavePractice() {
        if finderOpen { closeFinder() }
        practiceDesk = nil
        if findingIsDemo { switchFinding(toDemo: false) }
        intake.reset()
        gymDesk?.newDay()
    }

    // MARK: The person's own gym

    /// Puts a stored gym on the desk: its newest list, and everything done there so far.
    func openDesk(_ rec: WorkspaceRecord, in store: Store, snapshot snap: Snapshot, read: MemberRead?) throws {
        gymDesk = nil
        guard !rec.isSample, let read else { return }
        let dec = JSONDecoder()
        let batches = try store.allReads(for: rec, source: DailyBatch.source).map { try dec.decode(DailyBatch.self, from: $0.1) }
        var book = DailyBook(batches)
        if book.settings.gym.isEmpty {
            // A gym set up before there was a daily list: what it answered then.
            var s = DailySettings()
            s.gym = rec.name
            s.dues = snap.meta.dues
            s.joiningFee = snap.meta.joiningFee
            for (club, state) in snap.setup.map({ g in g.locations.compactMap { l in g.state(of: l).map { (l, $0) } } }) ?? [] { s.states[club] = state }
            book.apply(DailyBatch(at: "", by: "", settings: s))
        }
        gymDesk = makeDesk(rec, read: read, pool: DailyPool(read, states: book.settings.states), book: book)
    }

    private func makeDesk(_ rec: WorkspaceRecord, read: MemberRead, pool: DailyPool, book: DailyBook) -> GymDesk {
        GymDesk(practice: false, seed: rec.id, today: day, read: read, pool: pool, book: book, actor: actor, mailer: Mailer(),
             clock: { [weak self] in self?.day ?? "" },
             save: { [weak self] b in
                 guard let self, let store = self.store else { throw CocoaError(.fileNoSuchFile) }
                 _ = try store.addRead(try Self.encoded(b), source: DailyBatch.source, events: [], actor: self.actor, at: self.now, workspace: rec)
             })
    }

    static func encoded<T: Encodable>(_ v: T) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try enc.encode(v)
    }

    // MARK: A member list

    /// Asks for the file, or files: some gym systems keep people and memberships apart.
    func chooseLists() {
        guard !locked, intake.step == .start else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = UTType.memberFiles
        panel.prompt = "Use This List"
        panel.message = "Choose the member list you exported from your gym software. If there’s more than one file, choose them all."
        guard panel.runModal() == .OK else { return }
        takeLists(panel.urls)
    }

    /// Reads a member list: the first one for a new gym, or a newer one for the gym on the desk.
    func takeLists(_ urls: [URL]) {
        guard !urls.isEmpty, store != nil, !locked, setup == nil else { return }
        if finderOpen { closeFinder() }
        if practiceDesk != nil { leavePractice() }
        guard !(gymDesk?.sendingCount ?? 0 > 0) else { gymDesk?.say("Emails are still going out. Try again in a moment."); return }
        var files: [(name: String, data: Data)] = [], saved: [Date] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if url.pathExtension.lowercased() == "numbers" {
                problem = Problem(title: "Ignitris can’t read Numbers files", message: "In Numbers, choose File > Export To > CSV or Excel, then choose the exported file here.")
                return
            }
            if let d = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate { saved.append(d.addingTimeInterval(Self.clockShift)) }
            do { files.append((url.lastPathComponent, try Data(contentsOf: url))) } catch {
                problem = Problem(title: "Ignitris couldn’t open \(url.lastPathComponent)", message: error.localizedDescription)
                return
            }
        }
        let chosen = files, places = gymDesk?.pool.clubs ?? [], now = now
        let savedOn = saved.count == urls.count ? saved.min().map { DateText.iso($0, calendar: WallClock.localCalendar) } : nil
        intake.step = .reading("Reading your list")
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { () -> MemberTable in
                    chosen.count == 1 ? try MemberTable(fileName: chosen[0].name, data: chosen[0].data) : try MemberTable.combining(chosen, locations: places, now: now).table
                }
            }.value
            switch result {
            case .failure(let e):
                intake.step = .start
                problem = Problem(title: chosen.count == 1 ? "Ignitris couldn’t read that file" : "Ignitris couldn’t read those files", message: e.localizedDescription)
            case .success(var t):
                t.savedOn = savedOn
                intake.table = t
                var m = t.guessMapping()
                // A newer list from the same system has the same headings.
                for (field, heading) in gymDesk?.read.columns ?? [:] {
                    if let f = MemberField(rawValue: field), let i = t.headers.firstIndex(of: heading) { m[f] = i }
                }
                intake.mapping = m
                if MemberTable.canName(m), m[.lastVisit] != nil { readList() } else { intake.step = .columns }
            }
        }
    }

    /// The table as members, once it is known which column is which.
    func readList() {
        guard let t = intake.table else { return }
        let mapping = intake.mapping, now = now, states = gymDesk?.settings.states, earlier = gymDesk?.read
        let system = intake.system?.name ?? earlier?.system ?? "", old = gymDesk?.pool
        intake.step = .reading("Reading \(Format.plural(t.rows.count, "row", "rows"))")
        Task {
            let started = Date()
            let (read, pool, check) = await Task.detached(priority: .userInitiated) {
                var r = t.read(mapping: mapping, system: system, now: now)
                // An old export saved again today stands for the newest day in it.
                let saved = r.day, day = r.trueDay
                if day != saved { r.savedOn = day }
                r = r.leavingDated(after: earlier)
                let p = DailyPool(r, states: states)
                return (r, p, ListCheck(r, pool: p, saved: saved, since: old))
            }.value
            guard pool.members > 0, pool.noVisit < pool.members else {
                intake.step = .columns
                problem = pool.members == 0
                    ? Problem(title: "No members found in that file", message: "Check the Status column below, or export the list again with every member in it.")
                    : Problem(title: "That file doesn’t say when people last came in", message: "Choose the column with each person’s last visit below, or export the list again with it.")
                return
            }
            if let earlier, let why = read.notNewer(than: earlier) {
                intake.reset()
                problem = Self.refused(why)
                return
            }
            intake.read = read
            intake.pool = pool
            intake.check = check
            let sites = pool.clubs.count
            intake.step = .reading("Reading \(Format.plural(pool.members, "member", "members"))" + (sites > 1 ? " at \(sites) locations" : ""))
            if !Self.isSnapshot { try? await Task.sleep(for: .seconds(max(0, 1.4 - Date().timeIntervalSince(started)))) }
            intake.step = .check
        }
    }

    /// The person has seen what is on the list, and uses it.
    func useList() {
        guard intake.step == .check, let read = intake.read, let pool = intake.pool, let check = intake.check else { return }
        if gymDesk != nil { bringIn(read, pool: pool, check: check); return }
        intake.settings.dues = 0
        // Whoever's Mac this is signs, until they say otherwise: the check before the first email asks.
        intake.settings.signer = firstName ?? ""
        intake.step = .name
    }

    /// Why a list can't follow the one in use, in words.
    private static func refused(_ why: MemberRead.NotNewer) -> Problem {
        switch why {
        case .older(let saved, let earlier):
            Problem(title: "That list is older than the one you have", message: "It’s from \(DailyWords.long(saved)), before your list from \(DailyWords.long(earlier)). Export a new one and add that.")
        case .same:
            Problem(title: "That’s the same list as last time", message: "Everyone in it has the same last visit. Export a new one and add that.")
        case .noStatus(let heading):
            Problem(title: "That list doesn’t show who canceled", message: "Your last one had a \(heading) column and this one has none. Export it again the same way as last time.")
        case .nothingNew(let visit):
            Problem(title: "Nothing new in that list", message: "Its newest visit is from \(DailyWords.long(visit)), and your last list already had that. Export a new one, so people who came back aren’t missed.")
        }
    }

    func cancelIntake() { intake.reset() }

    /// Stores a newer list for the gym on the desk with who it shows to be back, then shows them.
    private func bringIn(_ read: MemberRead, pool: DailyPool, check: ListCheck) {
        guard let store, let rec = record, let desk = gymDesk else { return }
        intake.reset()
        do {
            let batch = DailyBatch(at: DateText.isoTime(now, calendar: WallClock.localCalendar), by: actor, returns: desk.book.lookFor(in: read), looked: read.day,
                                   lookedAt: pool.clubs.isEmpty ? nil : pool.clubs, listed: check.record)
            let data = try Self.encoded(read)
            let (kept, recs) = try store.addReads([("members", data), (DailyBatch.source, try Self.encoded(batch))],
                                                  events: [.membersImported(file: read.file, members: read.members.count, rows: read.rows, sha256: Store.sha256(data), merged: read.merged)],
                                                  actor: actor, at: now, workspace: rec)
            try adopt(records: recs, members: (read, kept[0]))
            desk.adopt(read, pool: pool, batch: batch)
            // Home says what changed, who came back and what to do about it.
            desk.show(at: "")
            desk.page = .home
        } catch {
            problem = Problem(title: "Couldn’t save that list", message: "Nothing was changed. \(error)")
        }
    }

    /// The gym, once its list is read and the questions answered: stored in one go, then opened.
    func finishIntake() {
        guard let store, let read = intake.read else { return }
        var s = intake.settings
        s.gym = s.gym.trimmed
        for c in intake.pool?.clubs ?? [] where s.states[c] == nil { s.states[c] = intake.state }
        if intake.pool?.clubs.isEmpty ?? true { s.states[""] = intake.state }
        s.states = s.states.filter { !$0.value.isEmpty }
        do {
            var g = GymSetup.blank(owner: actor)
            g.business = s.gym
            g.locations = intake.pool?.clubs ?? []
            g.members = read.staying
            g.dues = s.dues
            g.joiningFee = s.joiningFee
            g.system = MemberSystem.named(read.system)
            let data = try Self.encoded(read)
            let rec = try store.createWorkspace(name: s.gym, vertical: "fitness", kind: "live", snapshot: try Self.encoded(g.snapshot(now: now)), dayShift: 0, now: now,
                                                read: ("members", data),
                                                events: [.setupCompleted(business: s.gym, summary: g.summary),
                                                         .membersImported(file: read.file, members: read.members.count, rows: read.rows, sha256: Store.sha256(data), merged: read.merged)], actor: actor)
            _ = try store.addRead(try Self.encoded(DailyBatch(at: DateText.isoTime(now, calendar: WallClock.localCalendar), by: actor, settings: s, listed: intake.check?.record)),
                                  source: DailyBatch.source, events: [], actor: actor, at: now, workspace: rec)
            signedIn = true
            try open(rec, in: store)
            intake.reset()
        } catch {
            problem = Problem(title: "Couldn’t save your gym", message: "Nothing was changed, and your answers are still here. \(error)")
        }
    }

    /// Everything done so far, one row for each contact.
    func exportSent() { if let desk { export(desk.csv, named: "outreach") } }
    /// The numbers and names Results shows.
    func exportResults() { if let desk { export(desk.resultsCSV(from: desk.span.map(desk.since)), named: "results") } }
    /// The people the Members page shows.
    func exportMembers() { if let desk { export(desk.membersCSV, named: "members") } }

    private func export(_ csv: String, named: String) {
        guard let desk else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(desk.settings.gym), \(named) (\(desk.today)).csv"
        guard let url = Self.exportStandIn?(panel.nameFieldStringValue) ?? (panel.runModal() == .OK ? panel.url : nil) else { return }
        do { try Data(("\u{FEFF}" + csv).utf8).write(to: url); desk.say("Saved \(url.lastPathComponent)") } catch { problem = Problem(title: "Couldn’t save that file", message: error.localizedDescription) }
    }

    /// Under test: where an export goes, in place of the Mac's own Save panel.
    static var exportStandIn: ((String) -> URL?)?
}
