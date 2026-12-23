import SwiftUI
import Observation
import IgnitrisCore

/// The gym on screen: who is leaving, who to write to today and who came back, and everything a person can do there.
/// The same for a real gym and for the practice one; only `save` and `mailer` differ. A real gym's changes are stored
/// before the screen shows them, and its emails go through the person's own Mail. The practice gym stores and sends nothing.
@MainActor
@Observable
final class GymDesk {
    enum Page: String, CaseIterable, Identifiable {
        case leaving, write, back
        var id: String { rawValue }
        var title: String {
            switch self {
            case .leaving: "Who’s leaving"
            case .write: "Write today"
            case .back: "Who came back"
            }
        }
    }

    /// What is being asked over the page.
    enum Ask: Equatable {
        /// The check before the very first email: for the one on screen, or for all of today's.
        case first(all: Bool)
        case all
        case details
    }

    enum Mark: Equatable { case sending, sent, called, skipped }

    struct Note: Equatable {
        enum Back: Equatable { case none, cancel, undo([String]) }
        let id = UUID()
        let text: String
        var back = Back.none
    }

    /// Why the last email didn't go.
    struct Stuck: Equatable {
        let title: String
        let text: String
        var settings = false
        /// It may or may not have gone, and is written down as sent: what to undo if it didn't.
        var perhaps: [String]?
    }

    /// Someone found by a name or an address, to stop writing to.
    struct Found: Identifiable {
        let name: String, email: String, keys: [String]
        var id: String { keys.first ?? name }
    }

    struct Letter: Equatable {
        let person: DailyPerson
        let kind: DailyKind
        let subject: String
        let body: String
    }

    let practice: Bool
    let seed: String
    private(set) var today: String
    private(set) var read: MemberRead
    private(set) var pool: DailyPool
    private(set) var book: DailyBook
    /// Today's list for the location chosen, and for the whole gym.
    private(set) var plan = DailyPlan()
    private(set) var dayPlan = DailyPlan()

    var page = Page.leaving
    /// The location whose people are shown on Write today; empty for all of them.
    private(set) var place = ""
    private(set) var selected: String?
    /// Messages changed and not sent yet, each for one person as they stood when it was written (see `draft`).
    private(set) var drafts: [String: String] = [:]
    /// Who is on today's list, by location, so a changed setting doesn't deal it again while someone is reading it.
    @ObservationIgnored private var shown: [String: Set<String>] = [:]
    var ask: Ask?
    private(set) var note: Note?
    var stuck: Stuck?
    /// People whose message is open in the person's own email program, waiting for them to press Send there.
    private(set) var opened = Set<String>()
    private(set) var working = false

    /// Held for a few seconds, so a slip can be called back.
    private(set) var waiting: [Letter] = []
    /// On their way out through Mail, one at a time.
    private(set) var outbox: [Letter] = []
    @ObservationIgnored private var hold: Task<Void, Never>?
    @ObservationIgnored private var post: Task<Void, Never>?
    @ObservationIgnored private var noteTask: Task<Void, Never>?
    /// Nothing leaves while the app asks whether to close.
    @ObservationIgnored private var paused = false
    @ObservationIgnored private var pressed: ContinuousClock.Instant?

    @ObservationIgnored private let save: (DailyBatch) throws -> Void
    @ObservationIgnored private let mailer: Mailer?
    @ObservationIgnored private let clock: () -> String
    let actor: String
    static let holdFor = 6.0

    init(practice: Bool, seed: String, today: String, read: MemberRead, pool: DailyPool, book: DailyBook, actor: String,
         mailer: Mailer?, clock: @escaping () -> String, save: @escaping (DailyBatch) throws -> Void) {
        self.practice = practice; self.seed = seed; self.today = today; self.read = read; self.pool = pool; self.book = book
        self.actor = actor; self.mailer = mailer; self.clock = clock; self.save = save
        refresh()
        selected = nextOpen(after: nil)
    }

    var settings: DailySettings { book.settings }
    var results: DailyResults { book.results() }

    /// A location's name, or the gym's for a list with no locations in it.
    func named(_ club: String) -> String { club.isEmpty ? settings.gym : club }

    /// Days since the list on screen was made.
    var listAge: Int { DayNumber.between(read.day, today) ?? 0 }

    /// Something is being asked, or emails are still on their way.
    var busy: Bool { ask != nil || sendingCount > 0 }
    var sendingCount: Int { waiting.count + outbox.count }

    // MARK: Today's people

    private func refresh() {
        dayPlan = book.plan(pool, today: today, seed: seed, keeping: shown[""] ?? [])
        plan = place.isEmpty ? dayPlan : book.plan(only(place), today: today, seed: seed, keeping: shown[place] ?? [])
    }

    private func only(_ club: String) -> DailyPool {
        var p = pool
        p.quiet.removeAll { $0.club != club }
        p.quit.removeAll { $0.club != club }
        return p
    }

    func mark(_ p: DailyPerson) -> Mark? {
        if waiting.contains(where: { $0.person.id == p.id }) || outbox.contains(where: { $0.person.id == p.id }) { return .sending }
        switch book.touch(of: p, on: today)?.how {
        case .sent: return .sent
        case .called: return .called
        case .skipped: return .skipped
        case .alone, nil: return nil
        }
    }

    var person: DailyPerson? { selected.flatMap { id in plan.people.first { $0.id == id } } }
    var open: [DailyPerson] { plan.people.filter { mark($0) == nil } }
    var openToday: Int { dayPlan.people.filter { mark($0) == nil }.count }
    /// Those of them an email can go to.
    var letters: [DailyPerson] { open.filter(\.byEmail) }
    /// Everyone there is to write to is dealt with, though a few emails may still be on their way.
    var doneToday: Bool { openToday == 0 }

    private func nextOpen(after id: String?) -> String? {
        let list = plan.people
        let from = id.flatMap { i in list.firstIndex { $0.id == i } } ?? -1
        let left = list.enumerated().filter { mark($0.element) == nil }
        return (left.first { $0.offset > from } ?? left.first)?.element.id
    }

    func select(_ id: String) { selected = id }

    /// Up and down the list with the arrow keys.
    func step(_ by: Int) {
        guard let i = plan.people.firstIndex(where: { $0.id == selected }) else { selected = plan.people.first?.id; return }
        selected = plan.people[max(0, min(plan.people.count - 1, i + by))].id
    }

    /// Opens Write today, for one location or for all of them.
    func write(_ club: String = "") {
        place = club
        refresh()
        selected = nextOpen(after: nil)
        page = .write
    }

    /// A new day: a new twenty. The practice gym stays on its own day.
    func newDay() {
        let now = clock()
        guard !practice, now > today, waiting.isEmpty, outbox.isEmpty else { return }
        today = now
        opened = []
        shown = [:]
        refresh()
        selected = nextOpen(after: nil)
    }

    // MARK: The message

    func subject(_ p: DailyPerson) -> String { DailyWords.subject(p, settings, today: today) }

    func text(_ p: DailyPerson) -> String {
        if let t = book.touch(of: p, on: today), let b = t.body, !b.isEmpty { return b }
        return drafts[draft(p)] ?? (p.byEmail ? DailyWords.body(p, settings, today: today) : DailyWords.script(p, settings, today: today))
    }

    func edit(_ p: DailyPerson, _ text: String) {
        guard mark(p) == nil else { return }
        drafts[draft(p)] = text
    }

    /// A check-in someone changed is no message for them once a newer list shows they quit.
    private func draft(_ p: DailyPerson) -> String { "\(p.id)|\(p.since)|\(DailyWords.kind(p, today: today).rawValue)" }

    private func letter(_ p: DailyPerson) -> Letter {
        Letter(person: p, kind: DailyWords.kind(p, today: today), subject: subject(p), body: text(p))
    }

    // MARK: Sending

    var ready: Bool { settings.checked && settings.missing.isEmpty }

    /// A double click, or a key held down, is one press: the second would land on the next person.
    private func tooSoon() -> Bool {
        let now = ContinuousClock.now
        defer { pressed = now }
        return pressed.map { now - $0 < .milliseconds(400) } ?? false
    }

    /// Sends the message on screen, after the one check before the first ever email.
    func send() {
        guard !tooSoon() else { return }
        sendShown()
    }

    private func sendShown() {
        guard let p = person, p.byEmail, mark(p) == nil else { return }
        guard ready else { ask = .first(all: false); return }
        if settings.route == .own, !practice {
            if opened.contains(p.id) { finish(p, .sent, "Marked \(p.first) as sent") } else { openOwn(p) }
            return
        }
        putOnHold([letter(p)], "Sending to \(p.first)")
    }

    func askAll() { ask = ready ? .all : .first(all: true) }

    func sendAll() {
        guard ask == .all else { return }
        ask = nil
        // Nor does a second click land on what was behind the question.
        pressed = .now
        sendLetters(to: letters)
    }

    private func sendLetters(to people: [DailyPerson]) {
        let all = people.map(letter)
        guard !all.isEmpty, ready, settings.route == .mail || practice else { return }
        putOnHold(all, all.count == 1 ? "Sending to \(all[0].person.first)" : "Sending \(all.count) emails")
    }

    private func putOnHold(_ l: [Letter], _ text: String) {
        release()
        stuck = nil
        waiting = l
        selected = nextOpen(after: selected)
        show(Note(text: text, back: .cancel))
        hold = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.holdFor))
            guard !Task.isCancelled else { return }
            self?.release()
        }
    }

    /// Whatever is held goes now.
    func release() {
        hold?.cancel()
        hold = nil
        guard !waiting.isEmpty else { return }
        outbox += waiting
        waiting = []
        if note?.back == .cancel { note = nil }
        deliver()
    }

    private func deliver() {
        guard post == nil else { return }
        post = Task { [weak self] in
            while let self, !self.paused, let next = self.outbox.first {
                guard self.book.mayEmail(next.person, on: self.today) else {
                    self.outbox.removeAll { $0.person.id == next.person.id }
                    self.refresh()
                    continue
                }
                let done = (person: next.person, how: DailyHow.sent, kind: next.kind, subject: Optional(next.subject), body: Optional(next.body))
                do {
                    try await self.mailer?.send(next, settings: self.settings)
                } catch {
                    // The rest stay on the list, not sent.
                    self.outbox = []
                    if Mailer.mayHaveGone(error) {
                        // Written down as sent until the person says otherwise: better one too few than the same one twice.
                        guard let ids = self.keep([done], gone: true) else { break }
                        self.stuck = Mailer.stuck(error, first: next.person.first, perhaps: ids)
                    } else {
                        self.stuck = Mailer.stuck(error, first: next.person.first)
                    }
                    self.selected = next.person.id
                    break
                }
                let kept = self.keep([done], gone: true) != nil
                self.outbox.removeAll { $0.person.id == next.person.id }
                // With no way to write down who was sent one, no more go: they would all come up again.
                guard kept else { self.outbox = []; break }
                // A breath between emails, so Mail and the window stay quick.
                if self.mailer != nil, !self.outbox.isEmpty { try? await Task.sleep(for: .milliseconds(700)) }
            }
            self?.post = nil
            // Midnight may have passed on the way.
            self?.newDay()
        }
    }

    /// Mail didn't answer, and the person has looked: that email isn't in Sent.
    func didNotGo(_ ids: [String]) {
        stuck = nil
        undo(ids)
    }

    private func openOwn(_ p: DailyPerson) {
        let l = letter(p)
        guard Mailer.openOwn(l, settings: settings) else {
            stuck = Stuck(title: "No email program opened", text: "Set one up as your Mac’s default for email, or choose Mail in your gym’s details.")
            return
        }
        opened.insert(p.id)
    }

    /// Sends the message on screen to the gym's own address, to see how it arrives.
    func sendTest(_ settings: DailySettings) async -> Stuck? {
        guard let p = person ?? plan.people.first(where: \.byEmail) else { return nil }
        guard !practice, let mailer else { return nil }
        let me = Letter(person: p, kind: .checkIn, subject: "Test: \(DailyWords.subject(p, settings, today: today))", body: DailyWords.body(p, settings, today: today))
        do { try await mailer.send(me, settings: settings, to: settings.from.trimmed); return nil } catch { return Mailer.stuck(error, first: "the test") }
    }

    // MARK: Calls, skips and taking things back

    func called() { if !tooSoon(), let p = person, mark(p) == nil { finish(p, .called, "Marked \(p.first) as called") } }
    func skip() { if !tooSoon(), let p = person, mark(p) == nil { finish(p, .skipped, "Skipped \(p.first)") } }

    private func finish(_ p: DailyPerson, _ how: DailyHow, _ text: String) {
        release()
        let mail = how == .sent
        guard let ids = keep([(person: p, how: how, kind: DailyWords.kind(p, today: today), subject: mail ? subject(p) : nil, body: mail ? self.text(p) : nil)]) else { return }
        opened.remove(p.id)
        selected = nextOpen(after: p.id)
        show(Note(text: text, back: .undo(ids)))
    }

    /// Stores what was done, with anyone left alone who came up before them at the same location. Nil when it couldn't
    /// be stored; an email that has `gone` still counts as sent for as long as the app is open.
    @discardableResult
    private func keep(_ done: [(person: DailyPerson, how: DailyHow, kind: DailyKind, subject: String?, body: String?)], gone: Bool = false) -> [String]? {
        var touches: [DailyTouch] = []
        for (club, some) in Dictionary(grouping: done, by: \.person.club) {
            touches += book.dealing(with: some, in: book.plan(only(club), today: today, seed: seed, limit: 1_000_000), today: today)
        }
        let batch = DailyBatch(at: stamp, by: actor, touches: touches)
        var stored = true
        do { try save(batch) } catch {
            stored = false
            stuck = Stuck(title: gone ? "Sent, but not written down" : "That wasn’t saved",
                          text: gone ? "The email to \(done.first?.person.first ?? "them") went, but Ignitris couldn’t keep a note of it, so it stopped there. \(error.localizedDescription)"
                              : "Nothing was changed. \(error.localizedDescription)")
            guard gone else { return nil }
        }
        book.apply(batch)
        refresh()
        return stored ? touches.map(\.id) : nil
    }

    func takeBack() {
        guard let n = note else { return }
        switch n.back {
        case .none: break
        case .cancel:
            hold?.cancel()
            selected = waiting.first?.person.id
            waiting = []
        case .undo(let ids): guard undo(ids) else { return }
        }
        note = nil
    }

    @discardableResult
    private func undo(_ ids: [String]) -> Bool {
        let who = book.touches.first { ids.contains($0.id) && $0.how != .alone }
        guard put(DailyBatch(at: stamp, by: actor, undone: ids)) else { return false }
        refresh()
        if let who { selected = plan.people.first { !Set($0.keys).isDisjoint(with: who.keys) }?.id ?? selected }
        return true
    }

    /// Stores a change, then shows it. False, with the reason in `stuck`, when it couldn't be stored.
    private func put(_ b: DailyBatch) -> Bool {
        do { try save(b) } catch { stuck = Stuck(title: "That wasn’t saved", text: "Nothing was changed. \(error.localizedDescription)"); return false }
        book.apply(b)
        return true
    }

    private func show(_ n: Note) {
        note = n
        noteTask?.cancel()
        noteTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.holdFor))
            guard !Task.isCancelled, self?.note?.id == n.id else { return }
            self?.note = nil
        }
    }

    /// The reason, for a sheet to show on itself.
    func takeStuck() -> Stuck? { defer { stuck = nil }; return stuck }

    func say(_ text: String) { show(Note(text: text)) }

    /// Holds everything where it is while the app asks whether to close.
    func pause() {
        paused = true
        hold?.cancel()
        hold = nil
    }

    /// Emails are going out this moment, one of them perhaps already with Mail.
    var midway: Bool { post != nil }

    /// Waits for the one Mail has, so it is written down before the app closes; after `pause` no other follows it.
    /// False when Mail didn't say whether it went: the app stays open and asks.
    func settle() async -> Bool {
        while post != nil { try? await Task.sleep(for: .milliseconds(50)) }
        guard stuck?.perhaps != nil else { return true }
        waiting = []
        paused = false
        return false
    }

    /// Sends whatever is held and waits until all of it has gone, before the app closes.
    func sendRest() async {
        paused = false
        release()
        if !outbox.isEmpty { deliver() }
        while !outbox.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
    }

    // MARK: Someone asked for no more

    /// Nothing more goes to them, nor to anyone who reads the same inbox, starting with what is still on its way.
    @discardableResult
    func stop(_ name: String, keys: [String]) -> Bool {
        let inboxes = Set(keys.compactMap(Identity.address))
        func theirs(_ l: Letter) -> Bool { !Set(l.person.keys).isDisjoint(with: keys) || inboxes.contains(l.person.email.lowercased()) }
        waiting.removeAll(where: theirs)
        outbox.removeAll(where: theirs)
        if waiting.isEmpty, note?.back == .cancel { hold?.cancel(); hold = nil; note = nil }
        guard !book.hasStopped(keys) else { return true }
        guard put(DailyBatch(at: stamp, by: actor, stops: [DailyStop(day: today, name: name, keys: keys)])) else { return false }
        refresh()
        if person == nil { selected = nextOpen(after: nil) }
        return true
    }

    /// People with these letters in their name or email: on the newest list, or written to before and gone from it.
    /// An address that is on neither can still be stopped, once it is typed whole.
    func find(_ text: String) -> [Found] {
        let t = text.trimmed.lowercased()
        guard t.count >= 2 else { return [] }
        var out: [Found] = [], seen = Set<String>()
        func add(_ f: Found) {
            guard !f.keys.isEmpty, seen.isDisjoint(with: f.keys), !book.hasStopped(f.keys) else { return }
            seen.formUnion(f.keys)
            out.append(f)
        }
        for m in read.members where out.count < 5 && (m.name.lowercased().contains(t) || m.email.lowercased().contains(t)) {
            add(Found(name: DailyWords.tidy(m.name), email: m.email.trimmed, keys: Identity.keys(m)))
        }
        for d in book.touches.reversed() where out.count < 5 && d.how != .alone {
            let email = d.keys.lazy.compactMap(Identity.address).first ?? ""
            if d.name.lowercased().contains(t) || email.contains(t) { add(Found(name: d.name, email: email, keys: d.keys)) }
        }
        if out.isEmpty, DailyPool.isEmail(t), !book.hasStopped(address: t) { add(Found(name: t, email: "", keys: ["e:\(t)|"])) }
        return out
    }

    /// Whether these letters are someone who has already been stopped.
    func alreadyStopped(_ text: String) -> Bool {
        let t = text.trimmed.lowercased()
        return t.count >= 2 && book.stops.contains { $0.name.lowercased().contains(t) || $0.keys.contains { Identity.address($0)?.contains(t) ?? false } }
    }

    // MARK: Details, and newer lists

    @discardableResult
    func change(_ s: DailySettings) -> Bool {
        guard s != settings else { return true }
        let moved = s.states != settings.states
        guard put(DailyBatch(at: stamp, by: actor, settings: s)) else { return false }
        shown[""] = Set(dayPlan.people.map(\.id))
        if !place.isEmpty { shown[place] = Set(plan.people.map(\.id)) }
        if moved { pool = DailyPool(read, states: s.states) }
        refresh()
        if person == nil { selected = nextOpen(after: nil) }
        return true
    }

    /// Which state a location is in, for the rules on offers there.
    func setState(_ state: String, of club: String) {
        var s = settings
        s.states[club] = state
        change(s)
    }

    /// The person's answers to the check before the first email, then on with what they pressed: to the people they
    /// were looking at and nobody else, whatever the answers did to the list. False when they couldn't be stored.
    func passCheck(_ s: DailySettings, all: Bool) -> Bool {
        guard case .first = ask else { return true }
        var s = s
        s.checked = true
        let one = person, everyone = Set(letters.map(\.id))
        guard s.missing.isEmpty, change(s) else { return false }
        ask = nil
        pressed = .now
        // Someone who sends from their own email does it one at a time.
        if all, s.route == .mail || practice {
            sendLetters(to: letters.filter { everyone.contains($0.id) })
        } else if let one {
            guard plan.people.contains(where: { $0.id == one.id }) else { say("\(one.first) is one of the people left alone. Nothing was sent."); return true }
            selected = one.id
            sendShown()
        }
        return true
    }

    /// A newer member list, already stored with who it shows to be back.
    func adopt(_ new: MemberRead, pool: DailyPool, batch: DailyBatch) {
        read = new
        self.pool = pool
        book.apply(batch)
        today = max(today, clock())
        opened = []
        shown = [:]
        refresh()
        selected = nextOpen(after: nil)
    }

    /// The practice gym four weeks on.
    func skipAhead() {
        guard practice, !working, book.looked == nil else { return }
        release()
        working = true
        let read = read, book = book, today = today, seed = seed, states = settings.states
        Task {
            let (a, pool) = await Task.detached(priority: .userInitiated) {
                let a = PracticeGym.ahead(read, book: book, from: today, seed: seed)
                return (a, DailyPool(a.read, states: states))
            }.value
            for b in a.batches { self.book.apply(b) }
            self.read = a.read
            self.pool = pool
            self.today = a.today
            self.place = ""
            self.shown = [:]
            self.drafts = [:]
            self.note = nil
            self.refresh()
            self.selected = self.nextOpen(after: nil)
            self.working = false
        }
    }

    private var stamp: String { DateText.isoTime(Date(), calendar: WallClock.localCalendar) }

    /// Everything done so far, for a spreadsheet.
    var csv: String {
        var lines = ["Date,Name,Location,What was done,Subject,Message,Came back"]
        for t in book.touches where t.how != .alone {
            let how = switch t.how { case .sent: "Emailed"; case .called: "Called"; case .skipped: "Skipped"; case .alone: "" }
            lines.append([t.day, t.name, t.club, how, t.subject ?? "", t.body ?? "", book.returns[t.id]?.day ?? ""].map(CSV.quoted).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}
