import AppKit
import UserNotifications
import IgnitrisCore

/// Folder watching for new member lists, and due-date reminders. Both opt-in in Settings and stored per gym on this
/// Mac. Neither imports on its own: a file found in the folder opens the same review as a manual pick.
extension AppModel {
    /// Loads the gym's folder and reminder settings and checks both now, on app activation, and every ten minutes.
    func startWatchingLists() {
        listFolder = nil
        remindWhenDue = false
        guard !Self.isPreview, let rec = record, !rec.isSample else { return }
        if let data = UserDefaults.standard.data(forKey: "listFolder.\(rec.id)") {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) {
                listFolder = url
                // Folder moved or renamed: refresh the stale bookmark.
                if stale, let fresh = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                    UserDefaults.standard.set(fresh, forKey: "listFolder.\(rec.id)")
                }
            }
        }
        remindWhenDue = UserDefaults.standard.bool(forKey: "remindWhenDue.\(rec.id)")
        if listWatch == nil {
            listWatch = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.checkLists() }
            }
            listWatchActive = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.checkLists() }
            }
        }
        checkLists()
    }

    func checkLists() {
        checkListFolder()
        checkDue()
    }

    // MARK: Folder

    func chooseListFolder() {
        guard let rec = record, !rec.isSample else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Watch This Folder"
        panel.message = "Choose the folder you save member lists to. Ignitris opens each new one for you to check."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(data, forKey: "listFolder.\(rec.id)")
            listFolder = url
            say("New member lists saved to \(url.lastPathComponent) will open here.")
            checkListFolder()
        } catch {
            problem = Problem(title: "Ignitris couldn’t watch that folder", message: error.localizedDescription)
        }
    }

    func stopWatchingListFolder() {
        guard let rec = record else { return }
        UserDefaults.standard.removeObject(forKey: "listFolder.\(rec.id)")
        listFolder = nil
        say("Ignitris no longer watches a folder for member lists.")
    }

    /// Opens the newest member list saved since the last import, if nothing else is open. Each file is offered once;
    /// files that don't parse as member lists are skipped silently, since the folder may hold other spreadsheets.
    func checkListFolder() {
        guard let folder = listFolder, let rec = record, !rec.isSample, case .ready = phase, !locked, setup == nil,
              reimportTable == nil, !readingFile, problem == nil else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return }
        var byName: [String: URL] = [:]
        let files: [ListFolder.File] = urls.compactMap { u in
            guard let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true, let d = v.contentModificationDate else { return nil }
            byName[u.lastPathComponent] = u
            return ListFolder.File(name: u.lastPathComponent, saved: d.addingTimeInterval(Self.clockShift))
        }
        let offeredKey = "listFolderOffered.\(rec.id)"
        var offered = Set(UserDefaults.standard.stringArray(forKey: offeredKey) ?? [])
        let after = members.flatMap { WallClock(dayShift: 0).parse($0.readAt) }
        let fresh = ListFolder.fresh(files, after: after, offered: offered, calendar: WallClock.localCalendar)
        guard !fresh.isEmpty else { return }
        for f in fresh { offered.insert(ListFolder.key(f)) }
        UserDefaults.standard.set(Array(offered), forKey: offeredKey)
        let found = fresh.compactMap { byName[$0.name] }
        Task {
            let lists = await Task.detached(priority: .utility) { () -> [URL] in
                let scoped = folder.startAccessingSecurityScopedResource()
                defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
                return found.filter { u in
                    guard let data = try? Data(contentsOf: u), let t = try? MemberTable(fileName: u.lastPathComponent, data: data) else { return false }
                    let m = t.guessMapping()
                    return MemberTable.canName(m) && (m[.status] != nil || m[.ended] != nil || m[.lastVisit] != nil)
                }
            }.value
            guard !lists.isEmpty, reimportTable == nil, setup == nil, !readingFile, !locked else { return }
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            say(lists.count == 1 ? "Found a newer member list in \(folder.lastPathComponent): \(lists[0].lastPathComponent)."
                                 : "Found \(lists.count) newer member list files in \(folder.lastPathComponent).")
            chooseMemberFiles(lists, forSetup: false)
        }
    }

    // MARK: Reminder

    func setRemindWhenDue(_ on: Bool) {
        guard let rec = record, !rec.isSample else { return }
        remindWhenDue = on
        UserDefaults.standard.set(on, forKey: "remindWhenDue.\(rec.id)")
        guard on, Self.canNotify else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Task { @MainActor in
                if !granted { self.say("Notifications are off for Ignitris. Turn them on in System Settings, Notifications.") }
                self.checkDue()
            }
        }
    }

    /// One notification per handed-over list whose window has elapsed with no newer member list.
    func checkDue() {
        guard remindWhenDue, Self.canNotify, let rec = record, !rec.isSample, let ws = workspace else { return }
        let today = DateText.iso(now, calendar: WallClock.localCalendar)
        let due = ListFolder.due(ListJob.allCases.map { ($0, book($0)) }, lastList: members?.day, today: today)
        let toldKey = "dueReminded.\(rec.id)"
        var told = Set(UserDefaults.standard.stringArray(forKey: toldKey) ?? [])
        let new = due.filter { !told.contains($0.key) }
        guard let first = new.first else { return }
        for d in new { told.insert(d.key) }
        UserDefaults.standard.set(Array(told), forKey: toldKey)
        let system = ws.meta.system.flatMap { $0.isEmpty ? nil : $0 } ?? "your system"
        let which = new.count == 1
            ? "Your \(first.job == .winback ? "win-back" : "drifting") list from \(Self.shown(first.sent)) has had its days."
            : "\(new.count) of your lists have had their days."
        let counts = new.allSatisfy { $0.job == .drifting } ? "who stayed" : "who came back"
        let content = UNMutableNotificationContent()
        content.title = "A member list is due"
        content.body = "\(which) Export your member list from \(system) and bring it in, and Ignitris counts \(counts)."
            + (listFolder.map { " Save it to \($0.lastPathComponent) and it opens by itself." } ?? "")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "due.\(rec.id).\(first.key)", content: content, trigger: nil))
    }

    /// UNUserNotificationCenter requires a bundled .app, not a bare test binary.
    static var canNotify: Bool { Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil }
}
