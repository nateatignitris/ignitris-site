import Foundation
import MapKit

/// The way out: every question the search box and the finder put to Apple Maps or to a website leaves through here.
/// For anyone using Ignitris it does nothing but pass the question on.
///
/// The Return test (`--return-cases`) and the made-up networks (`--network-cases`) answer with made-up places and must
/// never reach the real ones. With either on the command line this is shut from the start and can't be opened again: a
/// question that gets here is written down and refused before anything is sent, and the test fails for it. So a stand-in that is missing shows up as a failure,
/// not as real gyms turning up in a made-up test.
///
/// (`ClickTest.swift`, a separate command that tries the real Apple Maps on purpose, doesn't go through here.)
enum Outside {
    enum Kind: String, CaseIterable, Sendable { case list = "Apple Maps list", search = "Apple Maps search", page = "web page" }

    struct Attempt: Sendable, CustomStringConvertible {
        let kind: Kind, from: String, what: String
        var description: String { "\(kind.rawValue) from \(from): \(what)" }
    }

    struct Shut: LocalizedError { var errorDescription: String? { "Nothing goes online in this test." } }

    static let isShut = CommandLine.arguments.contains("--return-cases") || CommandLine.arguments.contains("--network-cases")

    private static let lock = NSLock()
    nonisolated(unsafe) private static var stopped: [Attempt] = []
    /// What tried to go online while this was shut, in order. None of it did.
    static var attempts: [Attempt] { lock.withLock { stopped } }

    private static func mayPass(_ kind: Kind, _ from: String, _ what: @autoclosure () -> String) -> Bool {
        guard isShut else { return true }
        let a = Attempt(kind: kind, from: from, what: what())
        lock.withLock { stopped.append(a) }
        return false
    }

    /// Asks Apple Maps' quick list. Giving a completer its words is what sends the question.
    @MainActor static func list(_ words: String, _ completer: MKLocalSearchCompleter, from: String = #function) {
        guard mayPass(.list, from, words) else { return }
        completer.queryFragment = words
    }

    @MainActor static func search(_ request: MKLocalSearch.Request, from: String = #function) async throws -> MKLocalSearch.Response {
        guard mayPass(.search, from, request.naturalLanguageQuery ?? "a place in the list") else { throw Shut() }
        return try await MKLocalSearch(request: request).start()
    }

    static func page(_ url: URL, _ session: URLSession, from: String = #function) async throws -> (Data, URLResponse) {
        guard mayPass(.page, from, url.absoluteString) else { throw Shut() }
        return try await session.data(from: url)
    }

    static func bytes(_ url: URL, _ session: URLSession, from: String = #function) async throws -> (URLSession.AsyncBytes, URLResponse) {
        guard mayPass(.page, from, url.absoluteString) else { throw Shut() }
        return try await session.bytes(from: url)
    }
}
