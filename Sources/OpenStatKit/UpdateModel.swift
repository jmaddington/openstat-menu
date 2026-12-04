import Combine
import Foundation

/// What the Settings window and the right-click menu need from the updater, without OpenStatKit
/// depending on Sparkle. The app's `Updater` owns one and wires the closures to Sparkle.
///
/// AIDEV-NOTE: OS-UPDATE; main thread only. Toggle changes go out through the `set…` closures.
public final class UpdateModel: ObservableObject {
    /// "0.2.1 (7)": marketing version and build number of the running copy.
    public let version: String
    @Published public var canCheck = false
    @Published public var automaticallyChecks: Bool {
        didSet { if automaticallyChecks != oldValue { setAutomaticallyChecks(automaticallyChecks) } }
    }
    @Published public var automaticallyInstalls: Bool {
        didSet { if automaticallyInstalls != oldValue { setAutomaticallyInstalls(automaticallyInstalls) } }
    }

    public var setAutomaticallyChecks: (Bool) -> Void = { _ in }
    public var setAutomaticallyInstalls: (Bool) -> Void = { _ in }
    public var check: () -> Void = {}

    public init(version: String, automaticallyChecks: Bool = false, automaticallyInstalls: Bool = false) {
        self.version = version
        self.automaticallyChecks = automaticallyChecks
        self.automaticallyInstalls = automaticallyInstalls
    }
}
