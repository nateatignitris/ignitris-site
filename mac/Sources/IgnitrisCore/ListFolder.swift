import Foundation

/// Watched-folder pickup of new member lists, plus reminders when one is due.
///
/// Results only settle when a newer member list arrives, so timely exports drive measurement. Both features are
/// opt-in and never import on their own: a detected file goes through the same "newer list" flow as a manual pick.
public enum ListFolder {
    /// Accepted member-list extensions.
    public static let kinds: Set<String> = ["csv", "tsv", "txt", "xlsx", "xls", "htm", "html"]

    public struct File: Sendable, Hashable {
        public let name: String
        public let saved: Date
        public init(name: String, saved: Date) { self.name = name; self.saved = saved }
    }

    /// Dedup key. Includes mtime so a re-saved file with the same name is offered again.
    public static func key(_ f: File) -> String { "\(f.name)|\(Int(f.saved.timeIntervalSince1970))" }

    /// Candidates newer than `after` and not yet offered, limited to the newest file's day since multi-file exports
    /// land together. Skips dotfiles and Excel lock files ("~$Members.xlsx").
    public static func fresh(_ files: [File], after: Date?, offered: Set<String>, calendar: Calendar) -> [File] {
        let new = files.filter { f in
            kinds.contains((f.name as NSString).pathExtension.lowercased()) && !f.name.hasPrefix(".") && !f.name.hasPrefix("~$")
                && (after.map { f.saved > $0 } ?? true) && !offered.contains(key(f))
        }
        guard let newest = new.map(\.saved).max() else { return [] }
        return new.filter { calendar.isDate($0.saved, inSameDayAs: newest) }.sorted { $0.name < $1.name }
    }

    /// A sent round whose window has closed and is waiting on a member list dated `from` or later.
    public struct Due: Sendable, Hashable {
        public let job: ListJob
        public let round: Int
        public let sent: String
        /// Earliest member-list day that can settle the round.
        public let from: String
        /// Dedup key for reminders.
        public var key: String { "\(job.programID)|\(round)" }
        public init(job: ListJob, round: Int, sent: String, from: String) { self.job = job; self.round = round; self.sent = sent; self.from = from }
    }

    /// Sent rounds whose window closed by `today` with no member list read since.
    /// `lastList` is `MemberRead.day` of the newest import.
    public static func due(_ books: [(ListJob, WinbackBook)], lastList: String?, today: String) -> [Due] {
        var out: [Due] = []
        for (job, book) in books {
            for r in book.rounds where book.stage(r) == .sent {
                guard let sent = book.sent[r.round], let from = book.settlesOn(r), from <= today, (lastList ?? "") < from else { continue }
                out.append(Due(job: job, round: r.round, sent: sent.sentDay, from: from))
            }
        }
        return out.sorted { ($0.from, $0.job.programID, $0.round) < ($1.from, $1.job.programID, $1.round) }
    }
}
