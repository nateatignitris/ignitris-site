import Foundation

// Found locations going into a gym's list, and the names a member file may use for them.

public extension GymSetup {
    /// What adding found locations did.
    struct Added: Sendable, Equatable {
        public var added: [String] = []
        /// Already in the list: the same id, the same address or the same spot.
        public var already = 0
    }

    /// The locations already in the list, as found locations, to tell a new search's answers apart from them.
    var foundSites: [FoundSite] {
        locations.compactMap { name in
            guard let p = places?[name] else { return nil }
            // A place saved from Apple Maps' list before its listing came has only its address line: its street, town
            // and ZIP are read from that line, so the same gym found again is known to be this one.
            let line = FoundSites.fromLine(name: name, address: p.address)
            return FoundSite(id: p.siteID ?? "", name: name, street: p.street ?? (line.street.isEmpty ? GymSetup.firstPart(p.address) : line.street),
                             city: p.city ?? line.city,
                             region: p.state ?? (line.region.isEmpty ? StateRules.state(in: p.address) ?? "" : line.region),
                             postalCode: p.postalCode ?? line.postalCode,
                             country: p.country ?? "", latitude: p.latitude, longitude: p.longitude, page: p.page,
                             sources: (p.sources ?? []).compactMap(SiteSource.init(rawValue:)), sourceIDs: p.sourceIDs ?? [:],
                             aliases: p.aliases ?? [])
        }
    }

    /// The name in the list of the location a found one is, or nil when it isn't in the list yet.
    func listed(_ site: FoundSite) -> String? { listedNames([site])[site.id] }

    /// For many found locations at once: the name in the list of each one already there, by its id.
    func listedNames(_ sites: [FoundSite]) -> [String: String] {
        var pool = FoundSites.Pool()
        let have = foundSites
        for h in have { pool.add(h) }
        var out: [String: String] = [:]
        for s in sites { if let i = pool.index(of: s) { out[s.id] = pool.sites[i].name } }
        return out
    }

    /// Adds the found locations the owner chose, each once: one already in the list (the same id, address or spot)
    /// is left as it is. Each is named so it can be told from the others, and keeps its id, town, state, where it was
    /// found and its other names.
    @discardableResult
    mutating func addFound(_ chosen: [FoundSite], brand: String) -> Added {
        var result = Added()
        var all = foundSites
        var pool = FoundSites.Pool()
        for h in all { pool.add(h) }
        var names = FoundSites.NameIndex(chosen + all)
        var taken = Set(locations.map { $0.trimmed.lowercased() })
        func free(_ n: String) -> Bool { !taken.contains(n.trimmed.lowercased()) }
        for site in chosen {
            if pool.index(of: site) != nil { result.already += 1; continue }
            var name = FoundSites.listName(site, brand: brand, index: names)
            if !free(name) {
                let street = GymSetup.street(site.street)
                name = [name + Self.branch + street, name + Self.branch + site.postalCode, name + " (\(site.id.suffix(6)))"]
                    .first { free($0) && !$0.hasSuffix(Self.branch) } ?? name + " \(locations.count + 1)"
            }
            var p = SetupPlace(address: site.address, latitude: site.latitude, longitude: site.longitude)
            p.siteID = site.id
            p.street = site.street.isEmpty ? nil : site.street
            p.city = site.city.isEmpty ? nil : site.city
            p.state = site.region.isEmpty ? nil : site.region.uppercased()
            p.postalCode = site.postalCode.isEmpty ? nil : site.postalCode
            p.country = site.country.isEmpty ? nil : site.country.uppercased()
            p.sources = site.sources.map(\.rawValue)
            p.sourceIDs = site.sourceIDs.isEmpty ? nil : site.sourceIDs
            let other = FoundSites.aliases(for: site, brand: brand).filter { $0.caseInsensitiveCompare(name) != .orderedSame }
            p.aliases = other.isEmpty ? nil : other
            p.page = site.page
            p.status = site.status == .open ? nil : site.status.rawValue
            locations.append(name)
            taken.insert(name.trimmed.lowercased())
            if places == nil { places = [:] }
            places?[name] = p
            var kept = site
            kept.name = name
            all.append(kept)
            pool.add(kept)
            names.add(kept)
            result.added.append(name)
        }
        return result
    }

    /// Every name a member file may write for a location, lower case, with the location it means: each location's
    /// own name, and its other names where no other location shares them.
    var clubNames: [String: String] {
        var out: [String: String] = [:]
        for l in locations { out[l.lowercased()] = l }
        var claims: [String: Set<String>] = [:]
        for l in locations { for a in places?[l]?.aliases ?? [] { claims[a.trimmed.lowercased(), default: []].insert(l) } }
        for (a, ls) in claims where ls.count == 1 && out[a] == nil && !a.isEmpty { out[a] = ls.first! }
        return out
    }

    /// The location a member file's location column means, by its name or another of its names, ignoring case and
    /// spaces. Nil when none or more than one.
    func location(forClub club: String) -> String? {
        let key = club.trimmed.lowercased()
        if let l = clubNames[key] { return l }
        let squashed = FoundSites.words(club).joined(separator: " ")
        guard !squashed.isEmpty else { return nil }
        let hits = Set(clubNames.filter { FoundSites.words($0.key).joined(separator: " ") == squashed }.values)
        return hits.count == 1 ? hits.first : nil
    }
}
