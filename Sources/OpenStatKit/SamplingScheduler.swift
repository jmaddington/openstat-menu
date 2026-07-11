import Foundation

/// Runs repeating sampling handlers on a shared background queue, one timer per id.
///
/// AIDEV-NOTE: uses DispatchSourceTimer (not a RunLoop Timer) so sampling never touches the main
/// thread. Handlers run on `queue` (utility QoS). The controller is responsible for hopping any
/// UI work back to the main thread.
public final class SamplingScheduler {
    private let queue = DispatchQueue(label: "com.openstat.sampling", qos: .utility)
    private var timers: [String: DispatchSourceTimer] = [:]
    private let lock = NSLock()

    public init() {}

    /// Schedule (or replace) a repeating handler for `id`.
    public func schedule(id: String, interval: TimeInterval, handler: @escaping () -> Void) {
        lock.lock(); defer { lock.unlock() }
        timers[id]?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(100))
        timer.setEventHandler(handler: handler)
        timers[id] = timer
        timer.resume()
    }

    public func cancel(id: String) {
        lock.lock(); defer { lock.unlock() }
        timers[id]?.cancel()
        timers[id] = nil
    }

    public func cancelAll() {
        lock.lock(); defer { lock.unlock() }
        for timer in timers.values { timer.cancel() }
        timers.removeAll()
    }
}
