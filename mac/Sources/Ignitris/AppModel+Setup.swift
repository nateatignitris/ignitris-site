import SwiftUI
import IgnitrisCore
import IgnitrisStore

/// The screens of a gym that has set up but has no daily data yet.
enum LiveScreen: String, CaseIterable, Identifiable, Hashable {
    case start, overview, winbacks, drifting, members, report, setup
    var id: String { rawValue }

    var title: String {
        switch self {
        case .start: "Getting started"
        case .overview: "Overview"
        case .report: "Report"
        case .winbacks: "Win-backs"
        case .drifting: "Drifting members"
        case .members: "Members"
        case .setup: "Your setup"
        }
    }

    var icon: String {
        switch self {
        case .start: "flag.checkered"
        case .overview: "square.grid.2x2"
        case .report: "chart.bar.doc.horizontal"
        case .winbacks: "arrow.counterclockwise"
        case .drifting: "hourglass"
        case .members: "person.2"
        case .setup: "list.bullet.rectangle"
        }
    }
}

/// The setup answers while setup is open: one JSON file, plus the member file exactly as chosen.
/// Both are written whole (atomically), so a crash leaves the old copy or the new one, never half of one.
@MainActor
enum SetupDrafts {
    static var answersURL: URL { AppModel.dataDirectory.appendingPathComponent("Setup answers.json") }
    static var fileURL: URL { AppModel.dataDirectory.appendingPathComponent("Setup member file") }

    static var exists: Bool { FileManager.default.fileExists(atPath: answersURL.path) }

    static func load() -> GymSetup? {
        guard let d = try? Data(contentsOf: answersURL) else { return nil }
        return try? JSONDecoder().decode(GymSetup.self, from: d)
    }

    static func save(_ s: GymSetup) throws {
        try FileManager.default.createDirectory(at: AppModel.dataDirectory, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        try enc.encode(s).write(to: answersURL, options: .atomic)
    }

    static func saveFile(_ d: Data) throws {
        try FileManager.default.createDirectory(at: AppModel.dataDirectory, withIntermediateDirectories: true)
        try d.write(to: fileURL, options: .atomic)
    }

    static func loadFile() -> Data? { try? Data(contentsOf: fileURL) }
    static func removeFile() { try? FileManager.default.removeItem(at: fileURL) }

    static func clear() {
        try? FileManager.default.removeItem(at: answersURL)
        removeFile()
    }
}

extension AppModel {
    /// The setup answers as a binding for the setup screens.
    var setupBinding: Binding<GymSetup> {
        Binding(get: { self.setup ?? GymSetup() }, set: { self.setup = $0 })
    }

    var draftName: String? {
        let n = (setup ?? SetupDrafts.load())?.business.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return n.isEmpty ? nil : n
    }

    // MARK: Opening and closing setup

    /// Opens setup where it was left. `from` starts again from an earlier setup's answers, without its member file.
    func startSetup(from earlier: GymSetup? = nil) {
        guard !locked else { return }
        signedIn = true
        if setup == nil {
            if var s = earlier {
                s.step = .gym
                s.reached = .review
                s.importFile = nil
                s.importCarried = nil
                s.mapping = [:]
                s.textsConsent = false
                s.easyCancel = false
                SetupDrafts.removeFile()
                setup = s
            } else {
                setup = SetupDrafts.load() ?? GymSetup.blank(owner: actor)
            }
        }
        if setupTable == nil, let name = setup?.importFile {
            if let data = SetupDrafts.loadFile(), var t = try? MemberTable(fileName: name, data: data) {
                t.carried = setup?.importCarried
                setupTable = t
                refreshSetupPreview()
            } else {
                setup?.importFile = nil
                setup?.mapping = [:]
            }
        }
        flushDraft()
    }

    /// Closes setup and keeps the answers for next time.
    func closeSetup() {
        flushDraft()
        setup = nil
        setupTable = nil
        setupPreview = nil
    }

    /// Throws the answers away. Nothing else is touched.
    func discardSetup() {
        draftTask?.cancel()
        setup = nil
        setupTable = nil
        setupPreview = nil
        SetupDrafts.clear()
        draftExists = false
    }

    func setupGo(_ step: SetupStep) {
        guard var s = setup else { return }
        s.step = step
        if step.rawValue > s.reached.rawValue { s.reached = step }
        setup = s
        flushDraft()
    }

    func draftChanged() {
        draftTask?.cancel()
        draftTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.flushDraft()
        }
    }

    func flushDraft() {
        draftTask?.cancel()
        guard let s = setup else { return }
        do {
            try SetupDrafts.save(s)
            draftExists = true
        } catch {
            problem = Problem(title: "Your setup answers weren’t saved", message: "Ignitris will try again with your next change. \(error)")
        }
    }

    // MARK: The member file

    /// Reads the member files the person chose, away from the main thread, then keeps them beside the answers so
    /// setup can be closed and resumed. Two or more files from one system (a list of people and a list of
    /// memberships) are read as one list, and that list is what is kept.
    func chooseMemberFiles(_ urls: [URL], forSetup: Bool = true) {
        guard !urls.isEmpty else { return }
        var files: [(name: String, data: Data)] = []
        // When each file was last saved: the latest it can have been exported.
        var saved: [Date] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            // A Numbers document is a spreadsheet Ignitris can't read: say how to get one it can.
            if url.pathExtension.lowercased() == "numbers" {
                problem = Problem(title: "Ignitris can’t read Numbers files",
                                  message: "In Numbers, choose File > Export To > CSV or Excel, then choose the exported file here.")
                return
            }
            // On the app's own clock, which the pictures move forward.
            if let d = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                saved.append(d.addingTimeInterval(Self.clockShift))
            }
            do { files.append((url.lastPathComponent, try Data(contentsOf: url))) } catch {
                problem = Problem(title: "Ignitris couldn’t open \(url.lastPathComponent)", message: error.localizedDescription)
                return
            }
        }
        readingFile = true
        let chosen = files
        let savedOn = saved.count == urls.count ? saved.min().map { DateText.iso($0, calendar: WallClock.localCalendar) } : nil
        // A file with no location column can be named for one of the gym's locations.
        let places = forSetup ? setup?.locations ?? [] : workspace?.meta.clubs ?? []
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                let files = chosen
                return Result { () -> (MemberTable, Data) in
                    if files.count == 1 { return (try MemberTable(fileName: files[0].name, data: files[0].data), files[0].data) }
                    let both = try MemberTable.combining(files, locations: places, now: Date())
                    return (both.table, both.data)
                }
            }.value
            readingFile = false
            switch result {
            case .failure(let e):
                problem = Problem(title: files.count == 1 ? "Ignitris couldn’t read that file" : "Ignitris couldn’t read those files", message: e.localizedDescription)
            case .success(var (t, data)) where forSetup:
                t.savedOn = savedOn
                do { try SetupDrafts.saveFile(data) } catch {
                    problem = Problem(title: "That file wasn’t kept", message: String(describing: error))
                    return
                }
                setupTable = t
                setup?.importFile = t.fileName
                setup?.importCarried = t.carried
                setup?.setMapping(t.guessMapping())
                refreshSetupPreview()
                orb(.reading, next: .found, at: .setup)
            case .success(var (t, _)):
                t.savedOn = savedOn
                reimportTable = t
                reimportMapping = mapping(like: members, for: t)
                refreshReimportPreview()
                orb(.reading, next: .found, at: .topBar)
            }
        }
    }

    /// A member list opened from Finder (Open With, or dropped on the Dock icon). It goes into setup while setup
    /// is open or before any gym is set up; otherwise it is offered to the person's gym as a newer list.
    func openFromFinder(_ urls: [URL]) {
        guard store != nil, !locked else { fileFromFinder = urls; return }
        if setup != nil {
            setupGo(.members)
            chooseMemberFiles(urls, forSetup: true)
        } else {
            takeLists(urls)
        }
    }

    /// One member file, as chosen or dropped.
    func chooseMemberFile(_ url: URL, forSetup: Bool = true) { chooseMemberFiles([url], forSetup: forSetup) }

    func removeMemberFile() {
        previewTask?.cancel()
        setupTable = nil
        setupPreview = nil
        setup?.importFile = nil
        setup?.importCarried = nil
        setup?.mapping = [:]
        SetupDrafts.removeFile()
    }

    func setSetupColumn(_ f: MemberField, _ column: Int?) {
        setup?.mapping[f.rawValue] = column
        refreshSetupPreview()
    }

    func refreshSetupPreview() {
        guard let t = setupTable, let s = setup else { setupPreview = nil; return }
        let mapping = s.fieldMapping, system = s.systemName
        setupPreview = nil
        guard MemberTable.canName(mapping) else { return }
        previewTask?.cancel()
        previewTask = Task {
            let read = await Task.detached(priority: .userInitiated) { t.read(mapping: mapping, system: system, now: Date()) }.value
            guard !Task.isCancelled else { return }
            setupPreview = read
        }
    }

    func addLocations(_ names: [String]) {
        guard var s = setup else { return }
        for n in names where !s.locations.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { s.locations.append(n) }
        setup = s
    }

    /// Notes where a picked place stands, once Apple Maps has said. Nothing happens if setup was closed or the place
    /// removed in the meantime.
    func placeLocated(title: String, address: String, latitude: Double, longitude: Double) {
        guard var s = finderSetup, let name = s.placeName(title: title, address: address) else { return }
        s.places?[name]?.latitude = latitude
        s.places?[name]?.longitude = longitude
        finderSetup = s
    }

    /// Notes what Apple Maps knows of a picked place: where it stands and its address in parts, with Apple's own id
    /// for it, so a later search knows it however its address is written.
    func placeFound(title: String, address: String, site: FoundSite) {
        guard let name = finderSetup?.placeName(title: title, address: address) else { return }
        placeLearned(name, site: site)
    }

    /// The same, for a location in the list by its name. What the owner saved is kept: only what is missing is filled in.
    func placeLearned(_ name: String, site: FoundSite) {
        guard var s = finderSetup, var p = s.places?[name] else { return }
        p.latitude = p.latitude ?? site.latitude
        p.longitude = p.longitude ?? site.longitude
        if p.street == nil, !site.street.isEmpty { p.street = site.street }
        if p.city == nil, !site.city.isEmpty { p.city = site.city }
        if p.state == nil, !site.region.isEmpty { p.state = site.region.uppercased() }
        if p.postalCode == nil, !site.postalCode.isEmpty { p.postalCode = site.postalCode }
        if p.country == nil, !site.country.isEmpty { p.country = site.country.uppercased() }
        if !site.sourceIDs.isEmpty { p.sourceIDs = (p.sourceIDs ?? [:]).merging(site.sourceIDs) { old, _ in old } }
        p.sources = Array(Set((p.sources ?? []) + site.sources.map(\.rawValue))).sorted()
        s.places?[name] = p
        finderSetup = s
    }

    /// A location in the owner's list was clicked, in the list or in the drawing: lit at once, and its business's
    /// other locations found, the same way as for a place clicked in the search.
    func selectSaved(_ name: String) {
        guard let setup = finderSetup else { return }
        let line = FoundSites.fromLine(name: name, address: setup.places?[name]?.address ?? "")
        var site = setup.foundSites.first { $0.name == name } ?? line
        if site.street.isEmpty { site.street = line.street }
        if site.city.isEmpty { site.city = line.city }
        if site.region.isEmpty { site.region = line.region }
        if site.postalCode.isEmpty { site.postalCode = line.postalCode }
        let known = site
        var click = LocationFinder.Click(from: .saved, key: LocationFinder.listKey(name), site: known)
        if known.latitude != nil || !known.street.isEmpty {
            click.lookup = { @MainActor @Sendable () async -> FoundSite? in await LocationFinder.identify(known) }
        }
        click.learned = { @MainActor @Sendable [weak self] (got: FoundSite) -> Void in self?.placeLearned(name, site: got) }
        locationFinder.select(click, near: Array((setup.places ?? [:]).values))
    }

    // MARK: Starting

    /// Turns the answers into the gym's workspace: its snapshot, its first member list and the ledger entries
    /// for both, stored in one transaction. The answers are kept until that has succeeded.
    func finishSetup() {
        guard let s = setup, let store else { return }
        if let step = s.firstUnfinished { setupGo(step); return }
        let now = Date()
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let snap = try enc.encode(s.snapshot(now: now))
            var events: [Event] = [.setupCompleted(business: s.business.trimmingCharacters(in: .whitespacesAndNewlines), summary: s.summary)]
            var read: (source: String, data: Data)?
            if let t = setupTable, s.importFile != nil {
                let mr = t.read(mapping: s.fieldMapping, system: s.systemName, now: now)
                let data = try enc.encode(mr)
                read = ("members", data)
                events.append(.membersImported(file: t.fileName, members: mr.members.count, rows: mr.rows, sha256: Store.sha256(data), merged: mr.merged))
            }
            let name = s.business.trimmingCharacters(in: .whitespacesAndNewlines)
            let rec = try store.createWorkspace(name: name, vertical: "fitness", kind: "live", snapshot: snap, dayShift: 0, now: now,
                                                read: read, events: events, actor: actor)
            discardSetup()
            liveScreen = .start
            personID = nil
            try open(rec, in: store)
            orb(.celebrate, at: .topBar)
            say("Ignitris is set up for \(name).")
        } catch {
            problem = Problem(title: "Setup wasn’t saved", message: "Nothing was changed and your answers are still here. \(error)")
        }
    }

    // MARK: A newer member list

    /// Matches a new file's columns to the ones used last time, by heading; anything else is guessed.
    private func mapping(like earlier: MemberRead?, for t: MemberTable) -> [MemberField: Int] {
        var m = t.guessMapping()
        for (field, heading) in earlier?.columns ?? [:] {
            guard let f = MemberField(rawValue: field), let i = t.headers.firstIndex(of: heading) else { continue }
            m[f] = i
        }
        return m
    }

    func setReimportColumn(_ f: MemberField, _ column: Int?) {
        reimportMapping[f] = column
        refreshReimportPreview()
    }

    func refreshReimportPreview() {
        guard let t = reimportTable else { reimportPreview = nil; return }
        let mapping = reimportMapping, system = workspace?.meta.system ?? ""
        reimportPreview = nil
        guard MemberTable.canName(mapping) else { return }
        previewTask?.cancel()
        previewTask = Task {
            let read = await Task.detached(priority: .userInitiated) { t.read(mapping: mapping, system: system, now: Date()) }.value
            guard !Task.isCancelled else { return }
            reimportPreview = read
        }
    }

    func cancelReimport() {
        previewTask?.cancel()
        reimportTable = nil
        reimportPreview = nil
        reimportMapping = [:]
    }

    /// "Jan 8" for "2027-01-08".
    static func shown(_ day: String) -> String {
        let f = DateFormatter()
        f.calendar = WallClock.localCalendar
        f.timeZone = WallClock.localCalendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: day) else { return day }
        return Format.dayYear(d)
    }

    /// Stores the newer list and its ledger entry together. The previous lists are kept.
    func confirmReimport() {
        guard let t = reimportTable, let store, let rec = record, let ws = workspace else { return }
        let now = self.now
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            // A file with no leaving dates is dated from the list before it (see `leavingDated`).
            let mr = t.read(mapping: reimportMapping, system: ws.meta.system ?? "", now: now).leavingDated(after: members)
            // A file that can't be newer than the list already in, or can't tell who left, would settle lists wrongly
            // for good: it is turned away before anything is stored.
            if let why = mr.notNewer(than: members) {
                let system = ws.meta.system.flatMap { $0.isEmpty ? nil : $0 } ?? "your system"
                switch why {
                case .older(let saved, let earlier):
                    problem = Problem(title: "That file is older than your last member list",
                                      message: "\(t.fileName) was saved on \(Self.shown(saved)), before the list you brought in last (\(Self.shown(earlier))). Export a fresh member list from \(system) and choose that one. Nothing was changed.")
                case .same(let earlier):
                    problem = Problem(title: "That’s the same member list as last time",
                                      message: "Everyone in \(t.fileName) has the same status and last visit as in the list from \(Self.shown(earlier)). Export a fresh member list from \(system) and choose that one. Nothing was changed.")
                case .noStatus(let heading):
                    problem = Problem(title: "That file doesn’t say who has left",
                                      message: "Your last member list had a \(heading) column, and \(t.fileName) has none, so everyone in it would count as a member. Export it again from \(system) with each person’s status. Nothing was changed.")
                case .nothingNew(let visit):
                    problem = Problem(title: "Nothing new in that file",
                                      message: "The newest visit in \(t.fileName) is from \(Self.shown(visit)), and your last member list already had that. Export a fresh member list from \(system) and choose that one. Nothing was changed.")
                }
                return
            }
            let data = try enc.encode(mr)
            let sha = Store.sha256(data)
            // Every come-back list that has been handed over is looked up in the new member list. The list and
            // what it shows about them are stored together: both, or neither.
            var reads: [(source: String, data: Data)] = [("members", data)]
            var events: [Event] = [.membersImported(file: t.fileName, members: mr.members.count, rows: mr.rows, sha256: sha, merged: mr.merged)]
            var counts: [(ListJob, WinbackCount)] = []
            for job in ListJob.allCases {
                let book = book(job)
                for r in book.rounds {
                    guard let c = Winback.count(r, book: book, in: mr, sha256: sha) else { continue }
                    let counted = try enc.encode(c)
                    reads.append((job.countSource, counted))
                    events.append(.resultsCounted(program: job.programID, round: r.round, back: c.back.count, people: r.entries.count,
                                                  final: c.final, sha256: Store.sha256(counted)))
                    counts.append((job, c))
                }
            }
            let (kept, recs) = try store.addReads(reads, events: events, actor: actor, at: now, workspace: rec)
            try adopt(records: recs, members: (mr, kept[0]), counts: counts)
            cancelReimport()
            let comeBack = counts.filter { $0.0 == .winback }.map(\.1), drift = counts.filter { $0.0 == .drifting }.map(\.1)
            let back = comeBack.reduce(0) { $0 + $1.back.count }, stayed = drift.reduce(0) { $0 + $1.back.count }
            say("Imported \(mr.countWords) from \(t.fileName)."
                + (comeBack.isEmpty ? "" : " \(Format.plural(back, "person", "people")) from your come-back \(comeBack.count == 1 ? "list" : "lists") \(back == 1 ? "is a member" : "are members") again.")
                + (drift.isEmpty ? "" : " \(Format.plural(stayed, "person", "people")) on your drifting \(drift.count == 1 ? "list" : "lists") \(stayed == 1 ? "is" : "are") still \(stayed == 1 ? "a member" : "members")."))
        } catch {
            problem = Problem(title: "That list wasn’t imported", message: "Nothing was changed. \(error)")
        }
    }
}
