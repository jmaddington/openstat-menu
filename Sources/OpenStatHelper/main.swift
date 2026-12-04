import Foundation
import HelperShared
import os

// OpenStat's optional privileged helper: a launchd daemon (root) that answers one read-only
// question, "what are all processes using?", for the OpenStat app only.
//
// AIDEV-NOTE: OS-HELPER; started on demand by launchd when the app connects to the Mach service
// (registered through SMAppService from Settings). Accepts a connection only from code signed as
// com.openstat.app by our team, and exits shortly after the last connection closes so no root
// process lingers once OpenStat quits. See HelperShared for the rules on widening this surface.
private let log = Logger(subsystem: HelperShared.helperIdentifier, category: "helper")
private let idleExitSeconds = 10.0

final class Service: NSObject, OpenStatHelperProtocol {
    func protocolVersion(reply: @escaping (Int) -> Void) {
        reply(HelperShared.protocolVersion)
    }

    func processSnapshot(reply: @escaping (Data) -> Void) {
        reply(ProcessWire.encode(ProcessScan.all()))
    }
}

final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
    private let lock = NSLock()
    private var connections = 0
    private var idleExit: DispatchWorkItem?

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        // The system rejects any message from a peer that doesn't satisfy this requirement.
        connection.setCodeSigningRequirement(HelperShared.requirement(identifier: HelperShared.appIdentifier))
        connection.exportedInterface = NSXPCInterface(with: OpenStatHelperProtocol.self)
        connection.exportedObject = Service()
        connection.invalidationHandler = { [weak self] in self?.connectionClosed() }
        lock.lock()
        connections += 1
        idleExit?.cancel()
        idleExit = nil
        lock.unlock()
        connection.resume()
        return true
    }

    private func connectionClosed() {
        lock.lock()
        connections -= 1
        if connections <= 0 { scheduleIdleExitLocked() }
        lock.unlock()
    }

    func scheduleIdleExit() {
        lock.lock()
        scheduleIdleExitLocked()
        lock.unlock()
    }

    private func scheduleIdleExitLocked() {
        idleExit?.cancel()
        let work = DispatchWorkItem {
            log.info("Helper idle, exiting [OS-HLP02]")
            exit(0)
        }
        idleExit = work
        DispatchQueue.global().asyncAfter(deadline: .now() + idleExitSeconds, execute: work)
    }
}

let delegate = ListenerDelegate()
let listener = NSXPCListener(machServiceName: HelperShared.machServiceName)
listener.delegate = delegate
listener.resume()
log.info("Helper started, uid \(getuid(), privacy: .public) [OS-HLP01]")
delegate.scheduleIdleExit()   // launched with nobody connecting: don't stay around
RunLoop.main.run()
