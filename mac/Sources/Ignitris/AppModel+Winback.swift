import SwiftUI
import AppKit
import UniformTypeIdentifiers
import IgnitrisCore
import IgnitrisStore

// Win-back lists: enabling the program, generating a list from the newest member list, exporting it for the front
// desk, and discarding one. Returns are scored on reimport (see confirmReimport). Every write stores its payload
// and the ledger entry referencing it in one transaction.

extension AppModel {
    /// Today as an ISO date in the gym's local calendar.
    var today: String { DateText.iso(now, calendar: WallClock.localCalendar) }

    /// The win-back program once enabled.
    var winbackProgram: Program? { program(.winback) }
    /// Program described by the setup answers, shown before it's enabled.
    var winbackPlan: Program? { plan(.winback) }
    var shownRound: WinbackRound? { shownRound(.winback) }
    /// Remaining monthly win-back offer budget; nil if the gym set no cap.
    var winbackBudgetLeft: Double? { budgetLeft(.winback) }
    func turnOnWinbacks() { turnOn(.winback) }
    func makeWinbackList() { makeList(.winback) }
    func dropWinbackList() { dropList(.winback) }
    func handOverWinbacks() { handOver(.winback) }

    func program(_ job: ListJob) -> Program? { isSample ? nil : workspace?.programs[job.programID] }
    /// Program described by the setup answers, shown before it's enabled.
    func plan(_ job: ListJob) -> Program? { program(job) ?? workspace?.snapshot.setup?.program(job.programID) }
    func pool(_ job: ListJob) -> WinbackPool? { pools[job] }

    /// Selected list, else the one not yet handed over, else the newest.
    func shownRound(_ job: ListJob) -> WinbackRound? {
        let book = book(job)
        if let n = shownLists[job], let r = book.rounds.first(where: { $0.round == n }) { return r }
        return book.waiting ?? book.rounds.last
    }

    /// Per-location disclosure text required beside an individually chosen offer (see StateRules).
    var offerNotices: [String: String] { workspace?.snapshot.setup?.offerNotices ?? [:] }

    /// Disclosure text for a list's export. New York exempts prices below a member's current rate, so drifting lists
    /// (sent to current members) carry none.
    func notices(for r: WinbackRound) -> [String: String] { r.kind == .drifting ? [:] : offerNotices }

    /// Remaining monthly offer budget for a job; nil if the gym set no cap.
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

    /// Size of the randomized holdout on the job's next list.
    func heldBack(_ job: ListJob) -> Int {
        guard let pool = pool(job), let prog = program(job), let rec = record else { return 0 }
        return Winback.heldBack(pool, share: prog.controlShare, seed: rec.id)
    }

    /// Generates and stores the job's next list. Membership, holdout assignment and offers are fixed from this point.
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

    /// Discards a list before hand-over. Nobody on it was contacted, so they remain eligible for the next one.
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

    /// Effective offer per person on a list not yet handed over, plus approval decisions. Undecided offers fall back to
    /// the best one under the limit.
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

    /// Prompts for a save location, writes the export, and records the hand-over.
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

    /// Records the hand-over with each person's offer. Scoring starts from this point.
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

    /// Rewrites an already handed-over list's export byte-for-byte. Records nothing.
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
