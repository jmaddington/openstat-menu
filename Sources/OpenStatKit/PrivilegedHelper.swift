import Combine
import Foundation
import HelperShared
import ServiceManagement

/// The optional administrator helper, from the app's side: install/remove it (SMAppService) and
/// ask it for the all-process snapshot.
///
/// AIDEV-NOTE: OS-HELPER-APP; opt-in only. Nothing here runs unless the user turned the helper on
/// (first-run prompt or Settings). `state` is main-thread; `snapshot()` is called from sampling
/// queues. The connection pins the helper's code signature, so ad-hoc dev builds can't use it.
public final class PrivilegedHelper: ObservableObject {
    public static let shared = PrivilegedHelper()

    public enum State: Equatable {
        /// Not an app bundle that carries the helper (e.g. `swift run`).
        case unavailable
        case off
        /// Registered, waiting for the user to allow it in System Settings > Login Items.
        case needsApproval
        case on
    }

    @Published public private(set) var state: State = .unavailable
    /// Last install/remove error, for the Settings caption. nil when the last attempt worked.
    @Published public private(set) var lastError: String?

    private let active = AtomicFlag(false)
    private let lock = NSLock()
    private var connection: NSXPCConnection?

    private var service: SMAppService { SMAppService.daemon(plistName: HelperShared.daemonPlistName) }

    public var isBundled: Bool {
        let plist = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/LaunchDaemons/\(HelperShared.daemonPlistName)")
        return Bundle.main.bundleURL.pathExtension == "app" && FileManager.default.fileExists(atPath: plist.path)
    }

    /// Re-read the registration status (main thread). Call at launch and when Settings appears.
    public func refresh() {
        state = isBundled ? Self.state(for: service.status) : .unavailable
        active.set(state == .on)
        if state != .on { dropConnection() }
    }

    static func state(for status: SMAppService.Status) -> State {
        switch status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        case .notRegistered, .notFound: return .off
        @unknown default: return .off
        }
    }

    /// Install or remove the helper (main thread). Installing makes macOS ask for approval.
    public func setEnabled(_ enabled: Bool) {
        guard isBundled else { return }
        do {
            if enabled {
                try service.register()
            } else {
                dropConnection()
                try service.unregister()
            }
            lastError = nil
        } catch {
            // register() throws while approval is pending; the status says so, which is not a failure.
            if !(enabled && service.status == .requiresApproval) {
                lastError = error.localizedDescription
                Log.general.error("Helper \(enabled ? "install" : "removal", privacy: .public) failed: \(error.localizedDescription, privacy: .public) [OS-HLP10]")
            }
        }
        refresh()
        if state == .needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    public func openLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// All processes' counters from the helper, or nil when it is off or didn't answer. Blocks
    /// the calling (sampling) thread for the round trip; never call on the main thread.
    public func snapshot() -> [ProcessCounters]? {
        guard active.get() else { return nil }
        var result: [ProcessCounters]?
        let proxy = currentConnection().synchronousRemoteObjectProxyWithErrorHandler { [weak self] error in
            Log.general.error("Helper call failed: \(error.localizedDescription, privacy: .public) [OS-HLP11]")
            self?.dropConnection()
        } as? OpenStatHelperProtocol
        proxy?.processSnapshot { data in
            result = ProcessWire.decode(data)
            if result == nil { Log.general.error("Helper sent an unreadable snapshot [OS-HLP12]") }
        }
        return result
    }

    private func currentConnection() -> NSXPCConnection {
        lock.lock()
        defer { lock.unlock() }
        if let connection { return connection }
        let c = NSXPCConnection(machServiceName: HelperShared.machServiceName, options: .privileged)
        c.remoteObjectInterface = NSXPCInterface(with: OpenStatHelperProtocol.self)
        // Only talk to the real helper: same team, the helper's identifier.
        c.setCodeSigningRequirement(HelperShared.requirement(identifier: HelperShared.helperIdentifier))
        c.invalidationHandler = { [weak self] in self?.dropConnection() }
        c.resume()
        connection = c
        return c
    }

    private func dropConnection() {
        lock.lock()
        let old = connection
        connection = nil
        lock.unlock()
        old?.invalidationHandler = nil
        old?.invalidate()
    }
}
