import Foundation

/// Which device a temperature sensor belongs to. Classification is a best-effort mapping of
/// undocumented SMC keys / IOHID product names — see `SensorClassifier`.
public enum SensorCategory: String, Equatable, CaseIterable, Sendable {
    case cpu
    case gpu
    case soc
    case memory
    case battery
    case ssd
    case ambient
    case other
}

/// Where a reading came from. Both are private, unprivileged Apple-Silicon sources.
public enum SensorSource: String, Equatable, Sendable {
    case smc
    case iohid
}

/// One decoded temperature reading. `name` is the raw sensor identifier (SMC 4-char key like
/// `"Tp0T"`, or IOHID "Product" name like `"GPU MTR Temp Sensor"`) so Phase 4 can show it verbatim.
public struct TemperatureReading: Equatable, Sendable {
    public let name: String
    public let category: SensorCategory
    public let celsius: Double
    public let source: SensorSource

    public init(name: String, category: SensorCategory, celsius: Double, source: SensorSource) {
        self.name = name
        self.category = category
        self.celsius = celsius
        self.source = source
    }
}

/// Pure temperature helpers: SMC byte decode, sensor classification, the plausibility filter, and
/// representative-value selection. No IOKit here — this is the unit-test seam that `SensorsReader`
/// feeds with raw bytes/names from `SensorKitC`.
///
/// AIDEV-NOTE: OS-SEN-PURE; keep this file free of IOKit/CoreFoundation so tests need no hardware.
public enum SensorMath {

    // MARK: - Plausibility filter (docs/sensors-gpu.md §1/§4)

    /// Sane physical range for a real on-die temperature. Apple-Silicon HID/SMC hubs report bogus
    /// sensors: negative/zero PMU devices, disconnected `flt` reading 0, and mis-typed `ioft` keys
    /// that decode to astronomically large numbers. Stats/btop discard anything <10 or >110 C.
    public static let minPlausibleC = 10.0
    public static let maxPlausibleC = 110.0

    public static func isPlausible(_ celsius: Double) -> Bool {
        celsius.isFinite && celsius >= minPlausibleC && celsius <= maxPlausibleC
    }

    // MARK: - SMC data-type decode (docs/sensors-gpu.md §1a)

    /// FourCharCode for a 4-byte ASCII data-type string (e.g. `"flt "`), MSB-first — matches how
    /// `SensorKitC` packs `SKSMCKeyDesc.type`. Non-4-char input returns 0.
    public static func fourCharCode(_ s: String) -> UInt32 {
        let bytes = Array(s.utf8)
        guard bytes.count == 4 else { return 0 }
        return (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16)
             | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
    }

    static let typeFLT = fourCharCode("flt ")
    static let typeSP78 = fourCharCode("sp78")

    /// Decode raw SMC payload bytes to degrees Celsius by the key's `dataType`.
    ///   * `flt ` — 4-byte little-endian IEEE-754 float (the Apple-Silicon temperature format).
    ///   * `sp78` — 2-byte signed fixed point, value = rawBigEndianInt16 / 256 (classic Intel temp).
    /// Any other type (e.g. `ui8`, or the 8-byte `ioft` GPU keys that carry non-temperature data)
    /// returns nil so the caller drops it rather than surfacing garbage.
    public static func decodeSMC(type: UInt32, bytes: [UInt8]) -> Double? {
        switch type {
        case typeFLT where bytes.count >= 4:
            let bits = UInt32(bytes[0]) | (UInt32(bytes[1]) << 8)
                     | (UInt32(bytes[2]) << 16) | (UInt32(bytes[3]) << 24)
            let value = Double(Float(bitPattern: bits))
            return value.isFinite ? value : nil
        case typeSP78 where bytes.count >= 2:
            let raw = Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
            return Double(raw) / 256.0
        default:
            return nil
        }
    }

    // MARK: - Representative value

    /// Pick a single representative temperature for a category from a set of readings: the mean of
    /// all plausible readings in that category (btop averages the CPU-cluster sensors the same way).
    /// Returns nil when the category has no plausible reading. Averaging (vs. max) keeps the menu-bar
    /// number and its sparkline stable against a single noisy core hot-spot.
    public static func representative(_ readings: [TemperatureReading],
                                      category: SensorCategory) -> Double? {
        let values = readings.lazy
            .filter { $0.category == category && isPlausible($0.celsius) }
            .map(\.celsius)
        var sum = 0.0
        var n = 0
        for v in values { sum += v; n += 1 }
        return n > 0 ? sum / Double(n) : nil
    }
}

/// Maps raw sensor identifiers to a `SensorCategory`. Split from `SensorMath` only for readability;
/// also pure and unit-tested.
///
/// AIDEV-NOTE: OS-SEN-CLASSIFY; SMC keys are case-sensitive on the 2nd char — lowercase `Tp/Te/Tg/Ts`
/// are the per-cluster CPU/GPU/SOC die sensors, but uppercase `TP…`/`TG…` are unrelated (power
/// delivery, 8-byte `ioft`) and must NOT be treated as CPU/GPU. Verified on this M1 Max via probe.
public enum SensorClassifier {

    /// Classify a 4-char SMC key. Only the confidently-known Apple-Silicon prefixes map to a device;
    /// everything else is `.other` (still surfaced in the full dump, just not a headline sensor).
    public static func classifySMC(key: String) -> SensorCategory {
        if key.hasPrefix("Tp") || key.hasPrefix("Te") { return .cpu } // P-core / E-core clusters
        if key.hasPrefix("Tg") { return .gpu }                        // GPU clusters
        if key.hasPrefix("Ts") { return .soc }                        // SoC
        if key.hasPrefix("TB") { return .battery }                    // TB0T/TB1T/TB2T battery
        // AIDEV-TODO(SensorClassifier): finer buckets are deferred to avoid over-claiming without a
        //   per-chip authoritative map — candidates seen on this M1 Max: Tm*≈memory, TH0*/TaL*≈SSD/
        //   NAND, TA0*≈ambient. They currently fall to .other (still surfaced in the full dump); add
        //   verified mappings when building the Phase-4 grid. See docs/sensors-gpu.md §4 (key reuse).
        return .other
    }

    /// Classify an IOHID "Product" name. Names vary wildly by machine: this M1 Max exposes only
    /// generic `PMU tdie*`/`gas gauge battery`/`NAND CH0 temp`, while other M-series expose the
    /// nicer `pACC/eACC/GPU/SOC MTR Temp Sensor` names — this handles both so it is forward-portable.
    public static func classifyHID(name: String) -> SensorCategory {
        let n = name.lowercased()
        if n.contains("gas gauge") || n.contains("battery") { return .battery }
        if n.contains("nand") || n.contains("ssd") { return .ssd }
        if n.contains("gpu") { return .gpu }
        if n.contains("pacc") || n.contains("eacc") || n.contains("cpu") { return .cpu }
        if n.contains("soc") { return .soc }
        return .other // PMU tdie/tdev/tcal, ANE, and other unlabeled zones
    }
}
