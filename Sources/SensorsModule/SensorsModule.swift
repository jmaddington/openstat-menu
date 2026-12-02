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
    static let headlineCategory: SensorCategory = .cpu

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
            graph: GraphSpec(values: history.normalized(max: Self.graphMaxC), color: .systemOrange),
            details: Self.detailSections(readings)
        )
    }

    /// Row order: the devices users care about first, unclassified sensors last.
    static let sectionOrder: [SensorCategory] = [.cpu, .gpu, .soc, .memory, .ssd, .battery, .ambient, .other]

    /// Per-device temperature summary: ONE row per category that has plausible readings —
    /// "avg° / max°", labelled with the sensor count. Implausible readings are dropped, as in the bar.
    ///
    /// AIDEV-NOTE: OS-SEN-GRID; pure (unit-tested). Summarized (not every sensor) to keep the popover
    /// laptop-sized — an M1 Max exposes ~300 keys. A full per-sensor list belongs in a separate
    /// window (openstat-menu-7l6 tracks friendlier per-chip labels).
    static func detailSections(_ readings: [TemperatureReading]) -> [DetailSection] {
        let plausible = readings.filter { SensorMath.isPlausible($0.celsius) }
        let rows: [DetailRow] = sectionOrder.compactMap { category in
            let values = plausible.filter { $0.category == category }.map(\.celsius)
            guard let maxC = values.max(),
                  let mean = SensorMath.representative(plausible, category: category) else { return nil }
            return DetailRow("\(category.label) (\(values.count))",
                             "\(format(mean)) · max \(format(maxC))",
                             color: category == headlineCategory ? .systemOrange : nil)
        }
        return rows.isEmpty ? [] : [DetailSection(rows: rows)]
    }

    static func format(_ celsius: Double) -> String { "\(Int(celsius.rounded()))°" }
}

extension SensorCategory {
    /// Human-readable popover section name.
    var label: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .soc: return "SoC"
        case .memory: return "Memory"
        case .battery: return "Battery"
        case .ssd: return "SSD"
        case .ambient: return "Ambient"
        case .other: return "Other"
        }
    }
}
