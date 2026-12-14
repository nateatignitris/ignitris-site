import Foundation

/// Per-niche vocabulary and defaults. New verticals are added here; UI reads every noun from this struct.
public struct Vertical: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    /// Singular site noun, e.g. "club", "practice", "location".
    public let site: String
    public let sites: String
    public let customer: String
    public let customers: String
    /// Who works the call lists.
    public let staff: String
    /// Who signs off on offers.
    public let approver: String

    public static let fitness = Vertical(id: "fitness", name: "Gyms and fitness clubs", site: "location", sites: "locations",
                                         customer: "member", customers: "members", staff: "front-desk staff", approver: "manager")

    public static let all: [Vertical] = [.fitness]
    public static func named(_ id: String) -> Vertical { all.first { $0.id == id } ?? .fitness }
}
