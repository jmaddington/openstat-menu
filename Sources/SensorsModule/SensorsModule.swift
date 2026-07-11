import AppKit
import OpenStatKit

/// Temperature module (Apple Silicon). Reads every device temperature this box exposes via
/// `SensorsReader` (AppleSMC primary + IOHID secondary) and shows one representative CPU temperature
/// in the menu bar with a sparkline of its recent history. See docs/sensors-gpu.md §1.
///
/// AIDEV-NOTE: OS-SEN-MODULE; v1 surfaces a single CPU readout, but `SensorsReader.readAll()` already
/// returns ALL classified sensors (CPU/GPU/SOC/battery/…) so the Phase-4 multi-sensor grid can
/// consume the same reader without changing the reading path. Sensor reads are heavier than the
/// CPU/GPU ticks (SMC key sweep, IOHID service copy), so we sample less often (5 s).
public final class SensorsModule: MenuBarModule {
    public let id = "sensors"
    public let displayName = "Temp"
    public let sampleInterval: TimeInterval = 5

    /// Menu-bar sparkline scale: a fixed 110 C ceiling (the plausibility max) so the line height is
    /// comparable tick-to-tick and across launches, not auto-scaled to the recent window.
    private static let graphMaxC = 110.0

    /// Category the menu-bar headline tracks. CPU is the throttle-relevant one users watch; on this
    /// M1 Max it comes from the SMC `Tp*`/`Te*` core sensors.
    private static let headlineCategory: SensorCategory = .cpu

    private let reader: SensorsReader
    private var history = SampleHistory(capacity: 30)
    private var loggedNoSensors = false

    public init() {
        self.reader = SensorsReader()
    }

    /// Testing seam: inject a reader (production uses the default `SensorsReader`).
    init(reader: SensorsReader) {
        self.reader = reader
    }

    public func sample() -> ModuleDisplay? {
        let readings = reader.readAll()
        guard let cpu = SensorMath.representative(readings, category: Self.headlineCategory) else {
            if !loggedNoSensors {
                loggedNoSensors = true
                Log.modules.error("SensorsModule no plausible CPU temperature; module idle [OS-SEN05]")
            }
            return nil
        }

        history.push(cpu)
        let title = "\(Int(cpu.rounded()))°C"
        // GPU/SOC are read too (for the Phase-4 grid); log them so a live run confirms all sources.
        let gpu = SensorMath.representative(readings, category: .gpu).map { String(format: "%.0f", $0) } ?? "-"
        Log.modules.debug("SensorsModule sample cpu=\(title, privacy: .public) gpu=\(gpu, privacy: .public) sensors=\(readings.count, privacy: .public) [OS-SEN06]")

        return ModuleDisplay(
            title: title,
            graph: GraphSpec(values: history.normalized(max: Self.graphMaxC), color: .systemOrange)
        )
    }
}
