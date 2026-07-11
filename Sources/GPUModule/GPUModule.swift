import Foundation
import OpenStatKit

/// GPU utilization module (Apple Silicon, AGX).
///
/// AIDEV-TODO(GPUModule): implement the real reader — see docs/sensors-gpu.md §2.
///   1. Broad path: IORegistry IOAccelerator -> "PerformanceStatistics" dict ->
///      "Device Utilization %" (aliases "GPU Activity(%)", "GPU Core Utilization"). Unprivileged.
///   2. Precise (Apple Silicon): IOReport group "GPU Stats" / subgroup "GPU Performance States";
///      utilization = 1 - idle-state residency fraction from IOReportCreateSamplesDelta. No sudo.
///   3. Apple Silicon only (AGX driver) — no Intel discrete-GPU paths.
///   4. Feed % into SampleHistory; title like "42%".
public final class GPUModule: MenuBarModule {
    public let id = "gpu"
    public let displayName = "GPU"
    public let sampleInterval: TimeInterval = 2

    private var history = SampleHistory(capacity: 30)

    public init() {}

    public func sample() -> ModuleDisplay? {
        // Placeholder until the real IOAccelerator/IOReport reader lands.
        history.push(0)
        Log.modules.debug("GPUModule placeholder sample [OS-GPU00]")
        return ModuleDisplay(
            title: "GPU",
            graph: GraphSpec(values: history.normalized(max: 100), color: .systemPurple)
        )
    }
}
