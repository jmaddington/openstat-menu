import Foundation
import IOKit
import OpenStatKit

/// GPU utilization module (Apple Silicon, AGX integrated GPU).
///
/// Reads the whole-GPU busy percent from the unprivileged `IOAccelerator` IORegistry node's
/// nested `PerformanceStatistics` dictionary. No root, no entitlement. See docs/sensors-gpu.md §2a.
///
/// AIDEV-NOTE: OS-GPU; Apple Silicon has a single integrated GPU (IOClass `AGXAcceleratorG13X` on
/// M1 Max). We ship the IOAccelerator path only — see the IOReport AIDEV-TODO below for the
/// (deliberately un-shipped) precise DVFS-residency source.
public final class GPUModule: MenuBarModule {
    public let id = "gpu"
    public let displayName = "GPU"
    public let symbolName = "square.stack.3d.up"
    public let sampleInterval: TimeInterval = 2
    public let readouts = [Readout("usage", name: "GPU usage", label: "GPU", widest: "100%")]

    private var history = SampleHistory(capacity: 60)

    /// Guards the "no GPU utilization on this hardware" log so it fires once, not every tick.
    private var loggedNoUtilization = false

    public init() {}

    public func sample() -> ModuleDisplay? {
        guard let percent = Self.readIOAcceleratorUtilization() else {
            if !loggedNoUtilization {
                loggedNoUtilization = true
                Log.modules.error("GPUModule no GPU utilization available; module idle [OS-GPU05]")
            }
            return nil
        }

        history.push(percent)
        let title = "\(Int(percent.rounded()))%"
        Log.modules.debug("GPUModule sample \(title, privacy: .public) [OS-GPU06]")
        return ModuleDisplay(
            title: title,
            readings: ["usage": title],
            graph: GraphSpec(values: history.normalized(max: 100), color: .systemPurple),
            details: [DetailSection(title: "Last 2 minutes", rows: [
                DetailRow("Peak", "\(Int((history.values.max() ?? percent).rounded()))%"),
                DetailRow("Average", "\(Int(Self.mean(history.values).rounded()))%"),
            ])]
        )
    }

    private static func mean(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    // MARK: - Utilization extraction (pure, unit-tested)

    /// Ordered aliases for the whole-GPU busy percent inside a `PerformanceStatistics` dict. The key
    /// varies by driver/OS version; first present-and-valid one wins. See docs/sensors-gpu.md §2a.
    /// (This box, Apple M1 Max, exposes `"Device Utilization %"`.)
    static let utilizationKeys = ["Device Utilization %", "GPU Activity(%)", "GPU Core Utilization"]

    /// Extract the whole-GPU utilization percent (0...100) from a `PerformanceStatistics`-shaped
    /// dictionary, trying each alias in `utilizationKeys` order. Accepts any numeric representation
    /// (`NSNumber`/`Int`/`Double`). A key holding a non-numeric, negative, or non-finite value is
    /// skipped in favor of the next alias. The result is clamped to 0...100 so a driver quirk can't
    /// produce a nonsense title. Returns nil when no known key yields a usable number.
    ///
    /// AIDEV-NOTE: OS-GPU-EXTRACT; keep this pure (no IOKit) — it is the unit-test seam. The real
    /// IORegistry traversal in `readIOAcceleratorUtilization` just feeds it the nested dict.
    static func utilizationPercent(from stats: [String: Any]) -> Double? {
        for key in utilizationKeys {
            guard let raw = stats[key], let value = numericValue(raw) else { continue }
            guard value.isFinite, value >= 0 else { continue }
            return Swift.min(value, 100)
        }
        return nil
    }

    /// Coerce an IORegistry property value to a Double. Numbers arrive as `NSNumber` (bridged from
    /// CFNumber, and from Swift `Int`/`Double` in synthetic test dicts); anything else yields nil.
    private static func numericValue(_ raw: Any) -> Double? {
        (raw as? NSNumber)?.doubleValue
    }

    // MARK: - IORegistry traversal (IOKit; not unit-tested directly)

    /// Read the whole-GPU utilization percent (0...100) from the `IOAccelerator` IORegistry node.
    ///
    /// Enumerates services of class `kIOAcceleratorClassName`, reads each node's CF properties, and
    /// pulls utilization from the nested `PerformanceStatistics` dict via `utilizationPercent`.
    /// Returns the first node that yields a value (Apple Silicon has one integrated GPU), else nil.
    ///
    /// AIDEV-NOTE: OS-GPU-IOKIT; IOKit object lifetimes are load-bearing. The iterator, each
    /// io_object from `IOIteratorNext`, and the +1 CF dict from `IORegistryEntryCreateCFProperties`
    /// are each released exactly once — `while case let` scopes `service` per iteration so its
    /// `defer` release also fires on the early `return`. `takeRetainedValue()` consumes the CF +1.
    private static func readIOAcceleratorUtilization() -> Double? {
        guard let matching = IOServiceMatching(kIOAcceleratorClassName) else {
            Log.modules.error("GPUModule IOServiceMatching(IOAccelerator) returned nil [OS-GPU01]")
            return nil
        }

        var iterator: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard kr == KERN_SUCCESS else {
            Log.modules.error("GPUModule IOServiceGetMatchingServices failed kr=\(kr, privacy: .public) [OS-GPU02]")
            return nil
        }
        defer { IOObjectRelease(iterator) }

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }

            var properties: Unmanaged<CFMutableDictionary>?
            let pr = IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0)
            guard pr == KERN_SUCCESS,
                  let props = properties?.takeRetainedValue() as? [String: Any] else {
                Log.modules.debug("GPUModule CFProperties read failed pr=\(pr, privacy: .public) [OS-GPU03]")
                continue
            }

            guard let stats = props["PerformanceStatistics"] as? [String: Any],
                  let percent = Self.utilizationPercent(from: stats) else {
                continue
            }
            return percent
        }

        Log.modules.debug("GPUModule no IOAccelerator node exposed a utilization key [OS-GPU04]")
        return nil
    }

    // AIDEV-TODO(GPUModule): Optional precise source — IOReport group "GPU Stats" / subgroup
    //   "GPU Performance States", utilization = 1 - idle-state residency fraction via
    //   IOReportCreateSamplesDelta (docs/sensors-gpu.md §2b). Deliberately NOT shipped: it needs
    //   hand-declared private symbols + `-lIOReport` linking that can't be verified without more
    //   time. The IOAccelerator path above matches `ioreg`/Activity Monitor on this box, so it is
    //   the reliable default. Add IOReport as a preferred source behind this fallback later.
}
