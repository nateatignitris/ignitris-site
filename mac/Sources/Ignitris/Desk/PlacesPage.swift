import SwiftUI
import IgnitrisCore

/// The gym's own locations beside each other, and the way to look up any others.
struct PlacesPage: View {
    @Environment(AppModel.self) private var model
    let desk: GymDesk
    /// The location picked on the drawing, and the one the pointer is on in the table. Either is marked in both.
    @State private var lit: String?
    @State private var over: String?

    enum By: Hashable { case share, name, inactive, canceled, back }
    @State private var by = By.share

    private var span: (from: String, to: String) { (desk.since(90), desk.today) }

    var body: some View {
        DeskPage(title: "Locations", under: "From your member list of \(DailyWords.long(desk.read.day)). Click a number to see the people.") {
            Button("Find locations") { model.openFinder() }.buttonStyle(PaperButton(kind: .alt, small: true)).fixedSize().disabled(!model.canOpenFinder).help("Look up any gym’s locations").uiTarget("desk:look up")
            if desk.tallies.count > 2 {
                PaperPicker(name: "Sort by", options: [(By.share, "Highest share inactive"), (.inactive, "Most inactive"), (.canceled, "Most canceled lately"), (.back, "Highest share back"), (.name, "By name")], choice: $by, fill: false, small: true)
            }
        } content: {
            if desk.pool.clubs.count > 1 {
                map
                table
                counted
            } else {
                Text(desk.pool.clubs.isEmpty ? "Your member list doesn’t say who belongs to which location. Export it with a location column to compare them." : "Your member list has one location, \(desk.pool.clubs[0]).")
                    .paper(15, .regular, Paper.second, leading: 3).fixedSize(horizontal: false, vertical: true)
                table
                counted
            }
            lookup
        }
    }

    // MARK: Drawn

    private var map: some View {
        let own = desk.tallies.filter { !$0.club.isEmpty }
        return VStack(alignment: .leading, spacing: 8) {
            LocationField(names: own.map(\.club), counts: Dictionary(own.map { ($0.club.lowercased(), $0.members) }) { a, _ in a }, showsNext: false, bright: true,
                          listed: Dictionary(own.map { t in (t.club.lowercased(), FieldItem(id: LocationFinder.listKey(t.club), name: t.club, short: t.club, address: "", region: desk.settings.state(of: t.club) ?? "", saved: true)) }) { a, _ in a },
                          focus: (over ?? lit).map(LocationFinder.listKey), everyName: true) { id in
                let c = own.first { LocationFinder.listKey($0.club) == id }?.club
                lit = lit == c ? nil : c
            }
            .padding(.vertical, 8).frame(height: 340).frame(maxWidth: .infinity)
            .background(Paper.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .uiTarget("desk:own map")
            HStack(spacing: 14) {
                if let lit, let t = own.first(where: { $0.club == lit }) {
                    Text("\(lit): \(Format.int(Double(t.quiet))) inactive of \(Format.int(Double(t.known))) counted, \(Format.int(Double(t.members))) members in all").paper(14, .medium).lineLimit(1)
                    Button("See inactive members") { desk.open(.inactive, at: lit) }.buttonStyle(PaperLink(size: 14)).padding(.vertical, -10).uiTarget("desk:map inactive")
                    Button("Open its outreach") { desk.write(lit) }.buttonStyle(PaperLink(size: 14)).padding(.vertical, -10)
                } else { Text("Taller means more members. Click a location to mark it in the table.").paper(13.5, .regular, Paper.muted) }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: Compared

    private func share(_ a: Int, _ b: Int) -> Double { b > 0 ? Double(a) / Double(b) : -1 }

    private var table: some View {
        let s = span, all = ListRecord.sum(desk.tallies)
        func r(_ c: String?) -> DailyResults { desk.results(at: c, from: s.from) }
        let sorted = desk.tallies.sorted { a, b in
            switch by {
            case .share: (share(a.quiet, a.known), a.quiet) > (share(b.quiet, b.known), b.quiet)
            case .inactive: a.quiet > b.quiet
            case .canceled: a.canceled30 > b.canceled30
            case .back: (share(r(a.club).back, r(a.club).contacted), a.club) > (share(r(b.club).back, r(b.club).contacted), b.club)
            case .name: a.club < b.club
            }
        }
        return Section_(title: desk.tallies.count > 1 ? "Compare" : "Numbers") {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ColumnHead(text: "Location")
                    ColumnHead(text: "Counted", right: true).frame(width: 66)
                    ColumnHead(text: "Inactive", right: true).frame(width: 66)
                    ColumnHead(text: "Share", right: true).frame(width: 50)
                    ColumnHead(text: "Canceled, 30 d", right: true).frame(width: 92)
                    ColumnHead(text: "Contacted, 90 d", right: true).frame(width: 98)
                    ColumnHead(text: "Came back", right: true).frame(width: 106)
                }
                .padding(.bottom, 6)
                ForEach(sorted) { t in Hair(); row(t.club.isEmpty ? "No location listed" : t.club, t, r(t.club), t.club) }
                if desk.tallies.count > 1 { Rectangle().fill(Paper.lineStrong).frame(height: 1); row("All locations", all, r(nil), nil) }
                Hair()
            }
            Text("Share is inactive members out of those counted: not frozen, and with a visit date. Came back is out of people contacted before your newest list, so recent contacts aren’t in it yet. Small numbers move a lot: compare locations over a few months before you decide anything.")
                .paper(13, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ name: String, _ t: ListRecord.Tally, _ r: DailyResults, _ club: String?) -> some View {
        let s = span, strong = club == nil, at = club ?? ""
        func f(_ m: MemberFilter.Mark) -> MemberFilter { MemberFilter(marks: [m]) }
        let canceled = f(.canceled(from: DayNumber.of(desk.read.day).map { DayNumber.text($0 - 30) } ?? desk.read.day, to: desk.read.day)), contacted = f(.contacted(from: s.from, to: s.to)), back = f(.back(from: s.from, to: s.to))
        return HStack(spacing: 12) {
            PlaceLink(name: name) { desk.show(at: at); desk.page = .home }.fontWeight(strong ? .medium : .regular).uiTarget("desk:compare \(at)")
            CountLink(value: t.known, strong: strong) { desk.open(.counted, at: at) }.frame(width: 66).uiTarget("desk:counted at \(at)")
            CountLink(value: t.quiet, strong: strong) { desk.open(.inactive, at: at) }.frame(width: 66).uiTarget("desk:compare inactive \(at)")
            Text(DailySays.percent(t.quiet, of: t.known)).paper(14.5, strong ? .medium : .regular).frame(width: 50, alignment: .trailing)
            CountLink(value: desk.count(canceled.at(club)), strong: strong) { desk.open(canceled, at: at) }.frame(width: 92)
            CountLink(value: desk.count(contacted.at(club)), strong: strong) { desk.open(contacted, at: at) }.frame(width: 98)
            CountLink(value: desk.count(back.at(club)), text: r.contacted > 0 ? "\(r.back) of \(r.contacted), \(DailySays.percent(r.back, of: r.contacted))" : "–", strong: strong) { desk.open(back, at: at) }.frame(width: 106)
        }
        .frame(minHeight: 40)
        .background { if let club, club == lit { Color.clear.uiTarget("desk:marked \(club)") } }
        .background((club != nil && club == lit ? Paper.chosen : club != nil && club == over ? Paper.rowHover : .clear).padding(.horizontal, -10))
        .onHover { on in if let club, !club.isEmpty { if on { over = club } else if over == club { over = nil } } }
        .accessibilityAddTraits(club != nil && club == lit ? .isSelected : [])
    }

    // MARK: Who is in the numbers

    /// Everyone with a membership, in groups that add up, for each location.
    private var counted: some View {
        let all = ListRecord.sum(desk.tallies)
        return Section_(title: "Who is counted") {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ColumnHead(text: "Location")
                    ColumnHead(text: "All members", right: true).frame(width: 82)
                    ColumnHead(text: "Frozen", right: true).frame(width: 60)
                    ColumnHead(text: "No visit date", right: true).frame(width: 82)
                    ColumnHead(text: "Counted", right: true).frame(width: 66)
                    ColumnHead(text: "Visiting", right: true).frame(width: 62)
                    ColumnHead(text: "Inactive", right: true).frame(width: 62)
                    ColumnHead(text: "Over a year", right: true).frame(width: 78)
                }
                .padding(.bottom, 6)
                ForEach(desk.tallies.sorted { $0.club < $1.club }) { t in Hair(); parts(t.club.isEmpty ? "No location listed" : t.club, t, t.club) }
                if desk.tallies.count > 1 { Rectangle().fill(Paper.lineStrong).frame(height: 1); parts("All locations", all, nil) }
                Hair()
            }
            Text("Counted is all members less the frozen and those with no visit date. \(DailySays.whoIsInactive) \(DailySays.whyAYear)")
                .paper(13, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func parts(_ name: String, _ t: ListRecord.Tally, _ club: String?) -> some View {
        let strong = club == nil, at = club ?? ""
        func link(_ n: Int, _ f: MemberFilter, _ width: CGFloat) -> some View { CountLink(value: n, strong: strong) { desk.open(f, at: at) }.frame(width: width) }
        return HStack(spacing: 12) {
            Text(name).paper(14.5, strong ? .medium : .regular).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            link(t.members, .members, 82)
            link(t.frozen, .frozen, 60).uiTarget("desk:frozen at \(at)")
            link(t.noVisit, .noVisit, 82)
            link(t.known, .counted, 66)
            link(t.visiting, MemberFilter(groups: [.visiting]), 62)
            link(t.quiet, .inactive, 62)
            link(t.overAYear, .overAYear, 78).uiTarget("desk:over a year at \(at)")
        }
        .frame(minHeight: 36)
    }

    // MARK: Looked up, and nothing to do with the gym's own

    private var lookup: some View {
        let saved = model.savedLookups
        return Section_(title: "Look up locations") {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Click one location of any gym and see its others on a map, for a competitor or a place you may buy.").paper(14, .regular, Paper.second, leading: 3).fixedSize(horizontal: false, vertical: true)
                    Text((saved.isEmpty ? "" : "\(Format.plural(saved.count, "location", "locations")) saved there: \(DailySays.listed(saved, most: 4)). ") + "What you look up is kept apart. It never becomes one of your locations, and no member is moved to it.")
                        .paper(13.5, .regular, Paper.muted, leading: 2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button("Find locations") { model.openFinder() }.buttonStyle(PaperButton(kind: .alt, small: true)).fixedSize().disabled(!model.canOpenFinder).uiTarget("desk:look up below")
            }
        }
    }
}
