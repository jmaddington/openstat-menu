import Foundation

/// Runs repeating sampling handlers on a shared background queue, one timer per id.
///
/// AIDEV-NOTE: uses DispatchSourceTimer (not a RunLoop Timer) so sampling never touches the main
/// thread. Handlers run on `queue` (utility QoS). The controller is responsible for hopping any
/// UI work back to the main thread.
public final class SamplingScheduler {
    private let queue = DispatchQueue(label: "com.openstat.sampling", qos: .utility)
    private var timers: [String: DispatchSourceTimer] = [:]
    private var handlers: [String: () -> Void] = [:]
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
        handlers[id] = handler
        timer.resume()
    }

    /// Run `id`'s handler once, now, on the sampling queue (in addition to its regular ticks).
    /// Serial queue → never overlaps a scheduled tick. No-op for an unknown/cancelled id.
    public func runNow(id: String) {
        lock.lock()
        let handler = handlers[id]
        lock.unlock()
        if let handler { queue.async(execute: handler) }
    }

    public func cancel(id: String) {
        lock.lock(); defer { lock.unlock() }
        timers[id]?.cancel()
        timers[id] = nil
        handlers[id] = nil
    }

    public func cancelAll() {
        lock.lock(); defer { lock.unlock() }
        for timer in timers.values { timer.cancel() }
        timers.removeAll()
        handlers.removeAll()
    }
}
