import AppKit
import Foundation
import IOKit
import OpenStatKit

/// CPU usage module: aggregate utilization for Apple Silicon, sampled from Mach per-core ticks.
///
/// AIDEV-NOTE: OS-CPU; ticks are cumulative UInt32 counters (stored in signed `integer_t` slots).
/// We diff two snapshots with WRAPPING subtraction (`&-`) so a counter wrap survives correctly.
/// The Mach buffer from `host_processor_info` is kernel-owned and MUST be `vm_deallocate`d exactly
/// once per successful call (see `readCoreTicks` — freed via `defer`).
public final class CPUModule: MenuBarModule {
    public let id = "cpu"
    public let displayName = "CPU"
    public let symbolName = "cpu"
    public let sampleInterval: TimeInterval = 2
    public let readouts = [
        Readout("usage", name: "CPU usage", label: "CPU", widest: "100%"),
        Readout("load", name: "Load average (1 minute)", label: "Load", widest: "88.88"),
    ]

    /// Two minutes of user / system share (percent), stacked in the dropdown graph.
    private var userHistory = SampleHistory(capacity: 60)
    private var systemHistory = SampleHistory(capacity: 60)

    /// Previous per-core tick snapshot; `nil` until the first successful read establishes a baseline.
    private var previousTicks: [CoreTicks]?

    public init() {}

    public func detailVisibilityChanged(_ visible: Bool) { detailVisible.set(visible) }

    public func sample() -> ModuleDisplay? {
        // Process scan first, so its baseline advances even on ticks where the aggregate bails out.
        let processRows = sampleTopProcesses()

        guard let current = Self.readCoreTicks() else {
            // Read failed (e.g. host_processor_info error). Skip redraw; keep prior baseline intact.
            return nil
        }
        defer { previousTicks = current }

        guard let previous = previousTicks else {
            // First sample has no baseline to diff against — establish it and skip (no bogus reading).
            Log.modules.debug("CPUModule establishing first-sample baseline [OS-CPU02]")
            return nil
        }

        guard let percent = Self.aggregatePercent(previous: previous, current: current),
              let split = Self.breakdown(previous: previous, current: current) else {
            // No elapsed ticks between snapshots (identical/mismatched) — nothing meaningful to show.
            return nil
        }

        userHistory.push(split.user)
        systemHistory.push(split.system)
        let title = "\(Int(percent.rounded()))%"
        Log.modules.debug("CPUModule sample \(title, privacy: .public) [OS-CPU03]")

        var details: [DetailSection] = []
        if let perCore = Self.perCorePercent(previous: previous, current: current) {
            let efficiency = Self.efficiencyCores
            details.append(DetailSection(
                title: Self.coresTitle(count: perCore.count),
                cells: perCore.enumerated().map { i, p in
                    MeterCell(fraction: p / 100,
                              color: efficiency.contains(i) ? Self.efficiencyColor : .systemBlue)
                }
            ))
        }
        if let processRows {
            details.append(DetailSection(title: "Top processes", rows: processRows))
        }
        let loads = Self.loadAverages()
        var readings = ["usage": title]
        readings["load"] = loads.first
        details.append(DetailSection(rows: [
            DetailRow("Load average", loads.isEmpty ? "—" : loads.joined(separator: "  ")),
            DetailRow("Uptime", Self.formatUptime(Self.uptimeSeconds())),
            Self.thermalRow(ProcessInfo.processInfo.thermalState),
        ]))

        return ModuleDisplay(
            title: title,
            readings: readings,
            graph: GraphSpec(
                values: userHistory.normalized(max: 100), color: .systemBlue,
                secondary: systemHistory.normalized(max: 100), secondaryColor: .systemRed,
                style: .stacked,
                legend: [
                    BarSegment("User", Self.pct(split.user), fraction: 0, color: .systemBlue),
                    BarSegment("System", Self.pct(split.system), fraction: 0, color: .systemRed),
                ]),
            level: percent / 100,
            details: details
        )
    }

    // MARK: - Cores, load, uptime

    private static let efficiencyColor = NSColor.systemTeal

    private static func coresTitle(count: Int) -> String {
        if let p = perfLevelCores.performance, let e = perfLevelCores.efficiency, e > 0 {
            return "\(e) efficiency · \(p) performance"
        }
        return "\(count) cores"
    }

    /// Logical CPU indexes that are efficiency cores, from the device tree's per-cpu `cluster-type`
    /// ("E"/"P") and `logical-cpu-id`. Empty when the tree has neither (then all cores draw alike).
    ///
    /// AIDEV-NOTE: OS-CPU-CLUSTER; read from IODeviceTree rather than assuming "E cores come first" —
    /// host_processor_info order vs. perf level is otherwise undocumented. Static for the process.
    private static let efficiencyCores: Set<Int> = {
        var result = Set<Int>()
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return result }
        defer { IOObjectRelease(cpus) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, "IODeviceTree", &iterator) == KERN_SUCCESS else { return result }
        defer { IOObjectRelease(iterator) }
        while case let cpu = IOIteratorNext(iterator), cpu != 0 {
            defer { IOObjectRelease(cpu) }
            guard let type = IORegistryEntryCreateCFProperty(cpu, "cluster-type" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? Data,
                  let id = IORegistryEntryCreateCFProperty(cpu, "logical-cpu-id" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? NSNumber
            else { continue }
            if type.first == UInt8(ascii: "E") { result.insert(id.intValue) }
        }
        return result
    }()

    /// 1-, 5- and 15-minute load averages, e.g. ["2.31", "1.98", "1.75"]; empty if unavailable.
    private static func loadAverages() -> [String] {
        var loads = [Double](repeating: 0, count: 3)
        guard getloadavg(&loads, 3) == 3 else { return [] }
        return loads.map { String(format: "%.2f", $0) }
    }

    private static func uptimeSeconds() -> TimeInterval {
        var boot = timeval()
        var len = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &boot, &len, nil, 0) == 0, boot.tv_sec > 0 else { return 0 }
        return max(0, Date().timeIntervalSince1970 - TimeInterval(boot.tv_sec))
    }

    /// "8d 12h", "3h 5m", "12m".
    /// macOS's own verdict on heat: from "Normal" up to "Critical", where the system is slowing
    /// the processor to cool down. The closest thing to processor health the OS reports.
    static func thermalRow(_ state: ProcessInfo.ThermalState) -> DetailRow {
        switch state {
        case .nominal: return DetailRow("Thermal pressure", "Normal", color: .systemGreen)
        case .fair: return DetailRow("Thermal pressure", "Elevated", color: .systemYellow)
        case .serious: return DetailRow("Thermal pressure", "High, slowing down", color: .systemOrange)
        case .critical: return DetailRow("Thermal pressure", "Critical, slowing down", color: .systemRed)
        @unknown default: return DetailRow("Thermal pressure", "Unknown")
        }
    }

    static func formatUptime(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds)) / 60
        let (d, h, m) = (minutes / 1440, (minutes % 1440) / 60, minutes % 60)
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    // MARK: - Top processes (only while the dropdown is open)

    private static let topProcessCount = 5
    private let detailVisible = AtomicFlag()
    private var previousProcesses: (at: DispatchTime, usage: [pid_t: ProcessUsage])?

    /// nil while the dropdown is closed (no scan, baseline dropped). Otherwise the top CPU users
    /// since the previous scan — or a placeholder row on the first scan, which only sets the baseline.
    ///
    /// AIDEV-NOTE: OS-CPU-TOP; percent is per core (200% = two cores busy), current user's processes
    /// only (see ProcessSampler). Needs two scans, hence the brief "Measuring…" after opening.
    private func sampleTopProcesses() -> [DetailRow]? {
        guard detailVisible.get() else {
            previousProcesses = nil
            return nil
        }
        let now = DispatchTime.now()
        guard let previous = previousProcesses else {
            previousProcesses = (now, ProcessSampler.snapshot())
            return [DetailRow("Measuring…", "")]
        }
        let elapsed = Double(now.uptimeNanoseconds &- previous.at.uptimeNanoseconds) / 1e9
        // Opening the dropdown fires an immediate extra sample; a sub-half-second window is all
        // noise, so keep the existing baseline and wait for the next regular tick.
        guard elapsed >= 0.5 else { return [DetailRow("Measuring…", "")] }
        let usage = ProcessSampler.snapshot()
        previousProcesses = (now, usage)
        let top = ProcessSampler.topCPU(previous: previous.usage, current: usage,
                                        elapsed: elapsed, limit: Self.topProcessCount)
        guard !top.isEmpty else { return [DetailRow("All idle", "")] }
        return top.map {
            DetailRow(ProcessSampler.name(of: $0.pid),
                      String(format: $0.percent >= 10 ? "%.0f%%" : "%.1f%%", $0.percent),
                      iconPath: ProcessSampler.iconPath(of: $0.pid))
        }
    }

    private static func pct(_ v: Double) -> String { String(format: "%.0f%%", v) }

    /// P/E core counts from `hw.perflevel{0,1}.logicalcpu` (read once; static for the process).
    private static let perfLevelCores: (performance: Int?, efficiency: Int?) = (
        sysctlInt("hw.perflevel0.logicalcpu"), sysctlInt("hw.perflevel1.logicalcpu")
    )

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var len = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &len, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    // MARK: - Tick math (pure, unit-tested)

    /// Per-core cumulative tick counts from `host_processor_info` (`PROCESSOR_CPU_LOAD_INFO`).
    /// Stored as `UInt32` (the raw bit pattern of the kernel's signed `integer_t` slots) so wrapping
    /// subtraction behaves like the underlying unsigned counters.
    struct CPUBreakdown: Equatable {
        var user: Double
        var system: Double
        var idle: Double
    }

    struct CoreTicks: Equatable {
        var user: UInt32
        var system: UInt32
        var idle: UInt32
        var nice: UInt32
    }

    /// Aggregate CPU utilization percent (0...100) across all cores from two tick snapshots.
    ///
    /// Aggregate = Σ inUse / Σ total, where per core:
    ///   inUse = (user &- prev) + (system &- prev) + (nice &- prev); total = inUse + (idle &- prev).
    /// Total-weighted (not a mean of per-core percentages) so it matches wall-clock busy fraction.
    /// Returns `nil` when the arrays mismatch/are empty, or when no ticks elapsed (avoids 0/0).
    ///
    /// AIDEV-NOTE: OS-CPU-MATH; `&-` on the UInt32 deltas is load-bearing — counters overflow and a
    /// plain `-` would trap. Sums widen to UInt64 so many-core totals can't overflow.
    static func aggregatePercent(previous: [CoreTicks], current: [CoreTicks]) -> Double? {
        guard previous.count == current.count, !current.isEmpty else { return nil }

        var sumInUse: UInt64 = 0
        var sumTotal: UInt64 = 0
        for (prev, cur) in zip(previous, current) {
            let user   = cur.user   &- prev.user
            let system = cur.system &- prev.system
            let nice   = cur.nice   &- prev.nice
            let idle   = cur.idle   &- prev.idle
            let inUse = UInt64(user) + UInt64(system) + UInt64(nice)
            sumInUse += inUse
            sumTotal += inUse + UInt64(idle)
        }

        guard sumTotal > 0 else { return nil }
        return Double(sumInUse) / Double(sumTotal) * 100.0
    }

    /// User / system / idle split (percent, summing to 100) across all cores. `nice` counts as user
    /// (matches Activity Monitor). Same wrapping-delta rules and nil cases as `aggregatePercent`.
    static func breakdown(previous: [CoreTicks], current: [CoreTicks]) -> CPUBreakdown? {
        guard previous.count == current.count, !current.isEmpty else { return nil }
        var user: UInt64 = 0, system: UInt64 = 0, idle: UInt64 = 0
        for (prev, cur) in zip(previous, current) {
            user   += UInt64(cur.user &- prev.user) + UInt64(cur.nice &- prev.nice)
            system += UInt64(cur.system &- prev.system)
            idle   += UInt64(cur.idle &- prev.idle)
        }
        let total = user + system + idle
        guard total > 0 else { return nil }
        let t = Double(total)
        return CPUBreakdown(user: Double(user) / t * 100, system: Double(system) / t * 100,
                            idle: Double(idle) / t * 100)
    }

    /// Busy percent (0...100) of each core, in `host_processor_info` order. Same wrapping-delta rules
    /// as `aggregatePercent`; a core with no elapsed ticks reads 0. nil on mismatched/empty input.
    static func perCorePercent(previous: [CoreTicks], current: [CoreTicks]) -> [Double]? {
        guard previous.count == current.count, !current.isEmpty else { return nil }
        return zip(previous, current).map { prev, cur in
            let inUse = UInt64(cur.user &- prev.user) + UInt64(cur.system &- prev.system)
                + UInt64(cur.nice &- prev.nice)
            let total = inUse + UInt64(cur.idle &- prev.idle)
            return total > 0 ? Double(inUse) / Double(total) * 100 : 0
        }
    }

    // MARK: - Mach syscall

    /// Read per-core cumulative CPU ticks via `host_processor_info`. Returns `nil` on syscall failure.
    /// Frees the kernel-owned buffer exactly once (via `defer`) regardless of the return path.
    private static func readCoreTicks() -> [CoreTicks]? {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t!
        var numCpuInfo: mach_msg_type_number_t = 0

        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO,
                                         &numCPUs, &cpuInfo, &numCpuInfo)
        guard result == KERN_SUCCESS, let cpuInfo else {
            Log.modules.error("CPUModule host_processor_info failed rc=\(result, privacy: .public) [OS-CPU01]")
            return nil
        }
        // AIDEV-NOTE: OS-CPU-FREE; deallocate the kernel buffer once, even if we bail early below.
        defer {
            vm_deallocate(mach_task_self_,
                          vm_address_t(bitPattern: cpuInfo),
                          vm_size_t(numCpuInfo) * vm_size_t(MemoryLayout<integer_t>.stride))
        }

        let coreCount = Int(numCPUs)
        guard coreCount > 0 else { return nil }

        // Sanity-check the buffer is large enough for the claimed core count before indexing.
        let stateMax = Int(CPU_STATE_MAX)
        guard Int(numCpuInfo) >= coreCount * stateMax else {
            Log.modules.error("CPUModule short cpuInfo buffer cores=\(coreCount, privacy: .public) [OS-CPU04]")
            return nil
        }

        var cores: [CoreTicks] = []
        cores.reserveCapacity(coreCount)
        for i in 0..<coreCount {
            let base = stateMax * i
            cores.append(CoreTicks(
                user:   UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_USER)]),
                system: UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_SYSTEM)]),
                idle:   UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_IDLE)]),
                nice:   UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_NICE)])
            ))
        }
        return cores
    }
}
