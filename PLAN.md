# Open-Source iStat Menus Alternative — Build Plan

> Working title: **OpenStat** (name TBD — see "Naming" below). A native macOS menu-bar
> system monitor showing **CPU, GPU, network, per-device temperatures, and memory**.
> Target: a free, MIT-licensed, actively maintained alternative to the commercial
> [iStat Menus](https://bjango.com/mac/istatmenus/), positioned alongside the leading
> open-source incumbent [Stats](https://github.com/exelban/stats).

_Plan authored 2026-07-10 from a 4-track prior-art + technical research sweep._
_Companion research lives in `docs/` (see "Research appendix")._

---

## 0. Locked decisions (2026-07-10)

- **Platform: Apple Silicon (M-series) ONLY.** No Intel support — drop every Intel code path
  (Intel SMC `sp78` keys, Intel discrete-GPU `IOAccelerator` temp/clock keys, Intel single-perf-level
  CPU). This *simplifies* each metric: temps = IOHID sensor hub + `flt` SMC keys; GPU = AGX +
  IOReport; memory = always 16 KB pages; CPU = always E/P cluster split.
- **Power rails: v2** (post-1.0). No per-domain wattage, no IOReport `Energy Model`, no privileged
  helper in v1. Confirms the original Phase 6 placement.
- **v1 scope (locked):** CPU + GPU utilization + network + per-device temps + memory, Apple Silicon only.
- **Build model: standing teammate team** (named teammates sharing a task list), lead = me.
- **Build system: Swift Package Manager**, NOT `.xcodeproj` — CI/agent-friendly, no project file to
  maintain. An SPM executable target (AppKit, `NSApp.setActivationPolicy(.accessory)`) builds and
  runs the menu-bar app. **Toolchain nuance:** the *selected* developer dir is Command Line Tools
  (Swift 6.3.3, which has no XCTest), but **full Xcode IS installed** at `/Applications/Xcode.app`.
  We reach its XCTest (and, in Phase 5, notarization/archiving) non-invasively via
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` — no `sudo xcode-select` required. Use
  the repo `Makefile`: `make build` / `make test` / `make run`.
- **Name:** still "OpenStat" placeholder — rename before public launch (cheap at this stage).

### Environment (verified 2026-07-10)
arm64 · macOS 26.5.1 · Swift 6.3.3 · **full Xcode present** at `/Applications/Xcode.app` (selected
dir is Command Line Tools — use `DEVELOPER_DIR` to reach Xcode's XCTest / notarization) · git 2.53 ·
gh 2.92 (authed `jmaddington`) · beads `bd` 1.0.4. GUI runtime verification (seeing the menu bar in
action) needs the user's display; agents verify via `make build` / `make test` + logic unit tests.

---

## 1. Executive summary

We are building a native Swift menu-bar app that samples system metrics on a background
timer and renders live readouts (text + graphs) directly in the macOS menu bar, with a
click-through popover for detail and a separate settings window.

**The single most important architectural fact** driving every decision below: reading
temperatures and GPU utilization on macOS requires **private, undocumented APIs**
(AppleSMC / IOHIDEventSystem / IOAccelerator / IOReport). That means:

- **No Mac App Store, no App Sandbox.** We ship a **Developer ID–signed, notarized**
  app via direct download + Homebrew cask.
- **No root required** for *reading* any of our five metrics — a critical simplification.
  A privileged helper is only needed for fan *control* or `powermetrics` (both out of scope
  for v1).
- **Per-SoC maintenance is the recurring cost.** Apple rotates SMC/sensor keys with every
  chip generation (M1→M2→M3→M4→M5), so temperature support needs per-chip key tables that
  the community continuously extends. This is the main long-term effort, and we'll
  crowd-source it via GitHub issues the way Stats does.

The five requested metrics split cleanly into two difficulty tiers, which drives our phasing:

| Tier | Metrics | Difficulty | API surface | Sandbox-safe? | Root? |
|------|---------|-----------|-------------|---------------|-------|
| **Easy** | CPU, Memory, Network | Low | Public Mach / BSD sysctl | Yes* | No |
| **Hard** | GPU util, Temperatures | High | Private IOKit/SMC/IOHID/IOReport | No | No |

\* CPU/mem/net *counters* are sandbox-safe, but we abandon the sandbox anyway for the hard
tier, so we don't constrain ourselves to it. (The only truly sandbox-hostile easy-tier
feature is a per-process "top" list via `ps` subprocess — we'll use `proc_pidinfo` instead.)

---

## 2. Prior art & positioning

Full comparison in `docs/prior-art.md`. Highlights:

- **[Stats](https://github.com/exelban/stats)** (MIT, Swift/AppKit, 40k★, very active) — the
  reference implementation. Modular per-metric architecture, sudoless sensor reads, per-SoC
  SMC key tables. **We study it deeply and may borrow code (MIT-compatible).**
- **[SiliconScope](https://github.com/kennss/SiliconScope)** (MIT, SwiftUI, ~683★) —
  Apple-Silicon-only, "sudoless" IOReport power/bandwidth, surfaces ANE/Media-Engine/memory
  bandwidth. Best reference for advanced M-series telemetry without a root helper.
- **[MacMonitor](https://github.com/ryyansafar/MacMonitor)** (MIT, SwiftUI) — power rails via
  IOReport with a root helper. Reference for the helper pattern (if we ever add wattage).
- **[Hot](https://github.com/macmade/Hot)** (MIT) — compact, readable SMC + thermal-pressure
  reference.
- **iGlance** (GPL-3.0, abandoned 2020) and **MenuMeters** (GPL-2.0, dormant) — cautionary
  tales; also GPL makes their code license-incompatible with our MIT plan.

**How we differentiate / where to win:**
1. **UX polish + configurability** — the actual reason people pay for iStat Menus (stacked
   label/value bar items, per-item settings, history graphs everywhere, very low CPU
   overhead). Most free GitHub monitors are bare-bones here.
2. **Clean, modern, well-documented codebase** — lower the contribution barrier so the
   per-SoC key maintenance is sustainable by a community, not one maintainer.
3. **Optional stretch signals** the incumbents miss (ANE / Media Engine / memory bandwidth /
   per-domain power) — later phases.

---

## 3. Recommended tech stack

Full rationale in `docs/menu-bar-stack.md`.

| Decision | Choice | Why |
|----------|--------|-----|
| **Language** | Swift (+ small C/Obj-C shim for IOKit/SMC/IOHID) | Matches every reference impl; direct IOKit access |
| **Bar rendering** | AppKit **`NSStatusItem`** (one per readout, `variableLength`), custom-drawn each tick via `NSImage` or embedded `NSHostingView` | `MenuBarExtra` **cannot** draw live in-bar graphs — hard blocker |
| **Detail dropdown** | **`NSPopover`** hosting SwiftUI (`NSHostingController`) | Rich graphs/history; proven in Stats |
| **Settings UI** | Separate **SwiftUI `Settings` window** (`@AppStorage`) | Too large for a popover; users expect a window |
| **Sampling** | **`DispatchSourceTimer` on a background queue**, per-module intervals; reads OFF main thread, UI hop to main | Sensor reads are blocking & expensive (~50% of app CPU in Stats) |
| **Min macOS** | **macOS 13 Ventura** | Floor for `SMAppService` launch-at-login + modern SwiftUI; bar graphs work on any version |
| **Project shape** | **Swift Package Manager** — one `Package.swift`, executable target + library targets (`Kit`, each module, `SMCBridge` C target) | No full Xcode on this box; SPM builds/runs the menu-bar app for dev. Phase 5 adds a `.app`-bundling + notarize script (or full Xcode) for release |
| **Sandbox** | **Off** (non-sandboxed) | Private sensor APIs are sandbox-incompatible |
| **Distribution** | Developer ID sign + **notarize** + staple; DMG + **Homebrew cask** (`auto_updates true`) | Standard for this app class |
| **Auto-update** | **[Sparkle](https://sparkle-project.org/)** (HTTPS + EdDSA appcast, "gentle reminders") | De-facto standard; careful XPC signing, no `codesign --deep` |
| **Launch at login** | **`SMAppService`** (macOS 13+), default-OFF | Modern replacement for login-item helper |

---

## 4. Architecture

Mirror Stats' proven **modular design**: a shared `Kit` + independent, toggleable modules.
Each module is a self-contained unit users can disable (a real energy lever).

```
OpenStat/                         # git root
├─ OpenStat.xcodeproj             # app shell: Info.plist (LSUIElement=YES), entitlements, signing, Sparkle
├─ App/
│  ├─ AppDelegate.swift           # wires StatusItemManager, SMAppService, Sparkle updater
│  ├─ Settings/                   # SwiftUI Settings scene (separate window)
│  └─ Resources/
├─ Packages/
│  ├─ Kit/                        # shared models; SamplingScheduler (DispatchSourceTimer);
│  │                              #   StatusItemManager (NSStatusItem + NSImage/NSHostingView);
│  │                              #   chart/drawing helpers; PreferencesStore (@AppStorage)
│  ├─ SMCBridge/                  # C/Obj-C: AppleSMC + IOHIDEventSystem + IOAccelerator + IOReport, exposed to Swift
│  └─ Modules/
│     ├─ CPUModule/               # Reader + Widget(s) + Settings view
│     ├─ MemoryModule/
│     ├─ NetworkModule/
│     ├─ GPUModule/
│     └─ SensorsModule/           # temperatures (SMC + HID)
├─ scripts/                       # build / sign / notarize / generate_appcast automation
├─ Casks/                         # Homebrew cask formula (or PR'd upstream)
└─ Tests/                         # per-module unit tests
```

**Per-module contract:**
- **Reader** — background sampler producing typed readings (owns its sampling interval/price).
- **Widget(s)** — how it draws in the bar (line chart / bar chart / text / sensor grid).
- **Settings view** — module-specific preferences.
- Registers with a central **StatusItemManager** that owns the `NSStatusItem`s and timers.

**Sampling discipline:** never read sensors on the main thread; coalesce redraws (only when a
value changed); pause timers when the display sleeps or an item is hidden.

---

## 5. Per-metric technical approach

Deep API reference in `docs/metrics-apis.md` (CPU/mem/net) and `docs/sensors-gpu.md` (temps/GPU).

### 5.1 CPU usage — EASY, no root, public
- **`host_processor_info(PROCESSOR_CPU_LOAD_INFO)`** → per-core USER/SYSTEM/IDLE/NICE ticks.
  Compute % from **deltas between two samples** using **wrapping subtraction** (`&-`; ticks are
  UInt32 and overflow — a real bug Stats fixed).
- Prefer this over `host_statistics(HOST_CPU_LOAD_INFO)`, which goes stale below ~500 ms.
- **Apple Silicon:** split cores into **E/P clusters** (`sysctl hw.perflevel0/1.logicalcpu`),
  average each group — per-core % isn't comparable across heterogeneous cores.
- Top-processes list (optional, later): use **`proc_pidinfo`/`proc_pid_rusage`**, NOT a `ps`
  subprocess (subprocess = sandbox-hostile; also has a Mach-time-vs-ticks unit trap).
- `vm_deallocate` the returned buffer.

### 5.2 Memory — EASY, no root, public
- **`host_statistics64(HOST_VM_INFO64)`** → `vm_statistics64` page counts (active/inactive/
  wired/compressed/speculative/free/purgeable/external).
- **Multiply pages by `host_page_size()`, never hardcode 4096** — Apple Silicon uses **16 KB**
  pages (4× error otherwise).
- Total RAM: `sysctl hw.memsize`.
- Activity-Monitor parity: `used = active+inactive+speculative+wired+compressed − purgeable −
  external`; `App = used − wired − compressed`.
- **Memory pressure bar:** poll `sysctl kern.memorystatus_vm_pressure_level` (1/2/4) and/or
  subscribe to `DispatchSource.makeMemoryPressureSource` (seed initial state from the sysctl —
  the source misses the launch-time level). Swap: `sysctl vm.swapusage`.

### 5.3 Network traffic — EASY, no root, public
- **`sysctl` with `NET_RT_IFLIST2`** → `if_msghdr2.ifm_data` (`if_data64`, **64-bit**
  `ifi_ibytes`/`ifi_obytes`). **Do NOT use plain `getifaddrs` for bytes** — its `if_data` is
  32-bit and wraps at 4 GiB (use `getifaddrs` only to enumerate interface names).
- Throughput = byte deltas / interval; clamp deltas against link-rate headroom to reject
  garbage after wraps/resets.
- **Don't hardcode `en0`** — resolve the primary interface via `SCDynamicStore`
  (`State:/Network/Global/IPv4` → `PrimaryInterface`); classify Wi-Fi/Ethernet/cellular via
  `SCNetworkInterface` type constants.

### 5.4 GPU usage — HARD, no root, private
- **Primary (broad compatibility, Intel + Apple Silicon):** IORegistry `IOAccelerator` class →
  nested **`"PerformanceStatistics"`** dict → **`"Device Utilization %"`** (aliases:
  `"GPU Activity(%)"`, `"GPU Core Utilization"`), plus VRAM (`"In use system memory"`) and, on
  discrete GPUs, `"Temperature(C)"`/clocks. Unprivileged IORegistry read.
- **Precise (Apple Silicon):** **`IOReport`** framework — group `"GPU Stats"`, subgroup
  `"GPU Performance States"`; utilization = 1 − idle-state residency fraction from
  `IOReportCreateSamplesDelta`. Private but **unprivileged** (this is macmon's "no sudo" trick).
- Detect integrated vs discrete via the accelerator's `"IOClass"` string (agx/intel =
  integrated; nvidia/amd = discrete). Enumerate all accelerators (Intel Macs have 2).
- **Avoid `powermetrics`** (needs sudo + heavyweight subprocess).

### 5.5 Temperatures by device — HARDEST, no root, private, per-SoC
- **SMC path (Intel + Apple Silicon):** open `AppleSMC` via IOKit, `IOConnectCallStructMethod`
  with `KERNEL_INDEX_SMC`. Two-call dance per key (get-info then read). Decode by `dataType`
  FourCharCode (`sp78` = raw/256 on Intel; `flt` = IEEE float on Apple Silicon). Discover
  available keys at runtime via the `#KEY` count + `kSMCGetKeyFromIndex`, filter to `T*` (temp),
  `F*` (fan), `V*`, `P*`, `I*`.
- **Apple Silicon augment (IOHID sensor hub):** `IOHIDEventSystemClient` (private) with a
  matching dict `{PrimaryUsagePage: 0xff00, PrimaryUsage: 5}` for temperature; read named
  sensors (`"pACC MTR Temp Sensor"` = P-core cluster, `"eACC..."` = E-core, `"GPU MTR Temp
  Sensor"`, `"SOC..."`, `"ANE..."`, `"gas gauge battery"`) via `IOHIDServiceClientCopyEvent` +
  `IOHIDEventGetFloatValue`.
- **Per-SoC key tables are unavoidable** — the same key means different sensors on different
  chips (e.g. `Tp05` differs M1 Pro vs M2). Maintain per-model tables gated by detected chip;
  seed from [VirtualSMC `SMCSensorKeys.txt`](https://github.com/acidanthera/VirtualSMC/blob/master/Docs/SMCSensorKeys.txt)
  and Stats' `Modules/Sensors/values.swift`; crowd-source new chips via GitHub issues.
- Sanity-filter implausible reads (discard <10 °C or >110 °C; drop negative `PMU tdev*`).
- **Sandbox-safe fallbacks** (coarse, no throttle detail): `ProcessInfo.thermalState` and the
  `com.apple.system.thermalpressurelevel` Darwin notification — keep as graceful degradation.

---

## 6. Phased roadmap

Each phase ends in a runnable, testable milestone. Effort estimates assume one focused
developer (or an agent team) and are rough.

### Phase 0 — Foundations (~few days)
- Init repo; **`bd init --server --quiet`** (beads from day one per house rules); set up
  `.gitignore`, README, LICENSE (MIT).
- Xcode app project (`LSUIElement=YES`, non-sandboxed), local Swift Packages skeleton
  (`Kit`, `SMCBridge`, `Modules/*`).
- CI (GitHub Actions): build + unit tests on macOS runner.
- Provision Developer ID cert + notarization credentials (blocks distribution phases).
- **Milestone:** empty menu-bar app launches, shows a static icon, quits cleanly.

### Phase 1 — Core infra + CPU + Memory (the "easy, no-root" proof) (~1–2 weeks)
- Build `Kit`: `SamplingScheduler` (background `DispatchSourceTimer`), `StatusItemManager`
  (create/destroy `NSStatusItem`s, custom `NSImage` drawing, main-thread UI hop),
  chart/drawing helpers, `PreferencesStore`.
- **CPUModule** (`host_processor_info` deltas; E/P split; line-chart + % text widgets).
- **MemoryModule** (`host_statistics64`; used/app/wired/compressed; pressure bar).
- Basic `NSPopover` detail view (SwiftUI) for each.
- Unit tests for the delta math (overflow/wrap, page-size).
- **Milestone:** live CPU + memory in the bar with a working dropdown. Validates the whole
  render+sample architecture on the *easy* metrics before touching private APIs.

### Phase 2 — Network + GPU utilization (~1–2 weeks)
- **NetworkModule** (`NET_RT_IFLIST2` 64-bit counters; up/down throughput; primary-interface
  detection; up/down arrow widget + graph).
- **GPUModule** (`IOAccelerator` `Device Utilization %` for compatibility; IOReport GPU-state
  residency for Apple-Silicon precision; integrated/discrete detection).
- Build `SMCBridge` package scaffolding here (GPU already needs IOKit/IOReport).
- **Milestone:** all *non-temperature* metrics live. This is a genuinely useful app already.

### Phase 3 — Temperatures (the hard, per-SoC part) (~2–4 weeks + ongoing)
- `SMCBridge`: AppleSMC open/read, `#KEY` enumeration, dataType decoding.
- IOHID sensor-hub reader for Apple Silicon (Obj-C, matching dict + named sensors).
- **SensorsModule**: per-chip key tables (start with the maintainer's own Mac + community
  seeds), sensor grid widget, per-sensor bar-item option.
- Sanity filtering + graceful "sensor unavailable" handling.
- Establish the **community key-contribution flow** (issue template: "post your `#KEY` dump").
- **Milestone:** per-device temps (CPU/GPU/SSD/battery where available) on the maintainer's
  chip(s); documented path for others to add theirs.

### Phase 4 — UX polish & configurability (~2–3 weeks)
- History graphs everywhere; per-item layout (stacked label/value), per-module colors,
  configurable intervals, show/hide/reorder bar items.
- Settings window (tabbed, per-module).
- Low-overhead pass: profile energy, coalesce redraws, pause on display sleep.
- **Milestone:** feels like a polished product, not a demo — the actual iStat differentiator.

### Phase 5 — Distribution (~1 week + iteration)
- Sign (Developer ID) + notarize + staple; DMG with `/Applications` symlink.
- Sparkle integration (EdDSA-signed HTTPS appcast, delta updates, gentle reminders; careful
  XPC signing order, no `--deep`).
- `SMAppService` launch-at-login setting (default OFF).
- Homebrew cask (`auto_updates true` + `livecheck`); PR to homebrew-cask.
- **Milestone:** `brew install --cask openstat` works; auto-updates flow.

### Phase 6 — Stretch (post-1.0)
- Per-domain **power** (IOReport `Energy Model`: CPU/GPU/ANE/DRAM watts — decide helper vs
  private-API-only, à la MacMonitor vs SiliconScope).
- **ANE / Media Engine / memory-bandwidth** utilization (SiliconScope-style differentiation).
- Per-app network bandwidth; GPU FPS; disk, battery, fans, Bluetooth, clock modules.
- Localization; accessibility.

---

## 7. Risks & mitigations

| Risk | Severity | Mitigation |
|------|----------|-----------|
| **Per-SoC SMC/sensor keys** break/lag on new chips | High (ongoing) | Runtime `#KEY` discovery + graceful degradation; crowd-source keys via GitHub issues (Stats' proven model); per-model tables |
| **Private APIs break on macOS updates** | Medium | Hand-declared signatures isolated in `SMCBridge`; capability-probe at runtime, never assume; fast-follow OS betas |
| **No Mac App Store reach** (sandbox-incompatible) | Medium | Accept it (every serious monitor does); invest in Homebrew + direct-download + notarization UX |
| **Notarization / Sparkle XPC signing pitfalls** | Medium | Follow documented signing order; never `codesign --deep`; script + CI the release so it's reproducible |
| **Energy overhead** (sensor reads are heavy) | Medium | Per-module intervals; disable-able modules; off-main-thread sampling; pause on sleep/hidden |
| **"Just another monitor" — no adoption** | Medium | Differentiate on polish/configurability + clean contributable codebase; don't compete with Stats on raw feature count first |
| **License contamination** | Low | Only borrow from MIT sources (Stats/SiliconScope/MacMonitor/Hot); avoid GPL (iGlance/MenuMeters) code |

---

## 8. Licensing & naming

- **License: MIT** — matches the reference ecosystem, lets us borrow from Stats et al., and
  maximizes contribution.
- **Naming:** "OpenStat" is a working placeholder and **must be checked** for trademark /
  npm-Homebrew / existing-project collisions before public launch (iStat Menus is a Bjango
  trademark — avoid "iStat"/"iStats"). Candidates to vet: OpenStat, BarMetrics, Sysbar,
  MenuGauge. **Decision needed from the human.**

---

## 9. Decisions — status

Resolved 2026-07-10 (see §0):
1. ✅ **v1 scope** — CPU + GPU + network + temps + memory. Power/per-process/disk/battery post-1.0.
2. ✅ **Power rails** — v2 (deferred).
3. ✅ **Platform** — Apple Silicon only.
4. ✅ **Team model** — standing teammate team.

Still open:
- **Name** — "OpenStat" placeholder; pick/approve before public launch (§8).
- **Target chips** — which M-series Mac(s) does the maintainer have for temp-key work? Determines
  which SoCs ship with sensor support at launch (Phase 3). Not blocking Phases 0–2.

---

## Research appendix

The four source research reports this plan synthesizes (to be saved into `docs/`):
- `docs/prior-art.md` — competitive landscape (Stats, SiliconScope, MacMonitor, Hot, iGlance,
  MenuMeters, iStat Menus).
- `docs/metrics-apis.md` — CPU / memory / network native API reference (sandbox-safe tier).
- `docs/sensors-gpu.md` — temperatures / GPU / power via private IOKit/SMC/IOHID/IOReport.
- `docs/menu-bar-stack.md` — menu-bar UI framework, app architecture, distribution/packaging.

<!-- AIDEV-NOTE: This plan is research-backed (2026-07-10). The per-SoC temp-key maintenance in
     Phase 3 is the recurring cost of ANY macOS sensor app — do not underestimate it. -->
