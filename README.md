<p align="center">
  <img src="site/img/icon.png" width="148" alt="OpenStat icon">
</p>

<h1 align="center">OpenStat</h1>

<p align="center">
  <b>Your Mac's vitals, one icon wide.</b><br>
  A free, open-source menu-bar system monitor for Apple Silicon Macs.
</p>

<p align="center">
  <a href="https://github.com/jmaddington/openstat-menu/releases/latest"><b>Download</b></a>
  &nbsp;·&nbsp; <a href="#whats-in-it">Features</a>
  &nbsp;·&nbsp; <a href="#build-from-source">Build</a>
  &nbsp;·&nbsp; <a href="#how-it-works">How it works</a>
</p>

<p align="center">
  <img src="site/img/menubar-dark.png" height="34" alt="Seven OpenStat icons in the menu bar">
</p>

<p align="center">
  <img src="site/img/cpu-dark.png" width="250" alt="CPU dropdown">
  <img src="site/img/memory-dark.png" width="250" alt="Memory dropdown">
  <img src="site/img/network-dark.png" width="250" alt="Network dropdown">
</p>
<p align="center">
  <img src="site/img/disk-dark.png" width="250" alt="Disk dropdown">
  <img src="site/img/sound-dark.png" width="250" alt="Sound dropdown">
  <img src="site/img/sensors-dark.png" width="250" alt="Temperature dropdown">
  <img src="site/img/gpu-dark.png" width="250" alt="GPU dropdown">
</p>
<p align="center"><sub>Screenshots use sample data.</sub></p>

> **Working name.** "OpenStat" is a placeholder until a final name is picked (see `PLAN.md` §8).

## What's in it

Seven menu-bar items (hide any you don't want in Settings), each the width of a normal icon with a small level bar. Click one for a
compact dropdown; right-click for Settings, Launch at Login and Quit.

Prefer numbers? In Settings > Menu Bar, show any item's value next to its icon or instead of it, or
put everything you care about in **one combined item**: choose the values, their order and how they
are labelled. Click a value for its dropdown.

<p align="center">
  <img src="site/img/combined-dark.png" height="24" alt="One menu-bar item showing CPU usage, CPU temperature, memory, download and upload">
</p>

| | Menu bar shows | Dropdown adds |
|---|---|---|
| **CPU** | total load | user/system history, a meter per core (efficiency and performance), top processes, load average, uptime, thermal pressure |
| **GPU** | utilization | two-minute history, peak and average |
| **Temperature** | CPU temperature | average and hottest sensor for each part of the machine |
| **Memory** | share in use | app / wired / compressed split, pressure, swap, top processes by real memory |
| **Network** | current traffic | upload and download history, interface name, IP address, recent peaks |
| **Disk** | boot volume fullness | read/write activity, free space on every attached volume, SSD health (wear, temperature, data written) |
| **Sound** | output volume | output and input devices; click one to switch to it |

- **Stays on your Mac.** Nothing OpenStat reads leaves the machine. Its only network request is a
  daily check for a new version on GitHub, which you can turn off in Settings.
- **Administrator access is optional.** Everything works without it. If you want the process lists to
  include system processes, turn on the helper in Settings; it only reads usage figures.
- **Updates itself.** New releases install through Sparkle, and every update is signature-checked.
- **Light.** Samples every two to three seconds off the main thread; process lists are scanned only
  while a dropdown is open.
- **Yours to arrange.** Icons, values or one combined item; turn any item off in Settings; hold ⌘ and
  drag to reorder them.

## Install

Download the DMG from the [latest release](https://github.com/jmaddington/openstat-menu/releases/latest),
drag OpenStat to Applications and open it. Releases are Developer-ID signed and notarized.

**Requirements:** an Apple Silicon Mac (Intel is not supported) and macOS 13 or later.

## Build from source

Needs Xcode (the Command Line Tools alone lack XCTest and the SwiftUI macro plugin; the Makefile
points `DEVELOPER_DIR` at `/Applications/Xcode.app` for you).

```bash
make build     # compile
make test      # unit tests
make probe     # print every reader's live value on this Mac, no GUI needed
make run       # launch the menu-bar app
scripts/bundle.sh && open build/OpenStat.app    # assemble a real .app
```

Useful while changing the interface:

```bash
swift run OSProbe --snapshot out/          # render every dropdown from live readings to PNGs
swift run OSProbe --demo --snapshot out/   # same, with sample data (how the screenshots here are made)
make icon                                  # redraw the app icon from scripts/make-icon.swift
```

## Releasing

Push a `vX.Y.Z` tag on `main`. GitHub Actions tests, builds, signs, notarizes and publishes
`OpenStat-X.Y.Z.dmg` as a release. Signing credentials live in the repository's `release`
environment (`scripts/ci/set-release-secrets.sh` sets them once). The same run signs the DMG for
Sparkle and attaches `appcast.xml`, which installed copies read to update themselves
(`scripts/ci/set-sparkle-secret.sh` sets that key once). To do the same locally:
`DEVELOPER_ID="Developer ID Application: … (TEAMID)" scripts/notarize.sh`.

## How it works

Swift Package Manager, one small library per metric:

- **`OpenStatKit`** is the shared part: the `MenuBarModule` protocol, a background sampling
  scheduler, the menu-bar controller, and the SwiftUI dropdown built from a few common pieces
  (history graph, stacked bar, meters, rows).
- **`CPUModule`, `GPUModule`, `MemoryModule`, `NetworkModule`, `SensorsModule`, `DiskModule`** each
  read one thing from the system and describe what to show. The maths in each is a pure function
  with unit tests.
- **`OpenStat`** is the app itself; **`OSProbe`** is a command-line check that needs no menu bar.

Where the numbers come from: `host_processor_info` (CPU), `IOAccelerator` (GPU),
`host_statistics64` (memory), `NET_RT_IFLIST2` counters (network), `IOBlockStorageDriver` statistics
(disk), and the SMC plus IOHID sensors (temperature). Temperature and GPU readings use private
Apple APIs, so the app is not sandboxed and cannot ship on the Mac App Store.

More detail: [`PLAN.md`](PLAN.md) for the roadmap, [`docs/`](docs/) for the API research, and
[`site/`](site/) for the product page.
