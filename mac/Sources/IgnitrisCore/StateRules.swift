import Foundation

// State-level constraints on personalized gym offers. Our own reading of the statutes, not legal review;
// ambiguity resolves toward offering less.
//
// - WA, TX, KY, NH require health-club discounts to be written and available to every prospective member
//   (RCW 19.142.020, Tex. Occ. Code 702.402, KRS 367.920, N.H. RSA 358-I:7). Whether former members count as
//   prospective is unsettled in WA/TX/KY, so win-back offers are disabled there. NH's rule covers never-members only.
// - NY GBL 349-a (effective 2025-11-10) mandates a disclosure beside any algorithmic personalized price; NY
//   win-back offers carry it.
//
// State is derived from the setup place-picker address. Hand-typed locations have no state and get no rules;
// the UI flags them.

public enum StateRules {
    /// USPS code to name, 50 states plus DC.
    public static let names: [String: String] = [
        "AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas", "CA": "California", "CO": "Colorado",
        "CT": "Connecticut", "DE": "Delaware", "DC": "District of Columbia", "FL": "Florida", "GA": "Georgia",
        "HI": "Hawaii", "ID": "Idaho", "IL": "Illinois", "IN": "Indiana", "IA": "Iowa", "KS": "Kansas", "KY": "Kentucky",
        "LA": "Louisiana", "ME": "Maine", "MD": "Maryland", "MA": "Massachusetts", "MI": "Michigan", "MN": "Minnesota",
        "MS": "Mississippi", "MO": "Missouri", "MT": "Montana", "NE": "Nebraska", "NV": "Nevada", "NH": "New Hampshire",
        "NJ": "New Jersey", "NM": "New Mexico", "NY": "New York", "NC": "North Carolina", "ND": "North Dakota",
        "OH": "Ohio", "OK": "Oklahoma", "OR": "Oregon", "PA": "Pennsylvania", "RI": "Rhode Island",
        "SC": "South Carolina", "SD": "South Dakota", "TN": "Tennessee", "TX": "Texas", "UT": "Utah", "VT": "Vermont",
        "VA": "Virginia", "WA": "Washington", "WV": "West Virginia", "WI": "Wisconsin", "WY": "Wyoming",
    ]

    /// States where win-back offers are disabled; see header.
    public static let noWinbackOffers: Set<String> = ["WA", "TX", "KY"]

    /// Mandatory disclosure text for algorithmic personalized prices.
    public static let notices: [String: String] = ["NY": "THIS PRICE WAS SET BY AN ALGORITHM USING YOUR PERSONAL DATA"]

    /// Extracts the state from "…, Vancouver, WA", "…, WA 98660, United States" or "…, Seattle, Washington".
    /// Nil when ambiguous.
    public static func state(in address: String) -> String? {
        let parts = address.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        // Skip the street; scan from the end so a trailing country doesn't shadow the state.
        for part in parts.dropFirst().reversed() {
            var words = part.split(whereSeparator: \.isWhitespace).map(String.init)
            if let last = words.last, last.range(of: #"^\d{5}(-\d{4})?$"#, options: .regularExpression) != nil { words.removeLast() }
            guard !words.isEmpty else { continue }
            if words.count == 1, words[0].count == 2, words[0] == words[0].uppercased(), names[words[0]] != nil { return words[0] }
            let said = words.joined(separator: " ").lowercased()
            if let hit = names.first(where: { $0.value.lowercased() == said }) { return hit.key }
        }
        return nil
    }

    /// "Washington", "Washington or Texas", "Washington, Texas or Kentucky".
    public static func list(_ codes: [String]) -> String {
        let n = codes.map { names[$0] ?? $0 }
        guard n.count > 1 else { return n.first ?? "" }
        return n.dropLast().joined(separator: ", ") + " or " + n[n.count - 1]
    }
}

public extension GymSetup {
    /// Nil for hand-typed locations.
    func state(of location: String) -> String? {
        places?[location].flatMap { StateRules.state(in: $0.address) }
    }

    /// Lower-cased location name to state code, for locations with win-back disabled.
    var noWinbackOffers: [String: String] {
        var out: [String: String] = [:]
        for l in locations { if let s = state(of: l), StateRules.noWinbackOffers.contains(s) { out[l.lowercased()] = s } }
        return out
    }

    /// Lower-cased location name to required disclosure.
    var offerNotices: [String: String] {
        var out: [String: String] = [:]
        for l in locations { if let s = state(of: l), let n = StateRules.notices[s] { out[l.lowercased()] = n } }
        return out
    }

    /// Locations with no known state, so no rules apply.
    var locationsWithoutState: [String] { locations.filter { state(of: $0) == nil } }
}
