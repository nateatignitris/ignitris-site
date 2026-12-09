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

check(snapshot.programs.count == 3 && snapshot.people.count == 261 && snapshot.actions.count == 143 && snapshot.sources.count == 5,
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
    check(Format.usdSigned(e.diff, 2) == "+$9.67", "intro gain per lead reads \(Format.usdSigned(e.diff, 2))")
    check("\(Format.usdSigned(e.lo, 2)) to \(Format.usdSigned(e.hi, 2))" == "+$3.20 to +$16.14", "intro range")
    check(Format.usd(e.total) == "$92,282", "intro total \(Format.usd(e.total))")
    check(Format.usd(e.fee(share: snapshot.meta.feeShare)) == "$6,103", "intro fee")
    check(ws.clearSince(intro).map(iso) == "2026-10-30", "intro clear since")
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
check(pendingBefore == 29, "29 offers need approval, got \(pendingBefore)")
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
        check(try store!.snapshot(for: w).people.count == 261 && w.isSample, "snapshot round trip")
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

print(failures == 0 ? "ALL \(passes) CHECKS PASS" : "\(failures) FAILED, \(passes) passed")
exit(failures == 0 ? 0 : 1)
