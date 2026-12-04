import AppKit
import OpenStatKit
import Sparkle

/// Sparkle auto-update, set up the same way as Alaria. The feed is `appcast.xml` attached to the
/// latest GitHub Release (SUFeedURL in Info.plist, written by scripts/make-appcast.sh); an update
/// installs only if it verifies against SUPublicEDKey.
///
/// AIDEV-NOTE: OS-UPDATE; starts only inside a real .app with a feed. `swift run OpenStat` has no
/// bundle and Sparkle would error. This is the app's ONLY network use (github.com, daily).
final class Updater {
    static let shared = Updater()

    private var controller: SPUStandardUpdaterController?
    private var canCheckObservation: NSKeyValueObservation?
    private var model: UpdateModel?

    static var isUpdatableBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil
    }

    static var currentVersion: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    /// Starts Sparkle (main thread). Returns nil when this copy can't update itself.
    func start() -> UpdateModel? {
        if let model { return model }
        guard Self.isUpdatableBundle else {
            Log.general.info("Updater not started: not an app bundle with a feed [OS-UPD01]")
            return nil
        }
        let c = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        let updater = c.updater
        let m = UpdateModel(version: Self.currentVersion,
                            automaticallyChecks: updater.automaticallyChecksForUpdates,
                            automaticallyInstalls: updater.automaticallyDownloadsUpdates)
        m.canCheck = updater.canCheckForUpdates
        m.setAutomaticallyChecks = { updater.automaticallyChecksForUpdates = $0 }
        m.setAutomaticallyInstalls = { updater.automaticallyDownloadsUpdates = $0 }
        m.check = {
            // Menu-bar-only app: come forward so Sparkle's window isn't buried.
            NSApp.activate(ignoringOtherApps: true)
            c.checkForUpdates(nil)
        }
        canCheckObservation = updater.observe(\.canCheckForUpdates, options: [.new]) { updater, _ in
            let value = updater.canCheckForUpdates
            DispatchQueue.main.async { m.canCheck = value }
        }
        controller = c
        model = m
        Log.general.info("Updater started, version \(Self.currentVersion, privacy: .public) [OS-UPD02]")
        return m
    }
}
