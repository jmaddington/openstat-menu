# OpenStat

> ⚠️ Working name — see `PLAN.md §8`. Not yet a public release.

An open-source, MIT-licensed **menu-bar system monitor for Apple Silicon Macs** — a free
alternative to [iStat Menus](https://bjango.com/mac/istatmenus/). Shows **CPU, GPU, network,
per-device temperatures, and memory** live in the menu bar.

## Status

All five requested metrics are implemented and unit-tested (62 tests), verified against live
Apple Silicon (M1 Max). Remaining: UX polish (Phase 4) and signed/notarized distribution
(Phase 5). See [`PLAN.md`](PLAN.md) for the full build plan and [`docs/`](docs/) for the research.

| Metric | Phase | State |
|--------|-------|-------|
| CPU usage | 1 | ✅ implemented (`host_processor_info`, aggregate %) |
| Memory | 1 | ✅ implemented (`host_statistics64`, pressure) |
| Network | 2 | ✅ implemented (`NET_RT_IFLIST2` throughput) |
| GPU usage | 2 | ✅ implemented (`IOAccelerator` utilization) |
| Temperatures | 3 | ✅ implemented (AppleSMC + IOHID, per-device) |
| Power rails | v2 | ⏸ deferred |
| UX polish (graphs, settings, popovers) | 4 | ⬜ planned |
| Distribution (notarize, Sparkle, cask) | 5 | ⬜ planned |

## Requirements

- **Apple Silicon** Mac (M-series). Intel is out of scope.
- macOS 13+ (Ventura).
- Swift 6 toolchain (Command Line Tools is enough for development).

## Build & run (development)

```bash
make build     # compile (swift build)
make test      # unit tests (wraps DEVELOPER_DIR=Xcode; see below)
make probe     # headless end-to-end: print every reader's live value on this host
make run       # launch the menu-bar app (needs a GUI session)
```

The app runs as an accessory (menu-bar only, no Dock icon). Quit from any item's menu.

> **Toolchain note:** `make test` points `DEVELOPER_DIR` at `/Applications/Xcode.app` because XCTest
> ships with full Xcode, not the Command Line Tools. Plain `swift test` fails with "no such module
> 'XCTest'". `build`/`run`/`probe` work with either toolchain.

## Packaging & release

```bash
scripts/bundle.sh                                        # build + assemble OpenStat.app (ad-hoc signed)
DEVELOPER_ID="Developer ID Application: … (TEAMID)" \
  scripts/notarize.sh                                    # sign + notarize + staple + DMG
```

`bundle.sh` wraps the release binary in a proper `.app` (Info.plist with `LSUIElement`). Because the
temperature/GPU readers use private IOKit/SMC/IOHID APIs, the app is **not sandboxed** and ships via
**Developer-ID notarization**, not the Mac App Store. `notarize.sh` is the only step needing an Apple
Developer account (see the script header for one-time `notarytool` credential setup). Sparkle
auto-update and the Homebrew cask are pending a public release.

## Architecture

Swift Package Manager, modular by metric (mirrors [exelban/stats](https://github.com/exelban/stats)):

- `OpenStatKit` — shared contract (`MenuBarModule`), background `SamplingScheduler`,
  `MenuBarController` (owns the `NSStatusItem`s), drawing helpers.
- `CPUModule`, `MemoryModule`, … — one library target per metric; each implements
  `MenuBarModule.sample()` (called off-main) and returns a `ModuleDisplay`.
- `OpenStat` — the executable that registers modules and starts the controller.

Note: temperature/GPU reads use private IOKit/SMC/IOHID APIs, so the app is **not sandboxed**
and won't ship on the Mac App Store — distribution is Developer-ID-signed + notarized + Homebrew
cask (Phase 5).

## License

[MIT](LICENSE).
