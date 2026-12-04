import Darwin
import Foundation

/// What the app and its optional privileged helper share: names, the XPC protocol, the process
/// scan, and the wire format. Foundation only, so the root helper links nothing it doesn't need.
///
/// AIDEV-NOTE: OS-HELPER; the helper runs as ROOT. Keep its surface this small: methods that take
/// no input and return read-only counters. Do not add anything that takes a path, a pid to act on,
/// or a command. Both ends pin the other's code signature (identifier + team) before talking.
public enum HelperShared {
    public static let appIdentifier = "com.openstat.app"
    public static let helperIdentifier = "com.openstat.app.helper"
    public static let machServiceName = "com.openstat.app.helper"
    public static let daemonPlistName = "com.openstat.app.helper.plist"
    public static let teamID = "9922U2YSY3"
    /// Bump when the protocol or wire format changes; the app ignores a helper that disagrees.
    public static let protocolVersion = 1

    /// Code-signing requirement for a peer with this identifier, signed by our Developer ID team.
    public static func requirement(identifier: String) -> String {
        "identifier \"\(identifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\""
    }
}

@objc public protocol OpenStatHelperProtocol {
    func protocolVersion(reply: @escaping (Int) -> Void)
    /// Every process's cumulative CPU time and memory footprint, encoded by `ProcessWire`.
    func processSnapshot(reply: @escaping (Data) -> Void)
}

/// One process's cumulative counters.
public struct ProcessCounters: Equatable {
    public var pid: Int32
    /// Total CPU time (user + system) so far, in nanoseconds.
    public var cpuTimeNs: UInt64
    /// Physical footprint in bytes (Activity Monitor's "Memory").
    public var footprintBytes: UInt64
    public init(pid: Int32, cpuTimeNs: UInt64, footprintBytes: UInt64) {
        self.pid = pid
        self.cpuTimeNs = cpuTimeNs
        self.footprintBytes = footprintBytes
    }
}

public enum ProcessScan {
    /// Counters for every process this caller may read: its own user's when unprivileged, all of
    /// them as root. Unreadable pids (other users', exited mid-scan) are skipped. ~5 ms per 1000.
    public static func all() -> [ProcessCounters] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)   // headroom for new processes
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride)))
        guard count > 0 else { return [] }

        var result: [ProcessCounters] = []
        result.reserveCapacity(count)
        for pid in pids.prefix(count) where pid >= 0 {
            var info = rusage_info_v4()
            let rc = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard rc == 0 else { continue }
            result.append(ProcessCounters(pid: pid,
                                          cpuTimeNs: machToNanos(info.ri_user_time &+ info.ri_system_time),
                                          footprintBytes: info.ri_phys_footprint))
        }
        return result
    }

    /// rusage CPU times are in Mach absolute-time units (125/3 ns on Apple Silicon), not ns.
    private static let timebase: mach_timebase_info_data_t = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return tb.denom == 0 ? mach_timebase_info_data_t(numer: 1, denom: 1) : tb
    }()

    private static func machToNanos(_ ticks: UInt64) -> UInt64 {
        let (hi, lo) = ticks.multipliedFullWidth(by: UInt64(timebase.numer))
        return UInt64(timebase.denom).dividingFullWidth((hi % UInt64(timebase.denom), lo)).quotient
    }
}

/// Wire format for a snapshot: 20 little-endian bytes per process (Int32 pid, UInt64 CPU ns,
/// UInt64 footprint). Fixed-size records, so nothing in it can make the reader allocate or loop
/// beyond the data's own length.
public enum ProcessWire {
    static let recordSize = 20
    /// Far above any real process count; a larger payload is refused outright.
    static let maxRecords = 100_000

    public static func encode(_ processes: [ProcessCounters]) -> Data {
        var data = Data(capacity: processes.count * recordSize)
        for p in processes.prefix(maxRecords) {
            withUnsafeBytes(of: p.pid.littleEndian) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: p.cpuTimeNs.littleEndian) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: p.footprintBytes.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    /// nil unless the data is a whole number of records, within the cap, with no negative pid.
    public static func decode(_ data: Data) -> [ProcessCounters]? {
        guard data.count % recordSize == 0, data.count / recordSize <= maxRecords else { return nil }
        var result: [ProcessCounters] = []
        result.reserveCapacity(data.count / recordSize)
        let bytes = [UInt8](data)
        for offset in stride(from: 0, to: bytes.count, by: recordSize) {
            func read<T: FixedWidthInteger>(_ at: Int, _: T.Type) -> T {
                var v: T = 0
                for i in 0..<MemoryLayout<T>.size { v |= T(truncatingIfNeeded: bytes[at + i]) << T(8 * i) }
                return v
            }
            let pid = Int32(bitPattern: read(offset, UInt32.self))
            guard pid >= 0 else { return nil }
            result.append(ProcessCounters(pid: pid, cpuTimeNs: read(offset + 4, UInt64.self),
                                          footprintBytes: read(offset + 12, UInt64.self)))
        }
        return result
    }
}
