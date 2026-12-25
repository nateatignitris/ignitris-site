import SwiftUI
import AppKit
import IgnitrisCore

// The three screens, clicked through in the real window on practice data, from the first page to a list four weeks on.
//
//     Ignitris --preview-data desk --ui-click-test desk [--part practice|own|sending|offers|find|few|workspace|pilot|large] [--window 1080x700] \
//         --pictures <folder> --json <file>
//
// First the practice gym, then a gym with a made-up member list of its own: brought in, questions answered, emails
// sent to a stand-in for Mail (one refused first), the app closed and opened again, and a newer list brought in four
// weeks later. `offers` is a gym that was sending before offers were asked about, `find` is Find locations from every
// page it opens from, on made-up businesses, and `few` a gym with one inactive member, or none (`--count 0`).
// Every click is a mouse press where the thing is drawn. No email program is ever opened.

extension UIClickTest {
    static func type(_ text: String, _ window: NSWindow) async -> Bool {
        guard await until(3, { window.firstResponder as? NSTextView }) != nil else { return false }
        for ch in text { (window.firstResponder as? NSTextView)?.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)); await pause(0.02) }
        await pause(0.2)
        return true
    }

    static func csv(_ members: [ImportedMember], to name: String) -> URL {
        var lines = ["Member ID,Full Name,Email,Phone,Home Location,Status,Join Date,Last Visit,Cancel Date"]
        for m in members {
            lines.append([m.number ?? "", m.name, m.email, m.phone, m.club, m.status == .ended ? "Cancelled" : "Active", m.joined ?? "", m.lastVisit ?? "", m.ended ?? ""].map(CSV.quoted).joined(separator: ","))
        }
        // Each run its own folder: several go side by side, and one must never read the list another wrote.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Ignitris click test/\(argument("--preview-data") ?? "") \(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func deskCases(_ model: AppModel, window: NSWindow) async {
        began = Date()
        // `--part practice` and the like does one of them, so they can run side by side.
        let part = argument("--part")
        if part == nil || part == "practice" { AppModel.freshDemo = true; await practiceCase(model, window); AppModel.freshDemo = false }
        if part == nil || part == "own" { await ownCase(model, window) }
        if part == nil || part == "sending" { await sendingCase() }
        if part == "offers" { await offersCase(model, window) }
        if part == "find" { await findCase(model, window) }
        if part == "few" { await fewCase(model, window) }
        if part == "workspace" { await workspaceCase(model, window) }
        if part == "pilot" { await pilotCase(model, window) }
        if part == "large" { await largeCase(model, window) }
    }

    /// Brings something further down a page into view, as scrolling does.
    static func reveal(_ name: String, _ w: NSWindow) async {
        guard let page = w.contentView, let r = frames["desk:\(name)"] ?? frames[name] else { return }
        func all(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
        // The smallest one it is in, measured from the top as the frames are.
        let tall = page.bounds.height
        func place(_ v: NSScrollView) -> CGRect { let b = v.convert(v.bounds, to: nil); return CGRect(x: b.minX, y: tall - b.maxY, width: b.width, height: b.height) }
        guard let v = all(page).filter({ let b = place($0); return b.minX <= r.midX && b.maxX >= r.midX && ($0.documentView?.frame.height ?? 0) > $0.contentView.bounds.height + 1 }).min(by: { place($0).width < place($1).width }) else { return }
        let b = place(v)
        guard r.minY < b.minY + 4 || r.maxY > b.maxY - 4 else { return }
        var o = v.contentView.bounds
        o.origin.y += (v.contentView.isFlipped ? 1 : -1) * (r.midY - b.midY)
        v.contentView.scroll(to: v.contentView.constrainBoundsRect(o).origin)
        v.reflectScrolledClipView(v.contentView)
        await pause(0.3)
    }

    static func tap(_ name: String, _ window: NSWindow, _ step: String, wait: Double = 5, _ then: @escaping () -> Bool, detail: () -> String = { "" }, shot: String? = nil) async {
        let there = await until(5, { frames["desk:\(name)"] }) != nil
        if there { await reveal(name, window) }
        // Two presses closer together than this count as one (see GymDesk.tooSoon).
        await pause(0.45)
        // Something cut off by the window's edge is no button at all.
        let r = frames["desk:\(name)"] ?? .zero, all = window.contentView?.bounds ?? .zero
        let whole = r.minX >= -0.5 && r.minY >= -0.5 && r.maxX <= all.width + 0.5 && r.maxY <= all.height + 0.5 || name.hasPrefix("person") || name.hasPrefix("place")
        let pressed = there ? await click("desk:\(name)", window) : false
        let ok = await until(wait, { then() ? true : nil }) != nil
        var pic: String?
        if let shot { pic = await picture(shot, window) }
        note(step, ok: pressed && ok && whole, (there ? "" : "not on screen. ") + (whole ? "" : "cut off by the window. ") + detail(), picture: pic)
    }

    private static func practiceCase(_ model: AppModel, _ w: NSWindow) async {
        let start = await until(20, { frames["desk:practice"] }) != nil
        note("Opens on the first page", ok: start, "\(model.phase)", picture: await picture("first page", w))
        await tap("practice", w, "Try a demo", wait: 12, { model.practiceDesk != nil && frames["desk:do review"] != nil }, detail: { "\(model.practiceDesk?.pool.quietCount ?? -1) inactive members" }, shot: "home, nobody approved")
        guard let d = model.practiceDesk else { return }
        note("Nobody is on a list before the owner approves", ok: d.open.isEmpty && d.dayPlan.people.isEmpty && d.book.touches.isEmpty && frames["desk:do write"] == nil, "0 to contact")
        await tap("do review", w, "Review and approve", { d.page == .playbooks && d.playbook == .inactive }, detail: { "\(d.preview(.inactive).recipients.count) people" }, shot: "first playbook")
        await approveAll(d, w)
        await tap("tab home", w, "Home", { d.page == .home && frames["desk:do write"] != nil }, detail: { "\(d.openToday) today" }, shot: "home, approved")
        await tap("do write", w, "Open today’s outreach", { d.page == .write && d.open.count == 20 }, detail: { "\(d.open.count) people" }, shot: "today’s outreach")
        await tap("why", w, "How this list is built", { d.ask == .why }, detail: { "\(DailySays.standing(d.dayStanding).map(\.count).reduce(0, +)) of \(d.dayStanding.total) counted once" }, shot: "how this list is built")
        note("Its lines add up to everyone", ok: DailySays.standing(d.dayStanding).map(\.count).reduce(0, +) == d.pool.quietCount + d.pool.quitCount, "\(d.pool.quietCount) inactive and \(d.pool.quitCount) former")
        await tap("why done", w, "Done", { d.ask == nil })
        await tap("tab back", w, "Results, with nobody contacted yet", { d.page == .back && DailySays.stage(d.results) == .nobodyYet }, detail: { DailySays.resultsTitle(d.results) }, shot: "no contact yet")
        await tap("results write", w, "Open today’s outreach from there", { d.page == .write && d.open.count == 20 })
        // Only skipped: nobody was contacted, and the page says so.
        let gone = d.person
        await tap("skip", w, "Skip the first", { gone.map { d.mark($0) == .skipped } ?? false }, detail: { d.note?.text ?? "" })
        await tap("tab back", w, "Results, with one skipped", { DailySays.stage(d.results) == .onlySkipped && d.results.wroteEver == 0 }, detail: { DailySays.resultsMeaning(d.results, today: d.today) }, shot: "only skipped")
        await tap("tab write", w, "Back to today’s outreach", { d.page == .write })
        await cancelNote(w)
        note("Undo the skip", ok: gone.map { d.mark($0) == nil } ?? false && d.book.touches.allSatisfy { $0.how == .alone }, "\(d.open.count) to contact")
        await tap("tab home", w, "Back to Home", { d.page == .home })
        let cohort = d.dayPlan.people.map(\.id)
        await tap("place Hawthorne", w, "Click a location", { d.page == .home && d.place == "Hawthorne" }, detail: { "\(d.plan.people.count) of the 20 are there" }, shot: "home, one location")
        await tap("do write", w, "Its part of today’s list", { d.page == .write && d.place == "Hawthorne" && !d.plan.people.isEmpty && d.plan.people.allSatisfy { $0.club == "Hawthorne" && cohort.contains($0.id) } }, detail: { "\(d.plan.people.count) people, all there and all from the same 20" })
        // The menu of locations is the Mac's own, which a test can't click without taking over the screen.
        d.show(at: "")
        await tap("tab home", w, "Home again", { d.page == .home })
        await tap("do write", w, "Open today’s outreach", { d.page == .write && d.place.isEmpty && d.open.count == 20 && d.dayPlan.people.map(\.id) == cohort }, detail: { "the same \(d.open.count) people" })
        let one = d.person
        _ = await click("desk:message", w)
        let typed = await type("PS We miss you. ", w)
        note("Change the words", ok: typed && one.map { d.text($0).contains("PS We miss you.") } ?? false, "typed into the message", picture: await picture("words changed", w))
        await tap("send", w, "Send asks once first", { d.ask == .first(all: false) }, shot: "before the first email")
        await tap("check yes", w, "Looks good, send it", { d.ask == nil && d.waiting.count == 1 && d.person?.id != one?.id }, detail: { d.note?.text ?? "" }, shot: "sending")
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
        note("Today’s list is done", ok: done && d.doneToday, "\(d.openToday) left", picture: await picture("all done", w))
        await tap("next", w, "Go to Results", { d.page == .back && DailySays.stage(d.results) == .waiting }, detail: { DailySays.resultsMeaning(d.results, today: d.today) }, shot: "waiting for a list")
        await tap("ahead", w, "Show sample results", wait: 20, { !d.working && d.results.listDay != nil }, detail: { "\(DailySays.resultsTitle(d.results)). \(DailySays.answer(d.results))" }, shot: "sample results")
        await tap("leave", w, "Exit demo", { model.practiceDesk == nil && frames["desk:practice"] != nil })
        let kept = (try? model.store?.activeWorkspace()) ?? nil
        note("Nothing of the demo is stored", ok: kept == nil, kept?.name ?? "no gym stored")
    }

    /// The word at the end of the note: Cancel or Undo.
    static func cancelNote(_ w: NSWindow) async {
        guard let r = await until(3, { frames["desk:note"] }) else { return }
        frames["desk:note end"] = CGRect(x: r.maxX - 50, y: r.minY, width: 30, height: r.height)
        _ = await click("desk:note end", w)
        await pause(0.3)
    }

    /// The owner's yes to each playbook, one press each, as the page asks for it.
    static func approveAll(_ d: GymDesk, _ w: NSWindow) async {
        for k in PlaybookKind.allCases {
            if d.playbook != k { await tap("playbook \(k.rawValue)", w, "\(DailySays.playbook(k)): open it", { d.playbook == k }) }
            let v = d.preview(k)
            guard !v.recipients.isEmpty else { note("\(DailySays.playbook(k)): nobody to approve", ok: true); continue }
            await tap("approve", w, "\(DailySays.playbook(k)): approve", { d.book.playbook(k).approval != nil && d.waitingForOK(k) == (0, 0) }, detail: { "\(v.recipients.count) people \(d.reach(k)); nothing sent" }, shot: "approved \(k.rawValue)")
        }
    }

    /// The list just read, looked through and used.
    static func useList(_ model: AppModel, _ w: NSWindow, shot: String) async {
        let c = model.intake.check
        note("What is on it is shown before it is used", ok: c != nil && model.intake.step == .check, c.map { "\($0.record.all.members) members, \($0.record.all.quiet) inactive; to look at: \($0.issues.map(\.title).joined(separator: "; "))" } ?? "no check", picture: await picture(shot, w))
        await tap("use list", w, "Use this list", { model.intake.step != .check })
    }

    private static func ownCase(_ first: AppModel, _ w: NSWindow) async {
        var model = first
        _ = await until(20, { frames["desk:practice"] })
        let today = model.day, members = PracticeGym.list(today: today).members
        let list = csv(members, to: "Members this week.csv")
        model.openFromFinder([list])
        let read = await until(20, { frames["desk:use list"] }) != nil
        note("A member list opened from Finder", ok: read && model.intake.pool?.quietCount == 412 && model.gymDesk == nil, "\(model.intake.pool?.members ?? 0) members, \(model.intake.pool?.quietCount ?? 0) inactive")
        await useList(model, w, shot: "first list, checked")
        let asked = await until(20, { frames["desk:gym"] }) != nil
        guard asked else { return }
        _ = await click("desk:gym", w); _ = await type("Harbor Fitness", w)
        await tap("continue", w, "Its name", { model.intake.step == .price }, detail: { model.intake.settings.gym })
        _ = await click("desk:price", w); _ = await type("64", w)
        await tap("continue", w, "Its price", { model.intake.step == .state }, detail: { "\(model.intake.settings.dues)" })
        // The list of states is the Mac's own menu, which a test can't click without taking over the screen.
        model.intake.state = "OR"
        await pause(0.3)
        await tap("continue", w, "Its state, then Home", { model.gymDesk != nil && frames["desk:do review"] != nil }, detail: { "\(model.gymDesk?.settings.gym ?? "no gym"), \(model.gymDesk?.pool.quietCount ?? 0)" }, shot: "own gym")
        guard var d = model.gymDesk else { return }

        // Mail says no first, then takes them.
        var taken: [(to: String, from: String, subject: String, text: String)] = []
        var refuse = true
        Mailer.standIn = { to, from, subject, text in
            if refuse { throw Mailer.Failure(number: -1743, message: "Not authorized to send Apple events to Mail.") }
            taken.append((to, from, subject, text))
        }
        note("A new gym offers nothing until it says so", ok: !d.settings.half && !d.settings.coach && d.pool.quit.allSatisfy { !d.text($0).contains("half") }, "no offer in any of \(d.pool.quit.count) messages")
        note("Nobody is approved by bringing in a list", ok: d.dayPlan.people.isEmpty && PlaybookKind.allCases.allSatisfy { d.book.playbook($0).approval == nil })
        await tap("do review", w, "Review and approve", { d.page == .playbooks })
        await approveAll(d, w)
        await tap("tab home", w, "Home", { d.page == .home && frames["desk:do write"] != nil })
        await tap("do write", w, "Open today’s outreach", { d.page == .write && d.open.count == 20 })
        while let p = d.person, !p.byEmail { d.step(1); _ = p }
        let one = d.person
        _ = await click("desk:message", w); _ = await type("PS The rowers are fixed. ", w)
        await tap("send", w, "The check before the first email", { d.ask == .first(all: false) }, shot: "own gym check")
        _ = await click("desk:check yes", w)
        note("It won’t go on without an address", ok: d.ask != nil && !d.settings.checked, d.settings.missing.joined(separator: " "))
        _ = await click("desk:check from", w); _ = await type("hello@harborfitness.example", w)
        _ = await click("desk:check address", w); _ = await type("12 Harbor Way, Portland, OR 97201", w)
        // The test email is the message on screen, their own words and all, to their own address.
        refuse = false
        await tap("check test", w, "Send me a test first", { taken.count == 1 }, detail: { taken.first.map { "to \($0.to): \($0.subject)" } ?? "nothing sent" }, shot: "test sent")
        note("The test is what is shown", ok: taken.first?.to == "hello@harborfitness.example" && one.map { p in taken.first?.text.hasPrefix(d.text(p)) ?? false } ?? false && taken.first?.text.contains("PS The rowers are fixed.") ?? false && d.book.touches.isEmpty && d.ask != nil,
             "word for word, with the words typed in it; nobody marked as contacted")
        taken = []; refuse = true
        await tap("check yes", w, "Looks good, send it", { d.ask == nil && d.sendingCount == 1 }, detail: { "signed by \(d.settings.signer), from \(d.settings.from)" })
        let refused = await until(10, { d.stuck }) != nil
        note("Mail says no", ok: refused && one.map { d.mark($0) == nil && d.person?.id == $0.id } ?? false && d.book.touches.isEmpty,
             d.stuck?.title ?? "nothing said", picture: await picture("mail said no", w))
        refuse = false
        await tap("send", w, "Mail takes it", wait: 10, { one.map { d.mark($0) == .sent } ?? false }, detail: { taken.first.map { "to \($0.to), \($0.from)" } ?? "nothing sent" })
        let mail = taken.first
        note("The email is right", ok: mail?.to == one?.email && mail?.from == "\(d.settings.signer) at Harbor Fitness <hello@harborfitness.example>" && (mail?.text.contains("12 Harbor Way") ?? false) && (mail?.text.contains("Reply “stop”") ?? false || mail?.text.contains("stop") ?? false),
             mail?.text.replacingOccurrences(of: "\n", with: " / ") ?? "")
        let passed = d.person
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
        await tap("details", w, "Gym settings", { d.ask == .details }, shot: "details")
        if let s = d.plan.people.first(where: { d.mark($0) == .sent }) {
            _ = await click("desk:stop name", w); _ = await type(s.email, w)
            await tap("stop \(s.email)", w, "Someone asked us to stop", { d.book.hasStopped(s.keys) }, detail: { s.name })
        }
        await tap("save", w, "Save them", { d.ask == nil })

        // Four weeks on: ten of the people written to have been in, and three nobody wrote to.
        AppModel.clockShift += 28 * 86_400
        model = await reopen(w)
        guard let later = model.gymDesk else { note("Four weeks on", ok: false, "no gym"); return }
        note("Four weeks on, the list is old and says so", ok: later.listAge == 28 && later.openToday == 20, "\(later.listAge) days old, \(later.openToday) new people today")
        await tap("tab write", w, "Today’s outreach, on an old list", { later.page == .write }, shot: "old list")
        let wrote = Set(taken.prefix(10).map(\.to)), other = Set(later.pool.quiet.filter { p in !taken.contains { $0.to == p.email } && later.book.touches(of: p.keys).isEmpty && p.byEmail }.prefix(3).map(\.email))
        let day = model.day
        let newer = csv(members.map { m in
            var m = m
            if wrote.contains(m.email) || other.contains(m.email) || m.email == passed?.email {
                m.lastVisit = DayNumber.text((DayNumber.of(day) ?? 0) - 2)
                if m.status == .ended { m.status = .active; m.joined = m.lastVisit; m.ended = nil }
            }
            return m
        }, to: "Members four weeks later.csv")
        model.openFromFinder([newer])
        _ = await until(20, { frames["desk:use list"] })
        note("The list in use stays until the button", ok: later.results.listDay == nil && later.listAge == 28)
        await useList(model, w, shot: "newer list, checked")
        let shown = await until(20, { later.results.listDay }) != nil
        await pause(0.8)
        note("Then Home says what changed", ok: later.page == .home && later.record?.earlier == today && frames["desk:changed backIn"] != nil, "\(later.record?.changes.count ?? 0) changes", picture: await picture("own gym, newer list", w))
        await tap("tab back", w, "Results", { later.page == .back })
        note("A newer list shows who came back", ok: shown && later.results.back == 10, "\(later.results.back) came back, \(later.results.answer)", picture: await picture("own gym came back", w))
        note("Someone skipped who came back isn’t counted as contacted", ok: passed.map { p in later.results.skippedEver == 1 && later.results.contacted < later.results.wrote + 1 && !later.results.latest.contains { $0.name == p.name } && later.csv.contains("Skipped, not contacted") } ?? false,
             "\(passed?.name ?? "nobody") visited; \(DailySays.resultsTitle(later.results)); \(DailySays.picked(later.results))")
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
        func desk(_ settings: DailySettings, _ shelf: Shelf, read: MemberRead? = nil, kept: [DailyBatch] = []) -> GymDesk {
            out = []
            let r = read ?? list
            let pool = DailyPool(r, states: settings.states)
            // Everyone the playbooks reach is approved, so what is tested is the sending.
            var book = DailyBook([DailyBatch(at: "", by: "", settings: settings)])
            book.apply(DailyBatch(at: "", by: "", playbooks: PracticeGym.approvals(book, pool: pool, today: today, seed: "sending")))
            for b in kept { book.apply(b) }
            let d = GymDesk(practice: false, seed: "sending", today: today, read: r, pool: pool, book: book, actor: "Test", mailer: Mailer(), clock: { shelf.day },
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

        // 10. Midnight, or a Mac asleep until the next day, with emails in line.
        shelf = Shelf(); d = desk(s, shelf); d.askAll(); d.sendAll(); shelf.day = "2026-12-24"; d.newDay()
        let held = d.today == today && d.waiting.count == day
        d.release(); await gone(d); await pause(0.2)
        note("Emails still in line at midnight don’t go", ok: held && out.isEmpty && d.book.touches.isEmpty && d.today == "2026-12-24" && d.openToday == 20 && d.stuck?.title == "It’s a new day", d.stuck?.text ?? "nothing said")
        shelf = Shelf(); d = desk(s, shelf); d.askAll(); d.sendAll(); d.release()
        _ = await until(5, { out.isEmpty ? nil : true })
        shelf.day = "2026-12-24"; await gone(d); await pause(0.2)
        note("Nor the rest, when it passes partway", ok: out.count >= 1 && out.count < day && d.book.touches.filter { $0.how == .sent }.count == out.count && Set(d.book.touches.map(\.day)) == [today] && d.today == "2026-12-24", "\(out.count) of \(day) had gone")
        d = desk(s, { let x = Shelf(); x.day = "2026-12-24"; return x }()); d.send()
        note("Yesterday’s list left open sends nothing", ok: out.isEmpty && d.waiting.isEmpty && d.today == "2026-12-24" && d.stuck != nil, d.stuck?.title ?? "nothing said")

        // 11. Today's list that can't be stored.
        shelf = Shelf(); shelf.full = true; d = desk(s, shelf)
        let first20 = d.dayPlan.people.map(\.id)
        d.send(); let refused11 = d.waiting.isEmpty && out.isEmpty && d.stuck?.title == "Today’s list isn’t saved" && d.unkept != nil
        note("A list that can’t be saved says so, and sends nothing", ok: refused11, d.stuck?.text ?? "nothing said")
        shelf.full = false; d.stuck = nil; let kept11 = d.keepList()
        note("Saved again, it is the same list", ok: kept11 && d.unkept == nil && d.dayPlan.people.map(\.id) == first20)
        let twin = desk(s, Shelf(), kept: shelf.kept)
        note("And the same after opening again", ok: twin.dayPlan.people.map(\.id) == first20, "\(twin.dayPlan.people.count) people")

        // Someone put on hold, or back on a newer list, with their email in line.
        shelf = Shelf(); d = desk(s, shelf); d.askAll(); d.sendAll()
        let away = d.waiting[3].person, awayRow = d.board.row(id: away.id).map { d.board.member($0) }
        let heldNow = awayRow.map { d.hold($0, until: "2027-01-10", why: "On vacation") } ?? false
        d.release(); await gone(d)
        note("A hold reaches an email already in line", ok: heldNow && out.count == day - 1 && !out.contains { $0.to == away.email } && !d.letters.contains { $0.id == away.id }, away.name)
        d = desk(s, Shelf()); d.askAll(); d.sendAll()
        let seen = d.waiting[2].person, frozen = d.waiting[4].person
        var fresher = list
        for i in fresher.members.indices {
            let k = Set(Identity.keys(fresher.members[i]))
            if !k.isDisjoint(with: seen.keys) { fresher.members[i].lastVisit = today; fresher.members[i].status = .active; fresher.members[i].ended = nil }
            if !k.isDisjoint(with: frozen.keys) { fresher.members[i].status = .frozen; fresher.members[i].ended = nil }
        }
        d.adopt(fresher, pool: DailyPool(fresher, states: s.states), batch: DailyBatch(at: "", by: "", returns: [], looked: today))
        d.release(); await gone(d)
        note("Back in or frozen on a newer list: the approved email doesn’t go", ok: !out.contains { $0.to == seen.email || $0.to == frozen.email } && out.count == day - 2 && d.stuck != nil, "\(seen.name), \(frozen.name): \(d.stuck?.text ?? "nothing said")")

        // Put on today's list by hand, with nowhere to store it: all of it or none.
        shelf = Shelf(); d = desk(s, shelf)
        if let i = d.rowsStanding(.later).first {
            let m = d.board.member(i)
            _ = d.hold(m, until: "2026-12-24", why: "Back from a trip")
            shelf.day = "2026-12-24"; d.newDay()
            let due = d.board.row(id: m.id).map { d.board.stand($0) } == .followUpDue, before = d.dayPlan.people.count
            shelf.full = true
            let went = d.putOnToday(m)
            note("A follow-up that can’t be stored on the list stays due", ok: due && !went && d.board.row(id: m.id).map { d.board.stand($0) } == .followUpDue && d.dayPlan.people.count == before && d.stuck != nil, d.takeStuck()?.title ?? "nothing said")
            shelf.full = false
            note("Then it goes on, and is done", ok: d.putOnToday(m) && d.board.row(id: m.id).map { d.board.stand($0) } == .today && d.book.followUp(of: m.keys) == nil && d.dayPlan.people.count == before + 1, m.name)
        } else { note("Someone for a later day", ok: false) }
        shelf = Shelf(); d = desk(s, shelf); d.send(); d.release(); await gone(d)

        // 12. Someone written to before and no longer on the list, and an address on neither.
        if let p = d.book.touches.first(where: { $0.how == .sent }) {
            var without = list; without.members.removeAll { !Set(Identity.keys($0)).isDisjoint(with: p.keys) }
            d.adopt(without, pool: DailyPool(without, states: s.states), batch: DailyBatch(at: "", by: "", returns: [], looked: today))
            let email = p.keys.lazy.compactMap(Identity.address).first ?? "", f = d.find(email)
            note("Someone gone from the list can still be stopped", ok: f.count == 1 && f[0].name == p.name && d.stop(f[0].name, keys: f[0].keys) && d.alreadyStopped(email) && d.find(email).isEmpty, p.name)
        }
        let strange = d.find("someone@else.example")
        note("So can an address on no list", ok: strange.count == 1 && d.stop(strange[0].name, keys: strange[0].keys) && d.book.hasStopped(address: "Someone@Else.example"))

        // 13. Offers changed while emails are held, in line, or changed by hand.
        func pick(_ d: GymDesk, _ n: Int = 0) -> DailyPerson { d.letters.filter(\.quit).dropFirst(n).first ?? d.pool.quit.filter(\.byEmail)[n] }
        var none = s; none.half = false
        d = desk(s, Shelf())
        var p1 = pick(d); d.select(p1.id); d.send()
        let was = d.waiting.first?.body.contains("half price") ?? false
        _ = d.change(none)
        note("Offers off: the email being held stays here", ok: was && d.waiting.isEmpty && d.mark(p1) == nil && !d.text(p1).contains("half") && out.isEmpty, d.note?.text ?? "nothing said")
        note("And its new words wait for the owner", ok: !d.plan.people.contains { $0.id == p1.id } && d.waitingForOK(.former).changed > 0, "\(d.waitingForOK(.former).changed) changed")
        d = desk(s, Shelf()); d.askAll(); d.sendAll(); d.release()
        _ = await until(5, { out.isEmpty ? nil : true })
        _ = d.change(none); await gone(d)
        let firstOut = out.first?.to, formers = Set(d.pool.quit.map(\.email))
        note("And those still in line", ok: !out.dropFirst().contains { formers.contains($0.to) && $0.to != firstOut && $0.text.contains("half price") } && d.waitingForOK(.former).changed > 0, "\(out.count) sent, \(d.waitingForOK(.former).changed) to approve again")
        var texas = s; for c in d.pool.clubs { texas.states[c] = "TX" }
        d = desk(s, Shelf()); p1 = pick(d); d.select(p1.id); d.send(); _ = d.change(texas)
        note("A state that takes them off the list stops theirs too", ok: d.waiting.isEmpty && out.isEmpty && !d.plan.people.contains { $0.id == p1.id })

        d = desk(s, Shelf()); p1 = pick(d)
        let mine = d.text(p1) + "\n\nPS Ask for me."
        d.edit(p1, mine)
        var dearer = s; dearer.dues += 6
        _ = d.change(dearer)
        _ = d.approve(.former)
        note("A changed message survives, and waits to be checked", ok: d.text(p1) == mine && d.holdUp(p1) == .offers && !d.letters.contains(p1) && d.toCheck.contains(p1), "still says \(DailyWords.money(s.dues / 2))")
        d.select(p1.id); d.send(); let blocked = d.waiting.isEmpty && d.ask == nil
        await pause(0.45); d.askAll(); d.sendAll(); d.release(); await gone(d)
        note("Neither Send nor Send all sends it", ok: blocked && !out.contains { $0.to == p1.email } && d.mark(p1) == nil && out.count == day - 1, "\(out.count) others went")
        note("The others have the new price", ok: out.filter { formers.contains($0.to) }.allSatisfy { $0.text.contains(DailyWords.money(dearer.dues / 2)) })
        d.keepMine(p1); d.select(p1.id); await pause(0.45); d.send(); d.release(); await gone(d)
        note("Checked and kept, it goes as they wrote it", ok: out.last?.to == p1.email && out.last?.text.hasPrefix(mine) ?? false)
        d = desk(s, Shelf()); p1 = pick(d); d.edit(p1, "Old words, half price"); _ = d.change(none); _ = d.approve(.former); d.startOver(p1)
        note("Or starts over with today’s words", ok: d.holdUp(p1) == nil && !d.text(p1).contains("half") && d.letters.contains(p1))
        d.edit(p1, "  \n"); d.select(p1.id); d.send()
        note("An empty message never goes", ok: d.waiting.isEmpty && !d.letters.contains(p1))
        d = desk(s, Shelf())
        if let q = d.letters.first(where: { !$0.quit && !$0.isNew }) { d.edit(q, "Hi, it’s Sam."); _ = d.change(none); note("A check-in offers nothing, so it isn’t held up", ok: d.holdUp(q) == nil && d.letters.contains(q) && d.text(q) == "Hi, it’s Sam.") }

        // 14. Offers that were on by themselves in an earlier version.
        var before14 = s; before14.offersAgreed = nil; before14.noFee = nil
        d = desk(before14, Shelf()); p1 = pick(d); d.select(p1.id)
        let silent = !d.text(p1).contains("half")
        d.send(); let one14 = d.waiting.isEmpty && d.ask == .first(all: false)
        d.ask = nil; d.askAll(); let all14 = d.ask == .first(all: true)
        note("Old offers aren’t used, and Send asks about them first", ok: silent && one14 && all14 && out.isEmpty && d.settings.half && d.settings.coach, "ticks kept")
        var yes14 = d.settings; yes14.offersAgreed = true
        _ = d.passCheck(yes14, all: true); d.release(); await pause(0.3)
        note("Confirmed, the new words are shown before anything goes", ok: out.isEmpty && d.waiting.isEmpty && d.text(p1).contains("half price") && !d.settings.offersUnconfirmed, d.note?.text ?? "nothing said")
        d = desk(before14, Shelf()); d.select(pick(d).id); d.send()
        var no14 = d.settings; no14.half = false; no14.coach = false
        _ = d.passCheck(no14, all: false)
        note("Turned down, the email shown goes as shown", ok: d.waiting.count == 1 && !(d.waiting.first?.body.contains("half") ?? true) && !d.settings.half)

        // 15. The test email.
        d = desk(s, Shelf()); p1 = pick(d); d.select(p1.id); d.edit(p1, d.text(p1) + "\n\nPS Typed.")
        _ = await d.sendTest(d.settings)
        note("A test is the message on screen, changes and all", ok: out.count == 1 && out[0].to == s.from.trimmed && out[0].text.hasPrefix(d.text(p1)) && d.book.touches.isEmpty)
        out = []; _ = await d.sendTest(none)
        note("With other offers ticked, it is the new words", ok: out.count == 1 && !out[0].text.contains("half") && !out[0].text.contains("PS Typed.") && !d.testIsMine(p1, none) && d.text(p1).contains("PS Typed."))

        // 16. Someone who sends from their own email.
        var ownWay = s; ownWay.route = .own
        d = desk(ownWay, Shelf()); p1 = pick(d); d.select(p1.id); d.send()
        let openedOne = d.opened[p1.id]
        var ownNone = ownWay; ownNone.half = false
        _ = d.change(ownNone)
        note("An email opened with an old offer is opened again", ok: openedOne?.body.contains("half price") ?? false && d.opened.isEmpty && d.mark(p1) == nil, d.note?.text ?? "nothing said")
        _ = d.approve(.former); d.select(p1.id)
        await pause(0.45); d.send(); let shown16 = d.text(p1); d.edit(p1, "Typed after it was opened"); await pause(0.45); d.send()
        note("What is written down is what was opened", ok: d.book.touches.first { $0.how == .sent }?.body == shown16)

        // 5. A location nobody has said the state of.
        var fewer = s; fewer.states["Hawthorne"] = nil
        d = desk(fewer, Shelf())
        let before = d.pool.quit.contains { $0.club == "Hawthorne" }, waits = d.pool.waiting
        d.setState("OR", of: "Hawthorne")
        note("A new location’s offers wait for its state", ok: !before && waits > 0 && d.pool.unplaced.isEmpty && d.pool.quit.contains { $0.club == "Hawthorne" }, "\(waits) waited")
        Mailer.standIn = nil
    }

    // MARK: A gym that was sending before offers were asked about

    /// A gym brought in from a file, as `finishIntake` leaves it, without the clicks tested in `ownCase`.
    static func bring(_ model: AppModel, _ members: [ImportedMember], _ w: NSWindow, approve: [PlaybookKind] = PlaybookKind.allCases, _ more: (inout DailySettings) -> Void = { _ in }) async -> GymDesk? {
        _ = await until(20, { frames["desk:practice"] })
        model.openFromFinder([csv(members, to: "Members this week.csv")])
        _ = await until(30, { model.intake.step == .check ? true : nil })
        model.useList()
        guard model.intake.step == .name else { note("Bring in a member list", ok: false, model.problem?.title ?? "nothing read"); return nil }
        model.intake.settings.gym = "Harbor Fitness"; model.intake.settings.dues = 64; model.intake.settings.samePrice = true; model.intake.settings.signer = "Dana"
        model.intake.state = "OR"
        more(&model.intake.settings)
        model.finishIntake()
        _ = await until(5, { frames["desk:tab home"] })
        for k in approve { model.gymDesk?.approve(k) }
        await pause(0.5)
        return model.gymDesk
    }

    private static func offersCase(_ first: AppModel, _ w: NSWindow) async {
        var taken: [(to: String, text: String)] = []
        Mailer.standIn = { to, _, _, text in taken.append((to, text)) }
        // Stored as an earlier version did: both offers on by themselves, the first check long gone through.
        guard await bring(first, PracticeGym.list(today: first.day).members, w, approve: [.inactive], { s in
            s.half = true; s.coach = true; s.checked = true; s.from = "hello@harborfitness.example"; s.address = "12 Harbor Way, Portland, OR 97201"
        }) != nil else { return }
        let model = await reopen(w)
        guard let d = model.gymDesk else { note("Open the gym", ok: false); return }
        let mine = DailyWords.offer({ var s = d.settings; s.offersAgreed = true; return s }(), today: d.today) ?? ""
        note("An earlier version’s offers are kept, and not used", ok: d.settings.half && d.settings.coach && d.settings.offersUnconfirmed && d.pool.quit.allSatisfy { !d.text($0).contains("half") }, "no message mentions them")
        await tap("details", w, "Gym settings ask about them", { d.ask == .details && frames["desk:offer agree"] != nil }, shot: "settings with old offers")
        await tap("save", w, "Saving without a yes changes nothing", { d.ask == nil && d.settings.offersUnconfirmed && d.settings.half })
        await tap("tab playbooks", w, "Playbooks", { d.page == .playbooks })
        await tap("playbook former", w, "Former members", { d.playbook == .former }, shot: "former members, old offers")
        await tap("approve", w, "Approving asks about the old offers first", { d.ask == .offers && d.book.playbook(.former).approval == nil }, shot: "old offers asked about")
        await tap("check yes", w, "Yes, these offers", { d.ask == nil && !d.settings.offersUnconfirmed })
        note("Nobody is approved by that", ok: d.book.playbook(.former).approval == nil && taken.isEmpty)
        await tap("approve", w, "Then approve", { d.book.playbook(.former).approval != nil }, detail: { d.note?.text ?? "" }, shot: "former members approved")
        guard let p = d.rowsStanding(.later).compactMap({ i in d.outreach(d.board.member(i)) }).first(where: { $0.quit && $0.byEmail }) else { note("A former member to contact", ok: false); return }
        d.open(member: p.id)
        await tap("put today", w, "Put a former member on today’s list", { d.dayPlan.people.contains { $0.id == p.id } }, detail: { p.name }, shot: "put on today’s list")
        await tap("open message", w, "Open their message", { d.page == .write && d.person?.id == p.id })
        note("It has the offer said yes to", ok: d.text(p).contains(mine), mine)
        _ = await click("desk:message", w); _ = await type("PS Ask for Dana. ", w)
        let typed = d.text(p)
        // The offer changes after it was written and approved.
        await tap("details", w, "Gym settings", { d.ask == .details })
        await tap("offer half", w, "Untick the half-price month", { true })
        await tap("save", w, "Save", { d.ask == nil && !d.settings.half }, shot: "offer changed")
        note("Their approval no longer covers them", ok: !d.dayPlan.people.contains { $0.id == p.id } && d.waitingForOK(.former).changed > 0, "\(d.waitingForOK(.former).changed) to approve again")
        await tap("tab playbooks", w, "Playbooks", { d.page == .playbooks })
        if d.playbook != .former { await tap("playbook former", w, "Former members", { d.playbook == .former }) }
        await tap("approve", w, "Approve the new words", { d.waitingForOK(.former) == (0, 0) }, detail: { d.note?.text ?? "" })
        if !d.dayPlan.people.contains(where: { $0.id == p.id }) {
            d.open(member: p.id)
            await tap("put today", w, "Back on today’s list", { d.dayPlan.people.contains { $0.id == p.id } })
        }
        d.write(to: p.id)
        await pause(0.5)
        note("The message they changed is kept, and held", ok: d.text(p) == typed && d.holdUp(p) == .offers && !d.letters.contains(p), picture: await picture("edited message held", w))
        await pause(0.45); _ = await click("desk:send", w)
        note("Send does nothing until it is checked", ok: d.sendingCount == 0 && d.ask == nil && taken.isEmpty)
        let others = d.letters.count
        await tap("all", w, "Send all leaves it out, and says so", { d.ask == .all && !d.letters.contains(p) }, detail: { "\(others) emails, \(d.toCheck.count) to check" }, shot: "send all without it")
        await tap("all yes", w, "Send them", wait: 45, { d.sendingCount == 0 && d.letters.isEmpty }, detail: { "\(taken.count) sent" })
        note("Only the others went", ok: taken.count == others && !taken.contains { $0.to == p.email } && !taken.contains { $0.text.contains("half price") } && d.mark(p) == nil, "\(taken.count) sent")
        d.select(p.id); await pause(0.6)
        await tap("person \(p.id)", w, "Back to the edited message", { d.person?.id == p.id }, shot: "still to check")
        await tap("keep mine", w, "Keep my version", { d.holdUp(p) == nil && d.text(p) == typed })
        await tap("send", w, "Send it", wait: 10, { d.mark(p) == .sent })
        note("It went as they wrote it", ok: taken.last?.to == p.email && taken.last?.text.hasPrefix(typed) ?? false)
        Mailer.standIn = nil
    }

    // MARK: A gym with one inactive member, or none

    private static func fewCase(_ model: AppModel, _ w: NSWindow) async {
        let count = argument("--count").flatMap(Int.init) ?? 1, day = DayNumber.of(model.day) ?? 0
        var one = PracticeGym.list(today: model.day).members.first { $0.status == .active && $0.email.contains("@") && !$0.name.isEmpty }!
        one.club = ""; one.ended = nil
        let members = (0..<12).map { i in
            var m = one
            m.id = i + 1; m.number = "\(1000 + i)"; m.name = "\(["Ava", "Ben", "Cam", "Dee", "Eli", "Fay", "Gus", "Hal", "Ivy", "Jon", "Kay", "Lee"][i]) Park"; m.email = "person\(i)@example.com"
            m.joined = DayNumber.text(day - 400); m.lastVisit = DayNumber.text(day - (i < count ? 40 : 2))
            return m
        }
        guard let d = await bring(model, members, w, { $0.compare = false }) else { return }
        let title = DailySays.inactive(count)
        note("“\(title)”", ok: d.pool.quietCount == count && d.openToday == count, DailySays.today(d.dayStanding), picture: await picture(title, w))
        if count > 0 {
            await tap("do write", w, "Open today’s outreach", { d.page == .write && d.open.count == 1 }, shot: "one to contact")
            await tap("skip", w, "Skip them", { d.doneToday }, detail: { DailySays.done(d.dayStanding) }, shot: "nobody left")
            await tap("tab home", w, "Home, with nobody left today", { d.page == .home && frames["desk:do write"] == nil && frames["desk:do done"] != nil }, detail: { DailySays.today(d.dayStanding) }, shot: "nobody left today")
            await tap("tab back", w, "Results", { DailySays.stage(d.results) == .onlySkipped }, detail: { DailySays.resultsMeaning(d.results, today: d.today) }, shot: "results, only skipped")
        } else {
            await tap("tab write", w, "Today’s outreach, with nobody on it", { d.page == .write }, detail: { DailySays.done(d.dayStanding) }, shot: "nobody on the list")
            await tap("next", w, "Back to Home", { d.page == .home })
            await tap("tab back", w, "Results", { DailySays.stage(d.results) == .nobodyYet && frames["desk:results write"] == nil }, detail: { DailySays.resultsMeaning(d.results, today: d.today) }, shot: "results, nobody to contact")
        }
    }

    // MARK: Find locations

    private static func bytes(_ u: URL) -> Data? { try? Data(contentsOf: u) }

    /// Locations saved in the setup of an earlier Ignitris, as that one wrote them.
    private static func plantSetup() {
        var s = GymSetup()
        s.locations = ["Old Town", "Riverside"]
        s.business = "Harbor Fitness"
        try? SetupDrafts.save(s)
    }

    static func openFind(_ model: AppModel, _ w: NSWindow, from: String) async -> Bool {
        if ["start", "demo", "gym"].contains(from) { _ = await until(20, { frames["desk:practice"] }) }
        if from == "demo" { await tap("practice", w, "Try a demo", wait: 12, { model.practiceDesk != nil && frames["desk:tab home"] != nil }) }
        if from == "gym" { _ = await bring(model, PracticeGym.list(today: model.day).members, w) }
        await tap("find", w, "Click Find locations", { model.finderOpen && frames["search"] != nil }, detail: { model.finderBack }, shot: "find locations from the \(from)")
        return model.finderOpen
    }

    static func leaveFind(_ model: AppModel, _ w: NSWindow, from: String) async {
        let n = model.finding?.locations.count ?? 0
        _ = await click("find:back", w)
        let back = await until(5, { !model.finderOpen && frames[from == "start" ? "desk:practice" : "desk:tab home"] != nil ? true : nil }) != nil
        note("Back", ok: back, "\(n) saved in the finder", picture: await picture("back from find locations", w))
        note("No gym set up on the way", ok: model.setup == nil && !SetupDrafts.exists)
    }

    private static func findCase(_ first: AppModel, _ w: NSWindow) async {
        var model = first
        let world = FinderWorld(seed: argument("--seed").flatMap(UInt64.init) ?? 7, mood: .calm)
        FinderWorld.current = world
        PlaceSearch.standIn = .answer
        await MapsPacer.shared.setWindow(3); await MapsPacer.shared.setPace(400)
        guard let chain = world.business(.regional), let small = world.business(.small), let other = world.business(.chain) else { return }
        plantSetup()
        let answers = bytes(SetupDrafts.answersURL)
        func untouched(_ step: String) { note(step, ok: answers != nil && bytes(SetupDrafts.answersURL) == answers, "the earlier setup’s file, byte for byte") }

        // From the first page.
        guard await openFind(model, w, from: "start") else { return }
        note("The earlier setup’s locations are copied", ok: model.finding?.locations == ["Old Town", "Riverside"] && model.setup == nil, "\(model.findingCarried) copied")
        guard await clickBranch(chain, world.target(chain), label: "from the first page", window: w, model: model, wait: 60) != nil else { return }
        note("One click saves that one and only shows the rest", ok: model.finding?.locations.count == 3 && model.locationFinder.found.count > 1, "\(model.finding?.locations.count ?? 0) saved, \(model.locationFinder.found.count) found")
        _ = await click("find:back", w)
        note("Back to the first page", ok: await until(5, { !model.finderOpen && frames["desk:practice"] != nil ? true : nil }) != nil)
        untouched("The earlier setup isn’t changed")
        let real = bytes(FoundList.url), mine = model.finding?.locations ?? []
        note("The list is saved in a file of its own", ok: real != nil && mine.count == 3)

        // From the demo: a list of its own, that is never saved.
        guard await openFind(model, w, from: "demo") else { return }
        note("The demo’s finder starts empty", ok: model.finding?.locations.isEmpty ?? false && model.findingIsDemo && model.locationFinder.found.isEmpty, "none of the real list in it")
        if let t = await clickBranch(small, world.target(small), label: "from the demo", window: w, model: model, wait: 60) {
            await pause(1)
            note("A click in the demo saves nothing to the real list", ok: bytes(FoundList.url) == real && model.finding?.locations.count == 1, "“\(t)” is in the demo’s list only")
        }
        _ = await click("find:clear", w); await pause(0.5)
        note("Nor does Clear", ok: bytes(FoundList.url) == real && model.finding?.locations.isEmpty ?? false)
        _ = await click("find:back", w)
        note("Back to the demo", ok: await until(5, { !model.finderOpen && model.practiceDesk != nil && frames["desk:tab home"] != nil ? true : nil }) != nil)
        await tap("leave", w, "Exit demo", { model.practiceDesk == nil && frames["desk:practice"] != nil })
        guard await openFind(model, w, from: "start") else { return }
        note("The real list is as it was", ok: model.finding?.locations == mine && !model.findingIsDemo, "\(mine.count) saved")
        _ = await click("find:clear", w)
        note("Clear asks nothing and can be undone", ok: await until(3, { frames["find:undo"] != nil && model.finding?.locations.isEmpty ?? false ? true : nil }) != nil, picture: await picture("cleared", w))
        _ = await click("find:undo", w)
        note("Undo", ok: await until(3, { model.finding?.locations == mine ? true : nil }) != nil)
        _ = await click("find:back", w); await pause(0.6)

        // From a gym of its own, with a location chosen, someone chosen and a message half written.
        guard var d = await bring(model, PracticeGym.list(today: model.day).members, w, { s in
            s.checked = true; s.from = "hello@harborfitness.example"; s.address = "12 Harbor Way, Portland, OR 97201"
        }) else { return }
        var taken = 0
        Mailer.standIn = { _, _, _, _ in taken += 1 }
        await tap("place Hawthorne", w, "Choose a location", { d.place == "Hawthorne" })
        await tap("do write", w, "Its outreach", { d.page == .write && d.place == "Hawthorne" })
        while let p = d.person, !p.byEmail { d.step(1); if d.person?.id == p.id { break } }
        await pause(0.3)
        _ = await click("desk:message", w); _ = await type("PS Half written. ", w)
        let who = d.person?.id, words = d.person.map(d.text) ?? "", touches = d.book.touches.count, list = d.read.members.map(\.name), listed = d.plan.people.map(\.id)
        guard await openFind(model, w, from: "outreach") else { return }
        _ = await clickBranch(other, world.target(other), label: "from today’s outreach", window: w, model: model, wait: 90)
        note("The gym isn’t changed by it", ok: d.read.members.map(\.name) == list && d.plan.people.map(\.id) == listed && d.pool.clubs.count == PracticeGym.clubs.count && d.book.touches.count == touches, "\(d.pool.clubs.count) locations and \(d.pool.members) members, as before")
        _ = await click("find:back", w)
        note("Back to the same location, person and words", ok: await until(5, { !model.finderOpen && frames["desk:send"] != nil ? true : nil }) != nil && d.page == .write && d.place == "Hawthorne" && d.person?.id == who && d.person.map(d.text) == words && words.contains("PS Half written."),
             "Hawthorne, \(d.person?.name ?? "nobody")", picture: await picture("back to the half written message", w))

        // An email that can still be called back.
        await tap("send", w, "Send", { d.waiting.count == 1 })
        await pause(0.3)
        _ = await click("desk:find", w); model.openFinder()
        note("Find locations waits while an email can be canceled", ok: !model.finderOpen && !model.canOpenFinder && d.waiting.count == 1 && frames["desk:note"] != nil, d.note?.text ?? "", picture: await picture("cancel still showing", w))
        await cancelNote(w)
        note("Cancel works", ok: d.waiting.isEmpty && taken == 0 && d.person?.id == who && d.person.map(d.text) == words)
        await tap("skip", w, "Skip", { d.note != nil && d.mark(d.plan.people.first { $0.id == who }!) == .skipped })
        await tap("find", w, "Now it opens", { model.finderOpen })
        await pause(GymDesk.holdFor + 1)
        _ = await click("find:back", w)
        _ = await until(3, { frames["desk:note"] })
        note("The Undo waited", ok: d.note != nil && !model.finderOpen, d.note?.text ?? "gone")
        await cancelNote(w)
        note("And works", ok: d.plan.people.first { $0.id == who }.map { d.mark($0) == nil } ?? false && taken == 0)

        // Closed and opened again.
        let saved = model.finding?.locations ?? []
        model = await reopen(w)
        if let g = model.gymDesk { d = g }
        await tap("find", w, "Closed and opened again", { model.finderOpen && model.finding?.locations == saved && saved.count == 4 }, detail: { "\(saved.count) saved" }, shot: "saved list")
        untouched("The earlier setup still isn’t changed")
        note("Never online", ok: PlaceSearch.asked == 0, "questions put to Apple Maps: \(PlaceSearch.asked)")
        Mailer.standIn = nil
    }

    /// The app closed and opened again, on the same stored data.
    static func reopen(_ w: NSWindow) async -> AppModel {
        frames = [:]
        let m = AppModel()
        show(m, in: w)
        m.load()
        m.signedIn = true
        _ = await until(20, { frames["desk:tab home"] })
        await pause(0.5)
        return m
    }
}
