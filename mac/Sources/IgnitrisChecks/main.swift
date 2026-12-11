import Foundation
import IgnitrisCore
import IgnitrisStore

// Ignitris checks. Run with `swift run IgnitrisChecks` from mac/.
//  1. Every number the Mac app computes matches the web demo's own code (Tests/reference.json,
//     made by Tools/make_reference.mjs from demo/dashboard.js), to 1e-9.
//  2. Wording of numbers and dates.
//  3. Workspace rules: approvals, declines, overrides, stages.
//  4. Storage: the ledger chains, refuses edits, detects tampering, survives reopening; backups work.
//  5. Setup: member files are read correctly, answers are checked, and a gym's workspace is stored whole.
//  6. Win-backs from a gym's own member lists: who goes on a list, the comparison group, the offers, the count and the proof.

var failures = 0, passes = 0
@MainActor func check(_ ok: Bool, _ what: @autoclosure () -> String, file: String = #fileID, line: Int = #line) {
    if ok { passes += 1 } else { failures += 1; print("FAIL \(what())  (\(file):\(line))") }
}
@MainActor func close(_ a: Double?, _ b: Double?, _ what: String, tol: Double = 1e-9) {
    switch (a, b) {
    case (nil, nil): passes += 1
    case let (x?, y?):
        let ok = abs(x - y) <= tol * max(1, abs(y))
        check(ok, "\(what): got \(x), expected \(y)")
    default: check(false, "\(what): got \(String(describing: a)), expected \(String(describing: b))")
    }
}

let here = URL(fileURLWithPath: #filePath)
let macDir = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let repo = macDir.deletingLastPathComponent()
let samplePath = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) } ?? repo.appendingPathComponent("demo/sample_data.json")

let sampleData: Data
let snapshot: Snapshot
do {
    sampleData = try Data(contentsOf: samplePath)
    snapshot = try Snapshot.decode(sampleData)
} catch {
    print("FAIL can't read the sample workspace at \(samplePath.path): \(error)")
    exit(1)
}

// MARK: 1. Numbers match the web demo

check(snapshot.programs.count == 3 && snapshot.people.count == 260 && snapshot.actions.count == 139 && snapshot.sources.count == 5,
      "sample counts: \(snapshot.programs.count) programs, \(snapshot.people.count) people, \(snapshot.actions.count) actions, \(snapshot.sources.count) sources")

struct Ref: Decodable {
    struct G: Decodable { let n, S, C, mean, `var`, rate, given: Double }
    struct E: Decodable { let nt, nc, diff, se, lo, hi, z, p: Double; let t, c: G }
    struct RG: Decodable { let d, se: Double; let withinNoise: Bool }
    struct Sim: Decodable {
        let gain: Double; let need: Double?; let spend, succ, x, lam: Double; let binding: Bool
        let mix: [Double]; let appr, baseSucc, totalGain, totalSpend: Double
        let days, sends, apprPerDay, apprPerSend: Double?
    }
    struct LC: Decodable { let date: String?; let days: Int?; let sends: Int? }
    struct Pt: Decodable { let d: String; let diff, lo, hi, nt, nc: Double }
    struct Var: Decodable { let settings: PolicySettings; let gain: Double; let need: Double?; let spend, succ, lam: Double; let binding: Bool; let mix: [Double]; let appr: Double }
    struct P: Decodable {
        let estimate: E?; let rate_gap: RG?; let fee: Double; let settings: PolicySettings
        let simulate: Sim; let likely_clear: LC?; let series: [Pt]; let variants: [Var]
    }
    let as_of: String
    let programs: [String: P]
}

let refURL = macDir.appendingPathComponent("Tests/reference.json")
guard let refData = try? Data(contentsOf: refURL), let ref = try? JSONDecoder().decode(Ref.self, from: refData) else {
    print("FAIL can't read \(refURL.path). Run: node mac/Tools/make_reference.mjs")
    exit(1)
}
check(ref.as_of == snapshot.meta.asOf, "reference.json is for \(ref.as_of) but the sample is \(snapshot.meta.asOf). Run: node mac/Tools/make_reference.mjs")

let base = WallClock(dayShift: 0)
var ws = Workspace(snapshot: snapshot, clock: base)
let iso: (Date) -> String = { d in
    let c = base.calendar.dateComponents([.year, .month, .day], from: d)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
}

for prog in snapshot.programs {
    guard let r = ref.programs[prog.id] else { check(false, "no reference for \(prog.id)"); continue }
    let id = prog.id
    let e = ws.estimate(prog)
    check((e == nil) == (r.estimate == nil), "\(id): estimate presence")
    if let e, let re = r.estimate {
        close(e.nt, re.nt, "\(id) nt"); close(e.nc, re.nc, "\(id) nc")
        close(e.diff, re.diff, "\(id) diff"); close(e.se, re.se, "\(id) se")
        close(e.lo, re.lo, "\(id) lo"); close(e.hi, re.hi, "\(id) hi")
        close(e.z, re.z, "\(id) z"); close(e.p, re.p, "\(id) p")
        for (g, rg, name) in [(e.ignitris, re.t, "ignitris"), (e.control, re.c, "control")] {
            close(g.n, rg.n, "\(id) \(name) n"); close(g.successes, rg.S, "\(id) \(name) S"); close(g.spent, rg.C, "\(id) \(name) C")
            close(g.mean, rg.mean, "\(id) \(name) mean"); close(g.variance, rg.var, "\(id) \(name) var")
            close(g.rate, rg.rate, "\(id) \(name) rate"); close(g.givenPerSuccess, rg.given, "\(id) \(name) given")
        }
        close(e.fee(share: snapshot.meta.feeShare), r.fee, "\(id) fee")
        if let rg = r.rate_gap {
            close(e.rateGap.diff, rg.d, "\(id) rate gap"); close(e.rateGap.se, rg.se, "\(id) rate gap se")
            check(e.rateGap.withinNoise == rg.withinNoise, "\(id) rate gap within noise")
        }
    }

    let s = ws.settings(prog)
    check(s == r.settings, "\(id) default settings \(s) vs \(r.settings)")
    let sim = ws.simulate(prog), rs = r.simulate
    close(sim.gain, rs.gain, "\(id) sim gain"); close(sim.need.isFinite ? sim.need : nil, rs.need, "\(id) sim need")
    close(sim.spendPerPerson, rs.spend, "\(id) sim spend"); close(sim.successRate, rs.succ, "\(id) sim succ")
    close(sim.netPerPerson, rs.x, "\(id) sim x"); close(sim.lambda, rs.lam, "\(id) sim lambda")
    check(sim.budgetBinding == rs.binding, "\(id) sim binding")
    check(sim.mix.count == rs.mix.count, "\(id) sim mix size")
    for (a, b) in zip(sim.mix, rs.mix) { close(a, b, "\(id) sim mix") }
    close(sim.approvalShare, rs.appr, "\(id) sim approvals"); close(sim.baseSuccessRate, rs.baseSucc, "\(id) sim base")
    close(sim.totalGain, rs.totalGain, "\(id) sim total gain"); close(sim.totalSpend, rs.totalSpend, "\(id) sim total spend")
    close(sim.days(volume: prog.volume), rs.days, "\(id) sim days"); close(sim.sends(volume: prog.volume), rs.sends, "\(id) sim sends")
    close(sim.approvalsPerDay, rs.apprPerDay, "\(id) approvals per day"); close(sim.approvalsPerSend, rs.apprPerSend, "\(id) approvals per send")

    switch (ws.likelyClear(prog), r.likely_clear) {
    case (nil, nil): passes += 1
    case let (.date(d, days)?, lc?): check(iso(d) == lc.date && days == lc.days, "\(id) likely clear \(iso(d)) \(days) vs \(String(describing: lc.date)) \(String(describing: lc.days))")
    case let (.sends(n)?, lc?): check(n == lc.sends, "\(id) likely clear sends \(n) vs \(String(describing: lc.sends))")
    default: check(false, "\(id) likely clear mismatch")
    }

    let series = ws.series(prog)
    check(series.count == r.series.count, "\(id) series length \(series.count) vs \(r.series.count)")
    for (a, b) in zip(series, r.series) {
        check(iso(a.date) == b.d, "\(id) series date \(iso(a.date)) vs \(b.d)")
        close(a.estimate.diff, b.diff, "\(id) series diff \(b.d)"); close(a.estimate.lo, b.lo, "\(id) series lo \(b.d)")
        close(a.estimate.hi, b.hi, "\(id) series hi \(b.d)"); close(a.estimate.nt, b.nt, "\(id) series nt \(b.d)")
    }

    for v in r.variants {
        let x = Policy.simulate(prog, v.settings)
        close(x.gain, v.gain, "\(id) variant gain"); close(x.need.isFinite ? x.need : nil, v.need, "\(id) variant need")
        close(x.spendPerPerson, v.spend, "\(id) variant spend"); close(x.successRate, v.succ, "\(id) variant succ")
        close(x.lambda, v.lam, "\(id) variant lambda"); check(x.budgetBinding == v.binding, "\(id) variant binding")
        for (a, b) in zip(x.mix, v.mix) { close(a, b, "\(id) variant mix") }
        close(x.approvalShare, v.appr, "\(id) variant approvals")
    }
}

// The headline the product makes, in words.
if let intro = ws.programs["intro"], let e = ws.estimate(intro) {
    check(Format.usdSigned(e.diff, 2) == "+$9.22", "intro gain per lead reads \(Format.usdSigned(e.diff, 2))")
    check("\(Format.usdSigned(e.lo, 2)) to \(Format.usdSigned(e.hi, 2))" == "+$1.82 to +$16.62", "intro range")
    check(Format.usd(e.total) == "$194,342", "intro total \(Format.usd(e.total))")
    check(Format.usd(e.fee(share: snapshot.meta.feeShare)) == "$7,668", "intro fee")
    check(ws.clearSince(intro).map(iso) == "2026-10-28", "intro clear since")
}

// MARK: 2. Wording

check(Format.usdSigned(-11.2649, 2) == "\u{2212}$11.26", "negative dollars")
check(Format.usdSigned(-0.004, 2) == "$0.00", "no sign on zero")
check(Format.usd(-5) == "\u{2212}$5", "negative usd")
check(Format.usd(-0.4) == "$0", "rounds to zero")
check(Format.pts(-0.004) == "\u{2212}0.4 pts", "points \(Format.pts(-0.004))")
check(Format.pts(0.0004) == "0.0 pts", "zero points carry no sign: \(Format.pts(0.0004))")
check(Format.pct(0.3412) == "34.1%", "percent")
check(Format.price(19.5) == "$19.50" && Format.price(49) == "$49", "prices")
check(Format.plural(1, "offer", "offers") == "1 offer" && Format.plural(1207, "person", "people") == "1,207 people", "plurals")

let cal = WallClock.localCalendar
func local(_ s: String) -> Date { WallClock(dayShift: 0, calendar: cal).parse(s)! }
check(WallClock.shift(asOf: "2026-12-01T09:12:00", now: local("2026-12-02T10:00:00")) == 1, "day shift after the snapshot time")
check(WallClock.shift(asOf: "2026-12-01T09:12:00", now: local("2026-12-02T08:00:00")) == 0, "day shift before the snapshot time")
check(WallClock.shift(asOf: "2026-12-01T09:12:00", now: local("2027-03-15T23:59:00")) == 104, "day shift across months")

// MARK: 3. Workspace rules

let pendingBefore = ws.pendingApprovals
check(pendingBefore == 17, "17 offers need approval, got \(pendingBefore)")
let waiting = ws.actionRows.filter { $0.status == .approval }
if waiting.count >= 2 {
    let a = waiting[0].person, b = waiting[1].person
    var seq = 0
    func rec(_ e: Event) -> Recorded { seq += 1; return Recorded(seq: seq, at: ws.asOf, actor: "Check", event: e) }
    ws.apply(rec(.approvalDecided(person: a.id, approved: true)))
    ws.apply(rec(.approvalDecided(person: b.id, approved: false)))
    check(ws.pendingApprovals == pendingBefore - 2, "approving and declining clears two")
    check(ws.approval(of: a) == "approved" && ws.given(a) == a.given, "approved keeps the chosen offer")
    check(ws.approval(of: b) == "declined" && ws.given(b) == ws.fallbackRung(b), "declined falls back")
    // Taking a decision back puts the offer back on the list, and the ledger keeps both entries.
    let logBefore = ws.state.log.count
    ws.apply(rec(.approvalReopened(person: b.id)))
    check(ws.pendingApprovals == pendingBefore - 1, "taking a decline back puts it back on the list")
    check(ws.approval(of: b) != "declined", "a taken-back decline is no longer declined")
    check(ws.state.log.count == logBefore + 1, "taking back is written to the log")
    ws.apply(rec(.approvalDecided(person: b.id, approved: false)))
    check(ws.pendingApprovals == pendingBefore - 2, "deciding again after taking back counts once")
    if let prog = ws.programs[b.program] {
        check((prog.rungs[safe: ws.given(b)]?.cost ?? .infinity) <= snapshot.meta.approvalOver, "the fallback is within the approval limit")
    }
    check(ws.status(a).label == "Goes out at \(Format.sendTime)", "approved person's status reads \(ws.status(a).label)")
    ws.apply(rec(.offerChanged(person: b.id, given: 0, reason: "Asked for no offer")))
    check(ws.given(b) == 0, "an override wins")
    if let intro = ws.programs["intro"] {
        ws.apply(rec(.stageChanged(program: "intro", to: .always)))
        check(ws.stage(intro) == .always && ws.settings(intro).control == 10, "always on keeps 10% on today's rule")
    }
    check(ws.state.log.count == 6, "every change is in the log (four, plus a take-back and a fresh decision): \(ws.state.log.count)")
    var fresh = Workspace(snapshot: snapshot, clock: base)
    fresh.replay(ws.history)
    check(fresh.pendingApprovals == ws.pendingApprovals && fresh.state.log == ws.state.log, "replaying the ledger rebuilds the same state")
    let allChanges = ws.snapshot.programs.flatMap { ws.changes($0) }
    check(Set(allChanges.map(\.id)).count == allChanges.count, "change history ids are unique across programs (the report lists them together)")
}
let control = snapshot.people.first { !$0.isIgnitris }
check(control.map { !ws.canChange($0) } ?? false, "control-group offers can't be changed")

// MARK: 4. Storage

storageChecks: do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ignitris-checks-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    do {
        let url = dir.appendingPathComponent("Ignitris.sqlite")
        var store: Store? = try Store(url: url)
        let w = try store!.createWorkspace(name: "Larkhill Fitness", vertical: "fitness", kind: "sample", snapshot: sampleData, dayShift: 1)
        check(try store!.snapshot(for: w).people.count == 260 && w.isSample, "snapshot round trip")
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        try store!.append([.approvalDecided(person: "p1", approved: true), .stageChanged(program: "intro", to: .always)], actor: "Jordan Pike", at: t0, workspace: w)
        try store!.append([.settingsSaved(program: "saves", settings: PolicySettings(value: 250, maxRung: 2, approval: 100, budget: 12000, control: 20))], actor: "Jordan Pike", at: t0.addingTimeInterval(60), workspace: w)
        let recs = try store!.records(for: w)
        check(recs.count == 3 && recs.map(\.seq) == [1, 2, 3], "three ledger entries in order")
        if case .settingsSaved(_, let s) = recs[2].event { check(s.value == 250, "settings round trip") } else { check(false, "event round trip") }
        check(try store!.verify(w).isIntact, "the ledger verifies")

        var refusedUpdate = false, refusedDelete = false, refusedSnapshot = false
        do { try store!.unsafeExecuteForChecks("UPDATE ledger SET actor = 'Someone else' WHERE seq = 1") } catch { refusedUpdate = true }
        do { try store!.unsafeExecuteForChecks("DELETE FROM ledger WHERE seq = 2") } catch { refusedDelete = true }
        do { try store!.unsafeExecuteForChecks("UPDATE workspaces SET snapshot = X'00'") } catch { refusedSnapshot = true }
        check(refusedUpdate && refusedDelete && refusedSnapshot, "the database refuses to rewrite history")

        // Someone with the file and a SQLite tool can remove the triggers. The chain still catches it.
        try store!.unsafeExecuteForChecks("DROP TRIGGER ledger_no_update")
        try store!.unsafeExecuteForChecks("UPDATE ledger SET payload = replace(payload, 'true', 'false') WHERE seq = 1")
        let broken = try store!.verify(w)
        check(!broken.isIntact && broken.brokenAt == 1, "a changed entry is detected (broken at \(String(describing: broken.brokenAt)))")

        // A second, clean workspace on the same file; reopening keeps everything.
        let w2 = try store!.createWorkspace(name: "Larkhill Fitness", vertical: "fitness", kind: "sample", snapshot: sampleData, dayShift: 0)
        try store!.append([.approvalDecided(person: "p2", approved: false)], actor: "You", at: t0, workspace: w2)
        store = nil
        let reopened = try Store(url: url)
        check(try reopened.activeWorkspace()?.id == w2.id, "the newest workspace is active after reopening")
        check(try reopened.verify(w2).isIntact && reopened.records(for: w2).count == 1, "the second ledger is intact")
        check(try reopened.workspaces().count == 2, "both workspaces kept")
        let jsonl = String(decoding: try reopened.exportLedger(w2), as: UTF8.self)
        check(jsonl.split(separator: "\n").count == 2 && jsonl.contains("ignitris-ledger-v1"), "ledger export")
        let b = try reopened.backup(to: dir.appendingPathComponent("Backups"))
        let copy = try Store(url: b)
        check(try copy.records(for: w2).count == 1, "a backup opens and holds the ledger")
    } catch {
        check(false, "storage: \(error)")
    }
}

// MARK: 5. Setup

// Reading files: quotes, commas and line breaks inside quotes, doubled quotes, BOM, CRLF, other delimiters.
let tricky = "\u{FEFF}Name,Note\r\n\"Pike, Jordan\",\"Said \"\"hi\"\"\nthen left\"\r\n\r\nAna Ruiz,ok\r\n"
let parsed = CSV.parse(tricky)
check(parsed.count == 3, "CSV rows: \(parsed.count)")
check(parsed[safe: 1] == ["Pike, Jordan", "Said \"hi\"\nthen left"], "quoted fields: \(String(describing: parsed[safe: 1]))")
check(parsed[safe: 0]?.first == "Name", "byte-order mark removed")
check(CSV.parse("a;b;c\n1;2;3").first?.count == 3, "semicolon files")
check(CSV.parse("a\tb\n1\t2").last == ["1", "2"], "tab files")
check(CSV.text(from: Data([0x4E, 0xE9])) == "N\u{E9}", "Windows text (é) is read")

// Dates as gym systems write them.
check(DateText.day("12/3/2026") == "2026-12-03", "month first")
check(DateText.day("25/12/2026", dayFirst: true) == "2026-12-25", "day first")
check(DateText.day("2026-12-03 14:05:00") == "2026-12-03", "ISO with a time")
check(DateText.day("12/3/26 9:15 AM") == "2026-12-03", "two-digit year with a time")
check(DateText.day("Dec 3, 2026") == "2026-12-03" && DateText.day("3 December 2026") == "2026-12-03", "month names")
check(DateText.day("2/30/2026") == nil && DateText.day("13/13/2026") == nil && DateText.day("soon") == nil, "impossible dates are refused")
check(DateText.day("2/29/2028") == "2028-02-29" && DateText.day("2/29/2027") == nil, "leap years")

// A Mindbody-style export with a report title above the headings.
let export = """
Client List,,,,,,,,
Client ID,First Name,Last Name,Email,Mobile Phone,Home Location,Membership Name,Membership Start Date,Last Visit Date,Status
1001,Ana,Ruiz,ana@example.com,555-0101,Riverside,Unlimited,1/15/2025,11/30/2026,Active
1002,Ben,Cole,,555-0102,Riverside,Unlimited,3/2/2025,10/1/2026,Active
1003,Cara,Diaz,cara@example.com,,Eastgate,Off-peak,6/9/2024,8/20/2026,Terminated
1004,,,nobody@example.com,,Eastgate,,,,Active
1005,Dev,Shah,dev@example.com,,Downtown,Unlimited,2026-02-01,not a date,Suspended
"""
do {
    let t = try MemberTable(fileName: "clients.csv", data: Data(export.utf8))
    check(t.headerLine == 2 && t.rows.count == 5, "found the heading under the title: line \(t.headerLine), \(t.rows.count) rows")
    let m = t.guessMapping()
    check(m[.firstName] == 1 && m[.lastName] == 2 && m[.email] == 3 && m[.phone] == 4, "names and contacts matched: \(m)")
    check(m[.club] == 5 && m[.plan] == 6 && m[.joined] == 7 && m[.lastVisit] == 8 && m[.status] == 9, "location, plan, dates and status matched: \(m)")
    check(m[.fullName] == nil, "no full-name column is invented")
    let asOf = local("2026-12-03T09:00:00")
    let r = t.read(mapping: m, system: "Mindbody", now: asOf, calendar: cal)
    check(r.members.count == 4 && r.skippedNoName == 1, "four members, one row without a name: \(r.members.count), \(r.skippedNoName)")
    check(r.members.first?.name == "Ana Ruiz" && r.members.first?.id == 3, "first and last name joined, row number kept")
    check(r.unreadableDates == 1, "one unreadable date counted: \(r.unreadableDates)")
    check(r.count(.active) == 2 && r.count(.ended) == 1 && r.count(.frozen) == 1, "statuses: \(r.members.map(\.status))")
    check(r.quietCount(asOf: asOf, calendar: cal) == 1, "one active member quiet for 14+ days (Ben): \(r.quietCount(asOf: asOf, calendar: cal))")
    check(r.unknownClubs(["Riverside", "eastgate"]).map(\.club) == ["Downtown"], "locations not in the setup are found, ignoring case")
    check(r.columns["email"] == "Email" && r.columns["status"] == "Status", "the read records which column each field came from")
    let noStatus = try MemberTable(fileName: "m.csv", data: Data("Name,Club\nAna Ruiz,Riverside\n".utf8))
    check(noStatus.read(mapping: noStatus.guessMapping(), system: "", now: asOf, calendar: cal).members.first?.status == .active,
          "a list with no status or end dates is a list of current members")
} catch {
    check(false, "reading the export: \(error)")
}
// Mindbody's Members report: a leaving date in one of two columns, and dates about freezes and reasons beside them.
let membersReport = """
Membership Name,Client Name,Status,Joined On,Location,Phone,Next Autopay Date,Declined On,Expired On,Suspension Start Date,Suspension End Date,Last Visit,Terminated On,Reason for Termination
Unlimited,Ana Ruiz,Active,1/15/2025,Riverside,555-0101,12/15/2026,,,,,11/30/2026,,
Unlimited,Ben Cole,Terminated,3/2/2025,Riverside,555-0102,,,,,,9/1/2026,9/20/2026,Moved away
Off-peak,Cara Diaz,Expired,6/9/2024,Eastgate,555-0103,,,8/31/2026,,,8/20/2026,,
Unlimited,Dev Shah,Suspended,2/1/2026,Eastgate,555-0104,,,,11/1/2026,1/31/2027,10/28/2026,,
Unlimited,Eve Park,Terminated,5/5/2025,Riverside,555-0105,,,12/31/2026,,,10/2/2026,10/15/2026,Price
"""
do {
    let t = try MemberTable(fileName: "Members.csv", data: Data(membersReport.utf8))
    let m = t.guessMapping()
    check(m[.joined] == 3 && m[.ended] == 8 && m[.lastVisit] == 11 && m[.plan] == 0 && m[.fullName] == 1,
          "Mindbody's Members report: Joined On, Expired On and Last Visit matched, not the suspension dates: \(m)")
    let r = t.read(mapping: m, system: "Mindbody", now: local("2026-12-03T09:00:00"), calendar: cal)
    let by = Dictionary(uniqueKeysWithValues: r.members.map { ($0.name, $0) })
    check(by["Ben Cole"]?.ended == "2026-09-20" && by["Cara Diaz"]?.ended == "2026-08-31",
          "a leaving date is read from Terminated On where Expired On is empty: \(r.members.map { $0.ended ?? "-" })")
    check(by["Eve Park"]?.ended == "2026-10-15", "of two leaving dates, the one that has already happened: \(by["Eve Park"]?.ended ?? "-")")
    check(by["Dev Shah"]?.joined == "2026-02-01" && by["Dev Shah"]?.ended == nil && by["Dev Shah"]?.status == .frozen,
          "a freeze's dates are not taken for joining or leaving")
    check(r.columns["ended"] == "Expired On" && r.columns[MemberRead.endedAlso] == "Terminated On",
          "the leaving column keeps its own heading for the next import, and the other is named apart: \(r.columns)")
    let later = t.read(mapping: m, system: "Mindbody", now: local("2027-02-05T09:00:00"), calendar: cal)
    check(later.members.first { $0.name == "Eve Park" }?.ended == "2026-10-15",
          "a leaving day stays the same however much later the file is read, so nobody is asked twice for it")
    let pool = Winback.pool(r, today: "2026-12-03")
    check(pool.former == 3 && pool.noDate == 0, "every former member in the report has a leaving date: \(pool.former) former, \(pool.noDate) without")
    // A row for each membership: someone who switched plans is still a member, and nobody is listed twice.
    let switched = r.members + [
        ImportedMember(id: 90, name: "Ben Cole", phone: "555-0102", club: "Riverside", status: .active, lastVisit: "2026-12-01"),
        ImportedMember(id: 91, name: "Cara Diaz", phone: "555-0103", club: "Eastgate", status: .ended, ended: "2026-03-01"),
        ImportedMember(id: 92, name: "Ana Ruiz", phone: "555-0101", club: "Riverside", status: .active, lastVisit: "2026-10-01"),
    ]
    let sr = MemberRead(file: "m.csv", readAt: r.readAt, system: "Mindbody", columns: [:], rows: switched.count, skippedNoName: 0, unreadableDates: 0, members: switched)
    let sp = Winback.pool(sr, today: "2026-12-03")
    check(sp.former == 3 && sp.stillMember == 1 && !sp.candidates.contains { $0.member.name == "Ben Cole" }
          && sp.candidates.filter { $0.member.name == "Cara Diaz" }.map(\.left) == ["2026-08-31"],
          "a member on another plan isn't asked back, and someone who left twice is asked once, for the latest: \(sp.candidates.map { ($0.member.name, $0.left) })")
    check(sp.leftOut().contains { $0.why == "still a member on another membership" }, "and the reason is given")
    let dp = Drifting.pool(sr, today: "2026-12-03")
    check(dp.candidates.filter { $0.member.name == "Ana Ruiz" }.count <= 1 && dp.former == 3,
          "a member with two memberships is one drifting member: \(dp.former)")
} catch {
    check(false, "reading the Members report: \(error)")
}
// With no status in the file, a second leaving column doesn't fill in: an expiry date may be a term that renewed.
do {
    let t = try MemberTable(fileName: "m.csv", data: Data("Name,Email,Cancel Date,Expiration Date,Last Visit\nAna Ruiz,ana@x.com,,6/30/2026,11/30/2026\n".utf8))
    let r = t.read(mapping: t.guessMapping(), system: "", now: local("2026-12-03T09:00:00"), calendar: cal)
    check(r.members.first.map { $0.status != .ended && $0.ended == nil } == true, "a member with only a past expiry date isn't taken to have left: \(String(describing: r.members.first))")
} catch {
    check(false, "reading a file with no status: \(error)")
}
// A row for each membership: one person on several rows is read as one member.
let perMembership = """
Client ID,Client Name,Phone,Location,Membership Name,Status,Joined On,Last Visit,Terminated On
7,Ana Ruiz,555-0101,Riverside,Off-peak,Terminated,1/15/2024,3/1/2026,3/10/2026
7,Ana Ruiz,555-0101,Old Mill,Unlimited,Active,4/2/2026,11/30/2026,
8,Ben Cole,555-0102,Riverside,Unlimited,Terminated,2/1/2025,6/1/2026,6/15/2026
,Ben Cole,555-0102,Riverside,Class pack,Terminated,2/1/2025,8/1/2026,8/20/2026
,Cara Cole,555-0102,Riverside,Unlimited,Active,5/5/2025,11/29/2026,
"""
do {
    let t = try MemberTable(fileName: "Members.csv", data: Data(perMembership.utf8))
    let r = t.read(mapping: t.guessMapping(), system: "Mindbody", now: local("2026-12-03T09:00:00"), calendar: cal)
    let by = Dictionary(uniqueKeysWithValues: r.members.map { ($0.name, $0) })
    check(r.members.count == 3 && r.rows == 5, "five rows, three people: \(r.members.map(\.name))")
    check(by["Ana Ruiz"].map { $0.status == .active && $0.club == "Old Mill" && $0.plan == "Unlimited" && $0.joined == "2024-01-15" && $0.lastVisit == "2026-11-30" && $0.ended == nil } == true,
          "someone who switched plans is a member, where their current membership is, since they first joined: \(String(describing: by["Ana Ruiz"]))")
    check(by["Ben Cole"].map { $0.status == .ended && $0.ended == "2026-08-20" && $0.number == "8" } == true,
          "someone who left two memberships left on the later day, matched by name and phone: \(String(describing: by["Ben Cole"]))")
    check(by["Cara Cole"]?.status == .active, "someone else on the same phone is someone else")
    let household = MemberTable.onePerPerson([ImportedMember(id: 1, name: "Ana Ruiz", status: .ended, ended: "2026-09-01", number: "A100"),
                                             ImportedMember(id: 2, name: "Luis Ruiz", status: .active, number: "A100")])
    check(household.count == 2, "a household on one account number is still two people")
    check(r.merged == 2 && r.skippedNoName == 0, "two rows were further memberships: \(r.merged)")
    // The import says so, and an import entry from before merging is stored exactly as it was.
    let encI = JSONEncoder(); encI.outputFormatting = [.sortedKeys]
    let oldEntry = String(decoding: try encI.encode(Event.membersImported(file: "m.csv", members: 3, rows: 4, sha256: "x")), as: UTF8.self)
    let newEntry = Event.membersImported(file: "Members.csv", members: 3, rows: 5, sha256: "x", merged: r.merged)
    check(!oldEntry.contains("merged") && (try? JSONDecoder().decode(Event.self, from: Data(encI.encode(newEntry)))) == newEntry,
          "an import entry without merged rows is stored as before: \(oldEntry)")
    var logWS = Workspace(snapshot: GymSetup.blank(owner: "Jordan Pike").snapshot(now: local("2026-12-03T09:00:00"), calendar: cal), clock: WallClock(dayShift: 0, calendar: cal))
    logWS.apply(Recorded(seq: 1, at: local("2026-12-03T09:00:00"), actor: "Jordan Pike", event: newEntry))
    logWS.apply(Recorded(seq: 2, at: local("2026-12-03T09:00:00"), actor: "Jordan Pike", event: .membersImported(file: "old.csv", members: 3, rows: 4, sha256: "x")))
    check(logWS.state.log.map(\.what) == ["Imported 3 members from Members.csv. 2 rows were other memberships of someone already counted.",
                                          "Imported 3 members from old.csv. 1 row was skipped for having no name."],
          "the log says which rows were merged and which were skipped: \(logWS.state.log.map(\.what))")
} catch {
    check(false, "reading a file with a row for each membership: \(error)")
}
// An Excel workbook, as Mindbody's reports export: compressed, with shared and rich text, a title above the
// headings, gaps between rows and cells, and days stored as numbers under date styles. The first sheet is the one
// the workbook lists first, wherever its file is.
let workbook = Data(base64Encoded:
    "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") ?? Data()
do {
    check(Spreadsheet.kind(workbook) == .xlsx, "an Excel workbook is recognised")
    let t = try MemberTable(fileName: "Members.xlsx", data: workbook)
    check(t.headerLine == 2 && t.headers.first == "Membership Name" && t.rows.count == 2, "the headings under the title, and two members: line \(t.headerLine), \(t.rows.count)")
    let m = t.guessMapping()
    let r = t.read(mapping: m, system: "Mindbody", now: local("2026-12-03T09:00:00"), calendar: cal)
    let ana = r.members.first, ben = r.members.last
    check(ana?.name == "Ruiz, Ana" && ana?.joined == "2025-01-15" && ana?.lastVisit == "2026-11-30" && ana?.phone == "5550101" && ana?.status == .active,
          "rich text without its reading aid, and days stored as numbers: \(String(describing: ana))")
    check(ben?.name == "Cole & Sons, Ben" && ben?.joined == "2025-03-02" && ben?.lastVisit == "2026-09-01" && ben?.ended == "2026-09-20" && ben?.status == .ended,
          "text typed in a cell, a date with a time, and a day written out: \(String(describing: ben))")
    check(t.rows.first?.count == t.headers.count && t.rows.first?.last == "1234.5", "a number in a money style stays a number")
} catch {
    check(false, "reading the workbook: \(error)")
}
check(Spreadsheet.isDateFormat(id: 164, code: "mm\\-dd\\-yy") && !Spreadsheet.isDateFormat(id: 165, code: "\"$\"#,##0.00") && !Spreadsheet.isDateFormat(id: 0, code: nil),
      "date styles are told from money and plain numbers")
check(Spreadsheet.day(serial: 45672, base1904: false) == "2025-01-15" && Spreadsheet.day(serial: 44210, base1904: true) == "2025-01-15", "both of Excel's calendars")
do {
    _ = try MemberTable(fileName: "Members.numbers", data: Data(base64Encoded: "UEsDBBQAAAAAAKoii11pIt42AgAAAAIAAAASAAAASW5kZXgvRG9jdW1lbnQuaXdhAAFQSwECFAMUAAAAAACqIotdaSLeNgIAAAACAAAAEgAAAAAAAAAAAAAAgAEAAAAASW5kZXgvRG9jdW1lbnQuaXdhUEsFBgAAAAABAAEAQAAAADIAAAAAAA==") ?? Data())
    check(false, "a Numbers file is refused")
} catch {
    check(error.localizedDescription.contains("Export To > CSV or Excel"), "a Numbers file is refused with how to export it: \(error.localizedDescription)")
}
// Odd and damaged workbooks: a cell reference too long to be a column and a styled cell at the far right on every
// row are read without crashing or widening the rows; a sheet cut short, or bigger than it says, is refused.
let oddBook = Data(base64Encoded:
        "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") ?? Data()
let cutBook = Data(base64Encoded:
        "UEsDBBQAAAAIAGkki121rDtCgAcAANRRAAAYAAAAeGwvd29ya3NoZWV0cy9zaGVldDEueG1snZzLjhpXFEV/pcUHGOrWO6KxnEQZRpE8yRR1sBulgRYQO58f2oo5ZensvaTyyP3Yu7w8OYuqW2f9/t" +
        "/Dy8OX3fmyPx0fF9W71eL9Zv31dP778rzbXR9uPz1eHhfP1+vrT8vl5el5d9he3p1ed8fbTz6dzoft9fbl+fPy8nrebf/6Fjq8LMtq1S0P2/1xsVl/+96v2+t2sz6fvj6cb1e5fffp7S8fqsXD9XGx" +
        "P77sj7uP1/Pt+/vLZn3d/L497NbL62a9fPt6+fT/7/+sfv/jdXv95/JjYnm72v2S5X7JIir+uP0fnI4PJbusynx4uu6/ZP/QP3/75Za5vKEuv1/4xz+q8tP2bDDqO0btMeoMQ2UcRu0xVKXHaO4Yjc" +
        "doMgyVcRiNx1CVHqO9Y7Qeo80wVMZhtB5DVXqM7o7ReYwuw1AZh9F5DFXpMfo7Ru8x+gxDZRxG7zFUpccY7hiDxxgyDJVxGIPHUJUeY7xjjB5jzDBUxmGMHkNVeoxqFbNq5UGqVTqxVMqhvIUciywF" +
        "mMngVZP0O0yVwqiUhakARpUCTIz0CmZ6lQ51mbIwMNZlKcDEYK9gslfpaJcpCwPDXZYCTIz3CuZ7lQ54mbIwMOJlKcDEkK9gylfpmJcpCwODXpYCTIz6CmZ9lQ57mbIwMO5lKcDEwK9g4lfpyJcpCw" +
        "NDX5YCTIz9CuZ+lQ5+mbIwMPplKcDE8K9g+lfp+JcpCwMCIEs9TAkDKGAAJTUAmbKfHsEAZCnAhAEUMICSGoBMWRgwAFkKMJMP9fSpPv9YP+tzPX2wn2cAJQyggAGU1ABkysKAAchSgAkDKGAAJTUA" +
        "mbIwYACyFGDCAAoYQEkNQKYsDBiALAWYMIACBlBSA5ApCwMGIEsBJgyggAGU1ABkysKAAchSgAkDKGAAJTUAmbIwYACyFGDCAAoYQEkNQKYsDBiALIWbrmEANRhAnRqATNkbr2AAshRgwgBqMIA6NQ" +
        "CZsjBgALIUYMIAajCAOjUAmbIwYACyFGAmN/fp7n5+e3/W/X26wT/PAOowgBoMoE4NQKYsDBiALAWYMIAaDKBODUCmLAwYgCwFmDCAGgygTg1ApiwMGIAsBZgwgBoMoE4NQKYsDBiALAWYMIAaDKBO" +
        "DUCmLAwYgCwFmDCAGgygTg1ApiwMGIAsheeVYQANGECTGoBM2WeWYACyFGDCABowgCY1AJmyMGAAshRgwgAaMIAmNQCZsjBgALIUYMIAGjCAJjUAmbIwYACyFGAmD/npKX/+mH/Wc3560D/PAJowgA" +
        "YMoEkNQKYsDBiALAWYMIAGDKBJDUCmLAwYgCwFmDCABgygSQ1ApiwMGIAsBZgwgAYMoEkNQKYsDBiALAWYMIAGDKBJDUCmLAwYgCyFoz5hAC0YQJsagEzZ4z5gALIUYMIAWjCANjUAmbIwYACyFGDC" +
        "AFowgDY1AJmyMGAAshRgwgBaMIA2NQCZsjBgALIUYMIAWjCANjUAmbIwYACyFGAmh/3otF9+3G/WeT868DfPANowgBYMoE0NQKYsDBiALAWYMIAWDKBNDUCmLAwYgCwFmDCAFgygTQ1ApiwMGIAsBZ" +
        "gwgBYMoE0NQKYsDBiALIVTsmEAHRhAlxqATNmTsmAAshRgwgA6MIAuNQCZsjBgALIUYMIAOjCALjUAmbIwYACyFGDCADowgC41AJmyMGAAshRgwgA6MIAuNQCZsjBgALIUYMIAOjCALjUAmbIwYACy" +
        "FGAmh/7p1H9+7H/WuX86+D/PALowgA4MoEsNQKYsDBiALAWYMIAODKBLDUCmLAwYgCwFmDCADgygSw1ApiwMGIAshRdMwgB6MIA+NQCZsi+ZgAHIUoAJA+jBAPrUAGTKwoAByFKACQPowQD61ABkys" +
        "KAAchSgAkD6MEA+tQAZMrCgAHIUoAJA+jBAPrUAGTKwoAByFKACQPowQD61ABkysKAAchSgAkD6MEA+tQAZMrCgAHIUoCZvPxHb//lr//Nev+PXgCcZwB9GEAPBtCnBiBTFgYMQJYCTBhADwbQpwYg" +
        "UxYGDECWwruZYQADGMCQGoBM2fczwQBkKcCEAQxgAENqADJlYcAAZCnAhAEMYABDagAyZWHAAGQpwIQBDGAAQ2oAMmVhwABkKcCEAQxgAENqADJlYcAAZCnAhAEMYABDagAyZWHAAGQpwIQBDGAAQ2" +
        "oAMmVhwABkKcCEAQxgAENqADJlYcAAZCnATJYA0BaAfA3ArD0AtAhgngEMYQADGMCQGoBMWRgwAFkKaw3CAEYwgDE1AJmyqw3AAGQpwIQBjGAAY2oAMmVhwABkKcCEAYxgAGNqADJlYcAAZCnAhAGM" +
        "YABjagAyZWHAAGQpwIQBjGAAY2oAMmVhwABkKcCEAYxgAGNqADJlYcAAZCnAhAGMYABjagAyZWHAAGQpwIQBjGAAY2oAMmVhwABkKcCEAYxgAGNqADJlYcAAZCnATJYB0TagfB3QrH1AtBBo7kag6U" +
        "og3AkklgLN2wqEa4Fm7gVaTRYDrWgz0CpfDSRzHomWA8laQioTJNoPtMoXBMmcR6IVQbKWkCZLglbGCv4DUEsBAhQDFAAAAAgAaSSLXbWsO0KABwAA1FEAABgAAAAAAAAAAAAAAIABAAAAAHhsL3dv" +
        "cmtzaGVldHMvc2hlZXQxLnhtbFBLBQYAAAAAAQABAEYAAAC2BwAAAAA=") ?? Data()
let lieBook = Data(base64Encoded:
        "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") ?? Data()
do {
    let rows = try Spreadsheet.xlsxRows(oddBook)
    check(rows.count == 201 && rows.allSatisfy { $0.count == 2 } && rows[1] == ["Person 2", "Active"], "odd cells don't widen the rows: \(rows.first ?? [])")
} catch {
    check(false, "reading the odd workbook: \(error)")
}
for (bad, why) in [(cutBook, "a sheet cut short"), (lieBook, "a sheet bigger than it says")] {
    do {
        let rows = try Spreadsheet.xlsxRows(bad)
        check(false, "\(why) is refused, not read in part: \(rows.count) rows")
    } catch {
        check(error.localizedDescription.contains("damaged"), "\(why) is refused as damaged: \(error.localizedDescription)")
    }
}
// Status words as other systems write them.
for (word, want) in [("Pending Cancellation", MemberStatus.active), ("Cancellation Scheduled", .active), ("Canceling", .active),
                     ("DROP PENDING", .active), ("Deactivated", .ended), ("Done", .ended), ("Completed", .ended), ("Finished", .ended),
                     ("Alumni", .ended), ("Ex-Member", .ended), ("DROPPED", .ended), ("Canceled/Expired", .ended), ("Inactive Member", .ended),
                     ("Payment Failure", .active), ("Past Due", .active), ("Overdue", .active), ("Unpaid", .active), ("Declined", .active),
                     ("OK", .active), ("FROZEN", .frozen), ("Pending Hold", .frozen), ("On-Ramp", .active), ("Active Member", .active),
                     ("Prospect", .unknown), ("Lead", .unknown), ("Non-member", .unknown), ("Pending_customer_activation", .active),
                     ("Pending", .active), ("NOT STARTED", .active), ("Upcoming", .active), ("New", .active), ("Cancel Pending", .active),
                     ("Cancellation Pending", .active), ("Termination Pending", .active), ("Cancel Requested", .active), ("Expires Soon", .active),
                     ("EX_MEMBER", .ended), ("Ex Member", .ended), ("Past Member", .ended), ("Former Member", .ended), ("Lost", .ended),
                     ("No membership", .unknown), ("Trial Completed", .unknown), ("Intro Completed", .unknown), ("Trialing", .unknown),
                     ("Guest", .unknown), ("Activated", .active), ("Holding", .frozen), ("Unknown", .unknown)] {
    check(MemberTable.status(word) == want, "the status \"\(word)\" is read as \(want): \(MemberTable.status(word))")
}
check(MemberTable.status("Household") != .frozen, "\"hold\" inside \"Household\" is no freeze")

// Member files from other systems, laid out as their help centres describe them.
func readFile(_ text: String, today: String = "2026-12-03T09:00:00") throws -> MemberRead {
    let t = try MemberTable(fileName: "export.csv", data: Data(text.utf8))
    return t.read(mapping: t.guessMapping(), system: "", now: local(today), calendar: cal)
}
do {
    // Zen Planner's People report: a status, but no leaving date. A former member left when they last came in.
    let r = try readFile("""
    First Name,Last Name,Email,Phone,Status,Signup Date,Last Att. Date
    Ana,Ruiz,ana@example.com,4155550101,Member,1/5/2025,11/30/2026
    Ben,Cole,ben@example.com,4155550102,Alumni,2/1/2024,8/14/2026
    Cy,Hart,cy@example.com,4155550103,Prospect,,
    """)
    let by = Dictionary(uniqueKeysWithValues: r.members.map { ($0.name, $0) })
    check(r.columns["lastVisit"] == "Last Att. Date" && r.columns["joined"] == "Signup Date", "Zen Planner's columns are found: \(r.columns)")
    check(by["Ben Cole"]?.status == .ended && by["Ben Cole"]?.ended == "2026-08-14" && r.columns[MemberRead.endedFromVisit] == "Last Att. Date",
          "with no leaving column, a former member left on their last visit: \(String(describing: by["Ben Cole"]))")
    check(by["Ana Ruiz"]?.status == .active && by["Ana Ruiz"]?.ended == nil && by["Cy Hart"]?.status == .unknown,
          "a member stays a member, and a prospect is nobody's former member")
    let pool = Winback.pool(r, today: "2026-12-03")
    check(pool.candidates.map(\.member.name) == ["Ben Cole"] && pool.noDate == 0, "the former member can be asked back: \(pool.candidates.map(\.member.name)), \(pool.noDate) without a date")
} catch { check(false, "reading a Zen Planner file: \(error)") }
do {
    // Mariana Tek's Membership Details: one row a membership, and the day of the last change of status.
    let r = try readFile("""
    Membership Status,Membership Type,Customer Name,Customer Email,Customer Phone Number,Purchase Location,Last Status Change,Cancel Initiated On,Purchase Date,Customer ID
    Active,Unlimited,Ana Ruiz,ana@example.com,4155550101,Hayes Valley,2026-01-05,,2025-01-05,101
    Cancelled,Unlimited,Ben Cole,ben@example.com,4155550102,Hayes Valley,2026-09-30,2026-09-01,2024-02-01,102
    Done,10 Class Pack Monthly,Dee Moss,dee@example.com,4155550104,Marina,2026-07-31,,2026-01-31,104
    """)
    let by = Dictionary(uniqueKeysWithValues: r.members.map { ($0.name, $0) })
    check(r.columns["ended"] == "Last Status Change" && r.columns["club"] == "Purchase Location" && r.columns["memberID"] == "Customer ID",
          "Mariana Tek's columns are found: \(r.columns)")
    check(by["Ana Ruiz"].map { $0.status == .active && $0.ended == nil } == true, "a status change is no leaving for a current member: \(String(describing: by["Ana Ruiz"]))")
    check(by["Ben Cole"]?.ended == "2026-09-30" && by["Dee Moss"].map { $0.status == .ended && $0.ended == "2026-07-31" } == true,
          "for those who left, the last status change is the day they left")
} catch { check(false, "reading a Mariana Tek file: \(error)") }
do {
    // Rock Gym Pro's customer data, with its database names for headings.
    let r = try readFile("""
    CUSTOMER_ID,FIRSTNAME,LASTNAME,EMAIL,CELL_PHONE,CURRENT_STATUS,LAST_VISIT_DATE
    5001,Ana,Ruiz,ana@example.com,4155550101,OK,11/29/2026
    5002,Ben,Cole,ben@example.com,4155550102,FROZEN,10/02/2026
    5003,Cy,Hart,cy@example.com,4155550103,Terminated,07/19/2026
    """)
    check(r.columns["status"] == "CURRENT_STATUS" && r.columns["lastVisit"] == "LAST_VISIT_DATE" && r.columns["memberID"] == "CUSTOMER_ID"
          && r.columns["phone"] == "CELL_PHONE", "Rock Gym Pro's columns are found: \(r.columns)")
    check(r.members.map(\.status) == [.active, .frozen, .ended] && r.members[2].ended == "2026-07-19", "Rock Gym Pro's statuses are read: \(r.members.map(\.status))")
} catch { check(false, "reading a Rock Gym Pro file: \(error)") }
do {
    // Glofox's Lost members: everyone in it has left, on the day it concluded.
    let r = try readFile("""
    Full Name,Email,Phone,Membership,Plan Name,Commenced Date,Concluded Date,Status at conclusion
    Ana Ruiz,ana@example.com,4155550101,Unlimited,Monthly,03/01/2025,09/30/2026,Cancelled
    Ben Cole,ben@example.com,4155550102,Unlimited,Annual,01/15/2025,01/15/2026,Expired
    """)
    check(r.columns["ended"] == "Concluded Date" && r.columns["joined"] == "Commenced Date" && r.columns["status"] == "Status at conclusion",
          "Glofox's columns are found: \(r.columns)")
    check(r.members.allSatisfy { $0.status == .ended } && r.members.map(\.ended) == ["2026-09-30", "2026-01-15"], "Glofox's lost members have left: \(r.members.map(\.ended))")
} catch { check(false, "reading a Glofox file: \(error)") }
do {
    // Walla's Active Plans, with every status ticked.
    let r = try readFile("""
    Client Id,Client First Name,Client Last Name,Client Email,Client Phone,Package,Status,Created At,Finish At
    w1,Ana,Ruiz,ana@example.com,4155550101,Unlimited Monthly,Active,2026-11-01,
    w2,Ben,Cole,ben@example.com,4155550102,Unlimited Monthly,Canceled,2026-05-01,2026-08-31
    w3,Dee,Moss,dee@example.com,4155550104,10 Pack,Completed,2026-02-01,2026-06-15
    """)
    check(r.columns["firstName"] == "Client First Name" && r.columns["ended"] == "Finish At" && r.columns["memberID"] == "Client Id",
          "Walla's columns are found: \(r.columns)")
    check(r.members.map(\.status) == [.active, .ended, .ended] && r.members.map(\.ended) == [nil, "2026-08-31", "2026-06-15"],
          "Walla's plans are read: \(r.members.map(\.status)) \(r.members.map(\.ended))")
} catch { check(false, "reading a Walla file: \(error)") }

do {
    // ABC's custom member report: names last name first, a key for each person in a family, and a status date that
    // is the day they left only for those who left.
    let r = try readFile("""
    "Member Name (last, first)",Ordinal Identifier,Agreement #,Email,Cell Phone,Club Name,Member Status,Status Date,Membership Type,Member Since Date,Expiration Date,Last Visit Date/Time
    "Ruiz, Ana",900312345,900312345,ana@example.com,4155550101,Riverside,Active,01/05/2025,Platinum,01/05/2025,01/05/2027,11/30/2026 6:15 PM
    "Cole, Ben",900312346,900312346,ben@example.com,4155550102,Riverside,Cancelled,09/30/2026,Basic,02/01/2024,02/01/2026,08/20/2026 7:00 AM
    "Cole, Ava",90031234601,900312346,ava@example.com,4155550102,Riverside,Active,02/01/2024,Basic,02/01/2024,02/01/2026,11/28/2026 7:00 AM
    "Hart, Cy",900312347,900312347,cy@example.com,4155550103,Old Mill,Return for Collection,10/15/2026,Basic,03/01/2025,03/01/2026,06/02/2026 5:00 PM
    "Moss, Dee",900312348,900312348,dee@example.com,4155550104,Old Mill,Freeze,11/01/2026,Basic,03/01/2025,03/01/2027,10/20/2026 5:00 PM
    """)
    let by = Dictionary(uniqueKeysWithValues: r.members.map { ($0.name, $0) })
    check(r.columns["memberID"] == "Ordinal Identifier" && r.columns["club"] == "Club Name" && r.columns["status"] == "Member Status"
          && r.columns["joined"] == "Member Since Date" && r.columns["plan"] == "Membership Type", "ABC's columns are found: \(r.columns)")
    check(r.members.count == 5 && by["Ben Cole"] != nil && by["Ava Cole"] != nil, "names come the right way round, and a family is two people: \(r.members.map(\.name))")
    check(by["Ben Cole"].map { $0.status == .ended && $0.ended == "2026-09-30" && $0.lastVisit == "2026-08-20" } == true,
          "a cancelled member left on their status date, not their old contract's end: \(String(describing: by["Ben Cole"]))")
    check(by["Ana Ruiz"].map { $0.status == .active && $0.ended == nil } == true && by["Dee Moss"].map { $0.status == .frozen && $0.ended == nil } == true,
          "a status date is no leaving for a current or frozen member")
    check(by["Hart, Cy"] == nil && by["Cy Hart"]?.status == .unknown, "someone sent to collections is neither a member nor someone to ask back")
} catch { check(false, "reading an ABC file: \(error)") }
do {
    // ClubReady: the Member List run twice, once for active and once for inactive members, and Lost Sheep for the
    // last check-ins of members still coming in.
    let active = """
    Store ID,Member First Name,Member Last Name,Member ID,Member Since,Membership Expires,Membership Ended,Membership Type,Email,Member Status
    7,Ana,Ruiz,5001,01/05/2025,01/05/2027,,Unlimited,ana@example.com,Active Member
    """
    let inactive = """
    Store ID,Member First Name,Member Last Name,Member ID,Member Since,Membership Expires,Membership Ended,Membership Type,Email,Member Status
    7,Ben,Cole,5002,02/01/2024,09/30/2026,09/30/2026,Unlimited,ben@example.com,Inactive Member
    """
    let visits = """
    Store ID,User ID,Member Name,Membership Type,Member Since,Membership Expiration,Customer Status,Frozen,Last Check In,Email
    7,5001,Ana Ruiz,Unlimited,01/05/2025,01/05/2027,active,No,10/01/2026,ana@example.com
    7,5002,Ben Cole,Unlimited,02/01/2024,09/30/2026,inactive,No,08/20/2026,ben@example.com
    """
    let all = try MemberTable.combining([("Active.csv", Data(active.utf8)), ("Inactive.csv", Data(inactive.utf8)), ("Lost Sheep.csv", Data(visits.utf8))],
                                        now: local("2026-12-03T09:00:00"), calendar: cal).table
    let r = all.read(mapping: all.guessMapping(), system: "ClubReady", now: local("2026-12-03T09:00:00"), calendar: cal)
    let by = Dictionary(uniqueKeysWithValues: r.members.map { ($0.name, $0) })
    check(by["Ana Ruiz"].map { $0.status == .active && $0.lastVisit == "2026-10-01" } == true
          && by["Ben Cole"].map { $0.status == .ended && $0.ended == "2026-09-30" && $0.lastVisit == "2026-08-20" } == true,
          "ClubReady's three files make one list: \(r.members.map { "\($0.name) \($0.status) \($0.ended ?? "-") \($0.lastVisit ?? "-")" })")
    // A list of check-ins alone, beside lists that say who is a member, makes nobody a member.
    let checkins = "Checkin Date,ClubReady Member ID,Member First Name,Member Last Name\n11/30/2026,5002,Ben,Cole\n11/02/2026,5002,Ben,Cole\n"
    let withCheckins = try MemberTable.combining([("Inactive.csv", Data(inactive.utf8)), ("Check-ins.csv", Data(checkins.utf8))],
                                                 now: local("2026-12-03T09:00:00"), calendar: cal).table
    let r2 = withCheckins.read(mapping: withCheckins.guessMapping(), system: "ClubReady", now: local("2026-12-03T09:00:00"), calendar: cal)
    check(r2.members.count == 1 && r2.members[0].status == .ended && r2.members[0].lastVisit == "2026-11-30",
          "check-ins add a last visit but make nobody a member: \(r2.members.map { "\($0.name) \($0.status) \($0.lastVisit ?? "-")" })")
} catch { check(false, "reading ClubReady files: \(error)") }

do {
    // Rock Gym Pro keeps each location in its own system: the same report from two of them, chosen together.
    // Customer 5001 at one is someone else at the other.
    let downtown = """
    CUSTOMER_ID,FIRSTNAME,LASTNAME,EMAIL,CELL_PHONE,CURRENT_STATUS,LAST_VISIT_DATE
    5001,Ana,Ruiz,ana@example.com,4155550101,TERMINATED,08/20/2026
    5002,Dev,Shah,dev@example.com,4155550104,OK,10/01/2026
    """
    let uptown = """
    CUSTOMER_ID,FIRSTNAME,LASTNAME,EMAIL,CELL_PHONE,CURRENT_STATUS,LAST_VISIT_DATE
    5001,Ben,Cole,ben@example.com,4155550102,OK,11/30/2026
    5002,Eve,Park,eve@example.com,4155550105,OK,10/02/2026
    """
    let both = try MemberTable.combining([("Downtown.csv", Data(downtown.utf8)), ("Uptown.csv", Data(uptown.utf8))],
                                         now: local("2026-12-03T09:00:00"), calendar: cal).table
    let r = both.read(mapping: both.guessMapping(), system: "Rock Gym Pro", now: local("2026-12-03T09:00:00"), calendar: cal)
    check(r.members.count == 4 && r.members.allSatisfy { $0.number == nil }, "numbers from separate locations are no one's: \(r.members.map { "\($0.name) \($0.number ?? "-")" })")
    check(r.columns[MemberRead.endedFromVisit] == "Last Visit" && r.members.first { $0.name == "Ana Ruiz" }?.ended == "2026-08-20",
          "with no leaving dates in either file, the files read together still say so: \(r.columns)")
    let pool = Winback.pool(r, today: "2026-12-03")
    check(pool.candidates.map(\.member.name) == ["Ana Ruiz"] && pool.stillMember == 0, "Ana is asked back, though Ben holds her number at the other location")
    check(pool.candidates.first?.member.lastVisit == nil, "a last visit that stands for the leaving day says nothing of whether they were still coming in")
    check(Drifting.pool(r, today: "2026-12-03").former == 3, "and nobody's membership is lost to a shared number")

    // Named for the gym's locations, each file gives its people their location.
    let named = try MemberTable.combining([("Contacts - downtown.csv", Data(downtown.utf8)), ("uptown_contacts.csv", Data(uptown.utf8))],
                                          locations: ["Climb Co Downtown", "Climb Co Uptown"],
                                          now: local("2026-12-03T09:00:00"), calendar: cal).table
    let rn = named.read(mapping: named.guessMapping(), system: "Rock Gym Pro", now: local("2026-12-03T09:00:00"), calendar: cal)
    check(rn.members.first { $0.name == "Ana Ruiz" }?.club == "Climb Co Downtown" && rn.members.first { $0.name == "Ben Cole" }?.club == "Climb Co Uptown"
          && rn.byClub.map(\.count) == [2, 1], "each location's file gives its people that location: \(rn.members.map { "\($0.name) \($0.club)" })")
    check(MemberTable.location(named: "Contacts Denver.csv", among: ["Movement Boulder", "Movement Denver RiNo"]) == "Movement Denver RiNo"
          && MemberTable.location(named: "Movement contacts.csv", among: ["Movement Boulder", "Movement Denver RiNo"]) == nil
          && MemberTable.location(named: "contacts.csv", among: ["Movement Boulder", "Movement Denver RiNo"]) == nil
          && MemberTable.location(named: "Boulder and Denver.csv", among: ["Movement Boulder", "Movement Denver RiNo"]) == nil
          && MemberTable.location(named: "Golden.csv", among: ["Golden"]) == "Golden",
          "a file name points to one location only by that location's own words")
    // What reading each file found is kept when the files are read as one.
    let messy = downtown + "\n,,,,,,OK,10/01/2026\n5003,Fay,Lin,fay@example.com,4155550106,OK,31/31/2026\n5003,Fay,Lin,fay@example.com,4155550106,OK,10/03/2026\n"
    let kept = try MemberTable.combining([("Downtown.csv", Data(messy.utf8)), ("Uptown.csv", Data(uptown.utf8))],
                                         now: local("2026-12-03T09:00:00"), calendar: cal).table
    let rk = kept.read(mapping: kept.guessMapping(), system: "Rock Gym Pro", now: local("2026-12-03T09:00:00"), calendar: cal)
    check(rk.rows == 7 && rk.skippedNoName == 1 && rk.unreadableDates == 1 && rk.merged == 1 && rk.members.count == 5,
          "rows, nameless rows, unreadable dates and merged rows count across the files: \(rk.rows) \(rk.skippedNoName) \(rk.unreadableDates) \(rk.merged) \(rk.members.count)")

    // The same report exported twice, a month apart, chosen together.
    let november = "Name,Email,Status\nAna Ruiz,ana@example.com,Active\nBen Cole,ben@example.com,Active\nCy Hart,cy@example.com,Active\n"
    let december = "Name,Email,Status\nAna Ruiz,ana@example.com,Terminated\nBen Cole,ben@example.com,Active\nCy Hart,cy@example.com,Active\n"
    do {
        _ = try MemberTable.combining([("November.csv", Data(november.utf8)), ("December.csv", Data(december.utf8))], now: local("2026-12-03T09:00:00"), calendar: cal)
        check(false, "two copies of one list are not read as one")
    } catch { check(error.localizedDescription.contains("same list exported twice"), "two copies of one list are turned away: \(error.localizedDescription)") }
} catch { check(false, "reading Rock Gym Pro files: \(error)") }
do {
    // Walla's Active Plans: a plan that ended and one bought since, not yet started.
    let r = try readFile("""
    Client Id,Client First Name,Client Last Name,Client Email,Package,Status,Created At,Finish At
    w2,Ben,Cole,ben@example.com,Unlimited Monthly,Canceled,2026-05-01,2026-09-30
    w2,Ben,Cole,ben@example.com,Unlimited Monthly,Pending,2026-11-28,
    w3,Cy,Hart,cy@example.com,Intro Offer,Completed,2026-10-01,2026-10-31
    """)
    check(r.members.first { $0.name == "Ben Cole" }?.status == .active, "someone who has bought again is a member, not someone to ask back")
    check(r.members.first { $0.name == "Cy Hart" }?.status == .unknown, "an intro offer that ran out was never a membership")

    // A list with no status column: no leaving date means still a member.
    let plain = try readFile("Name,Email,Last Visit,Cancel Date\nAna Ruiz,ana@example.com,11/01/2026,\nBen Cole,ben@example.com,08/01/2026,09/15/2026\n")
    check(plain.members.map(\.status) == [.active, .ended], "with no status, a blank leaving date is a member: \(plain.members.map(\.status))")

    // ClubReady's "Date Added" and ABC's "Membership State" come before the columns they stand behind.
    let weak = try readFile("Date Added,Member Since,Name,Membership State,Member Status\n03/02/2019,11/10/2026,Ana Ruiz,Active,Frozen\n")
    check(weak.columns["joined"] == "Member Since" && weak.columns["status"] == "Member Status" && weak.members.first?.joined == "2026-11-10",
          "a weaker heading gives way to a stronger one: \(weak.columns)")

    // A booking still to come isn't a visit; where a visit was isn't where someone belongs.
    let ahead = try readFile("Client,Last Booking,Last Visit Location Type,Home Location\nAna Ruiz,12/20/2026,In person,Riverside\n")
    check(ahead.members.first?.lastVisit == nil && ahead.columns["club"] == "Home Location", "a future booking and a visit's place are left out: \(ahead.columns)")

    // Counts: members are the active and frozen, not every client in the file.
    let mixed = try readFile("Name,Status\nAna,Active\nBen,Frozen\nCy,Cancelled\nDee,Prospect\nEd,\n")
    check(mixed.staying == 2 && mixed.byClub.map(\.count) == [2] && mixed.countWords == "2 members, 1 former member and 2 other people",
          "who counts as a member: \(mixed.countWords)")

    // Read together with a list of check-ins, someone in collections or a prospect stays as their own file says,
    // whatever dates are beside them.
    let abc = """
    Expiration Date,Status Date,Member Name,Email,Member Status
    09/01/2026,10/15/2026,Cy Hart,cy@example.com,Return for Collection
    10/01/2026,,Dee Moss,dee@example.com,Prospect
    """
    let visits = "Member Name,Email,Check In Date\nCy Hart,cy@example.com,06/02/2026\n"
    let both = try MemberTable.combining([("Members.csv", Data(abc.utf8)), ("Check-ins.csv", Data(visits.utf8))], now: local("2026-12-03T09:00:00"), calendar: cal).table
    let r2 = both.read(mapping: both.guessMapping(), system: "ABC", now: local("2026-12-03T09:00:00"), calendar: cal)
    check(r2.members.count == 2 && r2.members.allSatisfy { $0.status == .unknown }, "nobody becomes a former member by being read with another file: \(r2.members.map(\.status))")

    // A leaving day still to come, from a file with no status: counted as left once the day has passed, however long
    // after the files were chosen.
    let later = "Name,Email,Cancel Date\nAna Ruiz,ana@example.com,01/15/2027\n"
    let kept = try MemberTable.combining([("Members.csv", Data(later.utf8)), ("Check-ins.csv", Data("Name,Email,Last Visit\nAna Ruiz,ana@example.com,11/30/2026\n".utf8))],
                                         now: local("2026-12-03T09:00:00"), calendar: cal).table
    let now = kept.read(mapping: kept.guessMapping(), system: "", now: local("2026-12-03T09:00:00"), calendar: cal)
    let after = kept.read(mapping: kept.guessMapping(), system: "", now: local("2027-02-01T09:00:00"), calendar: cal)
    check(now.members.first?.status == .active && after.members.first?.status == .ended, "a leaving still to come counts once it has come")
} catch { check(false, "reading the reviewer's files: \(error)") }

// Two files read as one: Mariana Tek's people, with their last check-ins, and its memberships, with the day each
// changed. Each person stands as the two files together say.
do {
    let people = """
    Customer ID,Email,First Name,Last Name,Full Name,Join Date,Phone Number,Home Location,Last Check-In,Membership Status
    101,ana@example.com,Ana,Ruiz,Ana Ruiz,2025-01-05,4155550101,Hayes Valley,2026-10-01,Active
    102,ben@example.com,Ben,Cole,Ben Cole,2024-02-01,4155550102,Hayes Valley,2026-08-20,
    103,cy@example.com,Cy,Hart,"Hart, Cy",2026-11-20,4155550103,Marina,2026-11-25,
    """
    let plans = """
    Membership Status,Membership Type,Customer Name,Customer Email,Customer Phone Number,Purchase Location,Last Status Change,Purchase Date,Customer ID
    Active,Unlimited,Ana Ruiz,ana@example.com,4155550101,Hayes Valley,2026-01-05,2025-01-05,101
    Cancelled,Unlimited,Ben Cole,ben@example.com,4155550102,Hayes Valley,2026-09-30,2024-02-01,102
    Done,10 Class Pack Monthly,Dee Moss,dee@example.com,4155550104,Marina,2026-07-31,2026-01-31,104
    """
    let both = try MemberTable.combining([("Customers.csv", Data(people.utf8)), ("Memberships.csv", Data(plans.utf8))], now: local("2026-12-03T09:00:00"), calendar: cal)
    let t = both.table
    let r = t.read(mapping: t.guessMapping(), system: "Mariana Tek", now: local("2026-12-03T09:00:00"), calendar: cal)
    let by = Dictionary(uniqueKeysWithValues: r.members.map { ($0.name, $0) })
    check(t.fileName == "Customers.csv + Memberships.csv" && r.members.count == 4 && r.merged == 2,
          "two files make one list, each person once: \(r.members.map(\.name)), \(r.merged) merged")
    check(by["Ana Ruiz"].map { $0.status == .active && $0.lastVisit == "2026-10-01" && $0.joined == "2025-01-05" && $0.plan == "Unlimited" } == true,
          "a member has their membership from one file and last visit from the other: \(String(describing: by["Ana Ruiz"]))")
    check(by["Ben Cole"].map { $0.status == .ended && $0.ended == "2026-09-30" && $0.lastVisit == "2026-08-20" } == true,
          "a blank status beside a cancelled membership is a former member: \(String(describing: by["Ben Cole"]))")
    check(by["Hart, Cy"]?.status == .unknown && by["Dee Moss"]?.status == .ended, "someone with no membership is nobody's member or former member")
    let back = Winback.pool(r, today: "2026-12-03"), drift = Drifting.pool(r, today: "2026-12-03")
    check(Set(back.candidates.map(\.member.name)) == ["Ben Cole", "Dee Moss"], "both former members can be asked back: \(back.candidates.map(\.member.name))")
    check(drift.candidates.map(\.member.name) == ["Ana Ruiz"] && drift.former == 1, "only the member is counted for drifting, not the drop-in: \(drift.candidates.map(\.member.name)), \(drift.former)")
    // The combined list is kept as a file of its own, and reads the same again.
    let again = try MemberTable(fileName: "kept.csv", data: both.data)
    check(again.headers == t.headers && again.rows == t.rows, "the combined list reads the same from what is kept")
    // A file with no names in it is turned away, saying which.
    do {
        _ = try MemberTable.combining([("Customers.csv", Data(people.utf8)), ("Totals.csv", Data("Month,Visits\nNov,400\n".utf8))], now: local("2026-12-03T09:00:00"), calendar: cal)
        check(false, "a file with no names is turned away")
    } catch {
        check(error.localizedDescription.contains("Totals.csv"), "a file with no names is turned away by name: \(error.localizedDescription)")
    }
} catch { check(false, "reading two files as one: \(error)") }

// Any system will do: each one Ignitris knows says which file to export from it, and is found again by the name a
// workspace keeps. A system it doesn't know is called what the gym calls it.
for sys in MemberSystem.allCases where sys != .other {
    check(!sys.who.isEmpty && (sys.exportStep().hasPrefix("In \(sys.name),") || sys == .abc && sys.exportStep().hasPrefix("In ABC,"))
          && (sys.files == 1 || sys.exportStep().contains("together")),
          "\(sys.name) says which file to export: \(sys.exportStep())")
    check(MemberSystem.named(sys.name) == sys, "\(sys.name) is found again by its name")
}
check(MemberSystem.named("Something else") == nil && MemberSystem.named("Gymnasium Pro") == nil && MemberSystem.named(nil) == nil,
      "a system Ignitris doesn't know isn't taken for one it does")
do {
    var g = GymSetup()
    g.system = .other; g.otherSystem = "  Gymnasium Pro "
    check(g.exportStep.hasPrefix("In Gymnasium Pro, export"), "a system Ignitris doesn't know is called what the gym calls it: \(g.exportStep)")
    g.otherSystem = ""
    check(g.exportStep.hasPrefix("In your system, export"), "with no name typed it is 'your system': \(g.exportStep)")
}
// Some systems save a web page with an Excel name.
let page = """
<html><body><table border=1><tr><th>Client Name</th><th>Status</th><th>Last Visit</th></tr>
<tr><td>Ruiz, Ana</td><td><b>Active</b></td><td>11/30/2026</td></tr>
<TR><TD>O&#39;Neil &amp; Co</TD><TD>Terminated<TD>9/1/2026</TR>
</table></body></html>
"""
do {
    check(Spreadsheet.kind(Data(page.utf8)) == .webPage, "a web page saved as .xls is recognised")
    let t = try MemberTable(fileName: "Members.xls", data: Data(page.utf8))
    check(t.headers == ["Client Name", "Status", "Last Visit"] && t.rows == [["Ruiz, Ana", "Active", "11/30/2026"], ["O'Neil & Co", "Terminated", "9/1/2026"]],
          "its table is read as rows, tags and entities taken out, unclosed cells too: \(t.rows)")
} catch {
    check(false, "reading the web page: \(error)")
}
do {
    _ = try MemberTable(fileName: "old.xls", data: Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, 0, 0]))
    check(false, "an older Excel file is refused")
} catch {
    check(error.localizedDescription.contains("older Excel file"), "an older Excel file is refused with what to do: \(error.localizedDescription)")
}
for (bad, why) in [(Data(), "empty"), (Data("just one column\nAna\n".utf8), "one column"), (Data("Name,Email\n".utf8), "headings only")] {
    check((try? MemberTable(fileName: "x.csv", data: bad)) == nil, "a file that is \(why) is refused")
}

// Answers: checked step by step, offers priced from the gym's own dues and fee.
var gym = GymSetup.blank(owner: "Jordan Pike")
check(gym.problems(.gym).count == 5 && gym.firstUnfinished == .gym, "a blank setup has five things to answer on step 1: \(gym.problems(.gym))")
gym.business = "Riverside Strength"; gym.locations = ["Riverside", "Eastgate"]; gym.members = 2400; gym.dues = 40; gym.joiningFee = 50
check(gym.problems(.gym).isEmpty, "step 1 done: \(gym.problems(.gym))")
do {
    var typo = gym
    typo.members = 6_405_949; typo.dues = 390; typo.joiningFee = 49
    check(typo.problems(.gym).count == 1 && typo.problems(.gym)[0].contains("extra digit"), "a member count with extra digits is caught: \(typo.problems(.gym))")
    typo.members = 50_000
    check(typo.problems(.gym).isEmpty, "50,000 members across two locations is allowed")
    typo.dues = 39_000; typo.joiningFee = 49_000
    check(typo.problems(.gym).count == 2, "dues and a fee far above any gym's are caught: \(typo.problems(.gym))")
}
check(gym.offers("intro").map(\.cost) == [0, 50, 90, 130] && gym.offers("saves").map(\.cost) == [0, 20, 40, 60], "offers priced from dues and fee")
check(gym.newMemberValue == 530 && gym.value("saves") == 240, "values: \(gym.newMemberValue), \(gym.value("saves"))")
gym.system = .mindbody; gym.siteID = "12a"
check(gym.problems(.members).count == 1, "a Site ID must be a number")
gym.siteID = " 123 456 "
check(gym.problems(.members).isEmpty && gym.siteNumber == "123456", "spaces typed into a Site ID are ignored")
gym.siteID = "123456"; gym.importFile = "clients.csv"; gym.mapping = ["email": 3]
check(gym.problems(.members).count == 1, "a member file needs a name column")
gym.mapping = ["firstName": 1, "lastName": 2]
check(gym.problems(.members).isEmpty, "step 2 done")
check(gym.problems(.offers) == ["Tick both rules to go on."], "rules must be confirmed: \(gym.problems(.offers))")
gym.textsConsent = true; gym.easyCancel = true
gym.programs[1].off = ["half1", "half2", "half3"]
check(gym.problems(.offers).count == 1, "a program needs an offer to choose")
gym.programs[1].off = ["half3"]; gym.programs[0].budget = 9000
check(gym.problems(.review).isEmpty && gym.firstUnfinished == nil, "ready to start: \(gym.problems(.review))")
check(gym.allowedOffers(gym.programs[1]).map(\.id) == ["none", "half1", "half2"], "turned-off offers are left out")
var noFee = gym; noFee.joiningFee = 0
check(noFee.todayOffer(noFee.programs[0]).id == "none" && noFee.offers("intro").map(\.label) == ["No offer", "First month free", "Two months free"],
      "with no joining fee, fee offers disappear and today's offer falls back")

// The workspace a setup makes.
let gymSnap = gym.snapshot(now: local("2026-12-03T09:30:00"), calendar: cal)
check(gymSnap.meta.workspace == "Riverside Strength" && gymSnap.meta.clubs == ["Riverside", "Eastgate"] && gymSnap.meta.asOf == "2026-12-03T09:30:00", "meta from the answers")
check(gymSnap.programs.map(\.id) == ["intro", "saves"] && gymSnap.programs.allSatisfy { $0.status == "draft" && $0.controlShare == 0.2 }, "programs that are on, as drafts")
check(gymSnap.programs[0].rungs[gymSnap.programs[0].current].label == "Joining fee waived", "today's offer is the comparison")
check(gymSnap.people.isEmpty && gymSnap.setup?.business == "Riverside Strength", "no people yet; the answers are kept")
let gymWS = Workspace(snapshot: gymSnap, clock: WallClock(dayShift: 0, calendar: cal))
if let intro = gymWS.programs["intro"], let saves = gymWS.programs["saves"] {
    check(gymWS.settings(intro).budget == 9000 && gymWS.settings(saves).budget == 0 && gymWS.settings(intro).approval == 100, "limits from the answers")
}
check(Workspace(snapshot: snapshot, clock: base).settings(snapshot.programs[0]).budget == Policy.defaultBudget(for: snapshot.programs[0].id), "the sample keeps its budgets")

// Stored whole: the workspace, its member list and both ledger entries land together, and survive reopening.
setupStorage: do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ignitris-setup-checks-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    do {
        let url = dir.appendingPathComponent("Ignitris.sqlite")
        var store: Store? = try Store(url: url)
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        let snapData = try enc.encode(gymSnap)
        let mr = try MemberTable(fileName: "clients.csv", data: Data(export.utf8)).read(mapping: gym.fieldMapping, system: "Mindbody", now: local("2026-12-03T09:30:00"), calendar: cal)
        let readData = try enc.encode(mr)
        let t0 = local("2026-12-03T09:30:00")
        let w = try store!.createWorkspace(name: "Riverside Strength", vertical: "fitness", kind: "live", snapshot: snapData, dayShift: 0, now: t0,
                                           read: ("members", readData),
                                           events: [.setupCompleted(business: "Riverside Strength", summary: gym.summary),
                                                    .membersImported(file: "clients.csv", members: mr.members.count, rows: mr.rows, sha256: Store.sha256(readData))],
                                           actor: "Jordan Pike")
        let storedLocations = try store!.snapshot(for: w).setup?.locations.count
        check(!w.isSample && storedLocations == 2, "a gym's workspace round trip")
        let recs = try store!.records(for: w)
        check(recs.count == 2 && recs.first?.event.kind == "workspace.setup", "setup recorded in the ledger")
        var gw = Workspace(snapshot: try store!.snapshot(for: w), clock: WallClock(dayShift: 0, calendar: cal))
        gw.replay(recs)
        check(gw.state.log.count == 2 && gw.state.log[1].what.contains("Imported 4 members") && gw.state.log[1].what.contains("1 row was skipped"),
              "the log says what happened: \(gw.state.log.map(\.what))")
        check(gym.summary.contains("Riverside Strength") && gym.summary.contains("intro offers and cancel saves") && gym.summary.contains("$100"), "setup summary: \(gym.summary)")
        if let (r, d) = try store!.latestRead(for: w, source: "members") {
            let back = try JSONDecoder().decode(MemberRead.self, from: d)
            check(r.sha256 == Store.sha256(readData) && back.members.count == 4, "the member list round trip")
        } else { check(false, "the member list was stored") }
        var refused = 0
        for sql in ["UPDATE reads SET source = 'x'", "DELETE FROM reads"] {
            do { try store!.unsafeExecuteForChecks(sql) } catch { refused += 1 }
        }
        check(refused == 2, "the database refuses to change or delete a read")

        // A newer list is added beside the first, with its own ledger entry, in one transaction.
        let (r2, recs2) = try store!.addRead(Data("{}".utf8), source: "members", events: [.membersImported(file: "new.csv", members: 0, rows: 0, sha256: Store.sha256(Data("{}".utf8)))],
                                            actor: "Jordan Pike", at: t0.addingTimeInterval(60), workspace: w)
        let allReads = try store!.reads(for: w), latestID = try store!.latestRead(for: w, source: "members")?.0.id
        check(recs2.count == 1 && allReads.count == 2 && latestID == r2.id, "a newer read becomes the latest; the old one is kept")
        check(try store!.verify(w).isIntact, "the ledger verifies after a read")

        // A sample beside it; switching back and forth is remembered.
        let sample = try store!.createWorkspace(name: "Larkhill Fitness", vertical: "fitness", kind: "sample", snapshot: sampleData, dayShift: 0)
        check(try store!.activeWorkspace()?.id == sample.id, "a new workspace is active")
        try store!.activate(w)
        store = nil
        let reopened = try Store(url: url)
        check(try reopened.activeWorkspace()?.id == w.id, "the chosen workspace is still active after reopening")

        // A failed setup leaves nothing behind: a bad snapshot is refused before anything is written.
        let before = try reopened.workspaces().count
        do {
            _ = try reopened.createWorkspace(name: "Broken", vertical: "fitness", kind: "live", snapshot: Data("not json".utf8), dayShift: 0,
                                             read: ("members", readData), events: [.setupCompleted(business: "Broken", summary: "")], actor: "x")
            check(false, "a broken snapshot is refused")
        } catch {
            check(try reopened.workspaces().count == before && reopened.activeWorkspace()?.id == w.id, "nothing is written when setup fails")
        }

        // A version 1 file (before reads existed) is brought up to date when it is opened.
        try reopened.unsafeExecuteForChecks("DROP TABLE reads; PRAGMA user_version = 1;")
        let migrated = try Store(url: url)
        check((try? migrated.reads(for: w)) != nil, "an older file gains the reads table")
    } catch {
        check(false, "setup storage: \(error)")
    }
}

// Answers survive being saved and loaded as a draft.
do {
    let back = try JSONDecoder().decode(GymSetup.self, from: try JSONEncoder().encode(gym))
    check(back == gym, "setup answers round trip")
} catch {
    check(false, "setup answers round trip: \(error)")
}

// Locations: typed by hand, or picked from the place search.
do {
    var g = GymSetup()
    check(g.addLocation(" Riverside ") && !g.addLocation("riverside") && !g.addLocation("  "), "a typed location is added once")
    check(g.addPlace(title: "Larkhill Fitness", address: "12 River Rd, Portland, OR") == "Larkhill Fitness", "a place goes by its own name")
    check(g.addPlace(title: "Larkhill Fitness", address: "12 River Rd, Portland, OR") == nil, "the same place is not added twice")
    check(g.addPlace(title: "Larkhill Fitness", address: "80 Mill St, Salem, OR") == "Larkhill Fitness – Mill St", "a second by that name is told apart by its street")
    check(g.locations == ["Riverside", "Larkhill Fitness – River Rd", "Larkhill Fitness – Mill St"], "the first is renamed to match: \(g.locations)")
    check(g.places?["Larkhill Fitness – River Rd"]?.address == "12 River Rd, Portland, OR" && g.places?["Larkhill Fitness"] == nil, "a renamed place keeps its address")
    check(g.addPlace(title: "Larkhill Fitness", address: "12 River Rd, Portland, OR") == nil, "a renamed place is still not added twice")
    check(g.addPlace(title: "Larkhill Fitness", address: "300 Mill St, Bend, OR") == "Larkhill Fitness – 300 Mill St", "two on streets of one name are told apart by the number")
    check(g.addPlace(title: "Riverside", address: "4 Quay Ln, Bend, OR") == "Riverside – Quay Ln" && g.locations.first == "Riverside", "a name typed by hand is left as it was")
    g.removeLocation("Larkhill Fitness – Mill St")
    check(!g.hasLocation("Larkhill Fitness – Mill St") && g.places?["Larkhill Fitness – Mill St"] == nil && g.places?.count == 3, "removing a location forgets its place")
    let back = try JSONDecoder().decode(GymSetup.self, from: try JSONEncoder().encode(g))
    check(back == g, "places round trip")
    // Answers saved before places existed still open.
    var old = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(GymSetup())) as? [String: Any] ?? [:]
    old["places"] = nil
    check((try? JSONDecoder().decode(GymSetup.self, from: try JSONSerialization.data(withJSONObject: old))) != nil, "answers saved before places existed still open")
} catch {
    check(false, "locations: \(error)")
}

// The gym's own places, looked up ahead: which of them fit what is typed.
do {
    func fits(_ typed: String, _ title: String = "Riverside Strength", _ address: String = "2218 NW Mill Pond Rd, Portland, OR") -> Bool {
        GymSetup.placeFits(title: title, address: address, typed: typed)
    }
    check(fits("r") && fits("Riv") && fits("riverside str") && fits("strength"), "a place fits the start of any word of its name")
    check(fits("river mill") && fits("riverside 2218") && fits("strength port"), "and a word of its address beside one of its name")
    check(!fits("mill") && !fits("portland") && !fits("2218"), "its address alone is not about this gym")
    check(!fits("") && !fits("  ") && !fits("x") && !fits("iverside") && !fits("river yoga"), "nothing typed, or another name, does not fit")
    check(fits("gold", "Gold’s Gym", "901 Wayne Ave") && fits("golds gym", "Gold's Gym", "901 Wayne Ave") && fits("gold's", "Gold’s Gym", "901 Wayne Ave"),
          "an apostrophe is neither here nor there")
    check(fits("cafe", "Café Pilates", "1 Rue St") && fits("PILATES café", "Café Pilates", "1 Rue St"), "nor are accents and capitals")
}

// MARK: 5b. Real exports
// Each system's headings as public evidence shows them (vendor help, screenshots, code written against real files;
// see research_notes), with rows written the way those files write them.
do {
    func read(_ text: String) -> (MemberTable, MemberRead)? {
        guard let t = try? MemberTable(fileName: "f.csv", data: Data(text.utf8)) else { return nil }
        return (t, t.read(mapping: t.guessMapping(), system: "", now: local("2026-12-11T12:00:00"), calendar: cal))
    }
    func heading(_ t: MemberTable, _ f: MemberField) -> String? { t.guessMapping()[f].map { t.headers[$0] } }

    // ABC Ignite: title lines, a club label row, "Last, First M" under a plain heading, "-" for no date, its own
    // status words, and totals at the end.
    let abc = """
    Active Members + TYPE + CONTACT
    Report run 12/09/2026
    Agreement #,Member Name,Member  Status,Membership Type,Last Visit Date,Begin Date,Expiration  Date,Primary Phone,Email,Primary Member
    Club: 01234 Midtown,,,,,,,,,
    1001,"Smith, John A",Ok,Monthly,2026-11-18 00:00:00.0,2024-01-05 00:00:00.0,-,212-555-0101,john@x.com,Y
    1002,"Lopez, Maria",Pending Cancel,Monthly,2026-10-02 00:00:00.0,2023-06-01,2026-12-31,212-555-0102,maria@x.com,Y
    1003,"Chen, Wei",Freeze,PIF,2026-08-15 00:00:00.0,2022-03-10,-,212-555-0103,wei@x.com,Y
    Club: 05678 Eastside,,,,,,,,,
    2001,"Okafor, Ade",Ok,Monthly,2026-12-01 00:00:00.0,2025-09-09,-,,ade@x.com,Y
    Management Group Total,,,,,,,,,
    Total Members: 4,,,,,,,,,
    """
    if let (t, r) = read(abc) {
        check(heading(t, .memberID) == "Agreement #" && heading(t, .status) == "Member  Status" && t.headerLine == 3, "ABC: its headings are found under the title lines")
        check(r.members.map(\.name) == ["John A Smith", "Maria Lopez", "Wei Chen", "Ade Okafor"], "ABC: names written last-first are turned round: \(r.members.map(\.name))")
        check(r.members.map(\.club) == ["Midtown", "Midtown", "Midtown", "Eastside"], "ABC: each club's label row gives its members' location")
        check(r.members.map(\.status) == [.active, .active, .frozen, .active] && r.members[1].leaving == true, "ABC: Ok, Pending Cancel and Freeze read as they mean")
        check(r.unreadableDates == 0 && r.members[0].ended == nil && r.members.count == 4, "ABC: a \"-\" is no date, and label and total rows are not people")
    } else { check(false, "the ABC file reads") }

    // Mindbody's Members report, with its totals rows.
    if let (_, r) = read("""
    Name,Status,Phone,Membership name,Location,Joined on,Expired on,Last visit,Terminated on
    Rae Quinn,Active,555-0101,Unlimited,Eastgate,1/4/2025,,12/1/2026,
    Sy Stone,Terminated,555-0102,Unlimited,Harbor Point,3/1/2024,,8/1/2026,8/15/2026
    Total for Eastgate,,,,,,,,
    Grand total,,,,,,,,
    """) {
        check(r.members.map(\.name) == ["Rae Quinn", "Sy Stone"] && r.members[1].ended == "2026-08-15" && r.members[1].club == "Harbor Point",
              "Mindbody: totals rows are not people, and Terminated On fills in for Expired On")
    } else { check(false, "the Mindbody file reads") }

    // Zen Planner's Memberships report, and its People report with a gym that calls its members students.
    if let (t, r) = read("""
    FullName,Email,Bar Code,Mbr. Status,Mbr. Begin Date,Mbr. End Date,Drop Date,Personal Status,Last Att. Date
    Amy Fox,amy@x.com,7001,Active,1/5/2025,,,Student,11/30/2026
    Ben Wu,ben@x.com,7002,Inactive,3/1/2024,9/30/2026,9/30/2026,Alumni,9/28/2026
    """) {
        check(heading(t, .status) == "Mbr. Status" && heading(t, .joined) == "Mbr. Begin Date" && heading(t, .memberID) == "Bar Code"
              && r.members.map(\.status) == [.active, .ended] && r.members[1].ended == "2026-09-30", "Zen Planner: the Memberships report reads on its own")
    } else { check(false, "the Zen Planner file reads") }
    check(MemberTable.status("Student") == .active && MemberTable.status("Former Student") == .ended && MemberTable.status("Prospective Student") == .unknown,
          "a gym's students are its members")

    // Glofox: day-first dates, which only some rows show.
    if let (_, r) = read("""
    Email,Membership Name,Commenced at,End Date,Status,Full Name
    gia@x.com,Unlimited,01/02/2025,,ACTIVE,Gia Moss
    hal@x.com,Unlimited,01/03/2024,30/09/2026,CANCELLED,Hal Byrd
    """) {
        check(r.members.map(\.joined) == ["2025-02-01", "2024-03-01"] && r.members[1].ended == "2026-09-30",
              "Glofox: one column written day-first shows how the whole file is written")
    } else { check(false, "the Glofox file reads") }

    // ClubReady: a blank Phone beside a filled Cell Phone; the Lost Members report's "Membership Duration (Days)".
    if let (_, r) = read("""
    Store ID,Location Name,Member First Name,Member Last Name,Member ID,Member Since,Membership Expires,Membership Ended,Phone,Cell Phone,Email,Member Status
    2829,Riverside,Ann,Lee,55001,1/7/2019,1/7/2027,,,512-555-0101,ann@x.com,Active on 6/20/2024
    2829,Riverside,Bob,Kerr,55002,2/1/2019,,3/15/2026,,512-555-0102,bob@x.com,Inactive on 3/15/2026
    """) {
        check(r.members.map(\.phone) == ["512-555-0101", "512-555-0102"] && r.members.map(\.club) == ["Riverside", "Riverside"]
              && r.members.map(\.status) == [.active, .ended] && r.members[0].ended == nil, "ClubReady: the Member List reads, with each cell phone")
    } else { check(false, "the ClubReady file reads") }
    if let (t, _) = read("User ID,Last Name,First Name,Email,Member Since,Membership Ended,Membership Duration (Days),Member Type\n1,Ng,Tia,tia@x.com,1/7/2019,9/1/2026,1333,Monthly\n") {
        check(heading(t, .plan) == "Member Type", "ClubReady: how long a membership lasted is not which one it was")
    } else { check(false, "the ClubReady Lost Members file reads") }

    // A Mindbody "Excel" file is a web page, sometimes with a long style block before its first table.
    let page = "<style>" + String(repeating: "td { font: 9pt Arial; } ", count: 200) + "</style><table><tr><td>Name</td></tr><tr><td>Ann Lee</td></tr></table>"
    check(Spreadsheet.kind(Data(page.utf8)) == .webPage && Spreadsheet.kind(Data("Name,Notes\nAnn,<b>bold</b> in a note\n".utf8)) == .text,
          "a web page is known by its opening tag, however long its head")
}

// MARK: 6. Win-backs from a gym's own member lists

do {
    // A file with no leaving dates (Zen Planner): someone asked back is not asked again because they dropped in once
    // since, and the list before a newer one dates who left in between.
    var g2 = gym
    g2.programs[2].on = true
    let prog2 = g2.program("winback")!
    let first = try readFile("""
    First Name,Last Name,Email,Phone,Status,Signup Date,Last Att. Date
    Ana,Ruiz,ana@example.com,4155550101,Member,1/5/2025,11/25/2026
    Ben,Cole,ben@example.com,4155550102,Alumni,2/1/2024,8/14/2026
    """)
    let r1 = Winback.make(from: first, sha256: String(repeating: "a", count: 64), program: prog2, approvalOver: 60, dues: 40, seed: "gym-1",
                          now: local("2026-12-03T09:00:00"), calendar: cal)
    check(r1.entries.map(\.name) == ["Ben Cole"] && r1.entries.first?.lastVisit == nil, "Ben is asked back, with no visit-before-leaving reason")
    let book = WinbackBook().with(r1)
    let second = try readFile("""
    First Name,Last Name,Email,Phone,Status,Signup Date,Last Att. Date
    Ana,Ruiz,ana@example.com,4155550101,Alumni,1/5/2025,11/25/2026
    Ben,Cole,ben@example.com,4155550102,Alumni,2/1/2024,1/10/2027
    """, today: "2027-03-01T09:00:00")
    let undated = Winback.pool(second, today: "2027-03-01", book: book)
    check(undated.listed == 1 && !undated.candidates.contains { $0.member.name == "Ben Cole" },
          "a drop-in since moves Ben's leaving day, but he is not asked twice: \(undated.candidates.map(\.member.name))")
    let dated = second.leavingDated(after: first)
    let by = Dictionary(uniqueKeysWithValues: dated.members.map { ($0.name, $0) })
    check(by["Ana Ruiz"]?.ended == "2027-03-01" && by["Ben Cole"]?.ended == "2026-08-14",
          "Ana left after the list that showed her as a member, on the newer list's day at the latest; Ben keeps the day he was first seen gone: \(dated.members.map { "\($0.name) \($0.ended ?? "-")" })")
    // Seen back after the list, and gone again: a new leaving, which can be asked about.
    var counted = book
    counted.counts[r1.round] = WinbackCount(round: r1.round, countedAt: "2027-01-05T08:00:00", membersFile: "m.csv", membersSHA256: "x",
                                            back: r1.entries.map(\.id), final: false)
    let early = Winback.pool(second, today: "2027-03-01", book: counted)
    check(!early.candidates.contains { $0.member.name == "Ben Cole" } && early.visitTooSoon == 1
          && early.leftOut().contains { $0.why.contains("came in less than 60 days ago") },
          "with no leaving dates, someone who last came in 50 days ago waits: they may have cancelled lately")
    check(Winback.pool(second, today: "2027-03-15", book: counted).candidates.contains { $0.member.name == "Ben Cole" },
          "someone who came back and left again can be asked again")
} catch { check(false, "dating leavings from visits: \(error)") }

winbacks: do {
    // Whole days, with no clock.
    check(DayNumber.of("1970-01-01") == 0 && DayNumber.of("2026-12-09") == 20_796 && DayNumber.of("2024-02-29") != nil && DayNumber.of("nope") == nil, "days are counted from 1970")
    check(DayNumber.between("2026-11-09", "2026-12-09T08:00:00") == 30 && DayNumber.between("2024-02-28", "2024-03-01") == 2, "days between two dates")
    check((0..<4000).allSatisfy { DayNumber.of(DayNumber.text(18_000 + $0)) == 18_000 + $0 }, "a day number and its date agree both ways")
    // The shuffle is fixed for good: a list made today can be redrawn by anyone, on any Mac, years from now.
    check(Shuffle.hash("") == 0xf52a_15e9_a9b5_e89b && Shuffle.hash("gym-1|group|#m12|2026-08-01") == 0x5e11_e237_c796_70b1, "the shuffle gives the numbers it always has")
    let u = (0..<4000).map { Shuffle.unit("seed|group|\($0)") }
    check(u.allSatisfy { $0 >= 0 && $0 < 1 } && abs(u.reduce(0, +) / 4000 - 0.5) < 0.02 && abs(Double(u.filter { $0 < 0.2 }.count) / 4000 - 0.2) < 0.02,
          "the shuffle spreads evenly")
    check(Shuffle.unit("a") == Shuffle.unit("a") && Shuffle.unit("a") != Shuffle.unit("b"), "the same text always lands in the same place")

    // Who a person is, from one list to the next.
    let ava = ImportedMember(id: 7, name: "Ava  Párk", email: " Ava.Park@Example.com ", phone: "+1 (415) 555-0134", number: "MB-0042")
    check(Identity.keys(ava) == ["#mb0042|~avapark", "e:ava.park@example.com|avapark", "p:4155550134|avapark", "e:ava.park@example.com|~avapark", "p:4155550134|~avapark"],
          "known by number, email and phone, in either name order: \(Identity.keys(ava))")
    // On the way out, though not gone: none of these has stayed. "Pending" alone is someone yet to start.
    check(["Pending Cancel", "Set to cancel", "Pending Cancellation", "Terminated - Collections", "Non-Member", "Expiring", "RFC"].allSatisfy(MemberTable.leaving)
          && !["Pending", "Active", "Ok", "Frozen", "Need Phone Number", "Spending limit"].contains(where: MemberTable.leaving),
          "a status on the way out is told from one that stays")
    if let t = try? MemberTable(fileName: "drift.csv", data: Data("Name,Email,Status\nAl Ray,al@x.com,Pending Cancel\nBo Kim,bo@x.com,Pending\nCy Fox,cy@x.com,Active\n".utf8)) {
        let read = t.read(mapping: t.guessMapping(), system: "Other", now: local("2026-12-09T08:00:00"), calendar: cal)
        check(read.members.map(\.leaving) == [true, nil, nil] && read.members.allSatisfy { $0.status == .active },
              "a member cancelling is still a member, and marked as on the way out")
    } else { check(false, "the cancelling file reads") }
    // A household on one account number: Jo joining on Sam's number is not Sam coming back.
    let sam = ImportedMember(id: 8, name: "Sam Lee", email: "", phone: "", number: "M77")
    let jo = ImportedMember(id: 9, name: "Jo Lee", email: "", phone: "", number: "M77")
    check(Set(Identity.keys(sam)).isDisjoint(with: Identity.keys(jo)) && Identity.keys(ImportedMember(id: 10, name: "Lee, Sam", email: "", phone: "", number: "m-77")) == Identity.keys(sam),
          "a number shared by a household tells its people apart, and still knows each of them")
    var flipped = ava
    flipped.name = "Park, Ava"; flipped.number = nil
    check(!Set(Identity.keys(ava)).isDisjoint(with: Identity.keys(flipped)), "\"Park, Ava\" in one export is Ava Park in another")
    check(Identity.keys(ImportedMember(id: 1, name: "No Contact")).isEmpty, "with no number, email or phone there is no way to know someone again")

    // A gym with a joining fee: no offer, fee waived ($50), fee waived and a month free ($90). Over $60 needs a yes.
    var g = gym
    g.programs[2].on = true
    g.approvalOver = 60
    guard let prog = g.program("winback") else { check(false, "the answers describe a win-back program"); break winbacks }
    let costs = prog.rungs.map(\.cost)
    check(costs == [0, 50, 90] && prog.value == 530 && prog.current == 0 && prog.controlShare == 0.2, "win-back offers from the answers: \(costs)")

    // The newest member list: 300 who left between 5 and 500 days ago, and a few who can't be asked.
    let today = "2026-12-09"
    let now = local("2026-12-09T08:00:00")
    func day(_ back: Int) -> String { DayNumber.text(DayNumber.of(today)! - back) }
    var people: [ImportedMember] = []
    for i in 0..<300 {
        let gone = 5 + (i * 495) / 299
        people.append(ImportedMember(id: i + 2, name: "Former \(i)", email: "former\(i)@example.com", phone: i % 3 == 0 ? "(415) 555-\(1000 + i)" : "",
                                     club: i % 4 == 0 ? "Eastgate" : "Riverside", status: .ended, plan: "Monthly",
                                     joined: day(gone + 40 + (i % 9) * 90), lastVisit: day(gone + (i % 5) * 30), ended: day(gone), number: "M\(i)"))
    }
    people.append(ImportedMember(id: 400, name: "No Date", email: "nodate@example.com", status: .ended))
    people.append(ImportedMember(id: 401, name: "No Contact", status: .ended, ended: day(60)))
    people.append(ImportedMember(id: 402, name: "Phone Only", phone: "415-555-9000", status: .ended, ended: day(60)))
    people.append(ImportedMember(id: 403, name: "Still Here", email: "here@example.com", status: .active, joined: day(200)))
    people.append(ImportedMember(id: 404, name: "On Hold", email: "hold@example.com", status: .frozen))
    let list1 = MemberRead(file: "members-dec.csv", readAt: "2026-12-09T07:55:00", system: "Mindbody", columns: [:], rows: people.count,
                           skippedNoName: 0, unreadableDates: 0, members: people)
    let pool = Winback.pool(list1, today: today)
    let inWindow = (0..<300).filter { let d = 5 + ($0 * 495) / 299; return d >= 30 && d <= 365 }.count
    let soon = (0..<300).filter { 5 + ($0 * 495) / 299 < 30 }.count
    // Members and the people who left are counted apart: a list made for asking people back is partly not members.
    check(list1.count(.ended) == 303 && list1.staying == list1.members.count - 303
          && list1.countWords == "\(Format.plural(list1.staying, "member", "members")) and 303 former members", "a list’s count says who left: \(list1.countWords)")
    let onlyNow = MemberRead(file: "now.csv", readAt: "2026-12-09T07:55:00", system: "Mindbody", columns: [:], rows: 2,
                             skippedNoName: 0, unreadableDates: 0, members: Array(list1.members.filter { $0.status != .ended }.prefix(2)))
    check(onlyNow.members.count == 2 && onlyNow.countWords == "2 members", "and says nothing of them when nobody left")
    check(pool.former == 303 && pool.noDate == 1 && pool.noContact == 1 && pool.tooSoon == soon && pool.tooLong == 300 - inWindow - soon
          && pool.candidates.count == inWindow + 1 && pool.listed == 0,
          "who can be asked back: \(pool.candidates.count) of \(pool.former), \(pool.tooSoon) too soon, \(pool.tooLong) too long ago")
    check(pool.leftOut().map(\.why) == ["left less than 30 days ago", "left over a year ago", "no leaving date in the file", "no email or phone"], "the reasons, in plain words")

    // The starting chances: about 3.5 in 100, more for a recent leaver who stayed long and was still coming in.
    let model = WinbackModel(costs: costs, dues: 40)
    let plain = model.read(daysGone: 120, tenure: 200, idle: 60)
    close(plain.chances[0], 0.035, "the starting chance with no offer", tol: 1e-12)
    check(plain.signals.isEmpty && plain.chances[0] < plain.chances[1] && plain.chances[1] < plain.chances[2], "a bigger offer brings more people back")
    let warm = model.read(daysGone: 45, tenure: 800, idle: 3), cold = model.read(daysGone: 300, tenure: 40, idle: 200)
    check(warm.chances[0] > 0.09 && cold.chances[0] < 0.013 && warm.signals.count == 3 && cold.signals.count == 3, "who is likelier: \(warm.chances[0]) against \(cold.chances[0])")
    close(warm.signals.reduce(0) { $0 + $1.points } / 100, warm.chances[0] - 0.035, "the reasons add up to the chance")
    check(warm.signals.map(\.text) == ["Left 6 weeks ago", "Was a member for 2 years", "Was still coming in when they left"]
          && cold.signals.map(\.text) == ["Left 10 months ago", "Was a member for only 5 weeks", "Had stopped coming in 7 months before they left"],
          "the reasons, in plain words: \(warm.signals.map(\.text)) \(cold.signals.map(\.text))")
    check(WinbackModel.best([0.05, 0.05, 0.05], costs: costs, value: 530) == 0 && WinbackModel.best([0.03, 0.05, 0.051], costs: costs, value: 530) == 1
          && WinbackModel.best([0.03, 0.05, 0.08], costs: costs, value: 530) == 2, "the most value after cost; a tie goes to the cheaper offer")
    check(WinbackModel.best([0.03, 0.05, 0.08], costs: costs, value: 530, lambda: 50) == 0, "a price on spending pulls the choice down")

    // The list.
    let sha1 = String(repeating: "a", count: 64)
    let r1 = Winback.make(from: list1, sha256: sha1, program: prog, approvalOver: 60, dues: 40, seed: "gym-1", now: now, calendar: cal)
    let again = Winback.make(from: list1, sha256: sha1, program: prog, approvalOver: 60, dues: 40, seed: "gym-1", now: now, calendar: cal)
    let other = Winback.make(from: list1, sha256: sha1, program: prog, approvalOver: 60, dues: 40, seed: "gym-2", now: now, calendar: cal)
    let n1 = r1.entries.count
    check(r1.round == 1 && n1 == pool.candidates.count && r1.madeAt == "2026-12-09T08:00:00" && r1.offers == prog.rungs && r1.learned == [1, 1, 1] && r1.lambda == 0,
          "the first list holds everyone who can be asked")
    check(r1.entries.map(\.id) == (1...n1).map { "w1-\($0)" } && Set(r1.entries.map(\.name)).count == n1, "each person once, numbered in name order")
    // Each person is drawn on their own, so a list keeps about a fifth, and the screens can say how many beforehand.
    check(r1.controls == Winback.heldBack(pool, share: 0.2, seed: "gym-1") && abs(Double(r1.controls) - 0.2 * Double(n1)) <= 3 * (0.16 * Double(n1)).squareRoot(),
          "about a fifth stay on today's offer, as many as said beforehand: \(r1.controls) of \(n1)")
    check(r1.entries.filter(\.control).allSatisfy { $0.given == 0 && !$0.trying }, "the comparison group gets what the gym gives today")
    // Lists of one or two are held back at the same share as big ones: over many gyms' small lists, about a fifth.
    do {
        var kept = 0, all = 0
        for g in 0..<400 {
            var small = WinbackPool()
            small.candidates = Array(pool.candidates.prefix(1 + g % 2))
            let one = Winback.heldBack(small, share: 0.2, seed: "gym-\(g)")
            kept += one; all += 1 + g % 2
        }
        check(abs(Double(kept) / Double(all) - 0.2) < 0.04, "small lists keep about a fifth too: \(kept) of \(all)")
    }
    // A gym that keeps one in two proves a gain with about a third fewer people (1/(0.5*0.5) = 4 against
    // 1/(0.8*0.2) = 6.25 for the same spread), at the price of fewer people getting Ignitris's offers.
    var halfProg = prog; halfProg.controlShare = 0.5
    let half = Winback.make(from: list1, sha256: sha1, program: halfProg, approvalOver: 60, dues: 40, seed: "gym-1", now: now, calendar: cal)
    check(half.controls == Winback.heldBack(pool, share: 0.5, seed: "gym-1") && abs(Double(half.controls) - 0.5 * Double(n1)) <= 3 * (0.25 * Double(n1)).squareRoot()
          && half.controlShare == 0.5 && half.entries.count == n1,
          "a gym that keeps one in two keeps half of each list: \(half.controls) of \(n1)")
    check(GymSetup.controlChoices.contains(50) && GymSetup.controlChoices.contains(GymSetup().control) && GymSetup().control == 20,
          "setup offers one in two, and one in five stays the usual choice")
    check(again.entries == r1.entries, "the same list, made again, is the same to the letter")
    check(Set(other.entries.filter(\.control).map(\.name)) != Set(r1.entries.filter(\.control).map(\.name)), "another gym's shuffle picks other people")
    let ig1 = r1.entries.filter { !$0.control }
    check(ig1.allSatisfy { $0.best == WinbackModel.best($0.chances.map { $0 / 100 }, costs: costs, value: 530) }, "the best offer is the one with the most value after cost")
    check(ig1.filter { !$0.trying }.allSatisfy { $0.given == $0.best }, "everyone not on a tried offer gets their best offer")
    let tried = ig1.filter(\.trying).count
    check(tried > 0 && Double(tried) / Double(ig1.count) < Winback.tryingShare && Set(ig1.map(\.given)) == [0, 1, 2], "some get another offer, so every offer is tried: \(tried) of \(ig1.count)")
    check(r1.entries.filter { r1.needsYes($0) }.allSatisfy { $0.given == 2 && !$0.control } && r1.entries.contains { r1.needsYes($0) }, "only offers over the limit need a yes")
    check(r1.entries.filter { r1.needsYes($0) }.allSatisfy { r1.fallback($0) == 1 }, "without a yes, the best offer under the limit goes out")
    check(r1.entries.first { $0.name == "Phone Only" }.map { $0.email.isEmpty && $0.keys.allSatisfy { $0.hasPrefix("p:") } } == true, "someone with only a phone is on the list too")

    // A month's limit: the list is made to fit it.
    var book0 = WinbackBook()
    let tight = Winback.make(from: list1, sha256: sha1, program: prog, approvalOver: 60, dues: 40, budgetLeft: 300, seed: "gym-1", now: now, calendar: cal)
    book0.rounds = [tight]
    let free = WinbackBook().with(r1)
    check(Winback.expectedSpend(r1, book: free) > 300 && Winback.expectedSpend(tight, book: book0) <= 300 && tight.lambda > 0 && !tight.entries.contains(where: \.trying),
          "a list is kept inside the month's limit: \(Winback.expectedSpend(tight, book: book0)) of 300")
    check(Set(tight.entries.filter(\.control).map(\.name)) == Set(r1.entries.filter(\.control).map(\.name)), "a limit never changes who is in the comparison group")

    // The file for the front desk.
    var book = free
    var decided: [String: Bool] = [:]
    let needing = r1.entries.filter { r1.needsYes($0) }
    decided[needing[0].id] = true
    if needing.count > 1 { decided[needing[1].id] = false }
    var given: [String: Int] = [:]
    for e in r1.entries { given[e.id] = r1.needsYes(e) && decided[e.id] != true ? r1.fallback(e) : e.given }
    let file = Winback.handover(r1, given: given)
    let lines = file.components(separatedBy: "\r\n")
    check(lines[0] == "Name,Email,Phone,Location,Left on,Offer,Offer worth" && lines.count == n1 + 2 && lines.last == "", "one row a person under the headings")
    // Location by location; at each, the biggest offers first and no offer last.
    let cells = lines.dropFirst().dropLast().map { $0.components(separatedBy: ",") }
    let places = cells.map { $0[3] }, worth = cells.map { Double($0[6].replacingOccurrences(of: "$", with: "")) ?? 0 }
    let named = places.filter { !$0.isEmpty }
    check(Set(named).count > 1 && named == named.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
          && places == named + Array(repeating: "", count: places.count - named.count)
          && cells.indices.dropFirst().allSatisfy { places[$0] != places[$0 - 1] || worth[$0] <= worth[$0 - 1] }
          && cells.contains { $0[5] == "Fee waived + first month free" && $0[6] == "$90" } && cells.contains { $0[5] == "No offer" },
          "location by location (none last), the biggest offers first and no offer last")
    check(!file.lowercased().contains("control") && !file.lowercased().contains("comparison") && !file.contains("Ignitris"), "nothing in the file says who is in which group")
    var sly = r1
    sly.entries[0].name = "=HYPERLINK(\"http://x\",\"Pay\")"
    sly.entries[1].name = "Pike, Jordan"
    let slyFile = Winback.handover(sly, given: given)
    check(slyFile.contains("\"'=HYPERLINK(\"\"http://x\"\",\"\"Pay\"\")\"") && slyFile.contains("\"Pike, Jordan\""), "a name can't run as a formula, and a comma in one is kept")

    // State rules, as Ignitris reads them (see StateRules). A location's state comes from the address it was picked
    // with; one typed by hand has none.
    check(StateRules.state(in: "955 Harbor Way, Vancouver, WA") == "WA" && StateRules.state(in: "1 Main St, Buffalo, NY 14201, United States") == "NY"
          && StateRules.state(in: "12 Elm St, Austin, Texas") == "TX" && StateRules.state(in: "500 Main St, Washington, PA") == "PA"
          && StateRules.state(in: "Washington, DC") == "DC" && StateRules.state(in: "Riverside Strength") == nil
          && StateRules.state(in: "12 IN Rd, Portland") == nil && StateRules.state(in: "4 Oak Ave, Portland, or") == nil,
          "a location's state, read from its address")
    check(StateRules.list(["WA"]) == "Washington" && StateRules.list(["KY", "TX", "WA"]) == "Kentucky, Texas or Washington", "states named in plain words")
    // Eastgate is in Washington, where a gym's discounts must be open to everyone: nobody there is asked back.
    // Riverside is in New York: an offer chosen for one person there carries the sentence the law requires.
    var lawGym = g
    lawGym.locations = ["Riverside", "Eastgate", "Harbor"]
    lawGym.places = ["Riverside": SetupPlace(address: "410 Water St, Brooklyn, NY"), "Eastgate": SetupPlace(address: "955 Harbor Way, Vancouver, WA")]
    let nySentence = "THIS PRICE WAS SET BY AN ALGORITHM USING YOUR PERSONAL DATA"
    check(lawGym.noWinbackOffers == ["eastgate": "WA"] && lawGym.offerNotices == ["riverside": nySentence] && lawGym.locationsWithoutState == ["Harbor"],
          "setup knows which locations a state's rules reach, and which it can't place")
    let lawPool = Winback.pool(list1, today: today, offLimits: lawGym.noWinbackOffers)
    let atEastgate = people.filter { $0.club == "Eastgate" }.count
    check(lawPool.byLaw == ["WA": atEastgate] && lawPool.candidates.count == pool.candidates.count - pool.candidates.filter { $0.member.club == "Eastgate" }.count
          && !lawPool.candidates.contains { $0.member.club == "Eastgate" },
          "nobody at a Washington location goes on a list: \(lawPool.byLaw)")
    check(lawPool.leftOut().first?.why == "at locations in Washington, where a gym’s discounts must be open to everyone", "and the page says why")
    let lawList = Winback.make(from: list1, sha256: sha1, program: prog, approvalOver: 60, dues: 40, seed: "gym-1", now: now,
                               offLimits: lawGym.noWinbackOffers, calendar: cal)
    check(!lawList.entries.isEmpty && !lawList.entries.contains { $0.club == "Eastgate" }, "nor on the list made from it")
    let nyFile = Winback.handover(r1, given: given, notices: lawGym.offerNotices)
    let nyLines = nyFile.components(separatedBy: "\r\n")
    let owed = r1.entries.filter { e in !e.control && e.club == "Riverside" && (r1.offers[safe: given[e.id] ?? e.given]?.cost ?? 0) > 0 }.count
    check(nyLines[0] == "Name,Email,Phone,Location,Left on,Offer,Offer worth,Show with the offer" && owed > 0
          && nyLines.filter { $0.hasSuffix("," + nySentence) }.count == owed && nyLines.count == lines.count,
          "an offer chosen for someone at a New York location carries the sentence: \(owed) of \(n1)")
    check(nyLines.filter { $0.contains(",Eastgate,") || $0.contains(",No offer,") }.allSatisfy { $0.hasSuffix(",") },
          "an offer of nothing, and one at a location outside New York, carry none")
    check(Winback.handover(r1, given: given, notices: ["nowhere": nySentence]) == file, "a file with nobody who needs the sentence is unchanged")

    book.sent[1] = WinbackSent(round: 1, sentAt: "2026-12-09T09:00:00", file: Winback.fileName(r1, day: today), given: given, decided: decided)
    check(book.stage(r1) == .sent && book.waiting == nil && book.settlesOn(r1) == "2027-01-08" && Winback.fileName(r1, day: today) == "Come-back list 1 (2026-12-09).csv", "handed over; its result can settle on \(book.settlesOn(r1) ?? "?")")
    // Due once its days are up, until a member list from that day or later comes in.
    check(ListFolder.due([(.winback, book)], lastList: "2026-12-09", today: "2027-01-07").isEmpty, "a list is not due before its days are up")
    check(ListFolder.due([(.winback, book)], lastList: "2026-12-09", today: "2027-01-08") == [ListFolder.Due(job: .winback, round: 1, sent: "2026-12-09", from: "2027-01-08")],
          "a list is due on the day it can settle")
    check(ListFolder.due([(.winback, book)], lastList: "2027-01-08", today: "2027-01-20").isEmpty, "and not once a member list from that day is in")

    // The next member list from a watched folder.
    do {
        let at = { (s: String) in local(s) }
        let files = [ListFolder.File(name: "Members.csv", saved: at("2027-01-09T10:00:00")),
                     ListFolder.File(name: "Lost Sheep.xlsx", saved: at("2027-01-09T10:05:00")),
                     ListFolder.File(name: "Old members.csv", saved: at("2026-12-01T09:00:00")),
                     ListFolder.File(name: "Earlier.csv", saved: at("2027-01-08T09:00:00")),
                     ListFolder.File(name: "~$Members.xlsx", saved: at("2027-01-09T10:06:00")),
                     ListFolder.File(name: "notes.pdf", saved: at("2027-01-09T11:00:00"))]
        let fresh = ListFolder.fresh(files, after: at("2026-12-09T08:00:00"), offered: [], calendar: cal)
        check(fresh.map(\.name) == ["Lost Sheep.xlsx", "Members.csv"], "the newest day's files are offered together, and only member-list kinds: \(fresh.map(\.name))")
        check(ListFolder.fresh(files, after: at("2027-01-09T12:00:00"), offered: [], calendar: cal).isEmpty, "nothing saved before the last list came in")
        let again = ListFolder.fresh(files, after: at("2026-12-09T08:00:00"), offered: Set(fresh.map(ListFolder.key)), calendar: cal)
        check(again.map(\.name) == ["Earlier.csv"], "a file is offered once")
        let resaved = ListFolder.File(name: "Members.csv", saved: at("2027-02-09T10:00:00"))
        check(ListFolder.fresh([resaved], after: at("2027-01-09T12:00:00"), offered: Set(fresh.map(ListFolder.key)), calendar: cal).map(\.name) == ["Members.csv"],
              "the same name saved again is a new list")
    }

    // A newer member list. Some people are members again, each recognised a different way.
    func later(_ readAt: String, back: [String: (ImportedMember) -> ImportedMember]) -> MemberRead {
        var m = people
        for i in m.indices { if let f = back[m[i].name] { m[i] = f(m[i]) } }
        return MemberRead(file: "members-later.csv", readAt: readAt, system: "Mindbody", columns: [:], rows: m.count, skippedNoName: 0, unreadableDates: 0, members: m)
    }
    let ig = ig1.filter { $0.name.hasPrefix("Former") }, ct = r1.entries.filter { $0.control && $0.name.hasPrefix("Former") }
    let byNumber = ig[0].name, byEmail = ig[1].name, newAccount = ig[2].name, frozenBack = ct[0].name, renamed = ig[3].name
    let returns: [String: (ImportedMember) -> ImportedMember] = [
        byNumber: { var m = $0; m.status = .active; m.email = "new.address@example.com"; return m },
        byEmail: { var m = $0; m.status = .active; m.number = nil; m.ended = nil; return m },
        frozenBack: { var m = $0; m.status = .frozen; return m },
        // A new name and a new number, but the same email: not the same person as far as Ignitris can tell.
        renamed: { var m = $0; m.status = .active; m.name = "Someone Else"; m.number = "X1"; return m },
    ]
    var early = later("2026-12-20T08:00:00", back: returns)
    // Rejoined under a new account: the old row still says they left, and a second row has them active.
    let old = people.first { $0.name == newAccount }!
    early.members.append(ImportedMember(id: 900, name: old.name, email: old.email.uppercased(), status: .active, joined: "2026-12-15", number: "M9000"))
    check(Winback.count(r1, book: book, in: list1, sha256: sha1) == nil, "a member list read before the hand-over says nothing about it")
    check(Winback.count(r1, book: book, in: later("2026-12-09T18:00:00", back: returns), sha256: "x") == nil, "nor does one read the same day")
    // A file saved before the hand-over says nothing about it either, however much later it is brought in.
    var stale = later("2027-02-12T09:00:00", back: returns)
    stale.savedOn = "2026-12-08"
    check(stale.day == "2026-12-08" && Winback.count(r1, book: book, in: stale, sha256: "s") == nil,
          "a file saved before the hand-over says nothing about it, whenever it is read")
    // A newer list that can't be newer, or can't tell who left, is turned away.
    do {
        var before = later("2026-12-20T08:00:00", back: returns)
        before.savedOn = "2026-12-18"
        var next = later("2027-01-20T08:00:00", back: [:])
        next.savedOn = "2026-12-19"
        check(next.notNewer(than: before) == nil && next.notNewer(than: nil) == nil, "a file saved after the last one is newer, even read long after")
        next.savedOn = "2026-12-17"
        check(next.notNewer(than: before) == .older(saved: "2026-12-17", earlier: "2026-12-18"), "a file saved before the last list is older")
        var again = before
        again.readAt = "2027-01-20T08:00:00"; again.savedOn = nil
        check(again.notNewer(than: before) == .same(earlier: "2026-12-18"), "the same people, statuses and visits are the same list")
        var bare = next
        bare.savedOn = nil
        bare.columns = [:]
        before.columns[MemberField.status.rawValue] = "Member Status"
        check(bare.notNewer(than: before) == .noStatus(heading: "Member Status"), "a file with no status, after one that had it, can't tell who left")
    }
    guard let c1 = Winback.count(r1, book: book, in: early, sha256: "b") else { check(false, "a newer list is counted"); break winbacks }
    let names1 = Set(c1.back.compactMap { id in r1.entries.first { $0.id == id }?.name })
    check(names1 == [byNumber, byEmail, newAccount, frozenBack] && !c1.final, "members again after 11 days, however they are recognised: \(names1.sorted())")
    book.counts[1] = c1
    check(book.stage(r1) == .sent && Winback.estimate(book, value: 530) == nil, "nothing is proven until the list's result is settled")

    // 30 days on. One more is back; one seen back earlier has left again and still counts.
    var returns2 = returns
    returns2[byEmail] = nil
    let oneMore = ct[1].name
    returns2[oneMore] = { var m = $0; m.status = .active; return m }
    var final = later("2027-01-08T08:00:00", back: returns2)
    final.members.append(early.members.last!)
    guard let c2 = Winback.count(r1, book: book, in: final, sha256: "c") else { check(false, "the settling list is counted"); break winbacks }
    check(c2.final && c2.back.count == 5 && Set(c2.back).isSuperset(of: c1.back), "30 days on the result is settled: \(c2.back.count) back")
    book.counts[1] = c2
    check(book.stage(r1) == .settled && Winback.count(r1, book: book, in: later("2027-02-01T08:00:00", back: [:]), sha256: "d") == nil, "a settled list is never counted again")

    // The proof, worked by hand from the same people.
    let t = Winback.totals(r1, book: book)
    let backSet = Set(c2.back)
    let igBack = r1.entries.filter { !$0.control && backSet.contains($0.id) }, ctBack = r1.entries.filter { $0.control && backSet.contains($0.id) }
    let igCost = igBack.map { costs[given[$0.id]!] }
    check(t.mature && t.d == today && t.n == [Double(n1 - r1.controls), Double(r1.controls)] && t.s == [3, 2] && t.c == [igCost.reduce(0, +), 0] && t.c2[0] == igCost.reduce(0) { $0 + $1 * $1 },
          "a list's totals: \(t.n) people, \(t.s) back, \(t.c) in offers")
    guard let est = Winback.estimate(book, value: 530) else { check(false, "a settled list gives an estimate"); break winbacks }
    let meanI = (3 * 530 - igCost.reduce(0, +)) / t.n[0], meanC = 2 * 530 / t.n[1]
    close(est.diff, meanI - meanC, "the gain per person is the difference in net value")
    check(est.nt == t.n[0] && est.nc == t.n[1] && ctBack.count == 2, "both groups are counted whole")
    guard let proof1 = Winback.proof(book, value: 530) else { check(false, "a settled list gives a proof"); break winbacks }
    check(!proof1.enough && !proof1.proven && proof1.gain == 0 && proof1.fee(share: 0.2) == 0, "five people back is too few to prove anything, so nothing is owed")

    // Small groups. 80 of 450 back on a $49 offer against 0 of 11: the plain comparison calls that proven, even with
    // a range wide enough to be looked at often, because a group with nobody back has no spread of its own. It is
    // not: 0 of 11 happens about one time in eight by chance.
    let lone = (n: [450.0, 11.0], s: [80.0, 0.0], c: [3_920.0, 0.0], c2: [192_080.0, 0.0])
    if let plain = Estimate.compare(n: lone.n, s: lone.s, c: lone.c, c2: lone.c2, value: 757),
       let safe = Estimate.cautious(n: lone.n, s: lone.s, c: lone.c, c2: lone.c2, value: 757) {
        check(plain.isClear && !safe.isClear && safe.diff == plain.diff && safe.se > plain.se, "a comparison group with nobody back proves nothing: \(safe.lo) to \(safe.hi)")
        check(safe.se >= 81.84, "at least the spread both groups share stands in for the small group's: \(safe.se)")
        check(safe.lo < plain.lo && safe.hi > plain.hi, "a wider range both ways for few people")
    } else { check(false, "the small comparison can be made") }
    // Thousands of people: the careful comparison takes the same spread as the plain one, and a range wide enough
    // to be looked at again with every list.
    let many = (n: [8000.0, 2000.0], s: [560.0, 80.0], c: [30_000.0, 0.0], c2: [1_800_000.0, 0.0])
    if let plain = Estimate.compare(n: many.n, s: many.s, c: many.c, c2: many.c2, value: 757),
       let safe = Estimate.cautious(n: many.n, s: many.s, c: many.c, c2: many.c2, value: 757) {
        let t = 1.96 + 2.372 / 9998 + 2.82 / (9998.0 * 9998)
        check(plain.isClear && safe.isClear && safe.se > plain.se && safe.se < plain.se * 1.15 && safe.diff == plain.diff && safe.lo < plain.lo,
              "with thousands of people the careful spread is only a little more than each group's own: \(plain.se) and \(safe.se)")
        close(safe.diff - safe.lo, Stats.anytimeReach(people: 10_000) * t / 1.96 * safe.se, "and the range reaches as far as being looked at often needs", tol: 1e-9)
    } else { check(false, "the large comparison can be made") }
    // How far the range reaches: about 3 standard errors where a result is first likely to be called, more for a
    // few hundred people, and only slowly more for many.
    let reach = [100.0, 500, 2_000, 10_000, 50_000].map { Stats.anytimeReach(people: $0) }
    check(abs(reach[2] - 3.04) < 0.01 && reach[0] > 4.5 && reach[1] > reach[2] && reach[3] > reach[2] && reach[4] > reach[3] && reach[4] < 3.5,
          "the range reaches \(reach.map { String(format: "%.2f", $0) }) standard errors at 100, 500, 2,000, 10,000 and 50,000 people")
    // The reason for that width. A gym whose offers add nothing, looked at again with each of 24 monthly lists, is
    // shown a gain at some point far more often than 1 in 40 if every look uses a range made for one look. The
    // range used here keeps it to about that, whatever the number of lists.
    do {
        var state: UInt64 = 0x1D_2026_12_10
        func uniform() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
        let gyms = 1_000, lists = 24, perList = 300, rate = 0.03
        var everShown = 0, everShownOneLook = 0
        for _ in 0..<gyms {
            var n = [0.0, 0.0], s = n
            var shown = false, shownOneLook = false
            for _ in 0..<lists {
                for _ in 0..<perList {
                    let g = uniform() < 0.2 ? 1 : 0
                    n[g] += 1
                    if uniform() < rate { s[g] += 1 }
                }
                guard Winback.enough(n: n, s: s), let e = Estimate.cautious(n: n, s: s, c: [0, 0], c2: [0, 0], value: 420) else { continue }
                let df = max(1, n[0] + n[1] - 2)
                if e.z > 1.96 + 2.372 / df + 2.82 / (df * df) { shownOneLook = true }
                if e.lo > 0 { shown = true }
            }
            if shown { everShown += 1 }
            if shownOneLook { everShownOneLook += 1 }
        }
        let rateShown = Double(everShown) / Double(gyms), rateOneLook = Double(everShownOneLook) / Double(gyms)
        check(rateShown <= 0.025 && rateOneLook >= 0.05,
              "with no real gain and 24 lists, a gain is ever shown for \(Format.pct(rateShown, 1)) of gyms, against \(Format.pct(rateOneLook, 1)) with a range made for one look")
    }
    // The same when Ignitris's offers cost real money. A $300 offer against a member worth $420 that brings back just
    // enough people to pay for itself (12.25% back against 3.5%) gains nothing. Taking each group's spread from its own
    // people called that a gain for about one gym in eight with 10% held back; the range used here stays under 1 in 40.
    do {
        var state: UInt64 = 0x1D_2026_12_11
        func uniform() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
        let gyms = 1_000, lists = 24, perList = 300, held = 30, cost = 300.0, value = 420.0
        let usual = 0.035, ours = usual * value / (value - cost)
        var everShown = 0, everShownOwn = 0
        for _ in 0..<gyms {
            var n = [0.0, 0.0], s = n, c = n, c2 = n
            var shown = false, shownOwn = false
            for _ in 0..<lists {
                for i in 0..<perList {
                    let g = i < held ? 1 : 0
                    n[g] += 1
                    if uniform() < (g == 1 ? usual : ours) {
                        s[g] += 1
                        if g == 0 { c[0] += cost; c2[0] += cost * cost }
                    }
                }
                guard Winback.enough(n: n, s: s), let e = Estimate.cautious(n: n, s: s, c: c, c2: c2, value: value),
                      let own = Estimate.compare(n: n, s: s, c: c, c2: c2, value: value) else { continue }
                if e.lo > 0 { shown = true }
                if own.diff - (e.diff - e.lo) / e.se * own.se > 0 { shownOwn = true }
            }
            if shown { everShown += 1 }
            if shownOwn { everShownOwn += 1 }
        }
        let rateShown = Double(everShown) / Double(gyms), rateOwn = Double(everShownOwn) / Double(gyms)
        check(rateShown <= 0.025 && rateOwn >= 0.05,
              "a $300 offer that only pays for itself is ever shown as a gain for \(Format.pct(rateShown, 1)) of gyms, against \(Format.pct(rateOwn, 1)) with each group's spread taken from its own people")
    }
    // A result is called only when each group was likely to see five people back.
    var big = WinbackBook()
    for k in 0..<12 {
        var copy = r1
        copy.round = k + 1
        for i in copy.entries.indices { copy.entries[i].id = "w\(k + 1)-\(i + 1)" }
        big = big.with(copy)
        big.sent[k + 1] = WinbackSent(round: k + 1, sentAt: "2026-12-09T09:00:00", file: "f.csv", given: [:], decided: [:])
        // Everyone Ignitris chose for with an even place comes back; nobody on today's offer does.
        big.counts[k + 1] = WinbackCount(round: k + 1, countedAt: "2027-01-08T08:00:00", membersFile: "m.csv", membersSHA256: "x",
                                         back: copy.entries.enumerated().filter { !$0.element.control && $0.offset % 2 == 0 }.map(\.element.id), final: true)
    }
    if let p12 = Winback.proof(big, value: 530) {
        check(p12.enough && p12.proven && p12.gain > 0, "with enough people back a gain is proven: \(p12.gain)")
        close(p12.fee(share: 0.2), 0.2 * p12.estimate.lo * p12.estimate.nt, "and the fee is a share of the low end of the range", tol: 1e-6)
    } else { check(false, "twelve settled lists give a proof") }

    // Learning: each offer is scaled by how it did here, held close to 1 with few results.
    let learnt = Winback.learning(book, costs: costs, dues: 40)
    check(learnt.tries.reduce(0, +) == n1 && learnt.tries[0] >= r1.controls && learnt.learned.allSatisfy { $0 >= 0.25 && $0 <= 4 }, "every settled person teaches something: \(learnt.tries)")
    check(Winback.learning(free, costs: costs, dues: 40).learned == [1, 1, 1], "an unsettled list teaches nothing yet")
    var lucky = book
    lucky.counts[1]?.back = r1.entries.filter { book.given($0, in: r1) == 1 }.map(\.id)
    let l2 = Winback.learning(lucky, costs: costs, dues: 40).learned
    check(l2[1] > 2 && l2[0] < 1 && l2[2] < 1, "an offer that brings people back is expected to do so again: \(l2)")

    // The next list: nobody twice for the same leaving; someone who came back and left again can be asked again.
    let pool2 = Winback.pool(final, today: "2027-01-08", book: book)
    // Four are members again; the one who rejoined under a new account is still a member, not merely listed.
    check(pool2.listed == n1 - 5 && pool2.stillMember == 1 && pool2.candidates.allSatisfy { c in !r1.entries.contains { $0.name == c.member.name } },
          "nobody is asked twice for the same leaving: \(pool2.listed) already listed of \(n1), \(pool2.stillMember) still a member")
    var again2 = final
    if let i = again2.members.firstIndex(where: { $0.name == byNumber }) { again2.members[i].status = .ended; again2.members[i].ended = "2027-01-20" }
    again2.readAt = "2027-03-01T08:00:00"
    let pool3 = Winback.pool(again2, today: "2027-03-01", book: book)
    check(pool3.candidates.contains { $0.member.name == byNumber }, "someone who came back and left again can be asked again")
    let r2 = Winback.make(from: again2, sha256: "e", program: prog, approvalOver: 60, dues: 40, seed: "gym-1", now: local("2027-03-01T08:00:00"), book: book, calendar: cal)
    check(r2.round == 2 && r2.entries.first?.id == "w2-1" && r2.learned == learnt.learned, "the second list is numbered on, and uses what the first taught")

    // Drifting members: the same lists, for members who have stopped coming in. Success is still being a member
    // when a member list 60 days or more after the hand-over is read.
    drifting: do {
        guard let dprog = g.program("drifting") else { check(false, "the answers describe a drifting program"); break drifting }
        var older = g
        older.programs.removeAll { $0.id == "drifting" }
        check(older.program("drifting")?.rungs.map(\.cost) == dprog.rungs.map(\.cost) && !older.snapshot(now: now, calendar: cal).programs.contains { $0.id == "drifting" },
              "a gym set up before drifting lists existed can still switch them on, and they start off")
        check(dprog.rungs.map(\.cost) == [0, 20, 40] && dprog.value == 240 && dprog.current == 0 && dprog.name == "Drifting members",
              "drifting offers from the answers: \(dprog.rungs.map(\.label)), a kept member worth \(dprog.value)")
        var members: [ImportedMember] = []
        for i in 0..<400 {
            let tenure = 20 + (i * 7) % 900, idle = (i * 3) % 400
            members.append(ImportedMember(id: 1000 + i, name: "Member \(i)", email: "member\(i)@example.com", club: i % 4 == 0 ? "Eastgate" : "Riverside",
                                          status: .active, plan: "Monthly", joined: day(tenure), lastVisit: day(min(idle, tenure)), number: "D\(i)"))
        }
        members.append(ImportedMember(id: 2000, name: "On Hold", email: "hold2@example.com", status: .frozen, joined: day(400), lastVisit: day(100)))
        members.append(ImportedMember(id: 2001, name: "Never Seen", email: "never@example.com", status: .active, joined: day(400)))
        members.append(ImportedMember(id: 2002, name: "Quiet No Contact", status: .active, joined: day(400), lastVisit: day(100)))
        members.append(ImportedMember(id: 2003, name: "Gone Already", email: "gone@example.com", status: .ended, joined: day(400), lastVisit: day(100), ended: day(40)))
        let dlist = MemberRead(file: "members-dec.csv", readAt: "2026-12-09T07:55:00", system: "Mindbody", columns: [:], rows: members.count,
                               skippedNoName: 0, unreadableDates: 0, members: members)
        let dpool = Drifting.pool(dlist, today: today)
        func drifting(_ i: Int) -> Bool {
            let tenure = 20 + (i * 7) % 900, idle = min((i * 3) % 400, tenure)
            return idle >= (tenure < 90 ? 14 : 30) && idle <= 365
        }
        let expected = (0..<400).filter(drifting).count
        let farGone = (0..<400).filter { min(($0 * 3) % 400, 20 + ($0 * 7) % 900) > 365 }.count
        check(dpool.job == .drifting && dpool.former == 403 && dpool.onHold == 1 && dpool.noDate == 1 && dpool.noContact == 1
              && dpool.candidates.count == expected && dpool.tooLong == farGone,
              "who is drifting: \(dpool.candidates.count) of \(dpool.former) members, \(dpool.tooLong) not seen in over a year")
        check(dpool.candidates.allSatisfy { c in
                  let t = c.member.joined.flatMap { DayNumber.between($0, today) } ?? 999
                  return c.daysGone >= (t < 90 ? 14 : 30) && c.left == c.member.lastVisit }
              && dpool.candidates.contains { ($0.member.joined.flatMap { DayNumber.between($0, today) } ?? 999) < 90 && $0.daysGone < 30 },
              "a new member is listed after two weeks without a visit, everyone else after a month")
        check(dpool.leftOut().map(\.why) == ["on hold", "not seen in over a year", "no last visit in the file", "no email or phone"],
              "the reasons, in plain words, without those still coming in: \(dpool.leftOut().map(\.why))")
        // The starting chances: about three in four stay; new members and the longest gone less often.
        let dm = DriftModel(costs: [0, 20, 40], dues: 40)
        let fresh = dm.read(idle: 20, tenure: 40), settled = dm.read(idle: 35, tenure: 1_000), long = dm.read(idle: 150, tenure: 300)
        check(fresh.chances[0] < 0.75 && settled.chances[0] > 0.8 && long.chances[0] < 0.65 && fresh.chances[0] < fresh.chances[1] && fresh.chances[1] < fresh.chances[2],
              "who is likelier to stay: \(fresh.chances[0]), \(settled.chances[0]), \(long.chances[0])")
        check(fresh.signals.map(\.text) == ["Joined only 5 weeks ago", "Last came in 2 weeks ago"] && long.signals.map(\.text) == ["Hasn’t come in for 5 months"],
              "the reasons, in plain words: \(fresh.signals.map(\.text)) \(long.signals.map(\.text))")
        // An offer costs the gym for everyone who stays, so it is chosen only where it changes enough.
        check(WinbackModel.best(settled.chances, costs: [0, 20, 40], value: 240) == 0, "a member likely to stay anyway gets no offer")

        let d1 = Winback.make(from: dlist, sha256: sha1, program: dprog, approvalOver: 60, dues: 40, seed: "gym-1", now: now, job: .drifting, calendar: cal)
        let dn = d1.entries.count
        check(d1.kind == .drifting && d1.job == .drifting && d1.rules == .drifting && dn == expected && d1.entries.first?.id == "d1-1"
              && d1.controls == Winback.heldBack(dpool, share: 0.2, seed: "gym-1") && abs(Double(d1.controls) - 0.2 * Double(dn)) <= 3 * (0.16 * Double(dn)).squareRoot()
              && r1.job == nil && r1.kind == .winback,
              "a drifting list: \(dn) members, \(d1.controls) kept on the usual way")
        check(d1.entries.allSatisfy { e in e.chances.allSatisfy { $0 >= 5 && $0 <= 99 } } && Set(d1.entries.filter { !$0.control }.map(\.given)).count > 1,
              "chances stay sensible, and more than one offer goes out")
        let dfile = Winback.handover(d1, given: [:])
        check(dfile.hasPrefix("Name,Email,Phone,Location,Last came in,Offer,Offer worth\r\n") && Winback.fileName(d1, day: today) == "Drifting members list 1 (2026-12-09).csv",
              "the front-desk file says when each last came in")
        // Encoded, a come-back list is as it always was.
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        let wjson = String(data: try enc.encode(r1), encoding: .utf8) ?? "", djson = String(data: try enc.encode(d1), encoding: .utf8) ?? ""
        check(!wjson.contains("\"job\"") && !wjson.contains("newMinDays") && djson.contains("\"job\":\"drifting\"")
              && (try? JSONDecoder().decode(WinbackRound.self, from: Data(wjson.utf8)))?.kind == .winback,
              "a come-back list stores no job, and reads back as one")

        // Handed over, then counted. Someone a member at the first look who has left by the second did not stay.
        var dbook = WinbackBook().with(d1)
        dbook.sent[1] = WinbackSent(round: 1, sentAt: "2026-12-09T09:00:00", file: "d.csv", given: [:], decided: [:])
        check(dbook.settlesOn(d1) == "2027-02-07", "a drifting list settles 60 days on")
        let leaverNames = Set(d1.entries.enumerated().filter { $0.offset % 5 == 0 }.map(\.element.name))
        let lateLeaver = d1.entries[1].name
        func membersOn(_ readAt: String, leavers: Set<String>) -> MemberRead {
            var m = members
            for i in m.indices where leavers.contains(m[i].name) { m[i].status = .ended; m[i].ended = "2027-01-01" }
            return MemberRead(file: "later.csv", readAt: readAt, system: "Mindbody", columns: [:], rows: m.count, skippedNoName: 0, unreadableDates: 0, members: m)
        }
        guard let c1 = Winback.count(d1, book: dbook, in: membersOn("2027-01-08T08:00:00", leavers: leaverNames), sha256: "b") else {
            check(false, "a drifting list can be looked up"); break drifting
        }
        check(!c1.final && c1.back.count == dn - leaverNames.count && c1.back.contains(d1.entries[1].id), "30 days on, not settled: \(c1.back.count) still members")
        dbook.counts[1] = c1
        let early = Winback.summary(dbook, pool: nil)
        let goneEarly = d1.entries.filter { !$0.control && !c1.back.contains($0.id) }.count
        check(early.back == 0 && early.notBack == goneEarly && early.asked == dn - d1.controls - goneEarly && early.keptBack == 0,
              "before a drifting list settles, nobody has stayed yet, and who has left already shows: \(early.notBack)")
        guard let c2 = Winback.count(d1, book: dbook, in: membersOn("2027-02-08T08:00:00", leavers: leaverNames.union([lateLeaver])), sha256: "c") else {
            check(false, "and looked up again"); break drifting
        }
        check(c2.final && c2.back.count == dn - leaverNames.count - 1 && !c2.back.contains(d1.entries[1].id), "60 days on, settled: someone who left since did not stay")
        dbook.counts[1] = c2
        let late = Winback.summary(dbook, pool: nil)
        check(late.back + late.notBack == dn - d1.controls && late.back == d1.entries.filter { !$0.control && c2.back.contains($0.id) }.count && late.settled == 1,
              "once settled, everyone Ignitris chose for stayed or left")
        let dt = Winback.totals(d1, book: dbook)
        check(dt.n[0] + dt.n[1] == Double(dn) && dt.s[0] + dt.s[1] == Double(c2.back.count) && dt.mature, "the totals count who stayed")
        if let dp = Winback.proof(dbook, value: 240) {
            let leftN = Double(dn - c2.back.count)
            check(dp.enough == (min(dt.n[0], dt.n[1]) * leftN / Double(dn) >= 5), "enough is judged on the rarer outcome, leaving: \(leftN) left")
        } else { check(false, "a settled drifting list gives a proof") }
        let dl = Winback.learning(dbook, costs: [0, 20, 40], dues: 40, job: .drifting)
        check(dl.tries.reduce(0, +) == dn && dl.learned.allSatisfy { $0 >= 0.25 && $0 <= 4 }, "leaving is learned on each offer: \(dl.learned)")
        let dpool2 = Drifting.pool(dlist, today: "2027-01-20", book: dbook)
        check(dpool2.listed > 0 && !dpool2.candidates.contains { c in d1.entries.contains { $0.name == c.member.name } }, "nobody is listed twice within 90 days")
        let dpool3 = Drifting.pool(dlist, today: "2027-03-20", book: dbook)
        check(dpool3.listed == 0, "and can be listed again after")

        // As the screens read it.
        var dg = g
        if let k = dg.programs.firstIndex(where: { $0.id == "drifting" }) { dg.programs[k].on = true }
        let dsnap = dg.snapshot(now: local("2026-12-03T09:30:00"), calendar: cal)
            .withWinbacks(dbook, pool: dpool2, now: local("2027-02-08T09:00:00"), job: .drifting, calendar: cal)
        check(dsnap.programs.contains { $0.id == "drifting" && $0.status == "running" } && dsnap.people.count == dn
              && dsnap.people.allSatisfy { $0.program == "drifting" && $0.id.hasPrefix("d1-") }
              && dsnap.people.filter { $0.outcome == "joined" }.count == c2.back.count
              && dsnap.people.first { $0.id == d1.entries[1].id }?.timeline.last?.text == "Had left when the list’s result was counted.",
              "the drifting program's people and results")
        var dw = Workspace(snapshot: dsnap, clock: WallClock(dayShift: 0, calendar: cal))
        dw.apply(Recorded(seq: 1, at: now, actor: "Jordan Pike", event: .listMade(program: "drifting", round: 1, people: dn, control: d1.controls, sha256: "x")))
        check(dw.state.log.last?.what == "Made drifting list 1: \(dn) members. \(d1.controls) stay on your usual offer so the gain can be measured.",
              "the log names a drifting list: \(dw.state.log.last?.what ?? "")")
        // Both jobs on, only a drifting list out: the headline is about drifting members, and a yes on one job's
        // offers leaves the other's waiting.
        var both = dg
        if let k = both.programs.firstIndex(where: { $0.id == "winback" }) { both.programs[k].on = true }
        var outOnly = WinbackBook().with(d1)
        outOnly.sent = dbook.sent
        let bsnap = both.snapshot(now: local("2026-12-03T09:30:00"), calendar: cal)
            .withWinbacks(WinbackBook(), pool: nil, now: local("2026-12-20T09:00:00"), calendar: cal)
            .withWinbacks(outOnly, pool: nil, now: local("2026-12-20T09:00:00"), job: .drifting, calendar: cal)
        let bw = Workspace(snapshot: bsnap, clock: WallClock(dayShift: 0, calendar: cal))
        check(bw.lead?.id == "drifting" && bw.standing(bw.lead!) == .waiting, "with only a drifting list out, the headline is about it: \(bw.lead?.id ?? "-")")
        check(bw.pendingApprovals(in: "winback") == 0 && bw.pendingApprovals(in: "drifting") == bw.pendingApprovals,
              "offers waiting for a yes are counted job by job")
    }

    // As the screens read it: people, actions and the program's totals, built afresh on the stored snapshot.
    let base = g.snapshot(now: local("2026-12-03T09:30:00"), calendar: cal)
    let waitingBook = free
    let before = base.withWinbacks(waitingBook, pool: nil, now: now, calendar: cal)
    var w = Workspace(snapshot: before, clock: WallClock(dayShift: 0, calendar: cal))
    check(before.people.count == n1 && before.actions.count == n1 && before.meta.asOf == "2026-12-09T08:00:00" && base.people.isEmpty, "a list's people are added; the stored snapshot is untouched")
    check(w.pendingApprovals == needing.count && w.programs["winback"]?.status == "draft", "offers over the limit wait for a yes: \(w.pendingApprovals)")
    if let p = w.people[needing[0].id] {
        w.apply(Recorded(seq: 1, at: now, actor: "Jordan Pike", event: .approvalDecided(person: p.id, approved: false)))
        check(w.given(p) == 1 && w.pendingApprovals == needing.count - 1 && w.state.log.last?.what.contains("Declined fee waived + first month free") == true,
              "a no sends the best offer under the limit: \(w.state.log.last?.what ?? "")")
        check(w.fallbackRung(p) == r1.fallback(needing[0]), "the list and the workspace agree on that offer")
    }
    let after = base.withWinbacks(book, pool: pool2, now: local("2027-01-08T09:00:00"), calendar: cal)
    let w2 = Workspace(snapshot: after, clock: WallClock(dayShift: 0, calendar: cal))
    guard let wp = w2.programs["winback"] else { check(false, "the program is there"); break winbacks }
    check(wp.status == "running" && wp.start == "2026-12-09T09:00:00" && wp.daily?.count == 1 && wp.volume == Double(pool2.candidates.count) && wp.population.count == pool2.candidates.count,
          "the program runs from its first hand-over")
    close(w2.estimate(wp)?.diff, est.diff, "the workspace's estimate is the same proof")
    check(after.people.filter { $0.outcome == "joined" }.count == 5 && after.people.filter { $0.outcome == "lost" }.count == n1 - 5 && w2.pendingApprovals == 0
          && after.actions.allSatisfy { $0.status == "delivered" }, "everyone's result is in")
    check(after.people.first { $0.id == needing[0].id }?.approval?.status == "approved" && after.people.first { $0.id == needing[0].id }?.given == 2, "a yes is kept with what went out")
    if needing.count > 2, let late = after.people.first(where: { $0.id == needing[2].id }) {
        check(late.given == 1 && late.approval?.status == "declined" && late.timeline.contains { $0.text.contains("Nobody had said yes") }, "an offer nobody decided went out as the one under the limit")
    }
    check(wp.rungStats?.ignitris.map { $0[0] }.reduce(0, +) == t.n[0] && wp.byClub?.map(\.club) == ["Eastgate", "No location", "Riverside"].filter { c in after.people.contains { $0.club == c } },
          "results by offer and by location")

    // What Overview and Report read. A gym's own result is never a gain, a fee or "proven" from too few people.
    let wClock = WallClock(dayShift: 0, calendar: cal)
    if let p0 = w.programs["winback"], let l0 = p0.lists {
        check(w.lead?.id == "winback" && w.standing(p0) == .none && w.estimate(p0) == nil && w.fee(p0) == 0 && !w.proven(p0) && w.series(p0).isEmpty,
              "a list that waits is no result")
        check(l0.made == 1 && l0.out == 0 && l0.people == n1 && l0.kept == r1.controls && l0.asked == 0 && l0.back == 0
              && l0.toCheck == ListsSummary.ToCheck(round: 1, people: n1, kept: r1.controls, needYes: needing.count), "where a waiting list stands: \(l0.people) people, \(l0.kept) kept")
    } else { check(false, "a waiting list is summed up") }
    var out1 = free
    out1.sent[1] = book.sent[1]
    out1.counts[1] = c1
    let wOut = Workspace(snapshot: base.withWinbacks(out1, pool: nil, now: local("2026-12-20T09:00:00"), calendar: cal), clock: wClock)
    if let p1 = wOut.programs["winback"], let l1 = p1.lists {
        let igSoFar = r1.entries.filter { !$0.control && c1.back.contains($0.id) }.count
        check(wOut.standing(p1) == .waiting && wOut.estimate(p1) == nil && wOut.fee(p1) == 0 && wOut.clearSince(p1) == nil, "a list that is out is waited for, not reported")
        check(l1.out == 1 && l1.settled == 0 && l1.waiting == ListsSummary.Out(round: 1, people: n1, sent: "2026-12-09", settles: "2027-01-08", backSoFar: 4)
              && l1.back == igSoFar && l1.asked == n1 - r1.controls - igSoFar && l1.notBack == 0 && l1.keptBack == 4 - igSoFar && l1.lastSent == "2026-12-09",
              "who is with the front desk and who is back so far: \(l1.asked) and \(l1.back)")
    } else { check(false, "a list that is out is summed up") }
    if let l2 = wp.lists, let e2 = w2.estimate(wp) {
        check(w2.standing(wp) == .early && !w2.enough(wp) && !w2.proven(wp) && w2.fee(wp) == 0 && w2.series(wp).isEmpty && w2.clearSince(wp) == nil && wp.proofs?.count == 1,
              "five people back is too early to say: no gain is shown and nothing is owed")
        check(l2.settled == 1 && l2.back == 3 && l2.notBack == n1 - r1.controls - 3 && l2.asked == 0 && l2.kept == r1.controls && l2.keptBack == 2 && l2.lastCounted == "2027-01-08"
              && l2.canAsk == pool2.candidates.count, "a settled list: \(l2.back) back, \(l2.notBack) not")
        // Enough is five people likely back in the smaller group, at the rate both groups share: 5 of everyone here.
        let raw = Double(n1) * 5 / (min(e2.nt, e2.nc) * 5 / Double(n1))
        let step = raw < 1_000 ? 10.0 : 100.0
        let need = w2.peopleNeeded(wp) ?? 0
        check(Double(need) == (raw / step).rounded(.up) * step && need > n1,
              "about how many people it takes before a gain can be told from chance: \(need), with \(n1) so far")
    } else { check(false, "a settled list is summed up") }
    // Twelve short lists counted on twelve days: the result builds list by list, and is called only once enough
    // people are behind it.
    var spread = WinbackBook()
    for k in 0..<12 {
        var copy = r1
        copy.round = k + 1
        copy.entries = Array(copy.entries.prefix(20))
        for i in copy.entries.indices { copy.entries[i].id = "w\(k + 1)-\(i + 1)" }
        spread = spread.with(copy)
        spread.sent[k + 1] = WinbackSent(round: k + 1, sentAt: "2026-12-09T09:00:00", file: "f.csv", given: [:], decided: [:])
        spread.counts[k + 1] = WinbackCount(round: k + 1, countedAt: "2027-01-\(String(format: "%02d", 8 + k))T08:00:00", membersFile: "m.csv", membersSHA256: "x",
                                            back: copy.entries.enumerated().filter { !$0.element.control && $0.offset % 2 == 0 }.map(\.element.id), final: true)
    }
    let wBig = Workspace(snapshot: base.withWinbacks(spread, pool: nil, now: local("2027-01-20T09:00:00"), calendar: cal), clock: wClock)
    if let pb = wBig.programs["winback"], let proofs = pb.proofs, proofs.count == 12, let eb = wBig.estimate(pb) {
        let firstEnough = proofs.firstIndex(where: \.enough) ?? 0
        var since = 11
        while since > 0, proofs[since - 1].proven { since -= 1 }
        check(proofs.first?.enough == false && proofs.first?.proven == false && firstEnough > 0 && proofs.last?.proven == true
              && wBig.series(pb).count == proofs.filter(\.enough).count && wBig.series(pb).count == 12 - firstEnough,
              "the first lists are too few to call: a gain is shown from list \(firstEnough + 1) of 12")
        check(wBig.standing(pb) == .proven && wBig.proven(pb) && since >= firstEnough && wBig.clearSince(pb) == wClock.at(proofs[since].at) && wBig.peopleNeeded(pb) == nil,
              "proven since list \(since + 1), the start of the run of proven results that reaches today")
        close(wBig.fee(pb), 0.2 * eb.lo * eb.nt, "and the fee the screens show is a share of the low end of the range", tol: 1e-6)
        close(eb.diff, Winback.proof(spread, value: pb.value)?.estimate.diff, "the newest list-by-list result is the proof over every settled list")
        check(pb.lists?.settled == 12 && pb.lists?.people == 12 * 20, "all twelve lists are summed up")
    } else { check(false, "twelve lists give the screens a result") }
    // The sample gym is measured day by day, as it always was.
    if let intro = ws.programs["intro"], let ei = ws.estimate(intro) {
        check(ws.lead?.id == "intro" && intro.proofs == nil && ws.enough(intro) && ws.standing(intro) == (ei.isClear ? .proven : .open) && ws.peopleNeeded(intro) == nil,
              "the sample's headline program is still intro offers")
        close(ws.fee(intro), ei.fee(share: ws.meta.feeShare), "and its fee is unchanged")
    } else { check(false, "the sample has its intro result") }
    check(gymWS.lead == nil || gymWS.lead?.proofs != nil, "a gym that has only set up has no headline program it can't run from files")

    // A list set aside before it was handed over: its people can be asked again, and its number is never reused.
    var aside = WinbackBook().with(r1)
    check(Winback.pool(list1, today: today, book: aside).candidates.isEmpty && aside.numbered == 1, "people on a list that waits are not asked twice")
    aside.rounds.removeAll()
    let redo = Winback.make(from: list1, sha256: sha1, program: prog, approvalOver: 60, dues: 40, seed: "gym-1", now: now, book: aside, calendar: cal)
    check(redo.round == 2 && redo.entries.count == n1 && redo.entries.first?.id == "w2-1", "a list made after one was set aside takes the next number")
    check(Set(redo.entries.filter(\.control).map(\.name)) == Set(r1.entries.filter(\.control).map(\.name)) && redo.entries.map(\.given) == r1.entries.map(\.given),
          "making the list again can't change who is kept on your usual offer, or anyone’s offer")
    var none = prog
    none.rungs = []
    let bare = Winback.make(from: list1, sha256: sha1, program: none, approvalOver: 60, dues: 40, seed: "gym-1", now: now, calendar: cal)
    check(bare.entries.count == n1 && bare.offers.map(\.label) == ["No offer"] && bare.entries.allSatisfy { $0.given == 0 }, "a program with no offers still makes a list, of no offers")

    // A gym that left win-backs off at setup can switch them on later.
    let off = gym.snapshot(now: local("2026-12-03T09:30:00"), calendar: cal)
    check(!off.programs.contains { $0.id == "winback" } && off.withWinbacks(WinbackBook(), pool: nil, turnedOn: ["winback"], now: now, calendar: cal).programs.map(\.id) == ["intro", "saves", "winback"],
          "win-backs can be switched on after setup")

    // Stored with the ledger: the list, its hand-over and its count, each with an entry that carries its fingerprint.
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ignitris-winback-checks-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    var store: Store? = try Store(url: dir.appendingPathComponent("Ignitris.sqlite"))
    let rec = try store!.createWorkspace(name: "Riverside Strength", vertical: "fitness", kind: "live", snapshot: try enc.encode(base), dayShift: 0, now: now,
                                         read: ("members", try enc.encode(list1)), events: [.setupCompleted(business: "Riverside Strength", summary: g.summary)], actor: "Jordan Pike")
    let listData = try enc.encode(r1), sentData = try enc.encode(book.sent[1]!), countData = try enc.encode(c2)
    try store!.addRead(listData, source: "winback.list", events: [.listMade(program: "winback", round: 1, people: n1, control: r1.controls, sha256: Store.sha256(listData))],
                       actor: "Jordan Pike", at: now, workspace: rec)
    try store!.addRead(sentData, source: "winback.sent", events: [.listHandedOver(program: "winback", round: 1, people: n1, file: "Come-back list 1 (2026-12-09).csv", sha256: Store.sha256(sentData))],
                       actor: "Jordan Pike", at: now.addingTimeInterval(3600), workspace: rec)
    let finalData = try enc.encode(final)
    let (both, recs) = try store!.addReads([("members", finalData), ("winback.count", countData)],
                                           events: [.membersImported(file: final.file, members: final.members.count, rows: final.rows, sha256: Store.sha256(finalData)),
                                                    .resultsCounted(program: "winback", round: 1, back: 5, people: n1, final: true, sha256: Store.sha256(countData))],
                                           actor: "Jordan Pike", at: now.addingTimeInterval(30 * 86_400), workspace: rec)
    check(both.count == 2 && recs.count == 2 && recs.map(\.event.kind) == ["members.imported", "results.counted"], "a member list and the counts it settles land together")
    store = nil
    let reopened = try Store(url: dir.appendingPathComponent("Ignitris.sqlite"))
    let lists = try reopened.allReads(for: rec, source: "winback.list")
    let stored = try JSONDecoder().decode(WinbackRound.self, from: lists[0].1)
    check(lists.count == 1 && stored.entries == r1.entries && stored.offers == r1.offers && lists[0].0.sha256 == Store.sha256(listData), "the list comes back to the letter")
    check(try reopened.allReads(for: rec, source: "members").count == 2 && reopened.verify(rec).isIntact, "both member lists are kept, and the ledger verifies")
    var lw = Workspace(snapshot: try reopened.snapshot(for: rec).withWinbacks(book, pool: nil, now: now, calendar: cal), clock: WallClock(dayShift: 0, calendar: cal))
    lw.replay(try reopened.records(for: rec))
    let said = lw.state.log.map(\.what)
    check(said.count == 5 && said[1] == "Made come-back list 1: \(n1) former members. \(r1.controls) stay on your usual offer so the gain can be measured."
          && said[2] == "Handed over come-back list 1 as Come-back list 1 (2026-12-09).csv, with the offer for each of \(n1) people."
          && said[4] == "Counted come-back list 1: 5 of \(n1) are members again. Its result is settled.", "the log says what happened: \(said)")
    var refused = false
    do { try reopened.unsafeExecuteForChecks("UPDATE reads SET data = X'00' WHERE source = 'winback.list'") } catch { refused = true }
    check(refused, "a stored list can't be changed")
    let dropRecs = try reopened.append([.listDropped(program: "winback", round: 7)], actor: "Jordan Pike", at: now.addingTimeInterval(31 * 86_400), workspace: rec)
    lw.apply(dropRecs[0])
    let lastStored = try reopened.records(for: rec).last?.event
    let stillIntact = try reopened.verify(rec).isIntact
    check(dropRecs[0].event.kind == "list.dropped" && lw.state.log.last?.what.hasPrefix("Set come-back list 7 aside") == true
          && lastStored == .listDropped(program: "winback", round: 7) && stillIntact, "setting a list aside is in the ledger too")
} catch {
    check(false, "win-backs: \(error)")
}


print(failures == 0 ? "ALL \(passes) CHECKS PASS" : "\(failures) FAILED, \(passes) passed")
exit(failures == 0 ? 0 : 1)
