import Foundation

/// The words and defaults for one kind of business. Ignitris is sold one niche at a time, and each
/// niche should read like it was built for them: a gym has members and locations, a dental group has
/// patients and practices. Adding a niche means adding a profile here, not changing screens.
public struct Vertical: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    /// What the business calls one site: "club", "practice", "location".
    public let site: String
    public let sites: String
    /// What it calls a paying customer.
    public let customer: String
    public let customers: String
    /// The people who run it day to day, for approvals and call lists.
    public let staff: String
    /// The person who signs off on offers.
    public let approver: String

    public static let fitness = Vertical(id: "fitness", name: "Gyms and fitness clubs", site: "location", sites: "locations",
                                         customer: "member", customers: "members", staff: "front-desk staff", approver: "manager")

    public static let all: [Vertical] = [.fitness]
    public static func named(_ id: String) -> Vertical { all.first { $0.id == id } ?? .fitness }
}
