import AppKit
import Sparkle

/// Sparkle updates from a signed feed. Each update is verified against the EdDSA key in Info.plist and is notarized.
///
/// Enabled only when `build.sh` embeds both the feed URL and the key (see README, Shipping updates). Unconfigured
/// builds, test runs and snapshots never check.
@MainActor
final class Updates {
    static let shared = Updates()
    private let controller: SPUStandardUpdaterController?

    /// Updates are configured; the menu shows Check for Updates.
    var isOn: Bool { controller != nil }

    private init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let feed = (info["SUFeedURL"] as? String).flatMap(URL.init(string:))
        let key = (info["SUPublicEDKey"] as? String) ?? ""
        guard Bundle.main.bundleURL.pathExtension == "app", !AppModel.isPreview, feed?.scheme == "https", !key.isEmpty else {
            controller = nil
            return
        }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    /// User-initiated check; reports the result, including "You're up to date".
    func check() { controller?.checkForUpdates(nil) }
}
