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
    public let displayName = "Temperature"
    public let symbolName = "thermometer.medium"
    public let sampleInterval: TimeInterval = 5
    public let readouts = SensorsModule.barCategories.map {
        Readout($0.rawValue, name: "\($0.label) temperature", label: $0.label, widest: "100°")
    }

    /// Devices offered as menu-bar values, headline first (saved by raw value; see `Readout`).
    static let barCategories: [SensorCategory] = [.cpu, .gpu, .soc, .memory, .ssd, .battery]

    /// Menu-bar sparkline scale: a fixed 110 C ceiling (the plausibility max) so the line height is
    /// comparable tick-to-tick and across launches, not auto-scaled to the recent window.
    static let graphMaxC = 110.0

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
            readings: Self.barReadings(readings),
            graph: GraphSpec(values: history.normalized(max: Self.graphMaxC), color: Self.heatColor(cpu)),
            level: Self.meterFraction(cpu),
            details: Self.detailSections(readings)
        )
    }

    /// Row order: the devices users care about first, unclassified sensors last.
    static let sectionOrder: [SensorCategory] = [.cpu, .gpu, .soc, .memory, .ssd, .battery, .ambient, .other]

    /// Per-device temperature summary: ONE meter row per category that has plausible readings —
    /// "avg° · max°", meter filled by the average and tinted by heat. Implausible readings are dropped.
    ///
    /// AIDEV-NOTE: OS-SEN-GRID; pure (unit-tested). Summarized (not every sensor) to keep the dropdown
    /// laptop-sized — an M1 Max exposes ~300 keys. A full per-sensor list belongs in a separate
    /// window (openstat-menu-7l6 tracks friendlier per-chip labels).
    static func detailSections(_ readings: [TemperatureReading]) -> [DetailSection] {
        let plausible = readings.filter { SensorMath.isPlausible($0.celsius) }
        let rows: [DetailRow] = sectionOrder.compactMap { category in
            let values = plausible.filter { $0.category == category }.map(\.celsius)
            guard let maxC = values.max(),
                  let mean = SensorMath.representative(plausible, category: category) else { return nil }
            return DetailRow(category.label, "\(format(mean)) · max \(format(maxC))",
                             color: heatColor(mean), fraction: meterFraction(mean))
        }
        return rows.isEmpty ? [] : [DetailSection(title: "Average · hottest sensor", rows: rows)]
    }

    /// Average temperature of each device that has plausible readings, by category raw value.
    static func barReadings(_ readings: [TemperatureReading]) -> [String: String] {
        var result: [String: String] = [:]
        for category in barCategories {
            result[category.rawValue] = SensorMath.representative(readings, category: category).map(format)
        }
        return result
    }

    /// Meter fill: 20 °C (cold idle) → empty, 110 °C (plausibility ceiling) → full.
    static func meterFraction(_ celsius: Double) -> Double {
        min(1, max(0, (celsius - 20) / (graphMaxC - 20)))
    }

    /// Green below 60 °C, orange to 85 °C, red above (roughly: fine / working hard / near throttle).
    static func heatColor(_ celsius: Double) -> NSColor {
        celsius < 60 ? .systemGreen : (celsius < 85 ? .systemOrange : .systemRed)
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
