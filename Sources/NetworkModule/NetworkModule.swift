import AppKit
import Foundation
import SystemConfiguration
import OpenStatKit

// MARK: - Pure arithmetic (testable, no syscalls)

/// Cumulative byte counters for one interface (or a sum of interfaces), read from `if_data64`.
/// AIDEV-NOTE: OS-NET; these are 64-bit monotonic counters from NET_RT_IFLIST2 (docs/metrics-apis.md
/// §3a) — NOT the 32-bit `if_data` from getifaddrs, which wraps at 4 GiB.
struct InterfaceCounters: Equatable {
    var inBytes: UInt64
    var outBytes: UInt64
}

/// Instantaneous throughput derived from two counter snapshots.
struct Throughput: Equatable {
    var downBytesPerSec: Double
    var upBytesPerSec: Double
    /// Combined down+up rate — what the sparkline plots.
    var totalBytesPerSec: Double { downBytesPerSec + upBytesPerSec }
}

/// Ceiling for a single direction's rate. Any computed rate above this is treated as a counter
/// reset / rollover artifact and reported as 0. Rationale: a genuine 64-bit wrap yields a small
/// true delta via `&-` (handled correctly), whereas a reset (interface bounced, counter jumps
/// DOWN without wrapping) makes `current &- previous` land near 2^64 → a rate ~1e18 B/s. 1 TB/s
/// (8 Tbps) sits far above any physical Mac link (Thunderbolt 5 ≈ 120 Gbps) yet ~7 orders of
/// magnitude below any reset artifact, so it cleanly separates the two.
let defaultMaxBytesPerSec: Double = 1_000_000_000_000

/// Down/up bytes-per-second from two cumulative snapshots taken `interval` seconds apart.
///
/// AIDEV-NOTE: OS-NET-MATH; wrapping subtraction (`&-`) is load-bearing — a genuine 64-bit counter
/// wrap produces the correct small delta, while a counter RESET produces a ~2^64 delta that the
/// `maxBytesPerSec` ceiling rejects (→ 0). Returns nil when `interval <= 0` (no baseline / bad clock).
func computeThroughput(previous: InterfaceCounters,
                       current: InterfaceCounters,
                       interval: TimeInterval,
                       maxBytesPerSec: Double = defaultMaxBytesPerSec) -> Throughput? {
    guard interval > 0 else { return nil }

    func ratePerSec(_ prev: UInt64, _ cur: UInt64) -> Double {
        let delta = cur &- prev                // wrapping: real wrap → small delta; reset → ~2^64
        let rate = Double(delta) / interval
        return rate > maxBytesPerSec ? 0 : rate   // implausible → treat as reset/rollover → 0
    }

    return Throughput(
        downBytesPerSec: ratePerSec(previous.inBytes, current.inBytes),
        upBytesPerSec: ratePerSec(previous.outBytes, current.outBytes)
    )
}

/// Format a bytes/sec rate the way the menu bar shows it, e.g. `1.2 MB/s`, `340 KB/s`, `0 B/s`.
/// Decimal units (1 KB = 1000 B) match the network convention; one decimal place below 10, none
/// above, to keep the string short in the menu bar.
func humanizeRate(_ bytesPerSec: Double) -> String {
    let b = Swift.max(0, bytesPerSec)
    let units: [(threshold: Double, symbol: String)] = [(1e9, "GB"), (1e6, "MB"), (1e3, "KB")]
    for (threshold, symbol) in units where b >= threshold {
        let value = b / threshold
        return value < 10
            ? String(format: "%.1f %@/s", value, symbol)
            : String(format: "%.0f %@/s", value, symbol)
    }
    return String(format: "%.0f B/s", b)
}

// MARK: - Module

/// Network throughput module: down/up bytes-per-second on the primary interface.
///
/// Reads 64-bit cumulative byte counters via BSD `sysctl(NET_RT_IFLIST2)` and resolves the active
/// interface via `SCDynamicStore` (never hardcodes en0). All reads are read-only, no root, no
/// entitlement. See docs/metrics-apis.md §3.
///
/// AIDEV-NOTE: OS-NET; stateful — keeps the previous snapshot for the delta. First sample only
/// establishes the baseline and returns nil (no bogus reading).
///
/// Interface selection: prefer the SCDynamicStore PrimaryInterface (the default-route interface);
/// if it can't be resolved or isn't present in the list, fall back to the SUM of all non-loopback
/// interfaces. The sparkline auto-scales against the rolling peak of recent samples, floored at
/// `graphFloorBytesPerSec` so idle traffic doesn't fill the graph.
public final class NetworkModule: MenuBarModule {
    public let id = "network"
    public let displayName = "Network"
    public let symbolName = "arrow.up.arrow.down"
    public let sampleInterval: TimeInterval = 2

    /// Minimum sparkline scale (1 MB/s): below this the graph stays proportionally short instead of
    /// snapping a few idle bytes/sec to full height.
    private static let graphFloorBytesPerSec: Double = 1_000_000

    private var history = SampleHistory(capacity: 30)

    /// Previous cumulative counters; nil until the first successful read establishes a baseline.
    private var previousCounters: InterfaceCounters?

    public init() {}

    public func sample() -> ModuleDisplay? {
        guard let read = Self.readInterfaceCounters() else {
            Log.modules.error("NetworkModule sample skipped: interface counters unavailable [OS-NET01]")
            return nil
        }
        let (current, interfaceLabel) = read
        defer { previousCounters = current }

        guard let previous = previousCounters else {
            Log.modules.debug("NetworkModule establishing first-sample baseline [OS-NET02]")
            return nil
        }

        guard let throughput = computeThroughput(previous: previous, current: current,
                                                  interval: sampleInterval) else {
            // interval <= 0 — shouldn't happen with the fixed 2 s period, but honor the guard.
            return nil
        }

        history.push(throughput.totalBytesPerSec)
        let scale = Swift.max(history.values.max() ?? 0, Self.graphFloorBytesPerSec)

        // Header + tooltip headline: just the combined rate; the dropdown rows split down/up.
        let title = humanizeRate(throughput.totalBytesPerSec)
        Log.modules.debug(
            "NetworkModule down=\(throughput.downBytesPerSec, format: .fixed(precision: 0)) up=\(throughput.upBytesPerSec, format: .fixed(precision: 0)) B/s [OS-NET03]"
        )

        return ModuleDisplay(
            title: title,
            graph: GraphSpec(values: history.normalized(max: scale), color: .systemTeal),
            details: [DetailSection(rows: [
                DetailRow("Download", humanizeRate(throughput.downBytesPerSec), color: .systemTeal),
                DetailRow("Upload", humanizeRate(throughput.upBytesPerSec), color: .systemIndigo),
                DetailRow("Peak, last minute", humanizeRate(history.values.max() ?? 0)),
                DetailRow("Interface", interfaceLabel),
            ])]
        )
    }

    // MARK: - System readers (syscalls; not unit-tested directly)

    /// Cumulative byte counters for the active interface (or sum of non-loopback interfaces).
    /// Returns nil on syscall failure or if the buffer contains no interface-info messages.
    ///
    /// AIDEV-NOTE: OS-NET-SYSCTL; two-call sysctl (size-probe → alloc → read). Messages are walked by
    /// `ifm_msglen`; `if_msghdr` and `if_msghdr2` share the same leading fields, so we read the common
    /// header for length/type/flags/index and only reinterpret RTM_IFINFO2 records as `if_msghdr2`.
    /// Copied out with `memcpy` (not `.pointee`) because record offsets aren't 8-byte aligned and
    /// `if_data64` holds UInt64 fields.
    /// Also returns a display label: the primary interface name, or "All interfaces" for the fallback.
    private static func readInterfaceCounters() -> (InterfaceCounters, String)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]

        var len = 0
        guard sysctl(&mib, u_int(mib.count), nil, &len, nil, 0) == 0, len > 0 else {
            Log.modules.error("NetworkModule sysctl size-probe failed errno=\(errno) [OS-NET04]")
            return nil
        }

        let buffer = UnsafeMutableRawPointer.allocate(
            byteCount: len, alignment: MemoryLayout<if_msghdr2>.alignment)
        defer { buffer.deallocate() }

        guard sysctl(&mib, u_int(mib.count), buffer, &len, nil, 0) == 0 else {
            Log.modules.error("NetworkModule sysctl read failed errno=\(errno) [OS-NET05]")
            return nil
        }

        let primaryName = readPrimaryInterfaceName()

        var primary = InterfaceCounters(inBytes: 0, outBytes: 0)
        var foundPrimary = false
        var allNonLoopback = InterfaceCounters(inBytes: 0, outBytes: 0)
        var interfaceMessages = 0

        var offset = 0
        let headerSize = MemoryLayout<if_msghdr>.size
        let header2Size = MemoryLayout<if_msghdr2>.size
        while offset + headerSize <= len {
            var header = if_msghdr()
            memcpy(&header, buffer.advanced(by: offset), headerSize)

            let msglen = Int(header.ifm_msglen)
            guard msglen > 0 else { break }   // guard against a zero-length record spinning forever

            if Int32(header.ifm_type) == RTM_IFINFO2, offset + header2Size <= len {
                var record = if_msghdr2()
                memcpy(&record, buffer.advanced(by: offset), header2Size)
                interfaceMessages += 1

                let inBytes = record.ifm_data.ifi_ibytes
                let outBytes = record.ifm_data.ifi_obytes
                let isLoopback = (record.ifm_flags & Int32(IFF_LOOPBACK)) != 0
                let name = interfaceName(forIndex: record.ifm_index)

                if let primaryName, name == primaryName {
                    primary.inBytes = inBytes
                    primary.outBytes = outBytes
                    foundPrimary = true
                }
                if !isLoopback {
                    allNonLoopback.inBytes &+= inBytes
                    allNonLoopback.outBytes &+= outBytes
                }
            }

            offset += msglen
        }

        guard interfaceMessages > 0 else {
            Log.modules.error("NetworkModule no RTM_IFINFO2 records in sysctl buffer [OS-NET06]")
            return nil
        }

        if let primaryName, foundPrimary {
            return (primary, primaryName)
        }
        // No resolvable primary (e.g. offline / no default IPv4 route) — sum all non-loopback links.
        return (allNonLoopback, "All interfaces")
    }

    /// Name of the primary (default-route) interface via SCDynamicStore, e.g. "en0". nil when
    /// unavailable (offline, or the store/key can't be read) — callers fall back to all interfaces.
    private static func readPrimaryInterfaceName() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "com.openstat.network" as CFString, nil, nil),
              let info = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString)
                as? [String: Any]
        else {
            return nil
        }
        return info["PrimaryInterface"] as? String
    }

    /// Interface name for a BSD interface index via `if_indextoname`, or nil if it can't be resolved.
    private static func interfaceName(forIndex index: UInt16) -> String? {
        var nameBuffer = [CChar](repeating: 0, count: Int(IFNAMSIZ))
        guard if_indextoname(UInt32(index), &nameBuffer) != nil else { return nil }
        return String(cString: nameBuffer)
    }
}
