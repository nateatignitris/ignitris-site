import Foundation

/// Dates in a snapshot are local wall-clock times ("2026-12-01T09:12:00"). A sample workspace can be
/// moved forward by whole days so its last moment lands on today; durations never change.
public struct WallClock: Sendable {
    public let calendar: Calendar
    /// Whole days added to every date in the snapshot when it is shown.
    public let dayShift: Int

    public init(dayShift: Int = 0, calendar: Calendar = WallClock.localCalendar) {
        self.dayShift = dayShift
        self.calendar = calendar
    }

    public static var localCalendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.locale = Locale(identifier: "en_US_POSIX")
        return c
    }

    /// Parses "YYYY-MM-DD" or "YYYY-MM-DDTHH:MM[:SS]" as a local time, without the day shift.
    public func parse(_ s: String) -> Date? {
        let parts = s.split(separator: "T", maxSplits: 1).map(String.init)
        let d = parts[0].split(separator: "-").compactMap { Int($0) }
        guard d.count == 3 else { return nil }
        var t = [0, 0, 0]
        if parts.count > 1 {
            let tt = parts[1].split(separator: ":").compactMap { Int(Double($0) ?? 0) }
            for (i, v) in tt.prefix(3).enumerated() { t[i] = v }
        }
        var c = DateComponents()
        c.year = d[0]; c.month = d[1]; c.day = d[2]
        c.hour = t[0]; c.minute = t[1]; c.second = t[2]
        return calendar.date(from: c)
    }

    /// A snapshot time as shown: parsed and moved by the day shift.
    public func at(_ s: String) -> Date {
        guard let d = parse(s) else { return .distantPast }
        return addDays(d, dayShift)
    }

    public func addDays(_ d: Date, _ n: Int) -> Date {
        calendar.date(byAdding: .day, value: n, to: d) ?? d
    }

    /// Whole calendar days from a to b.
    public func daysBetween(_ a: Date, _ b: Date) -> Int {
        let sa = calendar.startOfDay(for: a), sb = calendar.startOfDay(for: b)
        return calendar.dateComponents([.day], from: sa, to: sb).day ?? 0
    }

    public func sameDay(_ a: Date, _ b: Date) -> Bool { calendar.isDate(a, inSameDayAs: b) }

    /// The shift that moves `asOf` to the most recent matching time of day at or before `now`.
    public static func shift(asOf: String, now: Date, calendar: Calendar = WallClock.localCalendar) -> Int {
        let base = WallClock(dayShift: 0, calendar: calendar)
        guard let a = base.parse(asOf) else { return 0 }
        let hms = calendar.dateComponents([.hour, .minute, .second], from: a)
        var target = calendar.date(bySettingHour: hms.hour ?? 0, minute: hms.minute ?? 0, second: hms.second ?? 0, of: now) ?? now
        if target > now { target = base.addDays(target, -1) }
        return base.daysBetween(a, target)
    }
}
