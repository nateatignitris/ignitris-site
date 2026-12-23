import Foundation

// Locations brought in as a list: a column pasted or read from a spreadsheet. Names only; the finder
// (FoundSites.swift) is what brings addresses.

public enum ClubList {
    /// The names once each, in order, without blanks or names already in `existing`. Two rows are one only when
    /// their names are the same but for capitals and spacing: a pasted list has no addresses to tell more by.
    public static func unique(_ names: [String], excluding existing: [String]) -> [String] {
        func key(_ s: String) -> String {
            s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").folding(options: .caseInsensitive, locale: nil)
        }
        var seen = Set(existing.map(key))
        return names.compactMap {
            let n = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return !n.isEmpty && seen.insert(key(n)).inserted ? n : nil
        }
    }

    /// The state a listed name ends with, "TX" of "Hill Country, TX"; nil when it ends with none.
    public static func state(in name: String) -> String? {
        guard let comma = name.lastIndex(of: ",") else { return nil }
        let code = name[name.index(after: comma)...].trimmingCharacters(in: .whitespaces).uppercased()
        return StateRules.names[code] != nil ? code : nil
    }
}

public extension GymSetup {
    /// Adds listed names, each once. A name that ends with a state ("Hill Country, TX") keeps that state, so the
    /// state's rules apply to it; it gets no made-up address.
    @discardableResult
    mutating func addClubs(_ listed: [String]) -> [String] {
        let additions = ClubList.unique(listed, excluding: locations)
        locations += additions
        for name in additions {
            guard let st = ClubList.state(in: name) else { continue }
            var p = SetupPlace(address: "")
            p.state = st
            p.country = "US"
            p.sources = [SiteSource.file.rawValue]
            places = (places ?? [:]).merging([name: p]) { _, new in new }
        }
        return additions
    }
}
