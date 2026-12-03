// swift-tools-version: 6.0
// Ignitris for Mac. Built with Swift Package Manager; see README.md and build.sh.
import PackageDescription

let package = Package(
    name: "Ignitris",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic: data model, statistics, policy simulator, workspace state. No UI, no storage.
        .target(name: "IgnitrisCore"),
        // On-disk storage: SQLite, the append-only ledger, backups.
        .target(name: "IgnitrisStore", dependencies: ["IgnitrisCore"], linkerSettings: [.linkedLibrary("sqlite3")]),
        // The app.
        .executableTarget(name: "Ignitris", dependencies: ["IgnitrisCore", "IgnitrisStore"]),
        // Checks the numbers against the web demo's own code and tests the ledger. `swift run IgnitrisChecks`.
        .executableTarget(name: "IgnitrisChecks", dependencies: ["IgnitrisCore", "IgnitrisStore"]),
    ]
)
