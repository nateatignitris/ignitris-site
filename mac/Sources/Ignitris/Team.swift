import SwiftUI
import IgnitrisCore

// The people who run the gym in Ignitris, as overlapping circles in the top bar. Click them to see who each one is
// and the last thing they changed.

struct TeamMember: Identifiable {
    let name: String
    let role: String
    let last: ChangeEntry?
    var id: String { name }
}

extension Workspace {
    /// Everyone named in the workspace: its director and analyst, whoever says yes to offers, and anyone in the
    /// change history. The newest to change something comes first.
    var team: [TeamMember] {
        var roles: [String: String] = [:]
        func add(_ name: String?, _ role: String) {
            guard let n = name?.trimmingCharacters(in: .whitespaces), !n.isEmpty, n.lowercased() != "ignitris", roles[n] == nil else { return }
            roles[n] = role
        }
        add(meta.director, "Director")
        add(meta.approver, "Approves offers")
        add(meta.analyst, "Analyst")
        let changes: [ChangeEntry] = snapshot.programs.flatMap { $0.changes ?? [] }.sorted { (a: ChangeEntry, b: ChangeEntry) in a.t > b.t }
        for c in changes { add(c.who, "Team") }
        for p in snapshot.people { add(p.approval?.by, "Approves offers") }
        var latest: [String: ChangeEntry] = [:]
        for c in changes where latest[c.who] == nil { latest[c.who] = c }
        return roles.keys
            .map { TeamMember(name: $0, role: roles[$0] ?? "Team", last: latest[$0]) }
            .sorted { (a: TeamMember, b: TeamMember) in
                let x = a.last?.t ?? "", y = b.last?.t ?? ""
                return x != y ? x > y : a.name < b.name
            }
    }
}

/// Overlapping circles, the newest first, and "+n" for the rest.
struct TeamStack: View {
    let team: [TeamMember]
    var shown = 4
    var size: CGFloat = 30
    @State private var open = false
    @State private var hover = false

    var body: some View {
        let first = Array(team.prefix(shown))
        let more = team.count - first.count
        Button { open.toggle() } label: {
            HStack(spacing: -size * 0.24) {
                ForEach(Array(first.enumerated()), id: \.element.id) { i, m in
                    TeamFace(name: m.name, size: size)
                        .zIndex(Double(first.count - i))
                        .offset(x: hover ? CGFloat(i) * 2.5 : 0)
                }
                if more > 0 {
                    Text("+\(more)").ov(10.5, .medium, mono: true).foregroundStyle(Ov.text2)
                        .frame(width: size, height: size)
                        .background(Circle().fill(Color(hex: 0x24262B)))
                        .overlay(Circle().strokeBorder(Ov.bar, lineWidth: 2))
                        // A hairline of its own, as the faces have: on the light bar the pale circle had no edge.
                        .overlay(Circle().strokeBorder(Color.fg.opacity(0.12), lineWidth: 0.5).padding(2))
                        .offset(x: hover ? CGFloat(first.count) * 2.5 : 0)
                }
            }
            .padding(.horizontal, 6).frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hover)
        .help("Your team")
        .accessibilityLabel("Team: " + team.map(\.name).joined(separator: ", "))
        .popover(isPresented: $open, arrowEdge: .bottom) { TeamCard(team: team) }
    }
}

struct TeamFace: View {
    let name: String
    var size: CGFloat = 28
    var body: some View {
        Text(initials(name)).font(.ig(size * 0.34, .medium)).tracking(-0.2).foregroundStyle(Color.fg.opacity(0.92))
            .frame(width: size, height: size)
            .background(Circle().fill(LinearGradient(colors: [avatarTint(name).opacity(1), avatarTint(name).opacity(0.7)], startPoint: .top, endPoint: .bottom)))
            .overlay(Circle().strokeBorder(Ov.bar, lineWidth: 2))
            .overlay(Circle().strokeBorder(Color.fg.opacity(0.12), lineWidth: 0.5).padding(2))
    }
}

private struct TeamCard: View {
    let team: [TeamMember]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Team").ov(14, .medium).foregroundStyle(Ov.text)
                Spacer()
                Text("\(team.count)").ov(12, mono: true).foregroundStyle(Ov.text3)
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
            ForEach(team) { m in
                HStack(alignment: .top, spacing: 11) {
                    TeamFace(name: m.name, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(m.name).ov(13.5).foregroundStyle(Ov.text)
                            Text(m.role).ov(11.5).foregroundStyle(Ov.text3)
                        }
                        if let c = m.last {
                            Text(c.what).ov(12).foregroundStyle(Ov.text2).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
        .padding(.bottom, 8)
        .frame(width: 300)
    }
}
