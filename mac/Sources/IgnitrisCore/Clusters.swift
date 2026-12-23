import Foundation

// A business with too many locations to draw at once is drawn in groups, each a slab with its count, that open on a
// click: by part of the country when it is in more states than fit, by state, then by area within a state (nearby
// towns together, by ZIP code), then by ZIP code within a town. Every group holds fewer than the one it is in, so
// opening groups always comes down to locations, and every location is in exactly one group at each level.

public enum Clusters {
    /// What a location brings to the grouping.
    public struct Place: Sendable, Equatable {
        /// Its state or province, "TX", or "" when not known.
        public var region: String
        public var town: String
        public var postal: String
        public init(region: String, town: String, postal: String) {
            self.region = region
            self.town = town
            self.postal = postal
        }
    }

    public enum Kind: String, Sendable { case part, state, area, zip, piece }

    public struct Cluster: Sendable, Equatable, Identifiable {
        /// Unique among the groups beside it: "part:South", "state:TX", "area:houston~katy", "zip:77002~77019", "piece:2".
        public let id: String
        public let kind: Kind
        /// "South", "Texas", "Houston area", "Houston 77002–77019", "Houston, part 2 of 3".
        public let title: String
        /// Under its slab, beside the count: "South", "TX", "Houston", "77002–77019", "Part 2".
        public let short: String
        /// Which of the places given, in their order.
        public let members: [Int]
    }

    /// The most locations drawn as slabs at once.
    public static let mostShown = 30
    /// The most groups drawn at once.
    public static let mostGroups = 24

    /// Whether this many are drawn in groups.
    public static func grouped(_ count: Int, limit: Int = mostShown) -> Bool { count > limit }

    /// The groups for these places, when there are more than `limit`; none when they fit as they are. At least two,
    /// at most `mostGroups`, each with fewer than all of them.
    public static func split(_ places: [Place], limit: Int = mostShown) -> [Cluster] {
        guard places.count > limit else { return [] }
        let regions = Dictionary(grouping: places.indices, by: { places[$0].region.uppercased() })
        if regions.count > 1 {
            if regions.count <= mostGroups {
                return regions.map { code, members in
                    Cluster(id: "state:" + code, kind: .state, title: code.isEmpty ? "Somewhere not given" : Regions.name(code) ?? code,
                            short: code.isEmpty ? "?" : code, members: members)
                }
            }
            let parts = Dictionary(grouping: places.indices, by: { part(of: places[$0].region) })
            return parts.map { name, members in Cluster(id: "part:" + name, kind: .part, title: name, short: name, members: members) }
        }
        return areas(places, limit: limit)
    }

    /// The part of the country a state is in, as the Census Bureau draws them, or "Canada".
    public static func part(of region: String) -> String {
        let code = region.uppercased()
        if code.isEmpty { return "Not given" }
        for (name, codes) in partTable where codes.contains(code) { return name }
        return Regions.name(code) ?? code
    }
    private static let partTable: [(String, Set<String>)] = [
        ("Northeast", ["CT", "ME", "MA", "NH", "RI", "VT", "NJ", "NY", "PA"]),
        ("Midwest", ["IL", "IN", "MI", "OH", "WI", "IA", "KS", "MN", "MO", "NE", "ND", "SD"]),
        ("South", ["DE", "DC", "FL", "GA", "MD", "NC", "SC", "VA", "WV", "AL", "KY", "MS", "TN", "AR", "LA", "OK", "TX"]),
        ("West", ["AZ", "CO", "ID", "MT", "NV", "NM", "UT", "WY", "AK", "CA", "HI", "OR", "WA"]),
        ("Canada", ["AB", "BC", "MB", "NB", "NL", "NS", "ON", "PE", "QC", "SK", "NT", "NU", "YT"]),
    ]

    // MARK: Within one state

    /// One state's (or one town's) locations in nearby runs: towns kept whole and in ZIP order, as few runs as
    /// hold `limit` each, evened out.
    private static func areas(_ places: [Place], limit: Int) -> [Cluster] {
        let towns = Dictionary(grouping: places.indices, by: { townKey(places[$0]) })
        if towns.count > 1 {
            // Towns in the order of their lowest ZIP code: nearby towns are next to each other.
            let order = towns.keys.sorted { a, b in
                let za = lowestZip(towns[a]!, places), zb = lowestZip(towns[b]!, places)
                return (za, a) < (zb, b)
            }
            let runs = cut(order.map { towns[$0]! }, limit: limit)
            if runs.count > 1 {
                return runs.map { run in
                    let members = run.flatMap { $0 }
                    let names = run.map { town(of: $0, places) }
                    // Named by its biggest town.
                    let biggest = zip(run, names).max { a, b in (a.0.count, b.1) < (b.0.count, a.1) }!.1
                    let keys = run.map { townKey(places[$0[0]]) }
                    return Cluster(id: "area:" + keys.first! + "~" + keys.last!, kind: .area,
                                   title: run.count == 1 ? biggest : biggest + " area", short: biggest, members: members)
                }
            }
        }
        // One town (or none given): by ZIP code, then piece by piece.
        let place = town(of: Array(places.indices), places)
        let zips = Dictionary(grouping: places.indices, by: { zip5(places[$0].postal) })
        if zips.count > 1 {
            let order = zips.keys.sorted()
            let runs = cut(order.map { zips[$0]! }, limit: limit)
            if runs.count > 1 {
                return runs.map { run in
                    let first = zip5(places[run.first![0]].postal), last = zip5(places[run.last![0]].postal)
                    let span = first.isEmpty ? "no ZIP" : first == last ? first : first + "–" + last
                    return Cluster(id: "zip:" + first + "~" + last, kind: .zip, title: place.isEmpty ? "ZIP " + span : place + " " + span,
                                   short: span, members: run.flatMap { $0 })
                }
            }
        }
        let pieces = cut(places.indices.map { [$0] }, limit: limit)
        return pieces.enumerated().map { k, run in
            Cluster(id: "piece:\(k + 1)", kind: .piece, title: (place.isEmpty ? "Part" : place + ", part") + " \(k + 1) of \(pieces.count)",
                    short: "Part \(k + 1)", members: run.flatMap { $0 })
        }
    }

    /// Runs of the groups in order, as few as hold `limit` each (a group bigger than that stands alone), at most
    /// `mostGroups`, and then as even as that many runs can be.
    private static func cut(_ groups: [[Int]], limit: Int) -> [[[Int]]] {
        guard groups.count > 1 else { return [groups] }
        let total = groups.reduce(0) { $0 + $1.count }
        func runs(_ cap: Int) -> [[[Int]]] {
            var out: [[[Int]]] = [], now: [[Int]] = [], size = 0
            for g in groups {
                if !now.isEmpty, size + g.count > cap { out.append(now); now = []; size = 0 }
                now.append(g); size += g.count
            }
            if !now.isEmpty { out.append(now) }
            return out
        }
        var cap = limit
        // Too many runs at that size: bigger runs, until they fit.
        while runs(cap).count > mostGroups, cap < total { cap += max(1, cap / 8) }
        let count = runs(cap).count
        // As even as that many can be: the smallest size that still needs no more runs.
        var lo = max(1, (total + count - 1) / count), hi = cap
        while lo < hi {
            let mid = (lo + hi) / 2
            if runs(mid).count <= count { hi = mid } else { lo = mid + 1 }
        }
        return runs(lo)
    }

    private static func townKey(_ p: Place) -> String {
        p.town.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    /// The town most of these are in, as written.
    private static func town(of members: [Int], _ places: [Place]) -> String {
        let named = members.map { places[$0].town.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let counts = Dictionary(grouping: named, by: { $0 }).mapValues(\.count)
        return counts.max { a, b in (a.value, b.key) < (b.value, a.key) }?.key ?? ""
    }

    private static func lowestZip(_ members: [Int], _ places: [Place]) -> String {
        members.map { zip5(places[$0].postal) }.filter { !$0.isEmpty }.min() ?? "~"
    }

    /// "77002" of "77002-1234"; "M5V" of a Canadian "M5V 2T6".
    private static func zip5(_ postal: String) -> String {
        let p = postal.trimmingCharacters(in: .whitespaces).uppercased()
        if let first = p.first, first.isLetter { return String(p.prefix(3)) }
        return String(p.prefix(5))
    }
}
