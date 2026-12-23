import SwiftUI
import AppKit
import IgnitrisCore

// The three screens, clicked through in the real window on practice data, from the first page to a list four weeks on.
//
//     Ignitris --preview-data desk --ui-click-test desk [--part practice|own|sending] --pictures <folder> --json <file>
//
// First the practice gym, then a gym with a made-up member list of its own: brought in, questions answered, emails
// sent to a stand-in for Mail (one refused first), the app closed and opened again, and a newer list brought in four
// weeks later. Every click is a mouse press where the thing is drawn. No email program is ever opened.

extension UIClickTest {
    private static func type(_ text: String, _ window: NSWindow) async -> Bool {
        guard await until(3, { window.firstResponder as? NSTextView }) != nil else { return false }
        for ch in text { (window.firstResponder as? NSTextView)?.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)); await pause(0.02) }
        await pause(0.2)
        return true
    }

    private static func csv(_ members: [ImportedMember], to name: String) -> URL {
        var lines = ["Member ID,Full Name,Email,Phone,Home Location,Status,Join Date,Last Visit,Cancel Date"]
        for m in members {
            lines.append([m.number ?? "", m.name, m.email, m.phone, m.club, m.status == .ended ? "Cancelled" : "Active", m.joined ?? "", m.lastVisit ?? "", m.ended ?? ""].map(CSV.quoted).joined(separator: ","))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func deskCases(_ model: AppModel, window: NSWindow) async {
        began = Date()
        // `--part practice`, `own` or `sending` does one of the three, so they can run side by side.
        let part = argument("--part")
        if part == nil || part == "practice" { await practiceCase(model, window) }
        if part == nil || part == "own" { await ownCase(model, window) }
        if part == nil || part == "sending" { await sendingCase() }
    }

    private static func tap(_ name: String, _ window: NSWindow, _ step: String, wait: Double = 5, _ then: @escaping () -> Bool, detail: () -> String = { "" }, shot: String? = nil) async {
        let there = await until(5, { frames["desk:\(name)"] }) != nil
        // Two presses closer together than this count as one (see GymDesk.tooSoon).
        await pause(0.45)
        let pressed = there ? await click("desk:\(name)", window) : false
        let ok = await until(wait, { then() ? true : nil }) != nil
        var pic: String?
        if let shot { pic = await picture(shot, window) }
        note(step, ok: pressed && ok, (there ? "" : "not on screen. ") + detail(), picture: pic)
    }

    private static func practiceCase(_ model: AppModel, _ w: NSWindow) async {
        let start = await until(20, { frames["desk:practice"] }) != nil
        note("Opens on the first page", ok: start, "\(model.phase)", picture: await picture("first page", w))
        await tap("practice", w, "Try a practice gym", wait: 12, { model.practiceDesk != nil && frames["desk:write"] != nil }, detail: { "\(model.practiceDesk?.pool.quietCount ?? -1) stopped coming" }, shot: "who is leaving")
        guard let d = model.practiceDesk else { return }
        await tap("place Hawthorne", w, "Click a location", { d.page == .write && d.place == "Hawthorne" && d.plan.people.allSatisfy { $0.club == "Hawthorne" } }, detail: { "\(d.plan.people.count) people, all there" })
        await tap("tab leaving", w, "Back to Who’s leaving", { d.page == .leaving })
        await tap("write", w, "Write to today’s 20", { d.page == .write && d.place.isEmpty && d.open.count == 20 }, detail: { "\(d.open.count) people" })
        let one = d.person
        _ = await click("desk:message", w)
        let typed = await type("PS We miss you. ", w)
        note("Change the words", ok: typed && one.map { d.text($0).contains("PS We miss you.") } ?? false, "typed into the message", picture: await picture("words changed", w))
        await tap("send", w, "Send asks once first", { d.ask == .first(all: false) }, shot: "before the first email")
        await tap("check yes", w, "Looks good, send", { d.ask == nil && d.waiting.count == 1 && d.person?.id != one?.id }, detail: { d.note?.text ?? "" }, shot: "sending")
        await pause(0.4)
        await cancelNote(w)
        note("Cancel within six seconds", ok: d.waiting.isEmpty && d.person?.id == one?.id && d.book.touches.isEmpty && one.map { d.text($0).contains("PS We miss you.") } ?? false, "back on the list with its words kept")
        await tap("send", w, "Send it again", wait: 9, { one.map { d.mark($0) == .sent } ?? false }, detail: { "goes after six seconds" })
        note("What was sent is what was typed", ok: d.book.touches.first { $0.how == .sent }?.body?.contains("PS We miss you.") ?? false, "kept with the person")
        let two = d.person
        await tap("skip", w, "Skip", { two.map { d.mark($0) == .skipped } ?? false }, detail: { d.note?.text ?? "" })
        await cancelNote(w)
        note("Undo", ok: two.map { d.mark($0) == nil && d.person?.id == $0.id } ?? false, "back on the list")
        if let far = d.plan.people.dropFirst(5).first {
            await tap("person \(far.id)", w, "Click someone further down", { d.person?.id == far.id }, detail: { far.name })
        }
        await tap("all", w, "Send all asks first", { d.ask == .all }, shot: "send all")
        await tap("all yes", w, "Send them all", wait: 12, { d.sendingCount == 0 && d.letters.isEmpty }, detail: { "\(d.book.touches.filter { $0.how == .sent }.count) sent" })
        for _ in 0..<6 {
            guard let p = d.person, d.mark(p) == nil, !p.byEmail else { break }
            await tap("called", w, "I called", { d.mark(p) == .called }, detail: { p.name })
        }
        let done = await until(3, { frames["desk:next"] }) != nil
        note("That’s everyone for today", ok: done && d.doneToday, "\(d.openToday) left", picture: await picture("all done", w))
        await tap("next", w, "See what happens next", { d.page == .back })
        await tap("ahead", w, "Skip ahead four weeks", wait: 20, { !d.working && d.results.listDay != nil }, detail: { "\(d.results.back) came back" }, shot: "who came back")
        await tap("leave", w, "Leave the practice gym", { model.practiceDesk == nil && frames["desk:practice"] != nil })
        let kept = (try? model.store?.activeWorkspace()) ?? nil
        note("Nothing of the practice gym is stored", ok: kept == nil, kept?.name ?? "no gym stored")
    }

    /// The word at the end of the note: Cancel or Undo.
    private static func cancelNote(_ w: NSWindow) async {
        guard let r = await until(3, { frames["desk:note"] }) else { return }
        frames["desk:note end"] = CGRect(x: r.maxX - 50, y: r.minY, width: 30, height: r.height)
        _ = await click("desk:note end", w)
        await pause(0.3)
    }

    private static func ownCase(_ first: AppModel, _ w: NSWindow) async {
        var model = first
        _ = await until(20, { frames["desk:practice"] })
        let today = model.day, members = PracticeGym.list(today: today).members
        let list = csv(members, to: "Members this week.csv")
        model.openFromFinder([list])
        let asked = await until(20, { frames["desk:gym"] }) != nil
        note("A member list opened from Finder", ok: asked && model.intake.pool?.quietCount == 412, "\(model.intake.pool?.members ?? 0) members, \(model.intake.pool?.quietCount ?? 0) stopped coming", picture: await picture("gym name", w))
        guard asked else { return }
        _ = await click("desk:gym", w); _ = await type("Harbor Fitness", w)
        await tap("continue", w, "Its name", { model.intake.step == .price }, detail: { model.intake.settings.gym })
        _ = await click("desk:price", w); _ = await type("64", w)
        await tap("continue", w, "Its price", { model.intake.step == .state }, detail: { "\(model.intake.settings.dues)" })
        // The list of states is the Mac's own menu, which a test can't click without taking over the screen.
        model.intake.state = "OR"
        await pause(0.3)
        await tap("continue", w, "Its state, then who’s leaving", { model.gymDesk != nil && frames["desk:write"] != nil }, detail: { "\(model.gymDesk?.settings.gym ?? "no gym"), \(model.gymDesk?.pool.quietCount ?? 0)" }, shot: "own gym")
        guard var d = model.gymDesk else { return }

        // Mail says no first, then takes them.
        var taken: [(to: String, from: String, subject: String, text: String)] = []
        var refuse = true
        Mailer.standIn = { to, from, subject, text in
            if refuse { throw Mailer.Failure(number: -1743, message: "Not authorized to send Apple events to Mail.") }
            taken.append((to, from, subject, text))
        }
        await tap("write", w, "Write to today’s 20", { d.page == .write })
        while let p = d.person, !p.byEmail { d.step(1); _ = p }
        let one = d.person
        await tap("send", w, "The check before the first email", { d.ask == .first(all: false) }, shot: "own gym check")
        _ = await click("desk:check yes", w)
        note("It won’t go on without an address", ok: d.ask != nil && !d.settings.checked, d.settings.missing.joined(separator: " "))
        _ = await click("desk:check from", w); _ = await type("hello@harborfitness.example", w)
        _ = await click("desk:check address", w); _ = await type("12 Harbor Way, Portland, OR 97201", w)
        await tap("check yes", w, "Looks good, send", { d.ask == nil && d.sendingCount == 1 }, detail: { "signed by \(d.settings.signer), from \(d.settings.from)" })
        let refused = await until(10, { d.stuck }) != nil
        note("Mail says no", ok: refused && one.map { d.mark($0) == nil && d.person?.id == $0.id } ?? false && d.book.touches.isEmpty,
             d.stuck?.title ?? "nothing said", picture: await picture("mail said no", w))
        refuse = false
        await tap("send", w, "Mail takes it", wait: 10, { one.map { d.mark($0) == .sent } ?? false }, detail: { taken.first.map { "to \($0.to), \($0.from)" } ?? "nothing sent" })
        let mail = taken.first
        note("The email is right", ok: mail?.to == one?.email && mail?.from == "\(d.settings.signer) at Harbor Fitness <hello@harborfitness.example>" && (mail?.text.contains("12 Harbor Way") ?? false) && (mail?.text.contains("Reply “stop”") ?? false || mail?.text.contains("stop") ?? false),
             mail?.text.replacingOccurrences(of: "\n", with: " / ") ?? "")
        await tap("skip", w, "Skip one", { d.book.touches.contains { $0.how == .skipped } })
        await tap("all", w, "Send all asks first", { d.ask == .all })
        let count = d.letters.count
        await tap("all yes", w, "Send them all", wait: 40, { d.sendingCount == 0 && d.letters.isEmpty }, detail: { "\(taken.count) sent, \(count + 1) expected, \(Set(taken.map(\.to)).count) different people" })
        note("Each person once", ok: taken.count == count + 1 && Set(taken.map(\.to)).count == taken.count, "\(taken.count) emails")

        // Closed, and opened again.
        let before = d.book.touches.map(\.id).sorted()
        model = await reopen(w)
        if let again = model.gymDesk { d = again }
        note("Closed and opened again", ok: model.gymDesk != nil && d.book.touches.map(\.id).sorted() == before && d.settings.from == "hello@harborfitness.example" && d.settings.checked && d.pool.quietCount == 412,
             "\(d.book.touches.count) kept, \(d.openToday) left today", picture: await picture("opened again", w))

        // The same list again is refused.
        model.openFromFinder([list])
        let same = await until(15, { model.problem }) != nil
        note("The same list again", ok: same && d.results.listDay == nil, model.problem?.title ?? "taken without a word")
        model.problem = nil
        await pause(0.5)

        // Someone asks for no more emails.
        await tap("details", w, "Your gym’s details", { d.ask == .details }, shot: "details")
        if let s = d.plan.people.first(where: { d.mark($0) == .sent }) {
            _ = await click("desk:stop name", w); _ = await type(s.email, w)
            await tap("stop \(s.email)", w, "Someone asked us to stop", { d.book.hasStopped(s.keys) }, detail: { s.name })
        }
        await tap("save", w, "Save the details", { d.ask == nil })

        // Four weeks on: ten of the people written to have been in, and three nobody wrote to.
        AppModel.clockShift += 28 * 86_400
        model = await reopen(w)
        guard let later = model.gymDesk else { note("Four weeks on", ok: false, "no gym"); return }
        note("Four weeks on, the list is old and says so", ok: later.listAge == 28 && later.openToday == 20, "\(later.listAge) days old, \(later.openToday) new people today")
        await tap("tab write", w, "Write today, on an old list", { later.page == .write }, shot: "old list")
        let wrote = Set(taken.prefix(10).map(\.to)), other = Set(later.pool.quiet.filter { p in !taken.contains { $0.to == p.email } && later.book.touches(of: p.keys).isEmpty && p.byEmail }.prefix(3).map(\.email))
        let day = model.day
        let newer = csv(members.map { m in
            var m = m
            if wrote.contains(m.email) || other.contains(m.email) {
                m.lastVisit = DayNumber.text((DayNumber.of(day) ?? 0) - 2)
                if m.status == .ended { m.status = .active; m.joined = m.lastVisit; m.ended = nil }
            }
            return m
        }, to: "Members four weeks later.csv")
        model.openFromFinder([newer])
        let shown = await until(20, { later.results.listDay }) != nil
        await pause(0.8)
        note("A newer list shows who came back", ok: shown && later.page == .back && later.results.back == 10, "\(later.results.back) came back, \(later.results.answer)", picture: await picture("own gym came back", w))
        model = await reopen(w)
        note("And still does after opening again", ok: model.gymDesk?.results.back == 10 && model.gymDesk?.read.day == day, "\(model.gymDesk?.results.back ?? -1) came back")

        // The other way of sending: the message in the person's own email program.
        if let d = model.gymDesk, let p = d.plan.people.first(where: \.byEmail) {
            let l = GymDesk.Letter(person: p, kind: .checkIn, subject: "50% off & more?", body: "Hi Ava,\n\nA+B & \"C\" = 100%?\n")
            let q = Mailer.ownURL(l, settings: d.settings).flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
            note("A message opens whole in another email program", ok: q.first?.value == l.subject && q.last?.value?.hasPrefix("Hi Ava,\r\n\r\nA+B & \"C\" = 100%?") ?? false && q.last?.value?.hasSuffix("we won’t send another.") ?? false, "\(q.count) parts")
        }
        Mailer.standIn = nil
        note("Mail was never opened", ok: NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail").isEmpty || CommandLine.arguments.contains("--mail-was-open"), "")
    }

    // MARK: Sending, when things go wrong

    private struct NoRoom: LocalizedError { var errorDescription: String? { "The disk is full." } }
    private final class Shelf { var kept: [DailyBatch] = []; var full = false; var day = "2026-12-23" }

    /// The gym on the desk without its screens, and the ways an email could go to the wrong person, twice, or unrecorded.
    private static func sendingCase() async {
        let today = "2026-12-23", list = PracticeGym.list(today: today)
        var s = PracticeGym.settings
        s.checked = true; s.route = .mail
        var out: [(to: String, text: String)] = []
        Mailer.standIn = { to, _, _, text in out.append((to, text)) }
        func desk(_ settings: DailySettings, _ shelf: Shelf, read: MemberRead? = nil) -> GymDesk {
            out = []
            let r = read ?? list
            let d = GymDesk(practice: false, seed: "sending", today: today, read: r, pool: DailyPool(r, states: settings.states),
                            book: DailyBook([DailyBatch(at: "", by: "", settings: settings)]), actor: "Test", mailer: Mailer(), clock: { shelf.day },
                            save: { if shelf.full { throw NoRoom() }; shelf.kept.append($0) })
            d.write()
            return d
        }
        func gone(_ d: GymDesk) async { _ = await until(30, { d.sendingCount == 0 ? true : nil }) }

        // 1. Someone says stop while theirs is in line.
        var shelf = Shelf(), d = desk(s, shelf)
        let day = d.letters.count
        d.askAll(); d.sendAll(); d.release()
        _ = await until(5, { out.isEmpty ? nil : true })
        let last = d.outbox.last?.person
        if let last { d.stop(last.name, keys: last.keys) }
        await gone(d)
        note("Stop reaches an email already in line", ok: last != nil && !out.contains { $0.to == last?.email } && out.count == day - 1, "\(out.count) of \(day) went")
        d = desk(s, Shelf()); d.send()
        if let w = d.waiting.first?.person { d.stop(w.name, keys: w.keys) }
        note("And one still held", ok: d.waiting.isEmpty && d.note == nil && out.isEmpty)

        // 2. Asked whether to quit.
        d = desk(s, Shelf()); d.send(); d.pause()
        await pause(GymDesk.holdFor + 1)
        note("Nothing leaves while the app asks to quit", ok: out.isEmpty && d.waiting.count == 1)
        await d.sendRest()
        note("Send it, then quit", ok: out.count == 1 && d.book.touches.contains { $0.how == .sent })

        d = desk(s, Shelf()); d.askAll(); d.sendAll(); d.release()
        _ = await until(5, { out.isEmpty ? nil : true })
        d.pause()
        let closed = await d.settle(), went = out.count
        await pause(1.5)
        note("Quit without sending, partway: what went is written down", ok: closed && !d.midway && went > 0 && out.count == went && d.book.touches.filter { $0.how == .sent }.count == went, "\(went) of \(day) had gone")

        // 3. The check before the first email changes who is left alone.
        var first = s; first.checked = false
        d = desk(first, Shelf())
        let chosen = d.plan.people.last { $0.byEmail }!, all = Set(d.letters.map(\.email))
        d.select(chosen.id); d.send()
        var ticked = first; ticked.compare = false
        let took = d.passCheck(ticked, all: false)
        note("The first email goes to the person on screen", ok: took && d.waiting.map(\.person.id) == [chosen.id], "\(chosen.name), last of the twenty")
        _ = d.passCheck(ticked, all: false)
        note("Pressed twice, still one", ok: d.waiting.count == 1 && d.outbox.isEmpty)
        d = desk(first, Shelf()); d.askAll(); _ = d.passCheck(ticked, all: true); d.release(); await gone(d)
        note("Send all goes to those who were shown", ok: Set(out.map(\.to)) == all && out.count == all.count, "\(out.count) emails")

        // 6. Mail never says whether it went.
        shelf = Shelf(); d = desk(s, shelf)
        var asked = 0
        Mailer.standIn = { to, _, _, text in asked += 1; if asked == 3 { throw Mailer.Failure(number: -1712, message: "timed out") }; out.append((to, text)) }
        d.askAll(); d.sendAll(); d.release(); await gone(d)
        let unsure = d.person
        note("Mail goes quiet: marked as sent, the rest wait", ok: asked == 3 && d.stuck?.perhaps != nil && unsure.map { d.mark($0) == .sent && !d.letters.contains($0) } ?? false && d.letters.count == day - 3, d.stuck?.title ?? "nothing said")
        if let ids = d.stuck?.perhaps { d.didNotGo(ids) }
        note("It didn’t go: back on the list", ok: unsure.map { d.mark($0) == nil && d.letters.contains($0) } ?? false && d.stuck == nil && d.person?.id == unsure?.id)

        // 7. A double click.
        Mailer.standIn = { to, _, _, text in out.append((to, text)) }
        d = desk(s, Shelf()); d.send(); d.send(); d.skip()
        note("A double click is one press", ok: d.waiting.count == 1 && d.outbox.isEmpty && d.book.touches.isEmpty && out.isEmpty)

        // 8. Nowhere to write it down.
        shelf = Shelf(); d = desk(s, shelf)
        d.askAll(); d.sendAll(); shelf.full = true; d.release(); await gone(d)
        note("A full disk stops the rest", ok: out.count == 1 && d.letters.count == day - 1 && d.stuck != nil, d.stuck?.text ?? "nothing said")
        note("Stop says so when it can’t be kept", ok: !d.stop("Ava", keys: ["e:ava@x.com|ava"]) && d.takeStuck() != nil && d.stuck == nil)
        note("So do the details", ok: { var n = d.settings; n.gym = "Other"; return !d.change(n) && d.takeStuck() != nil && d.settings.gym != "Other" }())

        // 9. A changed message, then a newer list where they quit.
        d = desk(s, Shelf())
        if let p = d.plan.people.first(where: { !$0.quit && $0.byEmail }) {
            d.edit(p, "Old words")
            var newer = list
            for i in newer.members.indices where !Set(Identity.keys(newer.members[i])).isDisjoint(with: p.keys) { newer.members[i].status = .ended; newer.members[i].ended = "2026-11-15" }
            let pool = DailyPool(newer, states: s.states)
            d.adopt(newer, pool: pool, batch: DailyBatch(at: "", by: "", returns: [], looked: today))
            let now = pool.quit.first { !Set($0.keys).isDisjoint(with: p.keys) }
            note("Old words don’t follow someone who has quit", ok: now.map { !d.text($0).contains("Old words") && d.text($0).contains("since you left") } ?? false, p.name)
        }

        // 10. Midnight while emails are going out.
        shelf = Shelf(); d = desk(s, shelf); d.askAll(); d.sendAll(); shelf.day = "2026-12-24"; d.newDay()
        let held = d.today == today
        d.release(); await gone(d); await pause(0.2)
        note("A new day starts once the last one has gone", ok: held && d.today == "2026-12-24" && d.openToday == 20 && Set(d.book.touches.map(\.day)) == [today], "\(d.openToday) new people")

        // 12. Someone written to before and no longer on the list, and an address on neither.
        if let p = d.book.touches.first(where: { $0.how == .sent }) {
            var without = list; without.members.removeAll { !Set(Identity.keys($0)).isDisjoint(with: p.keys) }
            d.adopt(without, pool: DailyPool(without, states: s.states), batch: DailyBatch(at: "", by: "", returns: [], looked: today))
            let email = p.keys.lazy.compactMap(Identity.address).first ?? "", f = d.find(email)
            note("Someone gone from the list can still be stopped", ok: f.count == 1 && f[0].name == p.name && d.stop(f[0].name, keys: f[0].keys) && d.alreadyStopped(email) && d.find(email).isEmpty, p.name)
        }
        let strange = d.find("someone@else.example")
        note("So can an address on no list", ok: strange.count == 1 && d.stop(strange[0].name, keys: strange[0].keys) && d.book.hasStopped(address: "Someone@Else.example"))

        // 5. A location nobody has said the state of.
        var fewer = s; fewer.states["Hawthorne"] = nil
        d = desk(fewer, Shelf())
        let before = d.pool.quit.contains { $0.club == "Hawthorne" }, waits = d.pool.waiting
        d.setState("OR", of: "Hawthorne")
        note("A new location’s offers wait for its state", ok: !before && waits > 0 && d.pool.unplaced.isEmpty && d.pool.quit.contains { $0.club == "Hawthorne" }, "\(waits) waited")
        Mailer.standIn = nil
    }

    /// The app closed and opened again, on the same stored data.
    private static func reopen(_ w: NSWindow) async -> AppModel {
        frames = [:]
        let m = AppModel()
        show(m, in: w)
        m.load()
        m.signedIn = true
        _ = await until(20, { frames["desk:tab leaving"] })
        await pause(0.5)
        return m
    }
}
