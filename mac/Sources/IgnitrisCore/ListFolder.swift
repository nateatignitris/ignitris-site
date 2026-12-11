import Foundation

/// Picking up the next member list from a folder the gym chose, and saying when one is due.
///
/// A list's result is known only once a newer member list shows who came back, so the next list arriving on time
/// is what keeps the proof moving. Both are off until the gym turns them on, and neither brings anything in by
/// itself: a file found in the folder opens the same "newer list" check as one chosen by hand.
public enum ListFolder {
    /// The kinds of file a member list comes as.
    public static let kinds: Set<String> = ["csv", "tsv", "txt", "xlsx", "xls", "htm", "html"]

    /// A file in the folder: its name and when it was last saved.
    public struct File: Sendable, Hashable {
        public let name: String
        public let saved: Date
        public init(name: String, saved: Date) { self.name = name; self.saved = saved }
    }

    /// How a file is remembered once offered: its name and when it was saved, so the same name saved again is new.
    public static func key(_ f: File) -> String { "\(f.name)|\(Int(f.saved.timeIntervalSince1970))" }

    /// The files to offer as a newer member list: of a kind Ignitris reads, saved after the member list already in,
    /// not offered before, and saved the same day as the newest of them, since a system that exports a list as
    /// several files gives them together. Hidden files and Excel's lock files ("~$Members.xlsx") are never lists.
    public static func fresh(_ files: [File], after: Date?, offered: Set<String>, calendar: Calendar) -> [File] {
        let new = files.filter { f in
            kinds.contains((f.name as NSString).pathExtension.lowercased()) && !f.name.hasPrefix(".") && !f.name.hasPrefix("~$")
                && (after.map { f.saved > $0 } ?? true) && !offered.contains(key(f))
        }
        guard let newest = new.map(\.saved).max() else { return [] }
        return new.filter { calendar.isDate($0.saved, inSameDayAs: newest) }.sorted { $0.name < $1.name }
    }

    /// A handed-over list that has had its days, waiting for a member list from that day or later to count it.
    public struct Due: Sendable, Hashable {
        public let job: ListJob
        public let round: Int
        /// The day it went to the front desk.
        public let sent: String
        /// The first day a member list can settle it.
        public let from: String
        /// How a reminder is remembered once given.
        public var key: String { "\(job.programID)|\(round)" }
        public init(job: ListJob, round: Int, sent: String, from: String) { self.job = job; self.round = round; self.sent = sent; self.from = from }
    }

    /// The lists waiting on a newer member list: handed over, their days up by `today`, and none read since.
    /// `lastList` is the day the newest member list stands for (`MemberRead.day`).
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
