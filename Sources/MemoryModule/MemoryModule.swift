import Foundation
import OpenStatKit

/// Memory usage module: used / app / wired / compressed + memory-pressure level.
///
/// AIDEV-TODO(MemoryModule): implement the real reader — see docs/metrics-apis.md §2.
///   1. host_statistics64(mach_host_self(), HOST_VM_INFO64, ...) → vm_statistics64 page counts.
///   2. Pages → bytes via host_page_size() — Apple Silicon is 16 KB, NEVER hardcode 4096.
///   3. Total RAM via sysctlbyname("hw.memsize").
///   4. used = active+inactive+speculative+wired+compressed - purgeable - external;
///      app = used - wired - compressed; free = total - used.
///   5. Pressure: sysctl kern.memorystatus_vm_pressure_level (1/2/4) and/or
///      DispatchSource.makeMemoryPressureSource (seed initial state from the sysctl).
///   6. Push used-fraction into `history`, return title (e.g. "12.3 GB") + sparkline.
public final class MemoryModule: MenuBarModule {
    public let id = "memory"
    public let displayName = "MEM"
    public let sampleInterval: TimeInterval = 3

    private var history = SampleHistory(capacity: 30)

    public init() {}

    public func sample() -> ModuleDisplay? {
        // Placeholder until the real host_statistics64 reader lands.
        history.push(0)
        Log.modules.debug("MemoryModule placeholder sample [OS-MEM00]")
        return ModuleDisplay(
            title: "MEM",
            graph: GraphSpec(values: history.normalized(max: 1), color: .systemGreen)
        )
    }
}
