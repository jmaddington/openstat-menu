import ServiceManagement

/// Launch-at-login via `SMAppService` (macOS 13+, the modern replacement for login-item helpers).
///
/// AIDEV-NOTE: OS-LOGIN; only functions from a registered .app bundle — a no-op / failure when run
/// via `swift run`. Never registered without the user confirming: the welcome window pre-selects
/// it, but only "Get Started" applies it.
public enum LaunchAtLogin {
    public static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    public static func setEnabled(_ enabled: Bool) {
        do {
            switch (enabled, SMAppService.mainApp.status) {
            case (true, let s) where s != .enabled:
                try SMAppService.mainApp.register()
            case (false, .enabled):
                try SMAppService.mainApp.unregister()
            default:
                break
            }
        } catch {
            Log.general.error("LaunchAtLogin toggle to \(enabled, privacy: .public) failed: \(error.localizedDescription, privacy: .public) [OS-LOGIN01]")
        }
    }
}
