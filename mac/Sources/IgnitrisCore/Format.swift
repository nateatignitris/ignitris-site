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
    /// "Dec 2, 2027"
    public static func dayYear(_ d: Date) -> String { df("yMMMd").string(from: d) }
    /// "Dec 2" this year, "Dec 2, 2027" otherwise.
    public static func dayMaybeYear(_ d: Date, now: Date) -> String {
        Calendar.current.component(.year, from: d) == Calendar.current.component(.year, from: now) ? day(d) : dayYear(d)
    }
    /// "December 2, 2026"
    public static func dateFull(_ d: Date) -> String { df("yMMMMd").string(from: d) }
    /// "09:12"
    public static func clock(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }
    /// "Today 09:12", "Yesterday 17:40", "Nov 28, 14:00"
    public static func when(_ d: Date, now: Date) -> String {
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: now) { return "Today \(clock(d))" }
        if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(d, inSameDayAs: y) { return "Yesterday \(clock(d))" }
        if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(d, inSameDayAs: t) { return "Tomorrow \(clock(d))" }
        return "\(dayMaybeYear(d, now: now)), \(clock(d))"
    }
}

public extension String {
    /// First letter lower-cased, for use mid-sentence.
    var lowerFirst: String { isEmpty ? self : prefix(1).lowercased() + dropFirst() }
    var upperFirst: String { isEmpty ? self : prefix(1).uppercased() + dropFirst() }
}
