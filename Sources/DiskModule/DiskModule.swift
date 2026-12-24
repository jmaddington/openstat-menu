import AppKit
import Foundation
import IOKit
import OpenStatKit
import SensorKitC

/// One mounted volume's capacity, in bytes.
struct VolumeInfo: Equatable {
    var name: String
    var totalBytes: Int64
    var availableBytes: Int64
    var isBoot: Bool

    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(totalBytes - availableBytes) / Double(totalBytes)))
    }
}

/// Cumulative bytes read and written across all drives.
struct DiskCounters: Equatable {
    var readBytes: UInt64
    var writeBytes: UInt64
}

/// One NVMe drive's SMART health, decoded from the raw log.
struct DriveHealth: Equatable {
    var name: String
    /// Any SMART critical-warning bit set (spare low, temperature, reliability, read-only, backup).
    var hasWarning: Bool
    var celsius: Double
    var sparePercent: Int
    var spareThresholdPercent: Int
    /// Share of the drive's rated write endurance already used; can exceed 100.
    var percentUsed: Int
    var bytesWritten: Double
    var powerOnHours: UInt64
    var mediaErrors: UInt64

    var lifeRemaining: Double { Double(max(0, 100 - percentUsed)) / 100 }
}

/// Disk space module: free/used space on every attached, user-visible volume (internal, external,
/// disk images, network shares). The menu-bar level and headline track the boot volume.
///
/// AIDEV-NOTE: OS-DISK; two cadences in one module: read/write throughput (summed over every
/// IOBlockStorageDriver) every 2 s tick, volume space (Foundation resource values) refreshed every
/// 30 s because it changes slowly. No root, no entitlement.
public final class DiskModule: MenuBarModule {
    public let id = "disk"
    public let displayName = "Disk"
    public let symbolName = "internaldrive"
    public let sampleInterval: TimeInterval = 2
    public let readouts = [
        Readout("free", name: "Disk space free", label: "Disk", widest: "888 GB free"),
        Readout("read", name: "Disk read speed", label: "Disk", widest: "R 888 MB/s"),
        Readout("write", name: "Disk write speed", label: "Disk", widest: "W 888 MB/s"),
    ]

    private static let volumeRefreshSeconds: Double = 30
    /// SMART health changes over weeks; re-read it every 5 minutes.
    private static let healthRefreshSeconds: Double = 300
    /// Minimum graph scale (1 MB/s per direction) so idle trickle doesn't fill the graph.
    private static let graphFloorBytesPerSec: Double = 1_000_000

    private var loggedNoVolumes = false
    private var volumes: [VolumeInfo] = []
    private var volumesReadAt: DispatchTime?
    private var health: [DriveHealth] = []
    private var healthReadAt: DispatchTime?
    private var previousIO: (at: DispatchTime, counters: DiskCounters)?
    private var readHistory = SampleHistory(capacity: 60)
    private var writeHistory = SampleHistory(capacity: 60)

    public init() {}

    public func sample() -> ModuleDisplay? {
        let now = DispatchTime.now()
        if volumesReadAt.map({ Double(now.uptimeNanoseconds &- $0.uptimeNanoseconds) / 1e9 >= Self.volumeRefreshSeconds }) ?? true {
            volumes = Self.sorted(Self.readVolumes())
            volumesReadAt = now
            Log.modules.debug("DiskModule volumes=\(self.volumes.count, privacy: .public) [OS-DSK02]")
        }

        if healthReadAt.map({ Double(now.uptimeNanoseconds &- $0.uptimeNanoseconds) / 1e9 >= Self.healthRefreshSeconds }) ?? true {
            health = Self.readHealth()
            healthReadAt = now
        }

        // Throughput needs two readings; the first only sets the baseline (graph appears a tick later).
        var graph: GraphSpec?
        var readings: [String: String] = [:]
        if let counters = Self.readCounters() {
            if let previous = previousIO,
               let rates = Self.ioRates(previous: previous.counters, current: counters,
                                        interval: Double(now.uptimeNanoseconds &- previous.at.uptimeNanoseconds) / 1e9) {
                readHistory.push(rates.read)
                writeHistory.push(rates.write)
                readings["read"] = "R \(Self.formatRate(rates.read))"
                readings["write"] = "W \(Self.formatRate(rates.write))"
                let scale = max(readHistory.values.max() ?? 0, writeHistory.values.max() ?? 0,
                                Self.graphFloorBytesPerSec)
                graph = GraphSpec(
                    values: readHistory.normalized(max: scale), color: .systemTeal,
                    secondary: writeHistory.normalized(max: scale), secondaryColor: .systemPurple,
                    style: .mirrored,
                    legend: [
                        BarSegment("Read", Self.formatRate(rates.read), fraction: 0, color: .systemTeal),
                        BarSegment("Write", Self.formatRate(rates.write), fraction: 0, color: .systemPurple),
                    ])
            }
            previousIO = (now, counters)
        }

        guard let headline = volumes.first(where: \.isBoot) ?? volumes.first else {
            if !loggedNoVolumes {
                loggedNoVolumes = true
                Log.modules.error("DiskModule found no mounted volumes with capacity; module idle [OS-DSK01]")
            }
            return nil
        }
        let title = "\(Self.format(headline.availableBytes)) free"
        readings["free"] = title
        return ModuleDisplay(
            title: title,
            readings: readings,
            graph: graph,
            level: headline.usedFraction,
            details: Self.detailSections(volumes) + Self.healthSections(health)
        )
    }

    // MARK: - Pure (unit-tested)

    /// Boot volume first, then the rest by name (case-insensitive, numeric-aware).
    static func sorted(_ volumes: [VolumeInfo]) -> [VolumeInfo] {
        volumes.sorted {
            if $0.isBoot != $1.isBoot { return $0.isBoot }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// One meter row per volume: "<free> free of <total>", meter = used share, tinted by fullness.
    static func detailSections(_ volumes: [VolumeInfo]) -> [DetailSection] {
        guard !volumes.isEmpty else { return [] }
        return [DetailSection(title: volumes.count == 1 ? "Volume" : "\(volumes.count) volumes", rows: volumes.map {
            DetailRow($0.name, "\(format($0.availableBytes)) free of \(format($0.totalBytes))",
                      color: fullnessColor($0.usedFraction), fraction: $0.usedFraction)
        })]
    }

    /// One card per drive with SMART data: a verdict, wear as a meter, then the few numbers worth
    /// knowing. Summarized on purpose; the raw log has dozens of fields.
    ///
    /// AIDEV-NOTE: OS-DISK-HEALTH; "Life remaining" = 100 - NVMe "percentage used" (the vendor's
    /// estimate of rated write endurance consumed). The verdict turns bad on any SMART critical
    /// warning, media errors, or spare below the drive's own threshold.
    static func healthSections(_ drives: [DriveHealth]) -> [DetailSection] {
        drives.map { d in
            let failing = d.hasWarning || d.mediaErrors > 0 || d.sparePercent < d.spareThresholdPercent
            let worn = d.lifeRemaining <= 0.1
            let verdict = failing ? "Failing" : (worn ? "Worn" : "Good")
            let verdictColor: NSColor = failing ? .systemRed : (worn ? .systemOrange : .systemGreen)
            var rows = [
                DetailRow("Health", verdict, color: verdictColor),
                DetailRow("Life remaining", "\(Int((d.lifeRemaining * 100).rounded()))%",
                          color: d.lifeRemaining <= 0.1 ? .systemRed : (d.lifeRemaining <= 0.2 ? .systemOrange : .systemGreen),
                          fraction: d.lifeRemaining),
                DetailRow("Temperature", String(format: "%.0f°", d.celsius)),
                DetailRow("Written", format(Int64(min(d.bytesWritten, 9e18)))),
                DetailRow("Powered on", formatHours(d.powerOnHours)),
            ]
            if d.mediaErrors > 0 {
                rows.insert(DetailRow("Media errors", "\(d.mediaErrors)", color: .systemRed), at: 1)
            }
            let title = drives.count > 1 && !d.name.isEmpty ? "Drive health · \(d.name)" : "Drive health"
            return DetailSection(title: title, rows: rows)
        }
    }

    /// "37 h" below two days, then days, then years with one decimal.
    static func formatHours(_ hours: UInt64) -> String {
        if hours < 48 { return "\(hours) h" }
        let days = Double(hours) / 24
        return days < 365 ? String(format: "%.0f days", days) : String(format: "%.1f years", days / 365)
    }

    /// Decode one raw SMART log. Data units are 1000 x 512 bytes (NVMe spec).
    static func decodeHealth(name: String, criticalWarning: UInt8, kelvin: UInt16, spare: UInt8, spareThreshold: UInt8,
                             percentUsed: UInt8, dataUnitsWritten: UInt64, powerOnHours: UInt64,
                             mediaErrors: UInt64) -> DriveHealth {
        DriveHealth(name: name, hasWarning: criticalWarning != 0, celsius: Double(kelvin) - 273.15,
                    sparePercent: Int(spare), spareThresholdPercent: Int(spareThreshold),
                    percentUsed: Int(percentUsed), bytesWritten: Double(dataUnitsWritten) * 512_000,
                    powerOnHours: powerOnHours, mediaErrors: mediaErrors)
    }

    /// Blue while there is room, orange from 80% used, red from 90%.
    static func fullnessColor(_ usedFraction: Double) -> NSColor {
        usedFraction >= 0.9 ? .systemRed : (usedFraction >= 0.8 ? .systemOrange : .systemBlue)
    }

    /// Decimal units (1 GB = 10^9 bytes), matching Finder's capacity figures.
    static func format(_ bytes: Int64) -> String {
        let b = Double(max(0, bytes))
        let units: [(Double, String)] = [(1e12, "TB"), (1e9, "GB"), (1e6, "MB")]
        for (threshold, symbol) in units where b >= threshold {
            let value = b / threshold
            return value < 10 ? String(format: "%.1f %@", value, symbol) : String(format: "%.0f %@", value, symbol)
        }
        return String(format: "%.0f KB", b / 1e3)
    }

    /// Read/write bytes per second between two cumulative readings `interval` seconds apart.
    ///
    /// AIDEV-NOTE: OS-DISK-IO; the counters are a SUM over drives, so unplugging one makes the sum
    /// drop: wrapping subtraction then yields ~2^64, which the ceiling (100 GB/s, far above any
    /// drive) turns into 0 for that tick instead of a giant spike. nil when `interval <= 0`.
    static func ioRates(previous: DiskCounters, current: DiskCounters, interval: TimeInterval,
                        maxBytesPerSec: Double = 100e9) -> (read: Double, write: Double)? {
        guard interval > 0 else { return nil }
        func rate(_ prev: UInt64, _ cur: UInt64) -> Double {
            let r = Double(cur &- prev) / interval
            return r > maxBytesPerSec ? 0 : r
        }
        return (rate(previous.readBytes, current.readBytes), rate(previous.writeBytes, current.writeBytes))
    }

    static func formatRate(_ bytesPerSec: Double) -> String {
        "\(format(Int64(max(0, min(bytesPerSec, 9e18)))))/s"
    }

    // MARK: - System readers

    /// Cumulative bytes read/written, summed over every block storage driver (internal + external
    /// drives, disk images). nil if IOKit can't be queried.
    private static func readCounters() -> DiskCounters? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"),
                                           &iterator) == KERN_SUCCESS else {
            Log.modules.error("DiskModule IOBlockStorageDriver lookup failed [OS-DSK03]")
            return nil
        }
        defer { IOObjectRelease(iterator) }
        var total = DiskCounters(readBytes: 0, writeBytes: 0)
        while case let drive = IOIteratorNext(iterator), drive != 0 {
            defer { IOObjectRelease(drive) }
            guard let stats = IORegistryEntryCreateCFProperty(drive, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? [String: Any] else { continue }
            total.readBytes &+= (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            total.writeBytes &+= (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return total
    }

    /// SMART health of every NVMe drive that offers it (Apple's internal SSD does). Empty if none.
    private static func readHealth() -> [DriveHealth] {
        var raw = [SKNVMeHealth](repeating: SKNVMeHealth(), count: 8)
        let count = sk_nvme_copy_health(&raw, Int32(raw.count))
        guard count >= 0 else {
            Log.modules.error("DiskModule NVMe SMART lookup failed [OS-DSK04]")
            return []
        }
        return raw.prefix(Int(count)).map { r in
            let name = withUnsafeBytes(of: r.name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            return decodeHealth(name: name.trimmingCharacters(in: .whitespaces), criticalWarning: r.critical_warning,
                                kelvin: r.temperature_kelvin, spare: r.available_spare,
                                spareThreshold: r.spare_threshold, percentUsed: r.percent_used,
                                dataUnitsWritten: r.data_units_written, powerOnHours: r.power_on_hours,
                                mediaErrors: r.media_errors)
        }
    }

    /// Every user-visible mounted volume that reports a capacity. Hidden system volumes (Preboot,
    /// VM, the read-only system snapshot, …) are skipped by `.skipHiddenVolumes`.
    ///
    /// AIDEV-NOTE: OS-DISK-AVAIL; prefer "available for important usage" (what Finder shows — counts
    /// purgeable space APFS will free on demand); it reads 0 on non-APFS/network volumes, so fall
    /// back to the plain available capacity there.
    private static func readVolumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [
            .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeIsBrowsableKey,
        ]
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) else { return [] }

        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.volumeIsBrowsable ?? true,
                  let total = values.volumeTotalCapacity, total > 0 else { return nil }
            let important = values.volumeAvailableCapacityForImportantUsage ?? 0
            let available = important > 0 ? important : Int64(values.volumeAvailableCapacity ?? 0)
            return VolumeInfo(
                name: values.volumeName ?? url.lastPathComponent,
                totalBytes: Int64(total),
                availableBytes: min(available, Int64(total)),
                isBoot: url.path == "/"
            )
        }
    }
}
