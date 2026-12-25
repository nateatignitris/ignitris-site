import SwiftUI
import AppKit
import IgnitrisCore

// The owner's pages, clicked through in the real window (see DeskClickTest):
//
//     --part workspace   the demo: every number opens the people it counts, one member's notes, hold and do not contact,
//                        the playbooks, the drawing of the locations, results and what is exported
//     --part pilot       two made-up member lists four weeks apart (`--pilot <folder>`, see make_pilot.py there), from the
//                        file to the results, against numbers worked out without Ignitris
//     --part large       30 locations and 45,000 members: how long the window stands still at each step

extension GymDesk {
    /// Under test: everyone who stands there.
    func rowsStanding(_ s: MemberStand) -> [Int] { board.rows(MemberFilter(stands: [s])) }
}

extension UIClickTest {
    // MARK: The demo's pages

    /// Clicks a number and compares the people it opens with the number, one by one.
    private static func opens(_ name: String, _ w: NSWindow, _ d: GymDesk, _ step: String, _ n: Int, shot: String? = nil, _ each: @escaping (MemberBoard, Int) -> Bool) async {
        let place = d.place
        await tap(name, w, step, { d.page == .members && d.rows.count == n && n > 0 && d.rows.allSatisfy { each(d.board, $0) } },
                  detail: { "\(n) on the button, \(d.rows.count) people opened\(d.place.isEmpty ? "" : " at \(d.place)")" }, shot: shot)
        d.show(at: place)
    }

    static func workspaceCase(_ model: AppModel, _ w: NSWindow) async {
        _ = await until(20, { frames["desk:practice"] })
        await tap("practice", w, "Try a demo", wait: 15, { model.practiceDesk != nil && frames["desk:do write"] != nil }, shot: "home")
        guard let d = model.practiceDesk else { return }
        let twenty = d.dayPlan.people.map(\.id), touches = d.book.touches.count
        var taken = 0
        Mailer.standIn = { _, _, _, _ in taken += 1 }
        defer { Mailer.standIn = nil }
        func home() async { d.show(at: ""); d.page = .home; await pause(0.5) }

        // Home: each number opens those people.
        let from = d.since(30), quiet = d.count(.inactive), new = d.count(.new), former = d.count(.former), r30 = d.results(at: nil, from: from)
        note("Inactive is the same number on every page", ok: quiet == d.pool.quietCount && quiet == ListRecord.sum(d.tallies).quiet, "\(quiet) inactive, \(former) former")
        await opens("figure inactive", w, d, "Inactive members", quiet, shot: "inactive members") { b, i in MemberGroup.quiet.contains(b.member(i).group) }
        await home()
        await opens("figure new", w, d, "Joined lately, inactive", new) { b, i in b.member(i).group == .new }
        await home()
        await opens("figure former", w, d, "Former members", former) { b, i in b.member(i).group == .former }
        await home()
        await opens("figure contacted", w, d, "Contacted in 30 days", r30.wroteEver) { b, i in b.contacts(i).contains { ($0.how == .sent || $0.how == .called) && $0.day >= from } }
        await home()
        await opens("figure back", w, d, "Came back", r30.back, shot: "who came back") { b, i in b.contacts(i).contains { $0.day >= from } }
        for k in ListRecord.Kind.allCases {
            let n = d.record?.count(k) ?? 0
            guard n > 0 else { continue }
            await home()
            await opens("changed \(k.rawValue)", w, d, "Newest list: \(DailySays.change(k).name.lowercased())", n) { b, i in b.change(i)?.kind == k }
        }
        await home()
        let salem = d.tallies.first { $0.club == "Salem" }?.quiet ?? -1
        await opens("inactive at Salem", w, d, "Inactive at one location", salem) { b, i in b.member(i).club == "Salem" }

        // One location: numbers follow it, today's twenty don't change.
        await home()
        await tap("place Hawthorne", w, "Choose a location", { d.place == "Hawthorne" && d.page == .home })
        let there = Set(d.plan.people.map(\.id))
        await tap("do write", w, "Its part of today’s twenty", { d.page == .write && d.open.allSatisfy { $0.club == "Hawthorne" } })
        await tap("tab back", w, "Its results", { d.page == .back }, shot: "results, one location")
        await tap("tab home", w, "Home", { d.page == .home })
        note("Going round the locations never adds anyone to today", ok: d.dayPlan.people.map(\.id) == twenty && there.isSubset(of: twenty) && {
            for c in d.pool.clubs + [""] { d.show(at: c); if !Set(d.plan.people.map(\.id)).isSubset(of: twenty) { return false } }
            return d.dayPlan.people.map(\.id) == twenty
        }(), "the same \(twenty.count) at every location")

        // Members: search, one person, a note, a hold, do not contact.
        await home()
        await tap("tab members", w, "Members", { d.page == .members }, shot: "members")
        await tap("members 0", w, "All members", { d.filter == .members })
        guard let one = d.rowsStanding(.today).first.map({ d.board.member($0) }) else { note("Someone on today’s list", ok: false); return }
        _ = await click("desk:search", w); _ = await type(one.email, w)
        note("Search by email finds one person", ok: d.rows.count == 1 && d.rows.first.map { d.board.member($0).id } == one.id, "\(d.rows.count) found")
        await tap("member \(one.id)", w, "Open them", { d.member == one.id }, detail: { DailyWords.tidy(one.name) }, shot: "one member")
        _ = await click("desk:note text", w); _ = await type("Knee surgery, asked about swimming", w)
        await tap("note add", w, "Add a note", { d.board.row(id: one.id).map { d.board.notes($0).contains { $0.text.contains("Knee surgery") } } ?? false })
        await tap("hold", w, "Hold until…", { frames["desk:hold why"] != nil }, shot: "hold")
        _ = await click("desk:hold why", w); _ = await type("On vacation", w)
        await tap("hold save", w, "Hold them for two weeks", { d.board.row(id: one.id).map { d.board.stand($0) } == .followUp }, detail: { d.note?.text ?? "" }, shot: "on hold")
        let held = d.outreach(one)
        note("Off today’s list and out of Send all", ok: !d.dayPlan.people.contains { $0.id == one.id } && !d.letters.contains { $0.id == one.id } && held.map { !d.book.mayEmail($0, in: d.pool, on: d.today) } ?? false && d.dayPlan.people.count == twenty.count - 1,
             "\(d.dayPlan.people.count) left today, nobody put in their place")
        await tap("follow-up done", w, "End the hold", { d.book.followUp(of: one.keys) == nil }, detail: { d.note?.text ?? "" })
        await tap("never contact", w, "Never contact", { d.board.row(id: one.id).map { d.board.stand($0) } == .doNotContact }, shot: "do not contact")
        await tap("allow again", w, "Allow again", { d.ownStop(one) == nil })
        note("The note is still there", ok: d.board.row(id: one.id).map { !d.board.notes($0).isEmpty } ?? false)
        if d.board.row(id: one.id).map({ d.board.stand($0) }) == .later { await tap("put today", w, "Back on today’s list", { d.dayPlan.people.contains { $0.id == one.id } }) }

        // A follow-up that is due.
        await home()
        let due = d.count(.followUpsDue)
        await opens("do due", w, d, "Follow-ups due", due) { b, i in b.stand(i) == .followUpDue }
        if let m = d.rows.first.map({ d.board.member($0) }) {
            await tap("member \(m.id)", w, "Open one", { d.member == m.id }, shot: "follow-up due")
            let could = frames["desk:put today"] != nil
            if could { await tap("put today", w, "Put them on today’s list", { d.board.row(id: m.id).map { d.board.stand($0) } == .today && d.book.followUp(of: m.keys) == nil }) }
            else { await tap("follow-up done", w, "Mark it done", { d.book.followUp(of: m.keys) == nil }) }
        }

        // Someone not approved: their message is read before they can be.
        if let m = d.rowsStanding(.needsOK).map({ d.board.member($0) }).first(where: { d.canApproveAlone($0) }) {
            d.open(member: m.id); await pause(0.5)
            await tap("read one", w, "Not approved: read their message", { frames["desk:approve one"] != nil && !d.dayPlan.people.contains { $0.id == m.id } }, shot: "read before approving")
            await tap("approve one", w, "Approve and put on today’s list", { d.dayPlan.people.contains { $0.id == m.id } }, detail: { m.name })
        }

        // Playbooks.
        await home()
        let wait = PlaybookKind.allCases.map { d.waitingForOK($0).new + d.waitingForOK($0).changed }
        await tap("do approve", w, "People to approve", { d.page == .playbooks }, detail: { "\(wait.reduce(0, +)) at every location" }, shot: "playbook, to approve")
        let v = d.preview(.inactive), all = v.recipients.count
        note("Approved, waiting and left out add up", ok: v.approved + v.waiting.count == all && v.waiting.count == d.count(MemberFilter(groups: [.inactive], stands: [.needsOK])) && all + v.doneToday + v.excluded.map(\.count).reduce(0, +) == v.total,
             "\(v.approved) approved, \(v.waiting.count) waiting, \(v.excluded.map(\.count).reduce(0, +)) left out, \(v.doneToday) done today, of \(v.total)")
        await tap("rule Boise", w, "Turn one location off", { d.edited(.inactive) && !d.preview(.inactive).recipients.contains { $0.club == "Boise" } }, detail: { "\(d.preview(.inactive).recipients.count) of \(all) left; approve says “\(d.reach(.inactive))”" }, shot: "playbook, changed")
        note("Trying it changes nothing yet", ok: d.stored(.inactive).recipients.count == all && d.dayPlan.people.contains { $0.club == "Boise" } == twenty.contains { id in d.pool.person(id: id)?.club == "Boise" })
        await tap("drop changes", w, "Undo the change", { !d.edited(.inactive) && d.preview(.inactive).recipients.count == all })
        d.show(at: "Hawthorne"); await pause(0.4)
        note("From one location it still says it covers all", ok: frames["desk:scope"] != nil && d.reach(.inactive) == "at all 6 locations" && d.preview(.inactive).recipients.count == all, "\(all) people \(d.reach(.inactive))", picture: await picture("playbook from one location", w))
        await tap("approve", w, "Approve those waiting", { d.waitingForOK(.inactive) == (0, 0) }, detail: { d.note?.text ?? "" }, shot: "approved")
        note("Exactly the people shown were approved", ok: Set(d.preview(.inactive).recipients.map(\.id)) == Set(v.recipients.map(\.id)) && d.preview(.inactive).approved == all, "\(d.preview(.inactive).approved) approved")
        d.show(at: "")
        await tap("pause", w, "Pause it", { d.book.playbook(.inactive).paused && !d.dayPlan.people.contains { PlaybookKind($0) == .inactive } }, detail: { "\(d.openToday) left today" }, shot: "paused")
        await tap("pause", w, "Run it again", { !d.book.playbook(.inactive).paused && d.dayPlan.people.contains { PlaybookKind($0) == .inactive } }, detail: { "\(d.openToday) today" })

        // Locations.
        await tap("tab places", w, "Locations", { d.page == .places }, shot: "locations")
        for club in ["Salem", "Hawthorne"] {
            await reveal("own map", w)
            let on = await click("pick:\(LocationFinder.listKey(club))", w)
            note("Click \(club) on the drawing: its row is marked", ok: on && frames["desk:marked \(club)"] != nil && frames.keys.count { $0.hasPrefix("desk:marked ") } == 1, frames.keys.filter { $0.hasPrefix("desk:marked ") }.joined(), picture: await picture("\(club) marked", w))
        }
        let inHawthorne = d.tallies.first { $0.club == "Hawthorne" }?.quiet ?? -1
        await opens("map inactive", w, d, "Its inactive members", inHawthorne) { b, i in b.member(i).club == "Hawthorne" && MemberGroup.quiet.contains(b.member(i).group) }
        d.show(at: ""); d.page = .places; await pause(0.5)
        await opens("compare inactive Beaverton", w, d, "From the table", d.tallies.first { $0.club == "Beaverton" }?.quiet ?? -1) { b, i in b.member(i).club == "Beaverton" }
        d.show(at: ""); d.page = .places; await pause(0.5)
        await tap("look up", w, "Find locations, from Locations", { model.finderOpen })
        _ = await click("find:back", w); _ = await until(4, { frames["desk:own map"] })
        note("Back on Locations, the gym as it was", ok: d.page == .places && d.pool.clubs.count == 6)

        // Results and exports.
        await tap("tab back", w, "Results", { d.page == .back }, shot: "results")
        let r = d.results(at: nil, from: d.span.map(d.since))
        await opens("result back", w, d, "Came back", r.back) { b, i in !b.contacts(i).isEmpty }
        d.page = .back; await pause(0.4)
        if let week = d.book.weeks(until: d.today, count: 13).last(where: { $0.contacted > 5 }) {
            await opens("week \(week.start)", w, d, "One week’s bar", week.contacted) { b, i in b.contacts(i).contains { $0.day >= week.start } }
            d.page = .back; await pause(0.4)
        }
        var saved: [String: String] = [:]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Ignitris exports \(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        AppModel.exportStandIn = { name in folder.appendingPathComponent(name) }
        func read(_ part: String) -> String { saved[part] ?? { let t = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.first { $0.lastPathComponent.contains(part) }.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""; saved[part] = t; return t }() }
        await tap("export results", w, "Export the results", { !read("results").isEmpty }, detail: { d.note?.text ?? "" })
        let sheet = read("results"), people = d.pool.quiet.prefix(200).map(\.name)
        note("Counts only: nobody is named in it", ok: sheet.contains("All locations") && sheet.contains(",\(r.wroteEver),") && sheet.contains(",\(r.back),") && !sheet.contains("@") && !people.contains { sheet.contains($0) }, "\(sheet.split(whereSeparator: \.isNewline).count) lines")
        await tap("tab members", w, "Members", { d.page == .members })
        d.filter = MemberFilter(marks: [.notes]); await pause(0.4)
        await tap("export members", w, "Export the people shown", { !read("members").isEmpty })
        note("Notes and reasons are left out of it", ok: read("members").contains(one.email) && !read("members").contains("Knee surgery") && !read("members").contains("swimming") && !d.csv.contains("Knee surgery"), "\(read("members").split(whereSeparator: \.isNewline).count - 1) people")
        AppModel.exportStandIn = nil
        note("Nothing was sent all the way through", ok: d.sendingCount == 0 && taken == 0 && d.book.touches.count == touches, "\(taken) emails")
    }

    // MARK: Two lists, four weeks apart

    private struct Pilot: Decodable {
        struct Count: Decodable, Equatable { var members, frozen, noVisitDate, counted, visiting, inactive, overAYear, newInactive, former: Int }
        struct Listed: Decodable { var all: Count; var clubs: [String: Count] }
        struct Change: Decodable { var all: Int; var clubs: [String: Int] }
        var gym, first, second: String
        var rows: [Int]
        var duplicateRows: Int
        var firstList, secondList: Listed
        var changes: [String: Change]
        var backEmails: [String]
    }

    private static func same(_ what: String, _ expected: String, _ actual: String) { note(what, ok: expected == actual, "expected \(expected), actual \(actual)") }

    private static func compare(_ name: String, _ want: Pilot.Listed, _ t: [ListRecord.Tally]) {
        func say(_ c: Pilot.Count) -> String { "\(c.members) members = \(c.frozen) frozen + \(c.noVisitDate) no visit date + \(c.counted) counted (\(c.visiting) visiting, \(c.inactive) inactive, \(c.newInactive) of them new, \(c.overAYear) over a year); \(c.former) former" }
        func got(_ t: ListRecord.Tally) -> Pilot.Count { .init(members: t.members, frozen: t.frozen, noVisitDate: t.noVisit, counted: t.known, visiting: t.visiting, inactive: t.quiet, overAYear: t.overAYear, newInactive: t.newQuiet, former: t.former) }
        same("\(name), whole gym", say(want.all), say(got(ListRecord.sum(t))))
        for (club, c) in want.clubs.sorted(by: { $0.key < $1.key }) { same("\(name), \(club)", say(c), t.first { $0.club == club }.map { say(got($0)) } ?? "not there") }
    }

    /// The app closed and opened again on another day.
    private static func open(on day: String, _ w: NSWindow, _ model: AppModel, wait name: String) async -> AppModel {
        AppModel.clockShift += Double(DayNumber.between(model.day, day) ?? 0) * 86_400
        frames = [:]
        let m = AppModel()
        show(m, in: w)
        m.load()
        m.signedIn = true
        _ = await until(20, { frames[name] })
        await pause(0.5)
        return m
    }

    static func pilotCase(_ first: AppModel, _ w: NSWindow) async {
        guard let folder = argument("--pilot").map({ URL(fileURLWithPath: $0) }), let data = try? Data(contentsOf: folder.appendingPathComponent("expected.json")),
              let want = try? JSONDecoder().decode(Pilot.self, from: data) else { note("The pilot’s files", ok: false, "--pilot <folder> with expected.json"); return }
        // Copies of their own, saved on the day the gym would have saved them.
        let mine = FileManager.default.temporaryDirectory.appendingPathComponent("Ignitris pilot \(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: mine, withIntermediateDirectories: true)
        let files = ["Northside members, first list.csv", "Northside members, four weeks later.csv"].map { n in
            let to = mine.appendingPathComponent(n)
            try? FileManager.default.copyItem(at: folder.appendingPathComponent(n), to: to)
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: to.path)
            return to
        }
        _ = await until(20, { frames["desk:practice"] })
        var model = await open(on: want.first, w, first, wait: "desk:practice")

        // The first list.
        model.openFromFinder([files[0]])
        _ = await until(30, { frames["desk:use list"] })
        if let c = model.intake.check { compare("First list, before it is used", want.firstList, c.record.clubs) }
        same("Rows in the first file", "\(want.rows[0])", "\(model.intake.read?.rows ?? -1)")
        await useList(model, w, shot: "pilot, first list")
        _ = await until(5, { frames["desk:gym"] })
        _ = await click("desk:gym", w); _ = await type(want.gym, w)
        await tap("continue", w, "Its name", { model.intake.step == .price })
        _ = await click("desk:price", w); _ = await type("70", w)
        await tap("continue", w, "Its price", { model.intake.step == .state })
        model.intake.state = "OR"; await pause(0.3)
        await tap("continue", w, "Its state, then Home", { model.gymDesk != nil && frames["desk:do review"] != nil }, shot: "pilot, home, first day")
        guard var d = model.gymDesk else { return }
        compare("Home and Locations, first list", want.firstList, d.tallies)
        same("Inactive members on Home", "\(want.firstList.all.inactive)", "\(d.count(.inactive))")
        await tap("do review", w, "Review and approve", { d.page == .playbooks })
        await approveAll(d, w)

        // The people an owner trips over.
        func who(_ name: String, _ email: String? = nil) -> RosterMember? { d.board.rows(MemberFilter(text: name)).map { d.board.member($0) }.first { email == nil || $0.email == email } }
        guard let gail = who("Gail Winter"), let noel = who("Noel Stopp"), let sam1 = who("Sam Carter", "sam.carter.one@example.com"), let sam2 = who("Sam Carter", "sam.carter.two@example.com"),
              let rosa = who("Rosa Lane"), let theo = who("Theo Lane") else { note("Everyone is on Members", ok: false); return }
        note("Two people called Sam Carter with one phone are two members", ok: sam1.id != sam2.id && d.board.rows(MemberFilter(text: "Sam Carter")).count == 2, "\(sam1.number) and \(sam2.number)")
        func stand(_ m: RosterMember) -> MemberStand? { d.board.row(keys: m.keys).map { d.board.stand($0) } }
        let shared = [rosa, theo].filter { stand($0) == .sharedInbox }
        note("One household inbox at two locations: one of them at most", ok: shared.count == 1, "\(shared.first?.name ?? "neither") is left out: \(DailySays.because(.sharedInbox))")
        d.open(member: gail.id); await pause(0.4)
        await tap("hold", w, "Gail is on vacation: hold", { frames["desk:hold why"] != nil })
        _ = await click("desk:hold why", w); _ = await type("On vacation until mid December", w)
        await tap("hold save", w, "Hold for two weeks, with the reason", { stand(gail) == .followUp }, shot: "pilot, on hold")
        d.open(member: noel.id); await pause(0.4)
        await tap("never contact", w, "Noel asked not to be contacted", { stand(noel) == .doNotContact })
        d.open(member: sam1.id); await pause(0.4)
        _ = await click("desk:note text", w); _ = await type("Prefers mornings", w)
        await tap("note add", w, "A note about one Sam", { d.board.row(id: sam1.id).map { d.board.notes($0).count } == 1 })
        note("And not about the other", ok: d.board.row(id: sam2.id).map { d.board.notes($0).isEmpty } ?? false)
        for (m, n) in [(sam1, "one"), (sam2, "two")] where stand(m) != .today {
            d.open(member: m.id); await pause(0.4)
            if stand(m) == .later { await tap("put today", w, "Put Sam \(n) on today’s list", { stand(m) == .today }) } else { note("Sam \(n) can be contacted", ok: false, "\(stand(m).map(DailySays.stand) ?? "gone")") }
        }

        // Sent, to a stand-in for Mail.
        var taken: [String] = []
        Mailer.standIn = { to, _, _, _ in taken.append(to) }
        d.write(); await pause(0.4)
        let due = d.letters.map(\.email)
        await tap("all", w, "Send all: the check before the first email", { d.ask == .first(all: true) })
        _ = await click("desk:check from", w); _ = await type("hello@northside.example", w)
        _ = await click("desk:check address", w); _ = await type("5 North Rd, Portland, OR 97201", w)
        await tap("check yes", w, "Looks good, send them", wait: 60, { d.sendingCount == 0 && taken.count == due.count }, detail: { "\(taken.count) sent" }, shot: "pilot, sent")
        same("Emails sent, each to one address", "\(Set(due).count)", "\(Set(taken).count)")
        note("None to Gail, Noel or the one left out", ok: !taken.contains(gail.email) && !taken.contains(noel.email) && taken.filter { $0 == "lane.family@example.com" }.count <= 1)

        // Closed and opened again the same day.
        let cohort = d.dayPlan.people.map(\.id), grants = PlaybookKind.allCases.map { d.book.playbook($0).approval?.people.count ?? 0 }
        model = await open(on: want.first, w, model, wait: "desk:tab home")
        guard let again = model.gymDesk else { note("Opened again", ok: false); return }
        d = again
        note("Opened again: the same list, approvals, note, hold and do not contact", ok: d.dayPlan.people.map(\.id) == cohort && PlaybookKind.allCases.map { d.book.playbook($0).approval?.people.count ?? 0 } == grants
             && d.board.row(id: sam1.id).map { d.board.notes($0).first?.text } == "Prefers mornings" && stand(gail) == .followUp && stand(noel) == .doNotContact && d.book.touches.filter { $0.how == .sent }.count == taken.count,
             "\(cohort.count) on the list, \(grants.reduce(0, +)) approved, \(taken.count) sent")

        // Four weeks later, the second list.
        model = await open(on: want.second, w, model, wait: "desk:tab home")
        guard let later = model.gymDesk else { note("Four weeks later", ok: false); return }
        d = later
        note("Four weeks later Gail’s follow-up is due, and she isn’t contacted", ok: stand(gail) == .followUpDue && d.count(.followUpsDue) == 1 && !d.dayPlan.people.contains { $0.email == gail.email }, picture: await picture("pilot, four weeks later", w))
        model.openFromFinder([files[1]])
        _ = await until(30, { frames["desk:use list"] })
        if let c = model.intake.check {
            for (k, n) in want.changes.sorted(by: { $0.key < $1.key }) { same("Shown before it is used: \(k)", "\(n.all)", "\(ListRecord.Kind(rawValue: k).map { c.record.count($0) } ?? -1)") }
            same("Duplicate rows joined", "\(want.duplicateRows)", "\(model.intake.read?.merged ?? -1)")
        }
        await useList(model, w, shot: "pilot, second list")
        _ = await until(20, { d.results.listDay })
        await pause(0.6)
        note("Home, with what changed", ok: d.page == .home, picture: await picture("pilot, home, second list", w))
        // The twenty away over a year aren't in "inactive", and are one click away.
        await tap("group away over a year", w, "Who has been away over a year", { d.page == .members && d.rows.count == want.secondList.all.overAYear && d.rows.allSatisfy { d.board.member($0).lastVisit.flatMap { DayNumber.between($0, d.today) } ?? 0 > 365 } },
                  detail: { "expected \(want.secondList.all.overAYear), \(d.rows.count) opened, all more than 365 days since a visit" }, shot: "pilot, away over a year")
        if let i = d.rows.first { d.member = d.board.member(i).id; await pause(0.4); note("One of them says why they aren’t contacted", ok: d.board.stand(i) == .none && !DailySays.because(d.board.member(i).group).isEmpty, DailySays.because(d.board.member(i).group), picture: await picture("pilot, one away over a year", w)); d.member = nil }
        await tap("tab places", w, "Locations", { d.page == .places })
        await tap("over a year at Alder", w, "The same at one location", { d.page == .members && d.rows.count == want.secondList.clubs["Alder"]?.overAYear }, detail: { "\(d.rows.count) at Alder" })
        d.show(at: ""); d.page = .places; await pause(0.4)
        await reveal("frozen at Alder", w)
        note("Who is counted, location by location", ok: frames["desk:frozen at Alder"] != nil, picture: await picture("pilot, who is counted", w))
        d.page = .home; await pause(0.3)
        compare("Home and Locations, second list", want.secondList, d.tallies)
        for (k, n) in want.changes.sorted(by: { $0.key < $1.key }) {
            guard let kind = ListRecord.Kind(rawValue: k) else { continue }
            func line(_ f: (String) -> Int) -> String { n.clubs.keys.sorted().map { "\($0) \(f($0))" }.joined(separator: ", ") }
            same("Changed by location: \(k)", line { n.clubs[$0] ?? 0 }, line { d.count(MemberFilter(marks: [.changed(kind)], club: $0)) })
        }
        // Who came back is worked out here from the addresses the stand-in was given and the story file.
        let back = Set(taken).intersection(want.backEmails)
        same("Contacted, checked on the newer list", "\(taken.count)", "\(d.results.contacted)")
        same("Came back", "\(back.count)", "\(d.results.back)")
        let shown = Set(d.board.rows(MemberFilter(marks: [.back(from: want.first, to: want.second)])).map { d.board.member($0).email })
        note("The number opens exactly those people", ok: shown == back, "\(shown.count) of \(back.count)")
        let sams = d.board.rows(MemberFilter(text: "Sam Carter")).map { d.board.contacts($0).count { $0.how == .sent } }
        note("Both Sams contacted, one back", ok: sams == [1, 1] && back.contains(sam1.email) && !back.contains(sam2.email) && shown.contains(sam1.email) && !shown.contains(sam2.email))
        await tap("tab back", w, "Results", { d.page == .back }, detail: { DailySays.answer(d.results) }, shot: "pilot, results")
        // The file an owner would send on, cell by cell against the story and against what the stand-in for Mail was given.
        AppModel.exportStandIn = { name in mine.appendingPathComponent(name) }
        await tap("export results", w, "Export the results", { d.note != nil })
        AppModel.exportStandIn = nil
        let saved = (try? FileManager.default.contentsOfDirectory(at: mine, includingPropertiesForKeys: nil))?.first { $0.lastPathComponent.contains("results") }
        let cells = (saved.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
        if let folder = argument("--pictures"), let saved { try? FileManager.default.copyItem(at: saved, to: URL(fileURLWithPath: folder).appendingPathComponent("Northside results.csv")) }
        var clubOf: [String: String] = [:]
        for l in ((try? String(contentsOf: files[0], encoding: .utf8)) ?? "").split(whereSeparator: \.isNewline).dropFirst() { let c = l.split(separator: ",", omittingEmptySubsequences: false).map(String.init); clubOf[c[2]] = c[4] }
        // Two people read this inbox, at two locations: the one it was written to.
        if let left = shared.first { clubOf["lane.family@example.com"] = left.club == "Alder" ? "Birch" : "Alder" }
        let heads = cells.first { $0.first == "Location" } ?? []
        func percent(_ a: Int, _ b: Int) -> String { b > 0 ? "\(Int((Double(a) / Double(b) * 100).rounded()))%" : "" }
        for (club, c) in want.secondList.clubs.sorted(by: { $0.key < $1.key }) + [("All locations", want.secondList.all)] {
            let row = cells.first { $0.first == club } ?? [], sent = taken.filter { club == "All locations" || clubOf[$0] == club }, came = sent.filter(want.backEmails.contains)
            func cell(_ h: String) -> String { heads.firstIndex(of: h).flatMap { row.indices.contains($0) ? row[$0] : nil } ?? "–" }
            let names = ["All members", "Frozen", "No visit date", "Members counted", "Visiting", "Inactive", "Away over a year", "Share inactive", "Contacted", "Came back"]
            let should = ["\(c.members)", "\(c.frozen)", "\(c.noVisitDate)", "\(c.counted)", "\(c.visiting)", "\(c.inactive)", "\(c.overAYear)", percent(c.inactive, c.counted), "\(sent.count)", "\(came.count)"]
            same("Results file, \(club)", zip(names, should).map { "\($0) \($1)" }.joined(separator: ", "), names.map { "\($0) \(cell($0))" }.joined(separator: ", "))
        }
        note("It doesn’t claim outreach worked yet", ok: d.results.early && !DailySays.answer(d.results).contains("helped"), DailySays.answer(d.results))

        // The same list, and the older one, again.
        let before = (d.results.contacted, d.results.back, d.book.lists.count)
        for (f, n) in [(files[1], "The same list again"), (files[0], "The older list")] {
            model.openFromFinder([f])
            let said = await until(20, { model.problem }) != nil
            note("\(n) is refused", ok: said && before == (d.results.contacted, d.results.back, d.book.lists.count), model.problem?.title ?? "taken without a word")
            model.problem = nil; await pause(0.5)
        }
        model = await open(on: want.second, w, model, wait: "desk:tab home")
        if let last = model.gymDesk { d = last }
        note("Opened again: the same results, note and follow-up", ok: before == (d.results.contacted, d.results.back, d.book.lists.count) && stand(gail) == .followUpDue && stand(noel) == .doNotContact
             && d.board.rows(MemberFilter(text: "Sam Carter")).map { d.board.notes($0).count }.sorted() == [0, 1], "\(d.results.back) of \(d.results.contacted) back")
        Mailer.standIn = nil
        note("Mail was never opened", ok: NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail").isEmpty || CommandLine.arguments.contains("--mail-was-open"))
    }

    // MARK: A very large gym

    /// The longest the window stood still while something was done, in seconds.
    private static func stall(_ work: () async -> Void) async -> Double {
        var worst = 0.0, on = true
        let watch = Task { @MainActor in
            var last = ContinuousClock.now
            while on { try? await Task.sleep(for: .milliseconds(8)); let now = ContinuousClock.now; let gap = now - last; last = now; worst = max(worst, Double(gap.components.attoseconds) / 1e18 + Double(gap.components.seconds)) }
        }
        await work()
        await pause(0.4)
        on = false
        await watch.value
        return (worst * 100).rounded() / 100
    }

    static func largeCase(_ first: AppModel, _ w: NSWindow) async {
        var model = first
        let states = ["OR", "WA", "ID", "NV", "AZ"], clubs = (0..<30).map { "Club \($0 + 1)" }, today = DayNumber.of(model.day) ?? 0
        let given = ["Ava", "Ben", "Cam", "Dee", "Eli", "Fay", "Gus", "Hal", "Ivy", "Jon"], family = ["Park", "Lund", "Rowe", "Falk", "Pace", "Shah", "Dunn", "Kerr", "Vance", "Yates"]
        let members = (0..<45_000).map { i in
            let gone = i % 9 == 8, quiet = i % 5 == 0
            return ImportedMember(id: i + 1, name: "\(given[i % 10]) \(family[i / 10 % 10]) \(i)", email: "person\(i)@example.com", phone: "", club: clubs[i % 30], status: gone ? .ended : .active,
                                  joined: DayNumber.text(today - 400 - i % 900), lastVisit: DayNumber.text(today - (gone ? 90 + i % 200 : quiet ? 35 + i % 250 : i % 20)), ended: gone ? DayNumber.text(today - 60 - i % 200) : nil, number: "\(100_000 + i)")
        }
        let t0 = Date()
        guard var d = await bring(model, members, w, { s in for (i, c) in clubs.enumerated() { s.states[c] = states[i % 5] } }) else { return }
        note("45,000 members at 30 locations brought in and approved", ok: d.pool.clubs.count == 30 && d.dayPlan.people.count == 20, "\(Int(Date().timeIntervalSince(t0))) s from file to Home; \(d.pool.members) members, \(d.pool.quietCount) inactive", picture: await picture("large, home", w))
        func quick(_ step: String, _ most: Double = 0.5, shot: String? = nil, _ work: () async -> Void) async {
            let s = await stall(work)
            var pic: String?
            if let shot { pic = await picture(shot, w) }
            note(step, ok: s <= most, "the window stood still for \(s) s at most", picture: pic)
        }
        for (p, n) in [(GymDesk.Page.members, "Members"), (.playbooks, "Playbooks"), (.places, "Locations"), (.back, "Results"), (.write, "Today’s outreach"), (.home, "Home"), (.members, "Members again")] {
            await quick("Open \(n)", shot: p == .home ? nil : "large, \(p.rawValue)") { _ = await click("desk:tab \(p.rawValue)", w) }
        }
        await quick("All members, by name") { _ = await click("desk:members 0", w) }
        await quick("Search as it is typed", shot: "large, search") { _ = await click("desk:search", w); _ = await type("person123", w) }
        note("Search found them", ok: d.rows.count == members.count { $0.email.contains("person123") }, "\(d.rows.count)")
        d.filter = .members
        if let m = d.rowsStanding(.today).first.map({ d.board.member($0) }) {
            await quick("Open one member") { d.open(member: m.id) }
            await quick("Save a note", 0.8) { d.note("Test", on: m) }
            await quick("Hold them", 0.8) { d.hold(m, until: DayNumber.text(today + 10), why: "Away") }
        }
        await quick("Change location", 0.5) { d.show(at: "Club 7") }
        d.show(at: "")
        await quick("Skip someone", 0.8) { d.write(); await pause(0.3); _ = await click("desk:skip", w) }
        // More than two dozen locations are drawn by state, and each state opens.
        await tap("tab places", w, "Locations", { d.page == .places }, shot: "large, by state")
        let group = frames.keys.filter { $0.hasPrefix("group:") }.sorted()
        note("30 locations are drawn as their 5 states", ok: group.count == 5, group.joined(separator: ", "))
        if let g = group.first {
            _ = await click(g, w); await pause(0.8)
            let six = frames.keys.filter { $0.hasPrefix("pick:") }.sorted()
            note("A state opens into its locations", ok: six.count == 6, "\(six.count) locations", picture: await picture("large, one state", w))
            if let one = six.first {
                _ = await click(one, w); await pause(0.4)
                let marked = frames.keys.filter { $0.hasPrefix("desk:marked ") }
                note("And one of them marks its row", ok: marked.count == 1 && marked.first.map { LocationFinder.listKey(String($0.dropFirst(12))) } == String(one.dropFirst(5)), marked.joined())
            }
        }
        let t1 = Date()
        model = await reopen(w)
        if let again = model.gymDesk { d = again }
        note("Opened again", ok: model.gymDesk != nil && d.dayPlan.people.count == 19, "\((Date().timeIntervalSince(t1) * 10).rounded() / 10) s to Home")
    }
}
