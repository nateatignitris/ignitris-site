import SwiftUI
import AppKit
import UniformTypeIdentifiers
import IgnitrisCore
import IgnitrisStore

// A gym's come-back lists: switching win-backs on, making a list from the newest member list, saving it for the
// front desk, and setting one aside. Who came back is counted when a newer member list is imported (see
// confirmReimport). Everything here is stored whole beside the ledger entry that names it, in one step.

extension AppModel {
    /// Today, as a plain date.
    var today: String { DateText.iso(now, calendar: WallClock.localCalendar) }

    /// The gym's win-back program, once it is on.
    var winbackProgram: Program? { program(.winback) }
    /// The program the gym's answers describe, to show before it is switched on.
    var winbackPlan: Program? { plan(.winback) }
    /// The list the Win-backs page shows.
    var shownRound: WinbackRound? { shownRound(.winback) }
    /// What is left of this month's limit on come-back offers. Nil: the gym set none.
    var winbackBudgetLeft: Double? { budgetLeft(.winback) }
    func turnOnWinbacks() { turnOn(.winback) }
    func makeWinbackList() { makeList(.winback) }
    func dropWinbackList() { dropList(.winback) }
    func handOverWinbacks() { handOver(.winback) }

    /// A job's program, once it is on.
    func program(_ job: ListJob) -> Program? { isSample ? nil : workspace?.programs[job.programID] }
    /// The program the gym's answers describe, to show before it is switched on.
    func plan(_ job: ListJob) -> Program? { program(job) ?? workspace?.snapshot.setup?.program(job.programID) }
    func pool(_ job: ListJob) -> WinbackPool? { pools[job] }

    /// The list a job's page shows: the one picked, else the one not yet handed over, else the newest.
    func shownRound(_ job: ListJob) -> WinbackRound? {
        let book = book(job)
        if let n = shownLists[job], let r = book.rounds.first(where: { $0.round == n }) { return r }
        return book.waiting ?? book.rounds.last
    }

    /// The sentence each location's state requires beside an offer chosen for one person (see StateRules).
    var offerNotices: [String: String] { workspace?.snapshot.setup?.offerNotices ?? [:] }

    /// The sentences a list's file carries. New York's rule spares a price below a member's own, so a drifting
    /// list, which goes to members, carries none.
    func notices(for r: WinbackRound) -> [String: String] { r.kind == .drifting ? [:] : offerNotices }

    /// What is left of this month's limit on a job's offers. Nil: the gym set none.
    func budgetLeft(_ job: ListJob) -> Double? {
        guard let limit = workspace?.meta.budgets?[job.programID], limit > 0 else { return nil }
        return max(0, limit - Winback.spentThisMonth(book(job), today: today))
    }

    private func jobName(_ job: ListJob) -> String { job == .winback ? "win-backs" : "drifting members" }

    func turnOn(_ job: ListJob) {
        guard let store, let rec = record, !isSample, program(job) == nil, plan(job) != nil else { return }
        do {
            let recs = try store.append([.programTurnedOn(program: job.programID)], actor: actor, at: now, workspace: rec)
            try adopt(records: recs)
            orb(.gotIt, at: .topBar)
            say("\(jobName(job).upperFirst) \(job == .winback ? "are" : "is") on.")
        } catch {
            problem = Problem(title: "Couldn’t switch on \(jobName(job))", message: "Nothing was changed. \(error)")
        }
    }

    /// How many on a job's next list the shuffle will keep on the gym's usual offer.
    func heldBack(_ job: ListJob) -> Int {
        guard let pool = pool(job), let prog = program(job), let rec = record else { return 0 }
        return Winback.heldBack(pool, share: prog.controlShare, seed: rec.id)
    }

    /// Makes a job's next list from the newest member list and stores it. From here on who is on it, who stays
    /// on today's offer and each person's offer are fixed.
    func makeList(_ job: ListJob) {
        let book = book(job)
        guard let store, let rec = record, let ws = workspace, let prog = program(job), let read = members, let sha = membersSHA,
              book.waiting == nil else { return }
        let list = Winback.make(from: read, sha256: sha, program: prog, approvalOver: ws.meta.approvalOver, dues: ws.meta.dues,
                                budgetLeft: budgetLeft(job), seed: rec.id, now: now, book: book,
                                offLimits: job == .winback ? ws.snapshot.setup?.noWinbackOffers ?? [:] : [:], job: job)
        guard !list.entries.isEmpty else { say(job == .winback ? "Nobody new can be asked back today." : "Nobody new has stopped coming in."); return }
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let data = try enc.encode(list)
            let (_, recs) = try store.addRead(data, source: job.listSource,
                                              events: [.listMade(program: job.programID, round: list.round, people: list.entries.count,
                                                                 control: list.controls, sha256: Store.sha256(data))],
                                              actor: actor, at: now, workspace: rec)
            try adopt(records: recs, made: list)
            shownLists[job] = nil
            orb(.gotIt, at: .topBar)
            say("Made list \(list.round): \(job == .winback ? Format.plural(list.entries.count, "former member", "former members") : Format.plural(list.entries.count, "member", "members")).")
        } catch {
            problem = Problem(title: "Couldn’t make the list", message: "Nothing was changed. \(error)")
        }
    }

    /// Sets a job's list aside before it is handed over. Nobody on it was written to, so they can go on the next one.
    func dropList(_ job: ListJob) {
        guard let store, let rec = record, let r = book(job).waiting else { return }
        do {
            let recs = try store.append([.listDropped(program: job.programID, round: r.round)], actor: actor, at: now, workspace: rec)
            try adopt(records: recs, dropped: (job, r.round))
            shownLists[job] = nil
            say("List \(r.round) is set aside. Nobody on it was written to.")
        } catch {
            problem = Problem(title: "Couldn’t set the list aside", message: "Nothing was changed. \(error)")
        }
    }

    /// What each person on a list not yet handed over would be given right now, and the decisions made on the
    /// offers that need a yes. An offer nobody decided goes out as the best one under the limit.
    func finalOffers(_ r: WinbackRound) -> (given: [String: Int], decided: [String: Bool]) {
        var given: [String: Int] = [:], decided: [String: Bool] = [:]
        guard let ws = workspace else { return (given, decided) }
        for e in r.entries {
            guard !e.control, let p = ws.people[e.id] else { given[e.id] = e.given; continue }
            if r.needsYes(e), let d = ws.state.approvals[e.id] { decided[e.id] = d.approved }
            given[e.id] = ws.approval(of: p) == "pending" ? ws.fallbackRung(p) : ws.given(p)
        }
        return (given, decided)
    }

    /// Asks where to save the list's file, saves it, and records the hand-over.
    func handOver(_ job: ListJob) {
        guard let r = book(job).waiting else { return }
        let offers = finalOffers(r)
        guard let url = Self.askWhereToSave(Winback.fileName(r, day: today)) else { return }
        do {
            try Data(Winback.handover(r, given: offers.given, notices: notices(for: r)).utf8).write(to: url, options: .atomic)
        } catch {
            problem = Problem(title: "Couldn’t save the file", message: "The list was not handed over. \(error.localizedDescription)")
            return
        }
        if recordHandOver(r, file: url.lastPathComponent) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    /// Records that a list went to the front desk, with what each person was given. Results are counted from here.
    @discardableResult
    func recordHandOver(_ r: WinbackRound, file: String) -> Bool {
        guard let store, let rec = record, book(r.kind).sent[r.round] == nil else { return false }
        let offers = finalOffers(r)
        let sent = WinbackSent(round: r.round, sentAt: DateText.isoTime(now, calendar: WallClock.localCalendar), file: file,
                               given: offers.given, decided: offers.decided)
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let data = try enc.encode(sent)
            let (_, recs) = try store.addRead(data, source: r.kind.sentSource,
                                              events: [.listHandedOver(program: r.kind.programID, round: r.round, people: r.entries.count,
                                                                       file: file, sha256: Store.sha256(data))],
                                              actor: actor, at: now, workspace: rec)
            try adopt(records: recs, sent: (r.kind, sent))
            orb(.proud, at: .topBar)
            say("Saved list \(r.round) for your front desk.")
            return true
        } catch {
            problem = Problem(title: "The file was saved, but the hand-over wasn’t recorded", message: "Try saving the list again. \(error)")
            return false
        }
    }

    /// Saves the file of a list already handed over once more, exactly as it went out. Nothing is recorded.
    func saveWinbackFileAgain(_ r: WinbackRound) {
        guard let sent = book(r.kind).sent[r.round], let url = Self.askWhereToSave(sent.file) else { return }
        do {
            try Data(Winback.handover(r, given: sent.given, notices: notices(for: r)).utf8).write(to: url, options: .atomic)
            say("Saved \(url.lastPathComponent).")
        } catch {
            problem = Problem(title: "Couldn’t save the file", message: error.localizedDescription)
        }
    }

    private static func askWhereToSave(_ name: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}
