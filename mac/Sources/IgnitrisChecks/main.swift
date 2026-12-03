import Foundation
import IgnitrisCore
import IgnitrisStore

// Ignitris checks. Run with `swift run IgnitrisChecks` from mac/.
//  1. Every number the Mac app computes matches the web demo's own code (Tests/reference.json,
//     made by Tools/make_reference.mjs from demo/dashboard.js), to 1e-9.
//  2. Wording of numbers and dates.
//  3. Workspace rules: approvals, declines, overrides, stages.
//  4. Storage: the ledger chains, refuses edits, detects tampering, survives reopening; backups work.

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
    if let prog = ws.programs[b.program] {
        check((prog.rungs[safe: ws.given(b)]?.cost ?? .infinity) <= snapshot.meta.approvalOver, "the fallback is within the approval limit")
    }
    check(ws.status(a).label == "Goes out at 10:00", "approved person's status reads \(ws.status(a).label)")
    ws.apply(rec(.offerChanged(person: b.id, given: 0, reason: "Asked for no offer")))
    check(ws.given(b) == 0, "an override wins")
    if let intro = ws.programs["intro"] {
        ws.apply(rec(.stageChanged(program: "intro", to: .always)))
        check(ws.stage(intro) == .always && ws.settings(intro).control == 10, "always on keeps 10% on today's rule")
    }
    check(ws.state.log.count == 4, "every change is in the log: \(ws.state.log.count)")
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

print(failures == 0 ? "ALL \(passes) CHECKS PASS" : "\(failures) FAILED, \(passes) passed")
exit(failures == 0 ? 0 : 1)
