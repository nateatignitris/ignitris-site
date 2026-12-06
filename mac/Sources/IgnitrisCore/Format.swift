import Foundation

/// Number and date wording, matching the web demo exactly: a true minus sign, no sign on a value that
/// rounds to zero, US grouping.
public enum Format {
    public static let minus = "\u{2212}"

    private static func formatter(_ d: Int) -> NumberFormatter {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.minimumFractionDigits = d
        f.maximumFractionDigits = d
        f.roundingMode = .halfEven
        return f
    }

    /// Rounds like JavaScript's toFixed/toLocaleString for the values we show (half away from zero).
    private static func rounded(_ x: Double, _ d: Int) -> Double {
        let m = pow(10, Double(d))
        return (abs(x) * m).rounded(.toNearestOrAwayFromZero) / m
    }

    /// The magnitude of n with d decimals and US grouping.
    public static func num(_ n: Double, _ d: Int = 0) -> String {
        formatter(d).string(from: NSNumber(value: rounded(n, d))) ?? "\(n)"
    }

    /// Whole number with grouping.
    public static func int(_ n: Double) -> String {
        (n < 0 && rounded(n, 0) != 0 ? minus : "") + num(n, 0)
    }

    /// The sign n will carry when shown at d decimals: none if it rounds to zero.
    public static func sign(_ n: Double, _ d: Int = 2) -> String {
        let r = rounded(n, d)
        if r == 0 { return "" }
        return n > 0 ? "+" : minus
    }

    public static func usd(_ n: Double, _ d: Int = 0) -> String {
        (n < 0 && rounded(n, d) != 0 ? minus : "") + "$" + num(n, d)
    }

    /// Dollars with an explicit sign: +$9.67, −$11.26.
    public static func usdSigned(_ n: Double, _ d: Int = 0) -> String { sign(n, d) + "$" + num(n, d) }

    /// An offer's cost: cents only when there are some.
    public static func price(_ c: Double) -> String { c.truncatingRemainder(dividingBy: 1) != 0 ? usd(c, 2) : usd(c) }

    public static func pct(_ x: Double, _ d: Int = 1) -> String { num(x * 100, d) + "%" }

    /// A difference in percentage points, signed.
    public static func pts(_ x: Double, _ d: Int = 1) -> String { sign(x * 100, d) + num(x * 100, d) + " pts" }

    public static func plural(_ n: Int, _ one: String, _ many: String) -> String {
        "\(int(Double(n))) \(n == 1 ? one : many)"
    }

    // MARK: Dates

    private static func df(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = .current
        f.setLocalizedDateFormatFromTemplate(format)
        return f
    }

    /// "Dec 2"
    public static func day(_ d: Date) -> String { df("MMMd").string(from: d) }
    /// "Dec 2", for a chart's axis and the impact range.
    public static func dayMonth(_ d: Date) -> String { day(d) }
    /// "Tue, Dec 1"
    public static func weekdayDay(_ d: Date) -> String { df("EEEMMMd").string(from: d) }
    /// "Tuesday, Dec 1"
    public static func weekdayLong(_ d: Date) -> String { df("EEEEMMMd").string(from: d) }
    /// "Tue, Dec 1, 2026"
    public static func weekdayDayYear(_ d: Date) -> String { df("EEEMMMdyyyy").string(from: d) }
    /// "Tue"
    public static func weekdayShort(_ d: Date) -> String { df("EEE").string(from: d) }
    /// "Dec 2, 2027"
    public static func dayYear(_ d: Date) -> String { df("yMMMd").string(from: d) }
    /// "Dec 2" this year, "Dec 2, 2027" otherwise.
    public static func dayMaybeYear(_ d: Date, now: Date) -> String {
        Calendar.current.component(.year, from: d) == Calendar.current.component(.year, from: now) ? day(d) : dayYear(d)
    }
    /// "December 2, 2026"
    public static func dateFull(_ d: Date) -> String { df("yMMMMd").string(from: d) }
    /// The time of day the way this Mac shows it: "9:12 AM", or "09:12" where the clock is set to 24 hours.
    /// Every time on screen goes through here, so two clocks never disagree.
    public static func clock(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = .autoupdatingCurrent
        f.timeZone = .current
        f.setLocalizedDateFormatFromTemplate("jmm")
        return f.string(from: d)
    }
    /// "today at 9:12 AM", "yesterday at 5:40 PM", "Nov 28 at 2:00 PM". Lower case, to sit inside a sentence;
    /// use `.upperFirst` where it starts a line.
    /// A time of day in the Mac's own format, such as "10:00 AM".
    public static func clock(hour: Int, minute: Int = 0) -> String {
        let d = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: hour, minute: minute)) ?? Date(timeIntervalSinceReferenceDate: 0)
        return clock(d)
    }
    /// When the day's offers go out.
    public static var sendTime: String { clock(hour: 10) }
    /// When the morning's calls should be made by.
    public static var callBy: String { clock(hour: 12) }

    public static func when(_ d: Date, now: Date) -> String {
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: now) { return "today at \(clock(d))" }
        if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(d, inSameDayAs: y) { return "yesterday at \(clock(d))" }
        if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(d, inSameDayAs: t) { return "tomorrow at \(clock(d))" }
        return "\(dayMaybeYear(d, now: now)) at \(clock(d))"
    }
    /// "Thu, Dec 3 at 9:12 AM"
    public static func weekdayTime(_ d: Date) -> String { "\(df("EEEMMMd").string(from: d)) at \(clock(d))" }
}

public extension String {
    /// First letter lower-cased, for use mid-sentence.
    var lowerFirst: String { isEmpty ? self : prefix(1).lowercased() + dropFirst() }
    var upperFirst: String { isEmpty ? self : prefix(1).uppercased() + dropFirst() }
}
