import Foundation

/// UserDefaults-backed user preferences.
///
/// AIDEV-NOTE: OS-PREF; read by `MenuBarController` at startup (which modules to show). A Phase-4
/// settings UI will bind to the same keys. Injectable `defaults` keeps it unit-testable against a
/// throwaway suite instead of `.standard`.
public final class Preferences {
    public static let shared = Preferences(defaults: .standard)

    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func enabledKey(_ moduleID: String) -> String { "module.\(moduleID).enabled" }

    /// Whether a module's menu-bar item should be shown. Modules default to enabled unless the user
    /// has explicitly disabled them (absence of a stored value → enabled).
    public func isEnabled(_ moduleID: String) -> Bool {
        defaults.object(forKey: enabledKey(moduleID)) as? Bool ?? true
    }

    public func setEnabled(_ enabled: Bool, for moduleID: String) {
        defaults.set(enabled, forKey: enabledKey(moduleID))
    }

    /// True once the first-run question about the administrator helper has been asked.
    public var helperPrompted: Bool {
        get { defaults.bool(forKey: "helper.prompted") }
        set { defaults.set(newValue, forKey: "helper.prompted") }
    }
}
