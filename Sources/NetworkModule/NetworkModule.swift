import Foundation
import OpenStatKit

/// Network throughput module: up/down bytes-per-second on the primary interface.
///
/// AIDEV-TODO(NetworkModule): implement the real reader — see docs/metrics-apis.md §3.
///   1. sysctl NET_RT_IFLIST2 -> if_msghdr2.ifm_data (if_data64) for 64-bit ifi_ibytes/ifi_obytes
///      (NOT getifaddrs — its if_data is 32-bit and wraps at 4 GiB; use it only to enumerate names).
///   2. Throughput = byte deltas / interval; clamp deltas against link-rate headroom (reject wraps).
///   3. Primary interface via SCDynamicStore (State:/Network/Global/IPv4 -> PrimaryInterface);
///      never hardcode en0. Classify Wi-Fi/Ethernet via SCNetworkInterface type constants.
///   4. Stateful: keep previous byte counters for the delta. Title like "↓1.2 MB/s ↑200 KB/s".
public final class NetworkModule: MenuBarModule {
    public let id = "network"
    public let displayName = "NET"
    public let sampleInterval: TimeInterval = 2

    private var history = SampleHistory(capacity: 30)

    public init() {}

    public func sample() -> ModuleDisplay? {
        // Placeholder until the real NET_RT_IFLIST2 reader lands.
        history.push(0)
        Log.modules.debug("NetworkModule placeholder sample [OS-NET00]")
        return ModuleDisplay(
            title: "NET",
            graph: GraphSpec(values: history.normalized(max: 1), color: .systemTeal)
        )
    }
}
