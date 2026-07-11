# Reading Hardware Temperatures, GPU Usage & Power on macOS

What a Swift menu-bar app needs to read per-device temperatures, GPU utilization, and power on
Intel + Apple Silicon. **Up front:** there is **no public, supported API** for per-device
temperatures or GPU utilization on macOS. Every tool (Stats, iStat Menus, TG Pro, asitop, btop,
macmon) uses one or more of: the SMC IOKit interface, private IOKit-HID sensor APIs, the
`IOAccelerator` IORegistry dictionary, the private `IOReport` framework, or root-only
`powermetrics`. All undocumented; none can ship on the Mac App Store (require unsandboxed,
notarized app). Reference impl: [exelban/stats](https://github.com/exelban/stats).

---

## 1. TEMPERATURE SENSORS

Three viable code paths + one public-but-coarse fallback. On Apple Silicon combine SMC + HID.

### 1a. SMC via IOKit — Intel AND Apple Silicon
Apple Silicon Macs **do** have an SMC (virtual/embedded), reachable through the same IOKit
interface — **only the 4-char keys changed** (classic Intel keys like `TC0P` mostly return
nothing on M-series; M-series has its own key set).

Call sequence (from [stats/SMC/smc.swift](https://github.com/exelban/stats/blob/master/SMC/smc.swift), [beltex/SMCKit](https://github.com/beltex/SMCKit), smcFanControl):
- Service: `IOServiceMatching("AppleSMC")`
- `IOServiceGetMatchingService` → `IOServiceOpen` → connection
- `IOConnectCallStructMethod(conn, selector, inStruct, inSize, outStruct, &outSize)`
- Selector: `KERNEL_INDEX_SMC = 2`
- Struct `SMCKeyData_t`/`SMCParamStruct`: `key: UInt32` (FourCharCode), `keyInfo {dataSize,
  dataType, dataAttributes}`, `data8`, `data32`, `bytes: SMCBytes_t` (32-byte tuple), `result`.

**Read = two-call dance:** `data8 = kSMCGetKeyInfo` (learn dataSize/dataType) then `data8 =
kSMCReadKey` (fetch bytes). FourCharCode packs a string like `"TC0P"` MSB-first into a UInt32.

**Data-type decode** (`dataType` is itself a FourCharCode):
- `sp78` — signed fixed point, value = raw / 256 (classic temp on Intel)
- `flt ` — 4-byte little-endian IEEE float (common on Apple Silicon)
- `ui8 `/`ui16`/`ui32` — unsigned ints
- `fpe2` — `(bytes[0] << 6) + (bytes[1] >> 2)` (fan RPM)

**Discover keys on an unknown chip:** read `#KEY` (total count), iterate via `kSMCGetKeyFromIndex`,
dump every 4-char key, filter prefixes `T` (temp), `V` (volt), `P` (power), `I` (current),
`F` (fans). Stats' `SMC.shared.getAllKeys()` does exactly this.

**Representative temperature keys:**
| Device | Intel | Apple Silicon (vary by chip) |
|---|---|---|
| CPU | `TC0P` prox, `TC0D` die, `TCxC` per-core | M1 `Tp09`,`Tp0T`…; M2 E `Tp1h`–`Tp1l`; M3 E `Te05`–`Te0S`, P `Tf04`–`Tf4E` |
| GPU | `TG0P` prox, `TG0D` die | M1 `Tg05`,`Tg0D`,`Tg0L`,`Tg0T`; M2 `Tg0f`,`Tg0j`; M4 per-variant |
| SSD | `TH0x`/`TaLP` | varies |
| Battery | `TB0T`,`TB1T`,`TB2T` | via HID "gas gauge" |
| Ambient/PMU | `TA0P` | `PMU tdie`,`PMU tdev` (via HID) |

Authoritative-but-community list: [VirtualSMC SMCSensorKeys.txt](https://github.com/acidanthera/VirtualSMC/blob/master/Docs/SMCSensorKeys.txt).
Stats stores per-chip tables in [Modules/Sensors/values.swift](https://github.com/exelban/stats/blob/master/Modules/Sensors/values.swift)
(each `Sensor` carries a `platforms` array), filtered by `SystemKit.shared.device.platform`.

**Privileges: reading SMC keys does NOT need root.** Root/helper only to **write** keys (fan
control). Stats' `SMC/Helper` exists only for fan control, not reads.

### 1b. Apple Silicon HID sensor hub — IOHIDEventSystemClient (private)
On Apple Silicon, sensors are also (often more richly) exposed via a HID sensor hub read with the
**private** `IOHIDEventSystemClient` API. Used by btop's `ThermalSensors`, [fermion-star/apple_sensors](https://github.com/fermion-star/apple_sensors),
and Stats' [Modules/Sensors/reader.m](https://github.com/exelban/stats/blob/master/Modules/Sensors/reader.m).

Private decls (link `IOKit.framework`, declare yourself):
```c
IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef);
int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef, CFDictionaryRef);
CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef);
CFTypeRef  IOHIDServiceClientCopyProperty(IOHIDServiceClientRef, CFStringRef); // "Product" = name
IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef, int64_t type, int32_t, int64_t);
double IOHIDEventGetFloatValue(IOHIDEventRef, int32_t field);
```
Matching dict by usage page/usage: temperature `{PrimaryUsagePage:0xff00, PrimaryUsage:5}`,
current `{0xff08, 2}`, voltage `{0xff08, 3}`. Constants: `kIOHIDEventTypeTemperature = 15`,
`IOHIDEventFieldBase(type) = (type << 16)`.

Flow: create client → `SetMatching(temp dict)` → `CopyServices` → per service,
`IOHIDServiceClientCopyProperty(svc, CFSTR("Product"))` = name, `IOHIDServiceClientCopyEvent(svc,
15, 0, 0)` + `IOHIDEventGetFloatValue(evt, 15<<16)` = °C.

Sensor names on M-series: `pACC MTR Temp Sensor` (P-core cluster), `eACC MTR Temp Sensor`
(E-core), `GPU MTR Temp Sensor`, `SOC MTR Temp Sensor`, `PMU tdie`/`tdev`, `ANE MTR Temp Sensor`,
`gas gauge battery`. btop averages only `eACC`/`pACC` for "CPU temp" and excludes negative
`PMU tdev*`. **No root; but private API → no App Store / no sandbox.**

> **⚠️ EMPIRICAL CORRECTION (verified 2026-07-11 on Apple M1 Max, during Phase 3):** this table is
> NOT reliable across chips. On the M1 Max dev box, IOHID does **not** expose the classifiable
> `pACC/eACC/GPU/SOC "MTR Temp Sensor"` names above — only generic `PMU tdie*`/`tdev*`/`TP*`,
> `gas gauge battery`, and `NAND CH0 temp`. So IOHID alone could not distinguish CPU vs GPU here.
> **SMC** (§1a), by contrast, DID expose the classifiable `Tp*`/`Te*`/`Tg*`/`Ts*` key families.
> OpenStat therefore ships **SMC as the primary classified source** with IOHID as a secondary
> augment (battery + NAND). Treat the named-IOHID-sensor approach as chip-dependent; always probe
> the real hardware before trusting a sensor-name table.

### 1c. Public fallbacks (coarse, supported, sandbox-safe)
- `ProcessInfo.processInfo.thermalState` → `.nominal/.fair/.serious/.critical`. Public, but not a
  temperature; too coarse for throttle detection.
- Darwin notification `com.apple.system.thermalpressurelevel` via `notify_register_check` /
  `notify_get_state` / `notify_cancel`. No privileges; finer powermetrics-grade pressure levels;
  good sandbox-safe throttle indicator (still not °C).

---

## 2. GPU USAGE

### 2a. IOAccelerator "PerformanceStatistics" via IORegistry — primary source, no root
Used by Stats ([Modules/GPU/reader.swift](https://github.com/exelban/stats/blob/master/Modules/GPU/reader.swift)),
[gpuinfo](https://github.com/andersrennermalm/gpuinfo), [gpuer](https://github.com/simonw/gpuer).
Intel + Apple Silicon.
- Match `kIOAcceleratorClassName` (`"IOAccelerator"`). CLI equiv: `ioreg -r -c IOAccelerator -d 2`
  (Apple Silicon: `ioreg -r -c AGXAccelerator -d 1`).
- `IOServiceGetMatchingServices` → `IORegistryEntryCreateCFProperties` → read nested
  **`"PerformanceStatistics"`** dict:
  - **`"Device Utilization %"`** — main GPU-busy number (aliases `"GPU Activity(%)"`,
    `"GPU Core Utilization"`)
  - `"Renderer Utilization %"`, `"Tiler Utilization %"`
  - `"In use system memory"`, `"Alloc system memory"` (VRAM)
  - `"Temperature(C)"`, `"Fan Speed(%)"`, `"Core Clock(MHz)"` (mostly discrete)
- Integrated vs discrete (Stats): inspect `"IOClass"` — `nvaccelerator`/`nvidia`/`amd` = discrete;
  `intel`/`agx` = integrated (Apple Silicon uses AGX). Model from `"model"`/`"IOPCIMatch"`.
  Disambiguate multiple GPUs by enumeration index.
- **No root** (unprivileged IORegistry read). Caveat: whole-GPU aggregate, no per-process;
  cadence/accuracy varies by driver.

### 2b. IOReport — GPU/CPU utilization via DVFS residency, no root, private
Used by [macmon](https://github.com/vladkens/macmon), [mactop](https://github.com/metaspartan/mactop),
[macpow](https://github.com/k06a/macpow). `IOReport` = private but **unprivileged** shared lib.
Functions (declare + `-lIOReport`; see [macmon src/sources.rs](https://github.com/vladkens/macmon/blob/main/src/sources.rs)):
```
IOReportCopyChannelsInGroup / IOReportCopyAllChannels / IOReportMergeChannels
IOReportCreateSubscription / IOReportCreateSamples / IOReportCreateSamplesDelta
IOReportChannelGetGroup/GetSubGroup/GetChannelName / IOReportChannelGetUnitLabel
IOReportSimpleGetIntegerValue          // scalar channels
IOReportStateGetCount/StateGetNameForIndex/StateGetResidency  // state (DVFS) channels
```
Groups/subgroups:
- GPU util: group **`"GPU Stats"`**, subgroup **`"GPU Performance States"`** (DVFS residency).
- CPU util: group **`"CPU Stats"`**, subgroup **`"CPU Core Performance States"`**.
- Power: group **`"Energy Model"`** (subgroup `"PMP"` on some chips).

Derive utilization: subscribe → two `IOReportCreateSamples` an interval apart →
`IOReportCreateSamplesDelta`; for a state channel, `active = 1 − idle-residency-fraction`
(idle = state named `IDLE`/`OFF`/`DOWN`). Weighting non-idle states by frequency yields avg clock.
**No sudo** (this is macmon's "runs without sudo"); still private (no App Store/sandbox).

### 2c. powermetrics CLI — capable but root-only, poor GUI fit
`sudo powermetrics -s cpu_power,gpu_power,thermal,ane_power -i 1000 -f plist`. Exposes CPU/GPU
active residency, frequency, package/CPU/GPU/ANE power, DRAM bandwidth, thermal pressure. **Needs
root** → launchd helper streaming to a file the GUI tails (asitop's approach; a security/notarize
headache). Prefer IOReport (2b) + IOAccelerator (2a) — same numbers unprivileged.

### 2d. Intel: integrated vs discrete
Both an integrated (Intel) and discrete (AMD/NVIDIA) GPU may exist, each its own `IOAccelerator`
node — enumerate all, read each `PerformanceStatistics`. Discrete adds `Temperature(C)`/`Fan
Speed(%)`/clocks. IOReport GPU groups are Apple-Silicon-oriented; on Intel use IOAccelerator (2a).

---

## 3. POWER (brief)
- **IOReport, no root** — group `"Energy Model"` scalar energy/power channels via
  `IOReportSimpleGetIntegerValue` / Δt; channels map to CPU/GPU/ANE/DRAM. Units from
  `IOReportChannelGetUnitLabel` (mJ/µJ → watts). What macmon/mactop/macpow surface.
- **powermetrics** `cpu_power,gpu_power` — same data, but root (§2c).
- **SMC power keys (Intel mainly)** — `PSTR` (total), `PCPC` (CPU pkg), `PCPG` (GPU); read like
  any SMC key (unprivileged). Less consistent on Apple Silicon; prefer IOReport there.

---

## 4. Reliability & Caveats
- **SMC key instability (biggest pain).** Apple changes keys **every SoC** and **reuses a key for
  different sensors across chips** ([Stats #1012](https://github.com/exelban/stats/issues/1012):
  `Tp05` = "CPU perf core 2" on M1 Pro/Max but "CPU eff core 1" on M2). Need per-model tables +
  runtime `#KEY` discovery. New chips have no mapping until reverse-engineered.
- **HID sensors are guesswork** — names inferred, not specified; some report bogus/negative values
  (`PMU tdev*`); Stats discards temps <10 °C or >110 °C.
- **Undocumented IOKit temp ceilings** — a naive IOKit temp path saturated near 80 °C while SMC
  read past 100 °C correctly; cross-check sources.
- **Private-API / distribution constraints** — `IOHIDEventSystemClient*`, `IOReport*`, direct
  `AppleSMC`: **cannot** ship on Mac App Store or enable App Sandbox. Ship **notarized +
  unsandboxed** (Stats' model). Undeclared signatures → hand-declare, risk breakage on OS updates.

**Root needed?**
| Technique | Root? | Notes |
|---|---|---|
| SMC **read** (temps/power/fans) | No | fan/key **writes** need helper |
| IOHID temp/voltage/current | No | private API |
| IOAccelerator `PerformanceStatistics` (GPU util) | No | public-ish IORegistry read |
| IOReport (GPU/CPU util + power) | No | private, unprivileged |
| `thermalState` / thermalpressure notify | No | fully public, sandbox-safe |
| **powermetrics** | **YES** | needs helper; avoid for GUI |

## Recommended architecture
Temperatures = SMC read (per-chip key tables + `#KEY` discovery) with IOHID as the Apple-Silicon
augment. GPU util = IOAccelerator `Device Utilization %` for compatibility, IOReport GPU-state
residency for Apple-Silicon precision. Power = IOReport `Energy Model`. Keep `thermalState` +
`thermalpressurelevel` as sandbox-safe fallbacks. Ship notarized, **unsandboxed**, off App Store.
Only add a privileged helper for fan control or powermetrics — reads never need it.

## Key sources
- Stats: [SMC/smc.swift](https://github.com/exelban/stats/blob/master/SMC/smc.swift) · [Sensors/values.swift](https://github.com/exelban/stats/blob/master/Modules/Sensors/values.swift) · [Sensors/reader.m](https://github.com/exelban/stats/blob/master/Modules/Sensors/reader.m) · [GPU/reader.swift](https://github.com/exelban/stats/blob/master/Modules/GPU/reader.swift) · [#1012](https://github.com/exelban/stats/issues/1012)
- [fermion-star/apple_sensors](https://github.com/fermion-star/apple_sensors) · [btop macOS temps (DeepWiki)](https://deepwiki.com/aristocratos/btop/4.1-macos-temperature-sensors)
- [vladkens/macmon](https://github.com/vladkens/macmon) + [src/sources.rs](https://github.com/vladkens/macmon/blob/main/src/sources.rs) · [Medium write-up](https://medium.com/@vladkens/how-to-get-macos-power-metrics-with-rust-d42b0ad53967) · [k06a/macpow](https://github.com/k06a/macpow) · [metaspartan/mactop](https://github.com/metaspartan/mactop)
- [tlkh/asitop](https://github.com/tlkh/asitop) · [gpuinfo](https://github.com/andersrennermalm/gpuinfo) · [gpuer](https://github.com/simonw/gpuer)
- [VirtualSMC SMCSensorKeys.txt](https://github.com/acidanthera/VirtualSMC/blob/master/Docs/SMCSensorKeys.txt) · [beltex/SMCKit](https://github.com/beltex/SMCKit) · [dkorunic/iSMC](https://github.com/dkorunic/iSMC) · [Stan's throttle blog](https://stanislas.blog/2025/12/macos-thermal-throttling-app/)
