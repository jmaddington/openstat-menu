# macOS System Metrics: Native APIs for CPU / Memory / Network (Swift)

Reading live **CPU**, **memory**, **network** on macOS (Apple Silicon + Intel), non-root,
sandbox-friendly, native Swift. All three rely on **Mach host-info** and **BSD sysctl** calls
that are read-only, need **no root and no entitlement**, and work inside the App Sandbox. The
one exception (per-process data via subprocess) is called out. Frameworks: `Darwin`/`System`
(Mach + BSD, auto-imported), `Foundation`, `SystemConfiguration` (active-interface lookup). No
third-party dep required.

Reference implementation throughout: [exelban/stats](https://github.com/exelban/stats).

---

## 1. CPU Usage

### 1a. Per-core ticks — `host_processor_info` + `PROCESSOR_CPU_LOAD_INFO`

```swift
var numCPUsU: natural_t = 0
var cpuInfo: processor_info_array_t!
var numCpuInfo: mach_msg_type_number_t = 0
let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO,
                                 &numCPUsU, &cpuInfo, &numCpuInfo)
// cpuInfo layout: [core0: USER,SYSTEM,IDLE,NICE, core1: ...]
for i in 0..<Int(numCPUsU) {
    let user   = cpuInfo[CPU_STATE_MAX*i + Int(CPU_STATE_USER)]
    let system = cpuInfo[CPU_STATE_MAX*i + Int(CPU_STATE_SYSTEM)]
    let nice   = cpuInfo[CPU_STATE_MAX*i + Int(CPU_STATE_NICE)]
    let idle   = cpuInfo[CPU_STATE_MAX*i + Int(CPU_STATE_IDLE)]
}
```
Constants from `<mach/processor_info.h>`/`<mach/machine.h>`. These are the exact calls Stats'
CPU reader uses (`Modules/CPU/readers.swift`). **Free the buffer:** `vm_deallocate(mach_task_self_, ...)`.

### 1b. % from tick deltas
Ticks are cumulative — sample twice, diff, with **wrapping subtraction** (UInt32 overflow; Stats
shipped a fix for this):
```swift
let inUse = (user &- prevUser) + (system &- prevSystem) + (nice &- prevNice)
let total = inUse + (idle &- prevIdle)
let usagePerCore = Double(inUse) / Double(total)   // 0.0 ... 1.0
```
Aggregate = Σ inUse / Σ total. (green-coding.io "high grade cpu utilization on macOS".)

### 1c. Aggregate load — `host_statistics(HOST_CPU_LOAD_INFO)` (simpler, lower res)
`host_cpu_load_info.cpu_ticks` (user/system/idle/nice). **Caveat:** fails below ~500 ms
intervals (kernel updates it every _n_ ticks). Use `host_processor_info` for fast menu-bar updates.

### 1d. Per-process CPU (top list)
- Supported: `proc_pidinfo(pid, PROC_PIDTASKINFO, ...)` / `proc_pid_rusage(...)` from `<libproc.h>`.
- **Time-unit trap:** `proc_pidinfo` returns Mach absolute-time units, `host_processor_info`
  returns ticks; the conversion factor isn't exposed to userspace. Never divide one by the
  other — normalize each process's time against a per-process total.
- **What Stats does:** shells out to `ps -Aceo pid,pcpu,comm -r` — simple but **sandbox-blocked**
  (spawning subprocess). Use `proc_pidinfo` directly to stay sandbox-capable.

### CPU sandbox/entitlement/root
| Method | Sandbox-safe | Entitlement | Root |
|---|---|---|---|
| `host_processor_info` / `host_statistics` | yes | none | no |
| `proc_pidinfo` for **own** process | yes | none | no |
| `proc_pidinfo` for **other** processes | restricted under sandbox | none same-user | sometimes |
| `ps` subprocess | **no** (blocked) | — | no |

### Apple Silicon vs Intel
Heterogeneous cores (P + E) run at different clocks — per-core % isn't comparable across cores,
and `total_time ≈ interval × cores` is invalid. Split into E/P groups and average each; counts
from `sysctl hw.perflevel0.logicalcpu` / `hw.perflevel1.logicalcpu`. Intel has one perf level.

---

## 2. Memory

### 2a. `host_statistics64(HOST_VM_INFO64)` → `vm_statistics64`
```swift
var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
var stats = vm_statistics64()
withUnsafeMutablePointer(to: &stats) {
    $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
    }
}
```
Fields (in **pages**): `active_count`, `inactive_count`, `wire_count`, `compressor_page_count`,
`speculative_count`, `free_count`, `purgeable_count`, `external_page_count`, plus swapins/outs.
This is what `vm_stat(1)` wraps.

### 2b. Pages → bytes (Apple Silicon gotcha)
`host_page_size(mach_host_self(), &pageSize)` — **Apple Silicon = 16 KB (16384), Intel = 4 KB
(4096)**. Hardcoding 4096 under-reports 4× on Apple Silicon.

### 2c. Total RAM
`sysctlbyname("hw.memsize", ...)` (or `host_info(HOST_BASIC_INFO).max_mem`).

### 2d. Activity-Monitor parity (Stats' formula, bytes)
```
used = active + inactive + speculative + wired + compressed − purgeable − external
app  = used − wired − compressed
free = total − used
```
Activity Monitor: **Used = App + Wired + Compressed**; Wired = `wire_count`; Compressed =
`compressor_page_count`; Cached Files ≈ `purgeable + external`.

### 2e. Memory pressure (green/yellow/red)
- Poll: `sysctlbyname("kern.memorystatus_vm_pressure_level", ...)` → 1 normal / 2 warn / 4 critical.
- Notify: `DispatchSource.makeMemoryPressureSource` (`.normal`/`.warning`/`.critical`). Caveat:
  may miss `.normal` on recovery and can't read the level at launch — **seed from the sysctl**.
- Swap: `sysctlbyname("vm.swapusage", ...)` → `xsw_usage`.

### Memory sandbox/entitlement/root
All read-only, **sandbox-safe, no entitlement, no root**. Identical Apple Silicon vs Intel
except the page-size difference (§2b).

---

## 3. Network Traffic

### 3a. Recommended: `sysctl` + `NET_RT_IFLIST2` (64-bit counters)
```swift
var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, Int32(ifIndex)]
sysctl(&mib, u_int(mib.count), buffer, &size, nil, 0)
let h2 = buffer.withMemoryRebound(to: if_msghdr2.self, capacity: 1) { $0.pointee }
if Int32(h2.ifm_type) == RTM_IFINFO2 {
    let download = Int64(clamping: h2.ifm_data.ifi_ibytes)   // if_data64 → 64-bit
    let upload   = Int64(clamping: h2.ifm_data.ifi_obytes)
}
```
`if_msghdr2.ifm_data` is `struct if_data64` (64-bit). What Stats uses (`Modules/Net/readers.swift`).

### 3b. Why NOT plain `getifaddrs` + `if_data`
On macOS `ifa_data` is only 32-bit `if_data` — counters **wrap at 4 GiB** and don't expose
`if_data64`. Use `getifaddrs` only to **enumerate interface names**, read bytes via `NET_RT_IFLIST2`.

### 3c. Throughput from deltas
`downBps = (current.download &- previous.download) / interval` (guard wraps/resets). Stats
clamps each delta against link-rate headroom (`maxDelta = linkRateMbps*1e6/8*1.5*interval`);
oversized delta → treat as 0. Third-party processes see counters batched ~1 KiB and truncated
at 4 GiB, so exact parity with root tools isn't guaranteed.

### 3d. Active interface (don't hardcode en0)
```swift
import SystemConfiguration
let store = SCDynamicStoreCreate(nil, "monitor" as CFString, nil, nil)
let ipv4 = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
let primary = ipv4?["PrimaryInterface"] as? String   // e.g. "en0"
```
Classify with `SCNetworkInterfaceCopyAll()` + type constants (`kSCNetworkInterfaceTypeIEEE80211`
= Wi-Fi, `...Ethernet` = wired, `...WWAN` = cellular).

### Network sandbox/entitlement/root
`sysctl(NET_RT_IFLIST2)`, `getifaddrs`, `SCDynamicStore` reads are **read-only, sandbox-safe, no
root**. Reading counters does NOT need `com.apple.security.network.*` (those gate opening
sockets). Same code Apple Silicon vs Intel.

---

## Gotchas (all groups)
1. Counters are cumulative — always diff two samples.
2. UInt32 overflow — wrapping subtraction (`&-`); prefer 64-bit sources for network.
3. Apple Silicon 16 KB page — use `host_page_size()`, never hardcode 4096.
4. `host_statistics` stale below ~500 ms — use `host_processor_info` for fast updates.
5. CPU time-unit mismatch — don't mix `proc_pidinfo` (Mach time) and `host_processor_info` (ticks).
6. Per-process forces an architecture choice — `ps` subprocess breaks sandbox; use `proc_pidinfo`.
7. Memory-pressure source misses events — seed from sysctl.
8. Network byte parity imperfect for non-root processes.
9. Free Mach buffers (`vm_deallocate`; `malloc`/`free` for sysctl).
10. Don't hardcode `en0`.

### Bottom line on sandboxing
CPU/memory/network **counters** are all non-root and App-Sandbox-compatible with no
entitlement. The only sandbox-breaker is the per-process top list via `ps` subprocess — the
reason Stats ships un-sandboxed.

## Key sources
- Stats: [CPU](https://github.com/exelban/stats/blob/master/Modules/CPU/readers.swift) · [RAM](https://github.com/exelban/stats/blob/master/Modules/RAM/readers.swift) · [Net](https://github.com/exelban/stats/blob/master/Modules/Net/readers.swift)
- [green-coding.io CPU utilization](https://www.green-coding.io/blog/cpu-utilization-mac/) · [Decoding Mach (CPU metrics)](https://medium.com/@federicosauter/decoding-mach-investigating-macoss-kernel-for-advanced-cpu-metrics-6627bf5429a4) · [Apple forum: CPU by process](https://developer.apple.com/forums/thread/655349)
- [host_statistics64 docs](https://developer.apple.com/documentation/kernel/1502863-host_statistics64) · [DISPATCH_SOURCE_TYPE_MEMORYPRESSURE](https://developer.apple.com/documentation/dispatch/dispatch_source_type_memorypressure) · [fastfetch #2171](https://github.com/fastfetch-cli/fastfetch/issues/2171)
- [milen.me NET_RT_IFLIST2](https://milen.me/writings/macos-network-metrics-sysctl-net-rt-iflist2/) · [Apple forum 751648](https://developer.apple.com/forums/thread/751648) · [forum 108206 (4GB wrap)](https://developer.apple.com/forums/thread/108206)
- [Configuring the macOS App Sandbox](https://developer.apple.com/documentation/xcode/configuring-the-macos-app-sandbox)
