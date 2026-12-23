import Foundation

// US states and Canadian provinces as a gym's website names them in its addresses ("il", "illinois", "new-york"),
// with a point near the middle of each: enough to look near the owner first. Not for anything that needs a border.

public enum Regions {
    /// Two-letter code → (name, latitude, longitude).
    static let table: [String: (name: String, lat: Double, lng: Double)] = [
        "AL": ("Alabama", 32.8, -86.8), "AK": ("Alaska", 61.4, -150.0), "AZ": ("Arizona", 33.7, -111.9),
        "AR": ("Arkansas", 34.9, -92.4), "CA": ("California", 36.1, -119.7), "CO": ("Colorado", 39.1, -105.3),
        "CT": ("Connecticut", 41.6, -72.7), "DE": ("Delaware", 39.3, -75.5), "DC": ("District of Columbia", 38.9, -77.0),
        "FL": ("Florida", 27.8, -81.7), "GA": ("Georgia", 33.0, -83.6), "HI": ("Hawaii", 21.1, -157.5),
        "ID": ("Idaho", 44.2, -114.5), "IL": ("Illinois", 40.3, -89.0), "IN": ("Indiana", 39.8, -86.3),
        "IA": ("Iowa", 42.0, -93.2), "KS": ("Kansas", 38.5, -96.7), "KY": ("Kentucky", 37.7, -84.7),
        "LA": ("Louisiana", 31.2, -91.9), "ME": ("Maine", 44.7, -69.4), "MD": ("Maryland", 39.1, -76.8),
        "MA": ("Massachusetts", 42.2, -71.5), "MI": ("Michigan", 43.3, -84.5), "MN": ("Minnesota", 45.7, -93.9),
        "MS": ("Mississippi", 32.7, -89.7), "MO": ("Missouri", 38.5, -92.3), "MT": ("Montana", 46.9, -110.5),
        "NE": ("Nebraska", 41.1, -98.3), "NV": ("Nevada", 38.3, -117.1), "NH": ("New Hampshire", 43.5, -71.6),
        "NJ": ("New Jersey", 40.3, -74.5), "NM": ("New Mexico", 34.8, -106.2), "NY": ("New York", 42.2, -74.9),
        "NC": ("North Carolina", 35.6, -79.8), "ND": ("North Dakota", 47.5, -99.8), "OH": ("Ohio", 40.4, -82.8),
        "OK": ("Oklahoma", 35.6, -96.9), "OR": ("Oregon", 44.6, -122.1), "PA": ("Pennsylvania", 40.6, -77.2),
        "RI": ("Rhode Island", 41.7, -71.5), "SC": ("South Carolina", 33.9, -80.9), "SD": ("South Dakota", 44.3, -99.4),
        "TN": ("Tennessee", 35.7, -86.7), "TX": ("Texas", 31.1, -97.6), "UT": ("Utah", 40.2, -111.9),
        "VT": ("Vermont", 44.0, -72.7), "VA": ("Virginia", 37.8, -78.2), "WA": ("Washington", 47.4, -121.5),
        "WV": ("West Virginia", 38.5, -81.0), "WI": ("Wisconsin", 44.3, -89.6), "WY": ("Wyoming", 42.8, -107.3),
        "PR": ("Puerto Rico", 18.2, -66.5),
        "AB": ("Alberta", 53.9, -116.6), "BC": ("British Columbia", 49.3, -123.1), "MB": ("Manitoba", 49.9, -97.1),
        "NB": ("New Brunswick", 46.2, -66.2), "NL": ("Newfoundland and Labrador", 47.6, -52.7),
        "NS": ("Nova Scotia", 44.7, -63.6), "ON": ("Ontario", 43.7, -79.4), "PE": ("Prince Edward Island", 46.3, -63.1),
        "QC": ("Quebec", 45.5, -73.6), "SK": ("Saskatchewan", 52.1, -106.7),
    ]

    private static let byName: [String: String] = {
        var out: [String: String] = [:]
        for (code, r) in table { out[r.name.lowercased()] = code }
        return out
    }()

    /// The region a word of a page address stands for: "il", "illinois", "new-york", "district-of-columbia". Nil for
    /// anything else, including town names.
    public static func code(slug: String) -> String? {
        let s = slug.lowercased().replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").trimmed
        if s.count == 2, table[s.uppercased()] != nil { return s.uppercased() }
        return byName[s]
    }

    /// The region a location page's address points to, when it says: "/locations/il/…", "/gyms/addison-il".
    public static func code(inPage page: String) -> String? {
        guard let u = URL(string: page) else { return nil }
        let segs = u.path.split(separator: "/").map(String.init)
        for s in segs.dropLast() { if let c = code(slug: s) { return c } }
        if let last = segs.last {
            let words = last.split(separator: "-")
            if words.count > 1, let w = words.last, w.count == 2, let c = code(slug: String(w)) { return c }
        }
        return nil
    }

    public static func point(_ code: String) -> (Double, Double)? { table[code].map { ($0.lat, $0.lng) } }
    public static func name(_ code: String) -> String? { table[code]?.name }

    /// A rough point for the Mac's time zone, when nothing better is known about where the owner is.
    public static func point(timeZone id: String) -> (Double, Double)? {
        let zones: [String: (Double, Double)] = [
            "America/New_York": (40.7, -74.0), "America/Detroit": (42.3, -83.0), "America/Indiana/Indianapolis": (39.8, -86.2),
            "America/Kentucky/Louisville": (38.3, -85.8), "America/Chicago": (41.9, -87.6), "America/Denver": (39.7, -105.0),
            "America/Boise": (43.6, -116.2), "America/Phoenix": (33.4, -112.1), "America/Los_Angeles": (34.1, -118.2),
            "America/Anchorage": (61.2, -149.9), "Pacific/Honolulu": (21.3, -157.9), "America/Puerto_Rico": (18.4, -66.1),
            "America/Toronto": (43.7, -79.4), "America/Vancouver": (49.3, -123.1), "America/Edmonton": (53.5, -113.5),
            "America/Winnipeg": (49.9, -97.1), "America/Halifax": (44.6, -63.6), "America/Regina": (50.4, -104.6),
            "America/St_Johns": (47.6, -52.7), "America/Mexico_City": (19.4, -99.1), "Europe/London": (51.5, -0.1),
            "Europe/Dublin": (53.3, -6.3), "Australia/Sydney": (-33.9, 151.2), "Australia/Melbourne": (-37.8, 145.0),
            "Pacific/Auckland": (-36.8, 174.8),
        ]
        return zones[id]
    }
}
