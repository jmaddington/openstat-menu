import AppKit
import Foundation
import OpenStatKit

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

/// Disk space module: free/used space on every attached, user-visible volume (internal, external,
/// disk images, network shares). The menu-bar level and headline track the boot volume.
///
/// AIDEV-NOTE: OS-DISK; space only — read/write throughput (IOBlockStorageDriver statistics) is a
/// separate follow-up. Uses Foundation volume resource values: no root, no entitlement, cheap, but
/// space changes slowly so we sample every 30 s.
public final class DiskModule: MenuBarModule {
    public let id = "disk"
    public let displayName = "Disk"
    public let symbolName = "internaldrive"
    public let sampleInterval: TimeInterval = 30

    private var loggedNoVolumes = false

    public init() {}

    public func sample() -> ModuleDisplay? {
        let volumes = Self.sorted(Self.readVolumes())
        guard let headline = volumes.first(where: \.isBoot) ?? volumes.first else {
            if !loggedNoVolumes {
                loggedNoVolumes = true
                Log.modules.error("DiskModule found no mounted volumes with capacity; module idle [OS-DSK01]")
            }
            return nil
        }
        Log.modules.debug("DiskModule volumes=\(volumes.count, privacy: .public) bootUsed=\(headline.usedFraction, format: .fixed(precision: 3)) [OS-DSK02]")
        return ModuleDisplay(
            title: "\(Self.format(headline.availableBytes)) free",
            level: headline.usedFraction,
            details: Self.detailSections(volumes)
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

    // MARK: - System reader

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
