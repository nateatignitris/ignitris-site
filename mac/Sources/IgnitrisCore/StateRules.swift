import Foundation

// State rules on gym offers, as Ignitris reads the statutes. No lawyer has confirmed this reading; where it is
// unsure, it offers less.
//
// - Washington, Texas, Kentucky and New Hampshire require a health club's discounts to be written and open to every
//   prospective member (RCW 19.142.020, Tex. Occ. Code 702.402, KRS 367.920, N.H. RSA 358-I:7). Whether someone who
//   used to be a member counts as a prospective member is open in the first three, so Ignitris chooses no come-back
//   offers at locations there. New Hampshire's rule covers only people who were never members.
// - New York requires a set sentence beside any price set by an algorithm from a person's data (GBL 349-a, since
//   10 November 2025). A come-back offer Ignitris chose for one person at a New York location carries it.
//
// A location's state comes from the address it was picked with in setup. One typed by hand has none, and no rule
// can be applied to it: the app says so.

public enum StateRules {
    /// The states and DC by their postal codes.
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

    /// Where a gym's discounts must be open to everyone, and a former member may count as anyone who might join:
    /// Ignitris chooses no come-back offers there.
    public static let noWinbackOffers: Set<String> = ["WA", "TX", "KY"]

    /// The sentence a state requires beside an offer chosen from a person's data.
    public static let notices: [String: String] = ["NY": "THIS PRICE WAS SET BY AN ALGORITHM USING YOUR PERSONAL DATA"]

    /// The state in an American address written the usual way: "955 Harbor Way, Vancouver, WA", "…, WA 98660,
    /// United States" or "…, Seattle, Washington". Nil when there is none to be sure of.
    public static func state(in address: String) -> String? {
        let parts = address.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        // The first part is the street; the state is the last part that names one.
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
    /// The state a location is in, from the address it was picked with. Nil for one typed by hand.
    func state(of location: String) -> String? {
        guard let p = places?[location] else { return nil }
        if let s = p.state?.uppercased(), StateRules.names[s] != nil, p.country == nil || p.country == "US" { return s }
        if p.country != nil, p.country != "US" { return nil }
        return StateRules.state(in: p.address)
    }

    /// Locations where Ignitris chooses no come-back offers, by lower-case name, with the state each is in. A
    /// location's other names (see `clubNames`) are in it too, so a member file that writes "Gilbert" for "Life Time
    /// Gilbert" is held to the same rule.
    var noWinbackOffers: [String: String] {
        var out: [String: String] = [:]
        for (name, l) in clubNames { if let s = state(of: l), StateRules.noWinbackOffers.contains(s) { out[name] = s } }
        return out
    }

    /// The sentence each location's state requires beside an offer chosen for one person, by lower-case name and by
    /// its other names.
    var offerNotices: [String: String] {
        var out: [String: String] = [:]
        for (name, l) in clubNames { if let s = state(of: l), let n = StateRules.notices[s] { out[name] = n } }
        return out
    }

    /// Locations whose state isn't known, so no state's rules can be applied to them.
    var locationsWithoutState: [String] { locations.filter { state(of: $0) == nil } }
}
