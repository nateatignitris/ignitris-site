import SwiftUI
import Observation
import IgnitrisCore

/// The gym on screen: its members, who is contacted and why, today's outreach and the results, and everything a person
/// can do there.
/// The same for a real gym and for the practice one; only `save` and `mailer` differ. A real gym's changes are stored
/// before the screen shows them, and its emails go through the person's own Mail. The practice gym stores and sends nothing.
@MainActor
@Observable
final class GymDesk {
    enum Page: String, CaseIterable, Identifiable {
        case home, write, members, playbooks, places, back
        var id: String { rawValue }
        var title: String {
            switch self {
            case .home: "Home"
            case .write: "Today’s outreach"
            case .members: "Members"
            case .playbooks: "Playbooks"
            case .places: "Locations"
            case .back: "Results"
            }
        }
        var icon: String {
            switch self {
            case .home: "overview"
            case .write: "send"
            case .members: "people"
            case .playbooks: "approvals"
            case .places: "club"
            case .back: "report"
            }
        }
    }

    /// What is being asked over the page.
    enum Ask: Equatable {
        /// The check before the very first email: for the one on screen, or for all of today's.
        case first(all: Bool)
        case all
        case details
        /// Where everyone counted stands: why today's list is shorter.
        case why
        /// Offers saved before anyone was asked about them.
        case offers
    }

    enum Mark: Equatable { case sending, sent, called, skipped }

    struct Note: Equatable {
        enum Back: Equatable { case none, cancel, undo([String]), revert }
        let id = UUID()
        let text: String
        var back = Back.none
        /// What to store to take it back, for a note, a hold or a do-not-contact.
        var revert: DailyBatch?
        static func == (a: Note, b: Note) -> Bool { a.id == b.id && a.back == b.back }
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
        /// What it offers, so it never goes once the gym's offers have changed.
        var terms = ""
    }

    /// A message someone has changed, and what the one they started from offered.
    struct Draft: Equatable { var text: String; var terms: String }
    /// Why a message can't go as it stands.
    enum Hold: Equatable {
        /// It was changed by hand before the gym's offers were: someone has to look at it.
        case offers
        case empty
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
    /// Where everyone counted stands today, at the location chosen and in the whole gym.
    private(set) var standing = DailyStanding()
    private(set) var dayStanding = DailyStanding()

    /// What was just done on one page isn't news on the next, unless it can still be undone.
    var page = Page.home { didSet { if page != oldValue, let n = note, n.back == .none { note = nil } } }
    /// The location every page shows; empty for the whole gym.
    private(set) var place = ""
    private(set) var selected: String?
    /// Messages changed and not sent yet, each for one person as they stood when it was written (see `draft`).
    private(set) var drafts: [String: Draft] = [:]
    var ask: Ask?

    /// Who the Members page shows, wherever they are: the location is `place`.
    var filter = MemberFilter.members { didSet { if filter != oldValue { member = nil } } }
    var order = MemberOrder.name
    /// The member who is open there, and whether they were opened to be put on hold.
    var member: String?
    var startsHold = false
    /// The playbook that is open, and what has been changed on it and not approved yet.
    var playbook = PlaybookKind.inactive
    var trying: [PlaybookKind: PlaybookRules] = [:]
    var tryingOffers: DailySettings?
    /// How far back Results looks, in days; nil for everything.
    var span: Int? = 90

    /// Goes up whenever anything counted may have changed. What is worked out from it is kept until then.
    private(set) var version = 0
    @ObservationIgnored var kept = Kept()
    struct Kept {
        var board: MemberBoard?
        var counts: [MemberFilter: Int] = [:]
        var rows: (filter: MemberFilter, order: MemberOrder, rows: [Int])?
        var previews: [PlaybookKind: PlaybookPreview] = [:]
        var results: [String: DailyResults] = [:]
        /// Each playbook as it is stored, whatever is being tried out on its page.
        var stored: [PlaybookKind: PlaybookPreview] = [:]
    }
    /// Each location's numbers on the newest list.
    private(set) var tallies: [ListRecord.Tally] = []
    private(set) var note: Note?
    var stuck: Stuck?
    /// People whose message is open in the person's own email program, waiting for them to press Send there.
    /// Kept as it was opened: that is what they send.
    private(set) var opened: [String: Letter] = [:]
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
        tallies = ListRecord.tallies(pool)
        refresh()
        selected = nextOpen(after: nil)
    }

    var settings: DailySettings { book.settings }
    var results: DailyResults { results(at: nil, from: nil) }

    /// A location's name, or the gym's for a list with no locations in it.
    func named(_ club: String) -> String { club.isEmpty ? settings.gym : club }

    /// Days since the list on screen was made.
    var listAge: Int { DayNumber.between(read.day, today) ?? 0 }

    /// Something is being asked, or emails are still on their way.
    var busy: Bool { ask != nil || sendingCount > 0 }
    var sendingCount: Int { waiting.count + outbox.count }

    // MARK: Today's people

    /// - Parameter topUp: the owner has just approved more people or brought in a newer list, so today's list may take
    ///   more, up to the day's twenty. Nothing else ever adds anyone to it.
    func refresh(topUp: Bool = false) {
        dayPlan = book.plan(pool, today: today, seed: seed, topUp: topUp)
        // Drawn once for the whole gym and kept, so it is the same twenty at every location, on every page and after
        // opening the app again.
        let had = book.cohort(on: today), list = book.cohort(of: dayPlan, on: today)
        if had == nil ? !dayPlan.people.isEmpty : topUp && list != had {
            book.apply(DailyBatch(at: stamp, by: actor, cohort: list))
            unkept = nil
            keepList()
        }
        plan = place.isEmpty ? dayPlan : dayPlan.at(place)
        dayStanding = book.standing(pool, plan: dayPlan, today: today)
        standing = place.isEmpty ? dayStanding : book.standing(pool.at(place), plan: plan, today: today)
        changed()
    }

    /// Why today's list isn't stored yet. It stands for as long as the app is open, and could be another one after
    /// opening it again, so the pages say so and no email goes out until it is.
    private(set) var unkept: String?

    /// Stores today's list. True when it is stored.
    @discardableResult
    func keepList() -> Bool {
        guard let list = book.cohort(on: today) else { unkept = nil; return true }
        do { try save(DailyBatch(at: stamp, by: actor, cohort: list)); unkept = nil } catch { unkept = error.localizedDescription }
        return unkept == nil
    }

    /// The last thing before anything is put in line to go: it is still the day the list is for, and the list is stored.
    private func mayStart() -> Bool {
        if dayTurned() { return false }
        guard unkept == nil || keepList() else {
            stuck = Stuck(title: "Today’s list isn’t saved", text: "Nothing was sent. \(unkept ?? "")")
            return false
        }
        return true
    }

    /// Past midnight, or awake again on another day, with yesterday's list on screen or yesterday's emails in line: none
    /// of them go. They were picked for a day that is over, and may not be who to write to now.
    private func dayTurned() -> Bool {
        guard !practice, clock() > today else { return false }
        let n = sendingCount
        hold?.cancel()
        hold = nil
        waiting = []
        outbox = []
        if note?.back == .cancel { note = nil }
        newDay()
        if stuck?.perhaps == nil { stuck = Stuck(title: "It’s a new day", text: (n > 0 ? "\(Format.plural(n, "email", "emails")) from the day before didn’t go. " : "Nothing was sent. ") + "This is today’s list. Check it, then send.") }
        return true
    }

    func changed() { kept = Kept(); version += 1 }

    /// Shows one location on every page, or the whole gym. It only filters: nobody comes up because of it.
    func show(at club: String) {
        guard club != place else { return }
        place = club
        plan = place.isEmpty ? dayPlan : dayPlan.at(place)
        standing = place.isEmpty ? dayStanding : book.standing(pool.at(place), plan: plan, today: today)
        if person == nil { selected = nextOpen(after: nil) }
        if let m = member, let i = board.row(id: m), !place.isEmpty, board.member(i).club != place { member = nil }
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
    /// Those of them whose email can go as it stands.
    var letters: [DailyPerson] { open.filter { $0.byEmail && holdUp($0) == nil } }
    /// And those whose email someone has to look at first.
    var toCheck: [DailyPerson] { open.filter { $0.byEmail && holdUp($0) != nil } }
    /// Everyone there is to write to is dealt with, though a few emails may still be on their way.
    var doneToday: Bool { openToday == 0 }

    func nextOpen(after id: String?) -> String? {
        let list = plan.people
        let from = id.flatMap { i in list.firstIndex { $0.id == i } } ?? -1
        let left = list.enumerated().filter { mark($0.element) == nil }
        return (left.first { $0.offset > from } ?? left.first)?.element.id
    }

    func select(_ id: String) { selected = id }
    func selected(_ id: String?) { selected = id }

    /// Up and down the list with the arrow keys.
    func step(_ by: Int) {
        guard let i = plan.people.firstIndex(where: { $0.id == selected }) else { selected = plan.people.first?.id; return }
        selected = plan.people[max(0, min(plan.people.count - 1, i + by))].id
    }

    /// Opens Today's outreach, for one location or for all of them.
    func write(_ club: String = "") {
        show(at: club)
        selected = nextOpen(after: nil)
        page = .write
    }

    /// Opens today's outreach at one person's message.
    func write(to id: String) {
        if !plan.people.contains(where: { $0.id == id }) { show(at: "") }
        selected = id
        page = .write
    }

    /// Goes to a page, with whoever is next chosen on Today's outreach.
    func go(_ p: Page) { if p == .write { if page != .write { write(place) } } else { page = p } }

    /// Shows where everyone counted stands: in the whole gym, or at one location.
    func askWhy(_ club: String) {
        whyAt = club
        ask = .why
    }
    private(set) var whyAt = ""

    /// A new day: a new twenty. The practice gym stays on its own day.
    func newDay() {
        let now = clock()
        guard !practice, now > today, waiting.isEmpty, outbox.isEmpty else { return }
        // Emails opened in the person's own email program and never marked. They may have gone, so they are written down
        // as sent on the day they were opened, until the person says otherwise: better one too few than one twice.
        let open = opened.values.sorted { $0.person.name < $1.person.name }
        if !open.isEmpty, let ids = keep(open.map { (person: $0.person, how: .sent, kind: $0.kind, subject: $0.subject, body: $0.body) }, gone: true) {
            stuck = Stuck(title: open.count == 1 ? "Did you send yesterday’s email to \(open[0].person.first)?" : "Did you send the \(open.count) emails you opened yesterday?",
                          text: "It was open in your email and never marked, so Ignitris counts it as sent.", perhaps: ids)
        }
        today = now
        opened = [:]
        refresh()
        selected = nextOpen(after: nil)
    }

    // MARK: The message

    func subject(_ p: DailyPerson) -> String { DailyWords.subject(p, settings, today: today) }

    func text(_ p: DailyPerson) -> String {
        if let t = book.touch(of: p, on: today), let b = t.body, !b.isEmpty { return b }
        return drafts[draft(p)]?.text ?? words(p, settings)
    }

    /// The message as Ignitris writes it.
    private func words(_ p: DailyPerson, _ s: DailySettings) -> String {
        p.byEmail ? DailyWords.body(p, s, today: today) : DailyWords.script(p, s, today: today)
    }

    private func terms(_ p: DailyPerson) -> String { DailyWords.terms(p, settings, today: today) }

    func edit(_ p: DailyPerson, _ text: String) {
        guard mark(p) == nil else { return }
        drafts[draft(p)] = Draft(text: text, terms: drafts[draft(p)]?.terms ?? terms(p))
    }

    /// What stops this message from going: it was changed by hand and the gym's offers have changed since, or it is blank.
    func holdUp(_ p: DailyPerson) -> Hold? {
        guard mark(p) == nil, let d = drafts[draft(p)] else { return nil }
        if d.text.trimmed.isEmpty { return .empty }
        return d.terms == terms(p) ? nil : .offers
    }

    /// They have looked at their changed message, and it is right.
    func keepMine(_ p: DailyPerson) { drafts[draft(p)]?.terms = terms(p) }
    /// Back to the message as Ignitris writes it.
    func startOver(_ p: DailyPerson) { drafts[draft(p)] = nil }

    /// A check-in someone changed is no message for them once a newer list shows they quit.
    private func draft(_ p: DailyPerson) -> String { "\(p.id)|\(p.since)|\(p.quit ? "former" : "member")" }

    private func letter(_ p: DailyPerson) -> Letter {
        Letter(person: p, kind: DailyWords.kind(p, today: today), subject: subject(p), body: text(p), terms: terms(p))
    }

    // MARK: Sending

    var ready: Bool { settings.checked && settings.missing.isEmpty && !settings.offersUnconfirmed }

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
        guard let p = person, p.byEmail, mark(p) == nil, holdUp(p) == nil else { return }
        guard ready else { ask = .first(all: false); return }
        // It has gone already: that is written down whatever has changed since.
        if settings.route == .own, !practice, opened[p.id] != nil { finish(p, .sent, "Marked \(p.first) as sent"); return }
        guard mayStart() else { return }
        guard book.mayEmail(p, in: pool, on: today) else { notSent([p]); return }
        if settings.route == .own, !practice { openOwn(p); return }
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
        let all = people.filter { holdUp($0) == nil }.map(letter)
        guard !all.isEmpty, ready, settings.route == .mail || practice, mayStart() else { return }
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
                // The day by the Mac's clock this moment, not by when the email was put in line: it may have slept.
                if self.dayTurned() { break }
                // Whatever changed since it was put in line, an email never goes out with an offer the gym no longer makes.
                guard next.terms == self.terms(next.person) else { self.pullBack(); continue }
                // Nor to anyone who may not be emailed as the gym stands this moment: they are back, on hold, gone from
                // the list, at another address, or no longer approved. It is said, never just dropped.
                guard self.book.mayEmail(next.person, in: self.pool, on: self.today) else {
                    self.outbox.removeAll { $0.person.id == next.person.id }
                    self.notSent([next.person])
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

    /// Takes back what is still in line and offers something else than the gym does now. Those people are on the list
    /// again, and a message changed by hand has to be looked at before it goes.
    private func pullBack() {
        // Someone a changed state takes off the list, for its rules on offers, gets nothing either.
        func old(_ l: Letter) -> Bool { l.terms != terms(l.person) || pool.person(id: l.person.id) == nil || book.barred(l.person, on: today, list: pool.day) != nil }
        let back = (waiting + outbox).filter(old), open = opened.count
        opened = opened.filter { !old($0.value) }
        guard !back.isEmpty else {
            if opened.count < open { say("Offers changed. Open that email again.") }
            return
        }
        waiting.removeAll(where: old)
        outbox.removeAll(where: old)
        if waiting.isEmpty, note?.back == .cancel { hold?.cancel(); hold = nil; note = nil }
        selected = plan.people.contains { $0.id == back.first?.person.id } ? back.first?.person.id : nextOpen(after: nil)
        show(Note(text: "Offers changed. \(Format.plural(back.count, "email", "emails")) not sent.", back: waiting.isEmpty ? .none : .cancel))
    }

    /// Emails that were in line and may not go any more: who, and why.
    private func notSent(_ people: [DailyPerson]) {
        refresh()
        guard let first = people.first else { return }
        let why = pool.person(id: first.id).flatMap { $0.address == first.address ? book.barred($0, on: today, list: pool.day) : nil }.map(DailySays.because) ?? "Your newest member list shows something else for them now."
        stuck = Stuck(title: people.count == 1 ? "\(first.first) wasn’t emailed" : "\(people.count) people weren’t emailed", text: why)
        if person == nil { selected = nextOpen(after: nil) }
    }

    /// Mail didn't answer, and the person has looked: that email isn't in Sent.
    func didNotGo(_ ids: [String]) {
        stuck = nil
        undo(ids)
    }

    private func openOwn(_ p: DailyPerson) {
        let l = letter(p)
        guard Mailer.openOwn(l, settings: settings) else {
            stuck = Stuck(title: "No email app opened", text: "Set a default email app on this Mac, or choose Mail in Gym settings.")
            return
        }
        opened[p.id] = l
    }

    /// The person whose message a test shows: the one on screen, or the first an email goes to.
    var testPerson: DailyPerson? { person.flatMap { $0.byEmail ? $0 : nil } ?? letters.first }

    /// Sends the message on screen to the gym's own address, to see how it arrives: as someone changed it, unless the
    /// offers in `settings` are no longer the ones it was written with.
    func sendTest(_ settings: DailySettings) async -> Stuck? {
        guard let p = testPerson, !practice, let mailer else { return nil }
        let me = Letter(person: p, kind: DailyWords.kind(p, today: today), subject: "Test: \(DailyWords.subject(p, settings, today: today))", body: testText(p, settings))
        do { try await mailer.send(me, settings: settings, to: settings.from.trimmed); return nil } catch { return Mailer.stuck(error, first: "the test") }
    }

    func testText(_ p: DailyPerson, _ s: DailySettings) -> String { testIsMine(p, s) ? text(p) : words(p, s) }
    func hasEdits(_ p: DailyPerson) -> Bool { drafts[draft(p)] != nil }
    /// Whether a test carries the changes someone made.
    func testIsMine(_ p: DailyPerson, _ s: DailySettings) -> Bool {
        drafts[draft(p)].map { !$0.text.trimmed.isEmpty && $0.terms == DailyWords.terms(p, s, today: today) } ?? false
    }

    // MARK: Calls, skips and taking things back

    func called() { if !tooSoon(), let p = person, mark(p) == nil { finish(p, .called, "Marked \(p.first) as called") } }
    func skip() { if !tooSoon(), let p = person, mark(p) == nil { finish(p, .skipped, "Skipped \(p.first)") } }

    private func finish(_ p: DailyPerson, _ how: DailyHow, _ text: String) {
        release()
        // What they sent is what was opened in their email, whatever has been typed here since.
        let mail = how == .sent ? opened[p.id] ?? letter(p) : nil
        guard let ids = keep([(person: p, how: how, kind: DailyWords.kind(p, today: today), subject: mail?.subject, body: mail?.body)]) else { return }
        opened[p.id] = nil
        selected = nextOpen(after: p.id)
        show(Note(text: text, back: .undo(ids)))
    }

    /// Stores what was done, with anyone left alone who came up before them at the same location. Nil when it couldn't
    /// be stored; an email that has `gone` still counts as sent for as long as the app is open.
    @discardableResult
    private func keep(_ done: [(person: DailyPerson, how: DailyHow, kind: DailyKind, subject: String?, body: String?)], gone: Bool = false) -> [String]? {
        if unkept != nil { keepList() }
        let touches = book.dealing(with: done, in: dayPlan, today: today)
        let batch = DailyBatch(at: stamp, by: actor, touches: touches)
        var stored = true
        do { try save(batch) } catch {
            stored = false
            stuck = Stuck(title: gone ? "Sent, but not recorded" : "Couldn’t save that",
                          text: gone ? "The email to \(done.first?.person.first ?? "them") went out, but Ignitris couldn’t record it, so it stopped there. \(error.localizedDescription)"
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
        case .revert:
            guard var b = n.revert else { break }
            b.at = stamp
            guard put(b) else { return }
            refresh()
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
    func put(_ b: DailyBatch) -> Bool {
        do { try save(b) } catch { stuck = Stuck(title: "Couldn’t save that", text: "Nothing was changed. \(error.localizedDescription)"); return false }
        book.apply(b)
        return true
    }

    func show(_ n: Note) {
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

    /// Another page covers this one: an Undo waits, with all its time, until it can be seen again.
    func cover() { noteTask?.cancel() }
    func uncover() { if let n = note { show(n) } }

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

    /// Whatever is still waiting to go to these people doesn't.
    func takeOutOfLine(_ theirs: (DailyPerson) -> Bool) {
        waiting.removeAll { theirs($0.person) }
        outbox.removeAll { theirs($0.person) }
        if waiting.isEmpty, note?.back == .cancel { hold?.cancel(); hold = nil; note = nil }
    }

    // MARK: Someone asked for no more

    /// Nothing more goes to them, nor to anyone who reads the same inbox, starting with what is still on its way.
    @discardableResult
    func stop(_ name: String, keys: [String]) -> Bool {
        let inboxes = Set(keys.compactMap(Identity.address))
        takeOutOfLine { !Set($0.keys).isDisjoint(with: keys) && !Identity.apart($0.keys, keys) || inboxes.contains($0.address) }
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
        tryingOffers = nil
        if moved { pool = DailyPool(read, states: s.states); tallies = ListRecord.tallies(pool) }
        refresh()
        if person == nil { selected = nextOpen(after: nil) }
        pullBack()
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
        if ask == .offers {
            var s = s
            s.offersAgreed = true
            guard change(s) else { return false }
            ask = nil
            return true
        }
        guard case .first = ask else { return true }
        var s = s
        s.checked = true
        s.offersAgreed = true
        let one = person, everyone = Set(letters.map(\.id)), same = s.offersSame(as: settings)
        guard s.missing.isEmpty, change(s) else { return false }
        ask = nil
        pressed = .now
        // What they had read isn't what would go now, so nothing goes until they have seen it.
        if !same {
            if let one, plan.people.contains(where: { $0.id == one.id }) { selected = one.id }
            say("Offers changed. Nothing was sent.")
            return true
        }
        // Someone who sends from their own email does it one at a time.
        if all, s.route == .mail || practice {
            sendLetters(to: letters.filter { everyone.contains($0.id) })
        } else if let one {
            guard plan.people.contains(where: { $0.id == one.id }) else { notSent([one]); return true }
            selected = one.id
            sendShown()
        }
        return true
    }

    /// A newer member list, already stored with who it shows to be back.
    func adopt(_ new: MemberRead, pool: DailyPool, batch: DailyBatch) {
        read = new
        self.pool = pool
        tallies = ListRecord.tallies(pool)
        book.apply(batch)
        today = max(today, clock())
        opened = [:]
        trying = [:]
        member = nil
        if !place.isEmpty, !pool.clubs.contains(place) { place = "" }
        refresh(topUp: true)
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
            self.tallies = ListRecord.tallies(pool)
            self.today = a.today
            self.place = ""
            self.member = nil
            self.trying = [:]
            self.drafts = [:]
            self.note = nil
            self.refresh()
            self.selected = self.nextOpen(after: nil)
            self.working = false
        }
    }

    var stamp: String { DateText.isoTime(Date(), calendar: WallClock.localCalendar) }

    /// Everything done so far, for a spreadsheet. Someone skipped was never contacted, and what is seen of them since
    /// is only what the list shows. The words of the messages aren't in it: someone may have typed something private.
    var csv: String {
        var lines = ["Date,Name,Location,Membership,What was done,Subject,Next seen in a member list"]
        for t in book.touches where t.how != .alone {
            let how = switch t.how { case .sent: "Emailed"; case .called: "Called"; case .skipped: "Skipped, not contacted"; case .alone: "" }
            lines.append([t.day, t.name, t.club, t.kind == .quit ? "Former" : "Active", how, t.subject ?? "", book.returns[t.id]?.day ?? ""].map { CSV.quoted(CSV.text($0)) }.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}
