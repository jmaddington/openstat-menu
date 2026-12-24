import AppKit
import Foundation
import OpenStatKit

// MARK: - Pure arithmetic (testable, no syscalls)

/// Raw VM page counts pulled from `vm_statistics64` — all values are in PAGES, not bytes.
/// AIDEV-NOTE: field names mirror `vm_statistics64` (`wire_count`, `compressor_page_count`, …);
/// see docs/metrics-apis.md §2a. Pages become bytes only via the runtime page size (§2b).
struct MemoryPageCounts: Equatable {
    var active: UInt64
    var inactive: UInt64
    var speculative: UInt64
    var wired: UInt64
    var compressed: UInt64
    var purgeable: UInt64
    var external: UInt64
}

/// Derived byte figures matching Activity Monitor's breakdown (Used = App + Wired + Compressed).
struct MemoryUsage: Equatable {
    var usedBytes: UInt64
    var appBytes: UInt64
    var wiredBytes: UInt64
    var compressedBytes: UInt64
    var freeBytes: UInt64
    var totalBytes: UInt64

    /// Fraction of physical RAM in use, 0...1. Returns 0 when total RAM is unknown.
    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(usedBytes) / Double(totalBytes)
    }
}

// AIDEV-NOTE: OS-MEM core formula (docs/metrics-apis.md §2d). Multiply page counts by the RUNTIME
// page size (16384 on Apple Silicon, NOT a hardcoded 4096 — that under-reports 4x). Saturating
// subtraction guards two underflows: (a) purgeable+external exceeding the resident sum, and
// (b) used exceeding total. Wrapping operators (&*/&+) make overflow non-trapping, though real
// kernel inputs stay well within UInt64.
func computeMemoryUsage(pages: MemoryPageCounts, pageSize: UInt64, totalBytes: UInt64) -> MemoryUsage {
    func bytes(_ pageCount: UInt64) -> UInt64 { pageCount &* pageSize }

    let resident = bytes(pages.active) &+ bytes(pages.inactive) &+ bytes(pages.speculative)
        &+ bytes(pages.wired) &+ bytes(pages.compressed)
    let cached = bytes(pages.purgeable) &+ bytes(pages.external)

    let used = resident >= cached ? resident - cached : 0
    // Clamp used to total (only when total is known) so freeBytes/usedFraction never underflow.
    let usedClamped = totalBytes == 0 ? used : Swift.min(used, totalBytes)

    let wiredCompressed = bytes(pages.wired) &+ bytes(pages.compressed)
    let app = usedClamped >= wiredCompressed ? usedClamped - wiredCompressed : 0
    let free = totalBytes >= usedClamped ? totalBytes - usedClamped : 0

    return MemoryUsage(
        usedBytes: usedClamped,
        appBytes: app,
        wiredBytes: bytes(pages.wired),
        compressedBytes: bytes(pages.compressed),
        freeBytes: free,
        totalBytes: totalBytes
    )
}

/// Memory-pressure level, driving the sparkline color.
enum MemoryPressure: Equatable {
    case normal
    case warning
    case critical

    /// Maps `kern.memorystatus_vm_pressure_level`: 1 normal / 2 warning / 4 critical (else normal).
    init(rawLevel: Int32) {
        switch rawLevel {
        case 2: self = .warning
        case 4: self = .critical
        default: self = .normal
        }
    }

    var label: String {
        switch self {
        case .normal: return "Normal"
        case .warning: return "Warning"
        case .critical: return "Critical"
        }
    }

    var color: NSColor {
        switch self {
        case .normal: return .systemGreen
        case .warning: return .systemYellow
        case .critical: return .systemRed
        }
    }
}

// MARK: - Module

/// Memory usage module: used / app / wired / compressed + memory-pressure level.
///
/// Reads live VM statistics via Mach `host_statistics64` and BSD `sysctl` (all read-only, no root,
/// no entitlement). See docs/metrics-apis.md §2.
public final class MemoryModule: MenuBarModule {
    public let id = "memory"
    public let displayName = "Memory"
    public let symbolName = "memorychip"

    private static let topProcessCount = 5
    private let detailVisible = AtomicFlag()

    public func detailVisibilityChanged(_ visible: Bool) { detailVisible.set(visible) }
    public let sampleInterval: TimeInterval = 3
    public let readouts = [
        Readout("percent", name: "Memory used (%)", label: "Mem", widest: "100%"),
        Readout("used", name: "Memory used (GB)", label: "Mem", widest: "88.8 GB"),
        Readout("free", name: "Memory free", label: "Free", widest: "88.8 GB"),
        Readout("pressure", name: "Memory pressure", label: "Pressure", widest: "Normal"),
    ]

    private var history = SampleHistory(capacity: 60)

    /// Short binary-unit size for the dropdown, e.g. "29.9 GB", "512 MB" (RAM is sold in GiB, and
    /// one decimal keeps the two-column legend from truncating).
    static func formatBytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824
        if gb >= 100 || (gb >= 1 && gb == gb.rounded()) { return String(format: "%.0f GB", gb) }
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        return String(format: "%.0f MB", Double(bytes) / 1_048_576)
    }

    public init() {}

    public func sample() -> ModuleDisplay? {
        guard let pages = Self.readVMStatistics() else {
            Log.modules.error("MemoryModule sample skipped: VM stats unavailable [OS-MEM05]")
            return nil
        }
        let pageSize = Self.readPageSize()
        let total = Self.readTotalRAM()
        let usage = computeMemoryUsage(pages: pages, pageSize: pageSize, totalBytes: total)
        let pressure = Self.readMemoryPressure()

        history.push(usage.usedFraction)

        let fmt = Self.formatBytes
        Log.modules.debug(
            "MemoryModule used=\(usage.usedBytes) total=\(total) frac=\(usage.usedFraction, format: .fixed(precision: 3)) pressure=\(String(describing: pressure), privacy: .public) [OS-MEM06]"
        )

        func share(_ bytes: UInt64) -> Double { total > 0 ? Double(bytes) / Double(total) : 0 }
        var details = [DetailSection(
            title: "\(fmt(usage.usedBytes)) of \(fmt(usage.totalBytes))",
            bar: [
                BarSegment("App", fmt(usage.appBytes), fraction: share(usage.appBytes), color: .systemBlue),
                BarSegment("Wired", fmt(usage.wiredBytes), fraction: share(usage.wiredBytes), color: .systemOrange),
                BarSegment("Compressed", fmt(usage.compressedBytes), fraction: share(usage.compressedBytes), color: .systemPurple),
                BarSegment("Free", fmt(usage.freeBytes), fraction: 0, color: .tertiaryLabelColor),
            ],
            rows: [DetailRow("Pressure", pressure.label, color: pressure.color)]
        )]
        if let swap = Self.readSwap(), swap.total > 0 {
            details.append(DetailSection(rows: [DetailRow(
                "Swap", "\(fmt(swap.used)) of \(fmt(swap.total))",
                color: .systemBlue, fraction: Double(swap.used) / Double(swap.total))]))
        }
        // AIDEV-NOTE: OS-MEM-TOP; physical footprint (Activity Monitor's "Memory": excludes shared
        // pages), current user's processes only, scanned only while the dropdown is open.
        if detailVisible.get() {
            let top = ProcessSampler.topMemory(ProcessSampler.snapshot(), limit: Self.topProcessCount)
            details.append(DetailSection(title: "Top processes", rows: top.map {
                DetailRow(ProcessSampler.name(of: $0.pid), fmt($0.bytes),
                          iconPath: ProcessSampler.iconPath(of: $0.pid))
            }))
        }

        let title = "\(Int((usage.usedFraction * 100).rounded()))%"
        return ModuleDisplay(
            title: title,
            readings: ["percent": title, "used": fmt(usage.usedBytes), "free": fmt(usage.freeBytes),
                       "pressure": pressure.label],
            graph: GraphSpec(values: history.normalized(max: 1), color: pressure.color),
            details: details
        )
    }

    // MARK: - System readers (syscalls; not unit-tested directly)

    /// Reads raw VM page counts via `host_statistics64(HOST_VM_INFO64)`. Returns nil on failure.
    private static func readVMStatistics() -> MemoryPageCounts? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let kr = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else {
            Log.modules.error("host_statistics64 failed kr=\(kr) [OS-MEM01]")
            return nil
        }
        return MemoryPageCounts(
            active: UInt64(stats.active_count),
            inactive: UInt64(stats.inactive_count),
            speculative: UInt64(stats.speculative_count),
            wired: UInt64(stats.wire_count),
            compressed: UInt64(stats.compressor_page_count),
            purgeable: UInt64(stats.purgeable_count),
            external: UInt64(stats.external_page_count)
        )
    }

    /// Runtime VM page size (16 KB on Apple Silicon). Falls back to the kernel page-size global,
    /// never a hardcoded 4096.
    private static func readPageSize() -> UInt64 {
        var pageSize: vm_size_t = 0
        let kr = host_page_size(mach_host_self(), &pageSize)
        guard kr == KERN_SUCCESS, pageSize > 0 else {
            Log.modules.error("host_page_size failed kr=\(kr); using vm_kernel_page_size [OS-MEM02]")
            return UInt64(vm_kernel_page_size)
        }
        return UInt64(pageSize)
    }

    /// Total physical RAM in bytes via `sysctl hw.memsize`. Returns 0 on failure.
    private static func readTotalRAM() -> UInt64 {
        var size: UInt64 = 0
        var len = MemoryLayout<UInt64>.size
        guard sysctlbyname("hw.memsize", &size, &len, nil, 0) == 0 else {
            Log.modules.error("sysctl hw.memsize failed errno=\(errno) [OS-MEM03]")
            return 0
        }
        return size
    }

    /// Swap file usage via `sysctl vm.swapusage`. nil on failure; total is 0 until macOS first swaps.
    private static func readSwap() -> (used: UInt64, total: UInt64)? {
        var usage = xsw_usage()
        var len = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &len, nil, 0) == 0 else { return nil }
        return (usage.xsu_used, usage.xsu_total)
    }

    /// Current memory-pressure level via `sysctl kern.memorystatus_vm_pressure_level`.
    /// Seeds from the sysctl (per §2e) rather than a DispatchSource so the level is valid at launch.
    private static func readMemoryPressure() -> MemoryPressure {
        var level: Int32 = 0
        var len = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &len, nil, 0) == 0 else {
            Log.modules.error("sysctl memorystatus_vm_pressure_level failed errno=\(errno) [OS-MEM04]")
            return .normal
        }
        return MemoryPressure(rawLevel: level)
    }
}
