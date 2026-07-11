import Foundation
import OpenStatKit

/// CPU usage module: aggregate + per-core (E/P cluster) utilization for Apple Silicon.
///
/// AIDEV-TODO(CPUModule): implement the real reader — see docs/metrics-apis.md §1.
///   1. host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, ...) → per-core
///      USER/SYSTEM/IDLE/NICE ticks.
///   2. % from deltas vs the PREVIOUS sample using WRAPPING subtraction (&-) — ticks are UInt32
///      and overflow. inUse = (user&-p)+(system&-p)+(nice&-p); total = inUse + (idle&-p).
///   3. Apple Silicon E/P split: hw.perflevel0.logicalcpu (P) / hw.perflevel1.logicalcpu (E);
///      average each cluster separately (per-core % isn't comparable across heterogeneous cores).
///   4. vm_deallocate the returned processor_info buffer.
///   5. Push aggregate % into `history`, return title (e.g. "42%") + sparkline.
/// Keep this file self-contained; put any C interop in a small helper here (Kit stays UI-only).
public final class CPUModule: MenuBarModule {
    public let id = "cpu"
    public let displayName = "CPU"
    public let sampleInterval: TimeInterval = 2

    private var history = SampleHistory(capacity: 30)

    public init() {}

    public func sample() -> ModuleDisplay? {
        // Placeholder until the real host_processor_info reader lands.
        history.push(0)
        Log.modules.debug("CPUModule placeholder sample [OS-CPU00]")
        return ModuleDisplay(
            title: "CPU",
            graph: GraphSpec(values: history.normalized(max: 100), color: .systemBlue)
        )
    }
}
