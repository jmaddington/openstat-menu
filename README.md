# OpenStat

> ⚠️ Working name — see `PLAN.md §8`. Not yet a public release.

An open-source, MIT-licensed **menu-bar system monitor for Apple Silicon Macs** — a free
alternative to [iStat Menus](https://bjango.com/mac/istatmenus/). Shows **CPU, GPU, network,
per-device temperatures, and memory** live in the menu bar.

## Status

Early development. See [`PLAN.md`](PLAN.md) for the full build plan and
[`docs/`](docs/) for the technical research it's based on.

| Metric | Phase | State |
|--------|-------|-------|
| CPU usage | 1 | scaffolded (placeholder reader) |
| Memory | 1 | scaffolded (placeholder reader) |
| Network | 2 | planned |
| GPU usage | 2 | planned |
| Temperatures | 3 | planned |
| Power rails | v2 | deferred |

## Requirements

- **Apple Silicon** Mac (M-series). Intel is out of scope.
- macOS 13+ (Ventura).
- Swift 6 toolchain (Command Line Tools is enough for development).

## Build & run (development)

```bash
swift build          # compile
swift test           # run unit tests
swift run OpenStat   # launch the menu-bar app (needs a GUI session)
```

The app runs as an accessory (menu-bar only, no Dock icon). Quit from any item's menu.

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
