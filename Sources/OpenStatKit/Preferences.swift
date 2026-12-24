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

    // MARK: - Menu bar layout (see BarSettings)

    /// What a module's own item draws; icon only unless the user chose otherwise.
    public func barStyle(for moduleID: String) -> BarStyle {
        stored("module.\(moduleID).style") ?? .icon
    }

    public func setBarStyle(_ style: BarStyle, for moduleID: String) {
        defaults.set(style.rawValue, forKey: "module.\(moduleID).style")
    }

    public var barMode: BarMode {
        get { stored("bar.mode") ?? .separate }
        set { defaults.set(newValue.rawValue, forKey: "bar.mode") }
    }

    public var barLabels: BarLabels {
        get { stored("combined.labels") ?? .icons }
        set { defaults.set(newValue.rawValue, forKey: "combined.labels") }
    }

    /// Readout keys ("cpu.usage") in display order; nil until the user changes the default set.
    public var combinedReadouts: [String]? {
        get { defaults.stringArray(forKey: "combined.readouts") }
        set { defaults.set(newValue, forKey: "combined.readouts") }
    }

    private func stored<T: RawRepresentable>(_ key: String) -> T? where T.RawValue == String {
        defaults.string(forKey: key).flatMap(T.init(rawValue:))
    }

    /// True once the first-launch welcome window has been shown.
    public var welcomeShown: Bool {
        get { defaults.bool(forKey: "welcome.shown") }
        set { defaults.set(newValue, forKey: "welcome.shown") }
    }
}
