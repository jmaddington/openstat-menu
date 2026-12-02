import Foundation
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
    public let sampleInterval: TimeInterval = 2

    private var history = SampleHistory(capacity: 30)

    /// Previous per-core tick snapshot; `nil` until the first successful read establishes a baseline.
    private var previousTicks: [CoreTicks]?

    public init() {}

    public func sample() -> ModuleDisplay? {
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

        history.push(percent)
        let title = "\(Int(percent.rounded()))%"
        Log.modules.debug("CPUModule sample \(title, privacy: .public) [OS-CPU03]")

        var details = [DetailSection(title: "Usage", rows: [
            DetailRow("User", Self.pct(split.user), color: .systemBlue),
            DetailRow("System", Self.pct(split.system), color: .systemRed),
            DetailRow("Idle", Self.pct(split.idle)),
            DetailRow("Peak (1 min)", Self.pct(history.values.max() ?? percent)),
        ])]
        var cores = [DetailRow("Logical cores", "\(current.count)")]
        if let p = Self.perfLevelCores.performance { cores.append(DetailRow("Performance", "\(p)")) }
        if let e = Self.perfLevelCores.efficiency { cores.append(DetailRow("Efficiency", "\(e)")) }
        details.append(DetailSection(title: "Cores", rows: cores))

        return ModuleDisplay(
            title: title,
            graph: GraphSpec(values: history.normalized(max: 100), color: .systemBlue),
            details: details
        )
    }

    private static func pct(_ v: Double) -> String { String(format: "%.0f%%", v) }

    /// P/E core counts from `hw.perflevel{0,1}.logicalcpu` (read once; static for the process).
    /// Counts only — mapping individual cores to clusters is still undocumented (see AIDEV-TODO).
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

    // AIDEV-TODO(CPUModule): E/P cluster split (perflevel0=P / perflevel1=E via
    //   sysctl hw.perflevelN.logicalcpu). Skipped for now: host_processor_info core ordering vs
    //   perf-level indexing is undocumented on Apple Silicon, so a confident mapping isn't possible
    //   without empirical verification. Aggregate % (the widget's must-have) ships without it.
}
