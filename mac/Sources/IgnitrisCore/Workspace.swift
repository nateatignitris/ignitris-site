import Foundation

// A workspace is a snapshot plus everything people have done to it since: approvals, changed offers,
// program stages and settings. Those changes are events in an append-only ledger (see IgnitrisStore);
// the state below is only ever built by replaying them, so the audit trail and the app cannot disagree.

public enum Stage: String, Codable, Sendable, CaseIterable {
    case draft, pilot, proven, always

    public var label: String {
        switch self {
        case .draft: "Draft"
        case .pilot: "Pilot"
        case .proven: "Proven"
        case .always: "Always on"
        }
    }
    public var step: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// Something a person did. Stored in the ledger; never edited or removed.
public enum Event: Codable, Sendable, Hashable {
    case approvalDecided(person: String, approved: Bool)
    /// A decision taken back before the send: the offer waits for a yes again. The first decision stays in the
    /// ledger; this one is added after it.
    case approvalReopened(person: String)
    case offerChanged(person: String, given: Int, reason: String)
    case stageChanged(program: String, to: Stage)
    case settingsSaved(program: String, settings: PolicySettings)
    /// A gym finished setup. The answers themselves are in the workspace's snapshot.
    case setupCompleted(business: String, summary: String)
    /// A member file was read and stored. `sha256` is the stored read's fingerprint. `merged` counts rows that were
    /// further memberships of people already counted (nil in entries made before rows were merged).
    case membersImported(file: String, members: Int, rows: Int, sha256: String, merged: Int? = nil)
    /// A program the gym left off at setup was switched on.
    case programTurnedOn(program: String)
    /// A come-back or drifting list was made and stored: who is on it, who stays on today's offer, and each person's offer.
    /// `sha256` is the stored list's fingerprint, so the groups can't be redrawn later.
    case listMade(program: String, round: Int, people: Int, control: Int, sha256: String)
    /// A list was set aside before it was handed over: nobody was written to, and its people can go on the next
    /// list. Its stored copy stays, and its number is never used again.
    case listDropped(program: String, round: Int)
    /// The list was saved for the front desk. `sha256` fingerprints the stored record of what each person was given.
    case listHandedOver(program: String, round: Int, people: Int, file: String, sha256: String)
    /// A handed-over list was looked up in a newer member list. `final` settles its result.
    case resultsCounted(program: String, round: Int, back: Int, people: Int, final: Bool, sha256: String)

    public var kind: String {
        switch self {
        case .approvalDecided: "approval.decided"
        case .approvalReopened: "approval.reopened"
        case .offerChanged: "offer.changed"
        case .stageChanged: "program.stage"
        case .settingsSaved: "program.settings"
        case .setupCompleted: "workspace.setup"
        case .membersImported: "members.imported"
        case .programTurnedOn: "program.on"
        case .listMade: "list.made"
        case .listDropped: "list.dropped"
        case .listHandedOver: "list.handed"
        case .resultsCounted: "results.counted"
        }
    }
}

/// An event as recorded: when, by whom, and its place in the ledger.
public struct Recorded: Sendable, Hashable {
    public let seq: Int
    /// Workspace time: the snapshot's moment plus how long the workspace has been open.
    public let at: Date
    public let actor: String
    public let event: Event

    public init(seq: Int, at: Date, actor: String, event: Event) {
        self.seq = seq; self.at = at; self.actor = actor; self.event = event
    }
}

public struct Decision: Sendable, Hashable {
    public let approved: Bool
    public let by: String
    public let at: Date
}

public struct Override: Sendable, Hashable {
    public let given: Int
    public let reason: String
    public let by: String
    public let at: Date
}

public struct LogEntry: Sendable, Hashable, Identifiable {
    public let id: Int
    public let at: Date
    public let program: String?
    public let who: String
    public let what: String
}

public struct WorkspaceState: Sendable {
    public var approvals: [String: Decision] = [:]
    public var overrides: [String: Override] = [:]
    public var stages: [String: Stage] = [:]
    public var settings: [String: PolicySettings] = [:]
    public var log: [LogEntry] = []

    public init() {}
}

public struct PersonStatus: Sendable, Hashable {
    public enum Kind: String, Sendable { case waiting, open, won, lost }
    public let kind: Kind
    public let label: String
}

/// How an action stands today. "approval" becomes "scheduled" once a manager has decided.
public enum ActionStatus: String, Sendable, CaseIterable {
    case approval, scheduled, delivered, call

    public var label: String {
        switch self {
        case .approval: "Needs approval"
        case .scheduled: "Scheduled"
        case .delivered: "Given"
        case .call: "To call"
        }
    }
}

public struct ActionRow: Sendable, Identifiable {
    public let action: Action
    public let person: Person
    public let program: Program
    public let status: ActionStatus
    /// nil when no approval is needed; otherwise pending, approved or declined.
    public let approval: String?
    public let given: Int
    public let decision: Decision?
    public var id: String { action.id }
}

public struct Workspace: Sendable {
    public let snapshot: Snapshot
    public let clock: WallClock
    public private(set) var state = WorkspaceState()
    public private(set) var history: [Recorded] = []

    public let programs: [String: Program]
    public let people: [String: Person]
    public let actionByPerson: [String: Action]

    public init(snapshot: Snapshot, clock: WallClock) {
        self.snapshot = snapshot
        self.clock = clock
        programs = Dictionary(uniqueKeysWithValues: snapshot.programs.map { ($0.id, $0) })
        people = Dictionary(snapshot.people.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        actionByPerson = Dictionary(snapshot.actions.map { ($0.person, $0) }, uniquingKeysWith: { a, _ in a })
    }

    public var meta: Meta { snapshot.meta }
    /// The snapshot's moment, as shown.
    public var asOf: Date { clock.at(meta.asOf) }

    // MARK: Replaying the ledger

    public mutating func replay(_ records: [Recorded]) {
        state = WorkspaceState()
        history = []
        for r in records { apply(r) }
    }

    public mutating func apply(_ r: Recorded) {
        history.append(r)
        switch r.event {
        case let .approvalDecided(personID, approved):
            state.approvals[personID] = Decision(approved: approved, by: r.actor, at: r.at)
            if let p = people[personID], let prog = programs[p.program] {
                let offer = prog.rungs[safe: p.given]?.label.lowercased() ?? "the offer"
                let what = approved
                    ? "Approved \(offer) for \(p.name)."
                    : "Declined \(offer) for \(p.name). \(fallbackText(p, prog))"
                log(r, program: prog.id, what: what)
            }
        case let .approvalReopened(personID):
            state.approvals[personID] = nil
            if let p = people[personID], let prog = programs[p.program] {
                log(r, program: prog.id, what: "Took back the decision on \(p.name)’s offer. It waits for a yes again.")
            }
        case let .offerChanged(personID, given, reason):
            state.overrides[personID] = Override(given: given, reason: reason, by: r.actor, at: r.at)
            if let p = people[personID], let prog = programs[p.program] {
                let offer = prog.rungs[safe: given]?.label.lowercased() ?? "another offer"
                log(r, program: prog.id, what: "Changed \(p.name)’s offer to \(offer). Reason: \(reason)")
            }
        case let .stageChanged(programID, to):
            state.stages[programID] = to
            if let prog = programs[programID] {
                let what: String
                switch to {
                case .always: what = "Switched \(prog.name) to always on. \(Int(settings(prog).control))% of \(prog.people) stay on your usual offer so the result stays measured."
                case .pilot: what = "Approved the \(prog.name) pilot."
                default: what = "Moved \(prog.name) to \(to.label.lowercased())."
                }
                log(r, program: programID, what: what)
            }
        case let .settingsSaved(programID, s):
            let before = programs[programID].map { settings($0) }
            state.settings[programID] = s
            if let prog = programs[programID] {
                log(r, program: programID, what: settingsChangeText(prog, before: before, after: s))
            }
        case let .setupCompleted(_, summary):
            log(r, program: nil, what: summary)
        case let .membersImported(file, members, rows, _, merged):
            let more = merged ?? 0, skipped = rows - members - more
            log(r, program: nil, what: "Imported \(Format.plural(members, "member", "members")) from \(file)."
                + (more > 0 ? " \(Format.plural(more, "row was another membership", "rows were other memberships")) of someone already counted." : "")
                + (skipped > 0 ? " \(Format.plural(skipped, "row was", "rows were")) skipped for having no name." : ""))
        case let .programTurnedOn(programID):
            log(r, program: programID, what: "Switched on \((programs[programID]?.name ?? GymSetup.info(programID).name).lowercased()).")
        case let .listMade(programID, round, people, control, _):
            let drifting = programID == Drifting.programID
            log(r, program: programID, what: "Made \(Self.listName(programID)) \(round): "
                + "\(drifting ? Format.plural(people, "member", "members") : Format.plural(people, "former member", "former members")). "
                + "\(Format.plural(control, "stays", "stay")) on your usual offer so the gain can be measured.")
        case let .listDropped(programID, round):
            log(r, program: programID, what: "Set \(Self.listName(programID)) \(round) aside before it was handed over. Nobody on it was written to, and they can go on the next list.")
        case let .listHandedOver(programID, round, people, file, _):
            log(r, program: programID, what: "Handed over \(Self.listName(programID)) \(round) as \(file), with the offer for each of \(Format.plural(people, "person", "people")).")
        case let .resultsCounted(programID, round, back, people, final, _):
            let are = programID == Drifting.programID ? "are still members" : "are members again"
            log(r, program: programID, what: final
                ? "Counted \(Self.listName(programID)) \(round): \(Format.int(Double(back))) of \(Format.int(Double(people))) \(are). Its result is settled."
                : "Looked up \(Self.listName(programID)) \(round) in a newer member list: \(Format.int(Double(back))) of \(Format.int(Double(people))) \(are) so far.")
        }
    }

    /// "come-back list" or "drifting list", for the log.
    static func listName(_ programID: String) -> String { programID == Drifting.programID ? "drifting list" : "come-back list" }

    private mutating func log(_ r: Recorded, program: String?, what: String) {
        state.log.append(LogEntry(id: r.seq, at: r.at, program: program, who: r.actor, what: what))
    }

    private func fallbackText(_ p: Person, _ prog: Program) -> String {
        let k = fallbackRung(p)
        let label = prog.rungs[safe: k]?.label.lowercased() ?? "no offer"
        return "\(p.name.split(separator: " ").first.map(String.init) ?? "They") will get \(label) instead."
    }

    private func settingsChangeText(_ prog: Program, before: PolicySettings?, after s: PolicySettings) -> String {
        guard let b = before else { return "Saved settings for \(prog.name)." }
        var parts: [String] = []
        if b.value != s.value { parts.append("value of a \(prog.successNoun) \(Format.usd(b.value)) → \(Format.usd(s.value))") }
        if b.maxRung != s.maxRung { parts.append("most generous offer: \(prog.rungs[safe: s.maxRung]?.label.lowercased() ?? "none")") }
        if b.approval != s.approval { parts.append("approval needed over \(Format.usd(s.approval))") }
        if b.budget != s.budget { parts.append("monthly budget \(s.budget > 0 ? Format.usd(s.budget) : "no limit")") }
        if b.control != s.control { parts.append("comparison group \(Int(b.control))% → \(Int(s.control))%") }
        return parts.isEmpty ? "Saved \(prog.name) settings with no changes." : "Changed \(prog.name): " + parts.joined(separator: "; ") + "."
    }

    // MARK: Programs

    public func stage(_ prog: Program) -> Stage {
        if let s = state.stages[prog.id] { return s }
        return prog.status == "running" ? .pilot : (Stage(rawValue: prog.status) ?? .draft)
    }

    public func defaults(_ prog: Program) -> PolicySettings {
        Policy.defaults(for: prog, stage: stage(prog), approvalOver: meta.approvalOver, budgets: meta.budgets)
    }

    public func settings(_ prog: Program) -> PolicySettings { state.settings[prog.id] ?? defaults(prog) }

    public func simulate(_ prog: Program) -> Simulation { Policy.simulate(prog, settings(prog)) }

    /// The comparison so far. For a program proven list by list it is the newest of its list-by-list results, which
    /// are already made safe for small groups.
    public func estimate(_ prog: Program) -> Estimate? {
        if let proofs = prog.proofs { return proofs.last?.estimate }
        return prog.estimate(clock: WallClock(dayShift: 0, calendar: clock.calendar))
    }

    /// Whether there are enough results yet for the range around the estimate to mean anything. A program measured
    /// daily has no estimate at all before then.
    public func enough(_ prog: Program) -> Bool {
        if let proofs = prog.proofs { return proofs.last?.enough ?? false }
        return estimate(prog) != nil
    }

    /// Proven: enough results, and the whole likely range above zero.
    public func proven(_ prog: Program) -> Bool { enough(prog) && estimate(prog)?.isClear == true }

    /// How far a program's result has come, in the five steps the screens tell apart.
    public func standing(_ prog: Program) -> Standing {
        guard let e = estimate(prog) else { return (prog.lists?.out ?? 0) > 0 ? .waiting : .none }
        guard enough(prog) else { return .early }
        return e.isClear ? .proven : .open
    }

    /// Ignitris's fee so far for a program. Nothing unless its gain is proven.
    public func fee(_ prog: Program) -> Double { proven(prog) ? (estimate(prog)?.fee(share: meta.feeShare) ?? 0) : 0 }

    /// The program the headline numbers are about: intro offers where they have a result, else the first program
    /// that has one, else a program that is read from the gym's own lists and has no result yet, the one with a
    /// list out first. A gym that has set
    /// itself up has none until one of its programs is running: the others can't run from files.
    public var lead: Program? {
        if let intro = programs["intro"], estimate(intro) != nil { return intro }
        // Of the programs read from the gym's own lists, the one furthest along: a list out, then a list made.
        let listed = snapshot.programs.filter { $0.proofs != nil }
        return snapshot.programs.first { estimate($0) != nil }
            ?? listed.first { ($0.lists?.out ?? 0) > 0 } ?? listed.first { ($0.lists?.made ?? 0) > 0 } ?? listed.first
            ?? (snapshot.setup == nil ? programs["intro"] : nil)
    }

    /// For a program proven list by list whose result is still from too few people: about how many people its
    /// lists need before a gain can be told from chance, at the rate people have come back so far. Nil when it is
    /// not such a program, or nobody has come back yet.
    public func peopleNeeded(_ prog: Program) -> Int? {
        guard prog.proofs != nil, let e = estimate(prog), !enough(prog) else { return nil }
        return Winback.peopleNeeded(e)
    }

    /// The running estimate with dates as shown. For a program proven list by list: one point each time a list's
    /// result settled, from the first with enough results to mean anything.
    public func series(_ prog: Program) -> [(date: Date, estimate: Estimate)] {
        if let proofs = prog.proofs { return proofs.filter(\.enough).map { (clock.at($0.at), $0.estimate) } }
        let base = WallClock(dayShift: 0, calendar: clock.calendar)
        return prog.runningSeries(asOf: meta.asOf, clock: base).map { (clock.addDays($0.date, clock.dayShift), $0.estimate) }
    }

    public func start(_ prog: Program) -> Date? { prog.start.map { clock.at($0) } }
    public func clearSince(_ prog: Program) -> Date? { prog.clearSince.map { clock.at($0) } }

    public func pilotDays(_ prog: Program) -> Int {
        guard let s = prog.start, let a = clock.parse(s), let b = clock.parse(meta.asOf) else { return 0 }
        return clock.daysBetween(a, b)
    }

    public enum Clear: Sendable, Hashable { case date(Date, days: Int), sends(Int) }

    /// When the result is likely to clear zero at today's settings.
    public func likelyClear(_ prog: Program) -> Clear? {
        let sim = simulate(prog)
        guard sim.need.isFinite else { return nil }
        if let s = sim.sends(volume: prog.volume) { return .sends(Int(s.rounded(.up))) }
        guard let d = sim.days(volume: prog.volume) else { return nil }
        let days = Int(d.rounded(.up))
        return .date(clock.addDays(start(prog) ?? asOf, days), days: days)
    }

    /// Come-back emails go out on the first Tuesday of the month, at 10:00.
    public var nextSend: Date {
        let cal = clock.calendar
        var c = cal.dateComponents([.year, .month], from: asOf)
        c.month = (c.month ?? 1) + 1; c.day = 1; c.hour = 10
        var d = cal.date(from: c) ?? asOf
        while cal.component(.weekday, from: d) != 3 { d = clock.addDays(d, 1) }
        return d
    }

    // MARK: People and actions

    public func approval(of p: Person) -> String? {
        guard let a = p.approval else { return nil }
        if a.status != "pending" { return a.status }
        if let d = state.approvals[p.id] { return d.approved ? "approved" : "declined" }
        return "pending"
    }

    /// The best offer under the approval limit: what goes out when a manager says no, or nobody decides.
    public func fallbackRung(_ p: Person) -> Int {
        guard let prog = programs[p.program] else { return 0 }
        var best = 0, bv = -Double.infinity
        for (k, r) in prog.rungs.enumerated() where r.cost <= meta.approvalOver && k < p.chances.count {
            let v = p.chances[k] / 100 * (prog.value - r.cost)
            if v > bv + 1e-9 { bv = v; best = k }
        }
        return best
    }

    public func given(_ p: Person) -> Int {
        if let o = state.overrides[p.id] { return o.given }
        if approval(of: p) == "declined" { return fallbackRung(p) }
        return p.given
    }

    public func status(_ p: Person) -> PersonStatus {
        switch p.outcome {
        case "waiting": return PersonStatus(kind: .waiting, label: "No offer yet")
        case "open":
            let a = actionByPerson[p.id]
            if let a, a.status == "approval", approval(of: p) == "pending" { return PersonStatus(kind: .open, label: "Waiting for approval") }
            if let a, a.status == "approval" || a.status == "scheduled" { return PersonStatus(kind: .open, label: "Goes out at \(Format.sendTime)") }
            if p.program == "intro" { return PersonStatus(kind: .open, label: "Offer out") }
            if p.timeline.contains(where: { $0.text.contains("Accepted the offer") || $0.text.contains("Decided to stay") }) {
                return PersonStatus(kind: .open, label: "Stayed so far")
            }
            return PersonStatus(kind: .open, label: p.channel == "call" ? "On the call list" : "Offer made")
        case "joined": return PersonStatus(kind: .won, label: "Joined")
        case "kept": return PersonStatus(kind: .won, label: "Stayed")
        case "lost": return PersonStatus(kind: .lost, label: "Didn’t join")
        case "left": return PersonStatus(kind: .lost, label: "Left")
        default: return PersonStatus(kind: .open, label: p.outcome.capitalized)
        }
    }

    /// Staff can change an offer until it has gone out.
    public func canChange(_ p: Person) -> Bool {
        guard p.isIgnitris else { return false }
        if p.outcome == "waiting" { return true }
        guard let a = actionByPerson[p.id] else { return false }
        return ["approval", "scheduled", "call"].contains(a.status)
    }

    public var actionRows: [ActionRow] {
        snapshot.actions.compactMap { a in
            guard let p = people[a.person], let prog = programs[a.program] else { return nil }
            let ap = approval(of: p)
            var st = ActionStatus(rawValue: a.status) ?? .scheduled
            if st == .approval, ap != "pending" { st = .scheduled }
            return ActionRow(action: a, person: p, program: prog, status: st, approval: ap, given: given(p),
                             decision: a.status == "approval" && ap != "pending" ? state.approvals[p.id] : nil)
        }
    }

    public var pendingApprovals: Int { actionRows.filter { $0.status == .approval }.count }

    /// Offers waiting for a yes in one program only.
    public func pendingApprovals(in program: String) -> Int {
        actionRows.filter { $0.status == .approval && $0.program.id == program }.count
    }

    /// Program change history: the snapshot's own entries, then what people did in this app.
    public func changes(_ prog: Program) -> [LogEntry] {
        // Snapshot entries get negative ids, unique across programs (ledger entries use their positive seq).
        let k = snapshot.programs.firstIndex { $0.id == prog.id } ?? 0
        let base = (prog.changes ?? []).enumerated().map { i, c in
            LogEntry(id: -(k + 1) * 100_000 - i, at: clock.at(c.t), program: prog.id, who: c.who, what: c.what)
        }
        return base + state.log.filter { $0.program == prog.id }
    }
}

public extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
