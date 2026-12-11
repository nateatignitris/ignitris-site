import AppKit
import Sparkle

/// New versions of Ignitris, from a signed update feed (Sparkle). Each update is checked against the key in the
/// app's Info.plist before it is installed, and Apple has checked it too (notarized).
///
/// On only in a built app that names its feed and that key, which `build.sh` writes in when it is given them (see
/// README, Shipping updates). A build without them, a test run and the pictures never look for updates.
@MainActor
final class Updates {
    static let shared = Updates()
    private let controller: SPUStandardUpdaterController?

    /// True when this copy of Ignitris looks for updates, and the menu offers Check for Updates.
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

    /// Looks now, and says what it found, even "You're up to date".
    func check() { controller?.checkForUpdates(nil) }
}
