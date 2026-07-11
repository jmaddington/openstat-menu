# Prior Art — Open-Source macOS Menu-Bar System Monitors

*Research compiled 2026-07-10. Star counts / release dates as of that date.*

## Comparison table

| Project | Language / Framework | License | Metrics covered | Apple Silicon | Status |
|---|---|---|---|---|---|
| **Stats** (exelban) | Swift / AppKit | MIT | CPU, GPU, RAM, disk, network, sensors (temp/volt/power), battery, fans (legacy), Bluetooth, clock | Yes (M1–M5, per-SoC key maps) | **Very active** — v3.0.7, Jul 2026; 40.4k★; 24 open issues |
| **MacMonitor** (ryyansafar) | Swift / SwiftUI + WidgetKit | MIT | CPU (E/P/per-core), GPU, memory, battery health, fans, network, disk I/O, **power rails**, top procs | Apple Silicon only (M1–M5+) | **Active** — v2.0.2, May 2026; ~72★ |
| **SiliconScope** (kennss) | Swift / SwiftUI | MIT | CPU (E/P + DVFS), GPU, **ANE, Media Engine, memory bandwidth**, mem pressure, net, disk, temps, per-domain power, battery, per-proc | Apple Silicon only (macOS 14+) | **Very active** — v3.1.5, Jul 2026; ~683★ |
| **Hot** (macmade) | Swift + Obj-C | MIT | Thermal only: CPU temp, throttling/speed-limit (Intel), thermal pressure (AS), optional sensor graph | Yes (reduced feature set) | Maintained but slow — v1.9.4, Jul 2024; 3.0k★; 29 open issues |
| **iGlance** (iglance) | Swift | GPL-3.0 | CPU + CPU temp, memory, network, fan speed, battery | Not really (Intel-era) | **Abandoned** — v2.1.0, Oct 2020; 2.5k★ |
| **MenuMeters** (yujitach fork) | Objective-C | GPL-2.0 | CPU, memory, disk, network | No sensor/AS support | **Dormant** — v2.1.6.1, Nov 2021; 3.1k★ |
| **MacThrottle** (angristan) | Swift | (permissive) | Thermal pressure / throttling alerts only | Yes | Minor / niche, 2025 |
| *iStat Menus 7* (Bjango) | Swift (closed) | **Commercial** | CPU, GPU (+FPS), network (per-app), full sensor list, memory, disk, battery, weather, clock | Yes (frequency + extra sensors) | Commercial benchmark |

## Per-project notes

**Stats — github.com/exelban/stats** (MIT, Swift/AppKit, 40.4k★). The clear leader and closest existing thing to a free iStat Menus. Modular architecture: each metric is a self-contained module with its own menu-bar widget and dropdown. Reads temperature/voltage/power from the SMC via IOKit's `AppleSMC` user client and (on Apple Silicon) the HID sensor hub — **no root helper required**. Apple Silicon support is maintained per-SoC because Apple rotates the 4-char SMC sensor keys each generation; mappings live in `Modules/Sensors/values.swift` and are crowd-sourced through issues. Requires macOS 12+. Gaps: no per-domain power rails (watts) or ANE/Media-Engine load; sensor keys lag brand-new chips; fan *control* is legacy. The reference implementation to study first.

**MacMonitor — github.com/ryyansafar/MacMonitor** (MIT, SwiftUI + WidgetKit). Newer, Apple-Silicon-only (menu bar + desktop widget). Standout is **power-rail telemetry** — per-domain watts for CPU/GPU/ANE/DRAM/system from `IOReport`. Installs a privileged helper (`macmonitor-helper`) running as root, prompting once on first launch. Good source for structuring a root helper and sampling power on M-series.

**SiliconScope — github.com/kennss/SiliconScope** (MIT, SwiftUI). Most interesting recent entrant. Apple-Silicon-only (macOS 14+), explicitly **"sudoless"** — reaches IOReport/SMC/HID through public APIs and runtime-resolved private frameworks, getting power/bandwidth **without a root helper**. Trade-off: un-entitled private APIs → can't be sandboxed/App-Store (signed + Developer-ID notarized instead). Uniquely surfaces ANE, Media Engine and memory-bandwidth utilization, plus Process Inspector and Record & Replay. Best reference for advanced M-series telemetry without root.

**Hot — github.com/macmade/Hot** (MIT). Narrow: thermal throttling. Intel: CPU temp, speed limit, scheduler limit, available CPU count; Apple Silicon: CPU temp + thermal pressure. Reads via SMC. Compact, readable SMC-access reference.

**iGlance — github.com/iglance/iGlance** (GPL-3.0). Once popular; **no longer developed** (last v2.1.0, Oct 2020). Requires a privileged helper for temperature/fan reads (older pre-Apple-Silicon pattern; companion `iglance/SystemKit`). GPLv3 makes borrowing code license-incompatible with MIT. Cautionary tale.

**MenuMeters — github.com/yujitach/MenuMeters** (GPL-2.0). Community fork of the ragingmenace original. Classic CPU/memory/disk/network meters. **Dormant** (last Nov 2021); README recommends alternatives; no sensor/Apple-Silicon telemetry. Historical/UX interest only.

**Others:** *MacThrottle* (angristan) — tiny no-admin throttling alerter, good sudoless thermal-pressure example; *monitorbar* (tidiemme); sensor references *dkorunic/iSMC* (Go SMC decoder) and *fermion-star/apple_sensors* (M1 HID temp sensors). No genuine "Hydra"/"Hydra Menu" project found — treat as not-found.

**iStat Menus 7 (Bjango, commercial)** — the UX/feature bar we're matching. Standouts: very low CPU overhead; highly configurable menu-bar items (stacked label+value, Wi-Fi name, GPU FPS); detailed CPU (per-core, history, load avgs, uptime, frequency, top apps); GPU processor/memory/temp/frequency; full realtime sensor list; per-app network bandwidth with history/IPs; reworked "Combined" menu-bar mode. The polish + configurability target.

## Key takeaways for our build

- **Fork the Stats architecture mentally, borrow code (MIT).** Modular per-metric design; study `Modules/Sensors/values.swift` for per-SoC SMC key maps — maintaining those tables is the recurring cost of any macOS sensor app.
- **No root needed for the core feature set.** SMC + IOHID reads work sudoless (Stats + SiliconScope prove it). Avoid a privileged helper if possible.
- **Root (or private-framework tricks) only needed for power rails.** Per-domain watts come from `IOReport`. Decide early whether wattage is in-scope.
- **Apple Silicon is the whole game and a moving target.** Budget ongoing per-SoC key work; crowd-source via GitHub issues.
- **Differentiate on signals incumbents miss** (ANE/Media Engine/memory bandwidth, per-domain power) and on **UX polish + low overhead** (the reason people pay for iStat).

### Sources
- https://github.com/exelban/stats · https://github.com/exelban/stats/issues/1703
- https://github.com/ryyansafar/MacMonitor
- https://github.com/kennss/SiliconScope · https://siliconscope.calidalab.ai/
- https://github.com/macmade/Hot
- https://github.com/iglance/iGlance · https://github.com/iglance/SystemKit
- https://github.com/yujitach/MenuMeters · https://www.ragingmenace.com/software/menumeters/
- https://github.com/angristan/MacThrottle · https://github.com/tidiemme/monitorbar
- https://github.com/dkorunic/iSMC · https://github.com/fermion-star/apple_sensors
- https://bjango.com/mac/istatmenus/ · https://bjango.com/mac/istatmenus/versionhistory/
