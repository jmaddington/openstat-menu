import Darwin
import Foundation
import HelperShared

/// Cumulative per-process counters at one instant.
public struct ProcessUsage: Equatable {
    /// Total CPU time (user + system) consumed so far, in nanoseconds.
    public var cpuTimeNs: UInt64
    /// Physical footprint in bytes — Activity Monitor's "Memory" column. Counts memory the process is
    /// actually charged for (dirty + compressed + its own IOKit/GPU), NOT shared library/file pages.
    public var footprintBytes: UInt64
    public init(cpuTimeNs: UInt64, footprintBytes: UInt64) {
        self.cpuTimeNs = cpuTimeNs
        self.footprintBytes = footprintBytes
    }
}

/// Per-process CPU and memory for the "Top processes" lists.
///
/// AIDEV-NOTE: OS-PROC; unprivileged `proc_pid_rusage` only succeeds for the CURRENT USER's
/// processes (~70% of pids on the dev box) — root-owned ones (WindowServer, kernel_task, …) need
/// the optional privileged helper (PrivilegedHelper / OpenStatHelper), off unless the user opts in. A full scan is ~5 ms
/// for ~1000 pids, so callers scan only while their dropdown is open (detailVisibilityChanged).
public enum ProcessSampler {

    // MARK: - Syscalls

    /// Snapshot every readable process: the current user's, plus everyone's when the optional
    /// privileged helper is on (its answer wins where both have a pid).
    public static func snapshot() -> [pid_t: ProcessUsage] {
        var result: [pid_t: ProcessUsage] = [:]
        for p in ProcessScan.all() + (PrivilegedHelper.shared.snapshot() ?? []) {
            result[p.pid] = ProcessUsage(cpuTimeNs: p.cpuTimeNs, footprintBytes: p.footprintBytes)
        }
        return result
    }

    /// Display name: the executable's file name (full, e.g. "Google Chrome Helper (Renderer)"),
    /// falling back to the short kernel name, then "pid N" if the process is already gone.
    public static func name(of pid: pid_t) -> String {
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        if proc_pidpath(pid, &path, UInt32(path.count)) > 0 {
            let name = URL(fileURLWithPath: String(cString: path)).lastPathComponent
            if !name.isEmpty { return name }
        }
        var short = [CChar](repeating: 0, count: 64)
        if proc_name(pid, &short, UInt32(short.count)) > 0 { return String(cString: short) }
        return pid == 0 ? "kernel_task" : "pid \(pid)"
    }

    /// File to take the process's icon from: the outermost enclosing `.app` (so "Foo Helper
    /// (Renderer)" gets Foo's icon), else the executable itself. nil if the process is gone.
    public static func iconPath(of pid: pid_t) -> String? {
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
        return bundlePath(forExecutable: String(cString: path))
    }

    /// Pure: "/Applications/Foo.app/Contents/Frameworks/Foo Helper.app/Contents/MacOS/Foo Helper"
    /// → "/Applications/Foo.app"; a path with no `.app` component is returned unchanged.
    public static func bundlePath(forExecutable path: String) -> String {
        guard let range = path.range(of: ".app/") else { return path }
        return String(path[..<range.lowerBound]) + ".app"
    }

    // MARK: - Pure ranking (unit-tested)

    /// Top CPU users between two snapshots `elapsed` seconds apart. Percent is of ONE core (a process
    /// saturating 2 cores reads 200%), matching Activity Monitor. Processes absent from `previous`
    /// (just launched) or whose counter went backwards (pid reuse) are skipped; idle ones are dropped.
    public static func topCPU(previous: [pid_t: ProcessUsage], current: [pid_t: ProcessUsage],
                              elapsed: TimeInterval, limit: Int) -> [(pid: pid_t, percent: Double)] {
        guard elapsed > 0, limit > 0 else { return [] }
        var ranked: [(pid: pid_t, percent: Double)] = []
        for (pid, now) in current {
            guard let before = previous[pid], now.cpuTimeNs >= before.cpuTimeNs else { continue }
            let percent = Double(now.cpuTimeNs - before.cpuTimeNs) / (elapsed * 1e9) * 100
            if percent >= 0.05 { ranked.append((pid, percent)) }
        }
        ranked.sort { $0.percent != $1.percent ? $0.percent > $1.percent : $0.pid < $1.pid }
        return Array(ranked.prefix(limit))
    }

    /// Largest physical footprints in a snapshot.
    public static func topMemory(_ current: [pid_t: ProcessUsage], limit: Int) -> [(pid: pid_t, bytes: UInt64)] {
        guard limit > 0 else { return [] }
        let ranked = current.filter { $0.value.footprintBytes > 0 }
            .map { (pid: $0.key, bytes: $0.value.footprintBytes) }
            .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.pid < $1.pid }
        return Array(ranked.prefix(limit))
    }
}

/// A Bool shared between the main thread (dropdown open/close) and a module's sampling queue.
public final class AtomicFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool
    public init(_ value: Bool = false) { self.value = value }
    public func get() -> Bool { lock.lock(); defer { lock.unlock() }; return value }
    public func set(_ newValue: Bool) { lock.lock(); value = newValue; lock.unlock() }
}
