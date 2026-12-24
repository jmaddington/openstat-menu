# Project Instructions for AI Agents

This file provides instructions and context for AI coding agents working on this project.

<!-- BEGIN BEADS INTEGRATION v:1 profile:minimal hash:7510c1e2 -->
## Beads Issue Tracker

This project uses **bd (beads)** for issue tracking. Run `bd prime` to see full workflow context and commands.

### Quick Reference

```bash
bd ready              # Find available work
bd show <id>          # View issue details
bd update <id> --claim  # Claim work
bd close <id>         # Complete work
```

### Rules

- Use `bd` for ALL task tracking — do NOT use TodoWrite, TaskCreate, or markdown TODO lists
- Run `bd prime` for detailed command reference and session close protocol
- Use `bd remember` for persistent knowledge — do NOT use MEMORY.md files

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/SYNC_CONCEPTS.md for details and anti-patterns.

## Session Completion

**When ending a work session**, you MUST complete ALL steps below. Work is NOT complete until `git push` succeeds.

**MANDATORY WORKFLOW:**

1. **File issues for remaining work** - Create issues for anything that needs follow-up
2. **Run quality gates** (if code changed) - Tests, linters, builds
3. **Update issue status** - Close finished work, update in-progress items
4. **PUSH TO REMOTE** - This is MANDATORY:
   ```bash
   git pull --rebase
   git push
   git status  # MUST show "up to date with origin"
   ```
5. **Clean up** - Clear stashes, prune remote branches
6. **Verify** - All changes committed AND pushed
7. **Hand off** - Provide context for next session

**CRITICAL RULES:**
- Work is NOT complete until `git push` succeeds
- NEVER stop before pushing - that leaves work stranded locally
- NEVER say "ready to push when you are" - YOU must push
- If push fails, resolve and retry until it succeeds
<!-- END BEADS INTEGRATION -->


## Build & Test

Swift Package Manager (no `.xcodeproj`). Apple Silicon only, macOS 13+.

```bash
make build      # swift build
make test       # runs XCTest via DEVELOPER_DIR=Xcode (see below)
make run        # swift run OpenStat (needs a GUI session)
```

**Toolchain gotcha (important):** the *selected* developer dir on the dev box is Command Line
Tools, which has **no XCTest** and **no SwiftUIMacros plugin** (`@State` is a macro in the macOS 26+
SDK). Full Xcode IS installed at `/Applications/Xcode.app`, so the `Makefile` exports
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` for every target and `scripts/bundle.sh`
does the same. Plain `swift build`/`swift test` with CLT fail. CI (GitHub macOS runners) has Xcode
selected, so it runs `swift build`/`swift test` directly.

**Headless UI check:** `swift run OSProbe --snapshot DIR` (with DEVELOPER_DIR set) renders the
menu bar in each style, the Settings menu-bar pane and every module's dropdown, light + dark, to PNGs from live readings (with
detail-only content such as top processes switched on). No menu bar needed. LOOK at these after any
UI change.

**App icon:** drawn by `scripts/make-icon.swift` (dark plate, five level bars, live trace). Edit the
script and run `make icon`; commit the regenerated `Resources/AppIcon.icns`.

**Installer window:** the DMG opens as a styled window (artwork, 112 pt icons, arrow to
Applications). Artwork is code: edit `scripts/make-installer-art.swift`, run `make installer-art`,
commit `Resources/dmg/background.tiff`. Icon positions and window size live in the committed Finder
layout file `Resources/dmg/DS_Store`, which `package.sh` copies in as `.DS_Store` (so the
secret-holding sign job runs no drawing code or third-party tool). It only applies while the volume
is named "OpenStat" and the art stays at `.background/background.tiff`. To change the layout, make
a template with `create-dmg` (flags as in Alaria's `package.sh`; it opens a Finder window), mount
it, copy its `.DS_Store` over `Resources/dmg/DS_Store`, then open a `NOTARIZE=0 scripts/package.sh`
image and LOOK at it. Labels are drawn by Finder (black in light mode, white in dark), so the band
behind the icons must stay mid-tone.

**Website + screenshots:** `site/index.html` is the self-contained product page (not hosted
anywhere yet); README and page share `site/img/`. Regenerate the screenshots with
`swift run OSProbe --demo --snapshot site/img` (commit only the images a page uses) — demo data lives in `Sources/OSProbe/Demo.swift` and
must be kept in step with what modules emit. Never publish screenshots of live readings (they show
the owner's processes and IP address).

## Release (signed + notarized, automatic)

- **CI:** push a `vX.Y.Z` tag on a commit that is on `main` → `.github/workflows/release.yml` tests,
  builds, Developer-ID signs, notarizes + staples `OpenStat-X.Y.Z.dmg`, and publishes a GitHub Release.
  `build` has no secrets; `sign` holds them (`release` environment); `publish` alone can write.
- **Secrets (one-time, real Terminal, it prompts):**
  `scripts/ci/set-release-secrets.sh <DeveloperID.p12> ~/.appstoreconnect/private_keys/AuthKey_B2YL6DZ8DW.p8`
  (same Developer ID + notary key as Afterimage/Murmur).
- **Local:** `DEVELOPER_ID="Developer ID Application: … (9922U2YSY3)" scripts/notarize.sh` uses the
  `notary` keychain profile. Pipeline = `bundle.sh` → `sign.sh` → `package.sh` (refuses to skip
  notarization unless `NOTARIZE=0`).

## Auto-update (Sparkle 2, same setup as Alaria / `~/dev/hermes-mac`)

- App: `Sources/OpenStat/Updater.swift` (starts only inside a .app with `SUFeedURL`) fills an
  `UpdateModel` (OpenStatKit, no Sparkle dependency) that drives Settings > Updates (auto-check /
  auto-install toggles, Check Now) and "Check for Updates…" in the right-click menu. Checks daily.
- Feed: `SUFeedURL` = `releases/latest/download/appcast.xml`. The release `sign` job runs
  `scripts/make-appcast.sh` on the notarized DMG; `publish` uploads `appcast.xml` with it. Each
  appcast holds only its own release. **The feed 404s while the repo is private**, so updates only
  work once the repo (or the release assets) are public.
- Signing: DMG EdDSA-signed with secret `SPARKLE_ED_PRIVATE_KEY` (`release` environment; set once
  with `scripts/ci/set-sparkle-secret.sh` in a real Terminal). The app accepts only updates matching
  `SUPublicEDKey` in `Resources/Info.plist`. **The only key backup is the maintainer's login
  keychain, account `sparkle-openstat`. If it is lost, installed copies can't verify future updates.**
- Versioning: Sparkle compares `CFBundleVersion` = the release workflow run number; the workflow
  refuses a build number that isn't higher than the live appcast's. Don't rename/recreate release.yml.
- Build: `bundle.sh` embeds `Sparkle.framework` from `.build/artifacts`; `sign.sh` signs it
  inside-out before the app (never `--deep`). `scripts/ci/unpack_app.py` allows the framework's
  symlinks (relative, no `..`, nothing stored beneath one).
- Upgrading Sparkle: bump `Package.swift` and `SPARKLE_VERSION`/`SPARKLE_SHA256` in
  `scripts/ci/sparkle-tools.sh`.
- Local dry run: `SPARKLE_KEYCHAIN_ACCOUNT=sparkle-openstat VERSION=… BUILD=… scripts/make-appcast.sh <dmg>`
  (macOS shows a keychain prompt for `sign_update`; only the user may answer it).
- Copies without Sparkle (v0.2.0 and earlier) must install the first Sparkle release by hand.

## Optional administrator helper (user request 2026-12-04)

- Opt-in root helper so CPU/Memory "Top processes" include system processes. Off by default; asked
  once on first launch (`AppDelegate.offerHelperOnce`) and switchable in Settings > System access.
- Pieces: `HelperShared` (Foundation-only: XPC protocol, `ProcessScan`, `ProcessWire` format, the
  code-signing requirement), `OpenStatHelper` (the launchd daemon; exits 10 s after the last
  connection closes), `OpenStatKit/PrivilegedHelper` (SMAppService register/unregister + the query).
  `ProcessSampler.snapshot()` merges the helper's answer when it is on.
- **Security rules:** the helper's methods take no input and return read-only counters; never add
  one that takes a path, a pid to act on, or a command. Both ends pin the peer's signature
  (identifier + team `9922U2YSY3`), so it only works in Developer-ID-signed builds, not ad-hoc ones.
  If the bundle ID changes (bead of8), change `HelperShared`, the daemon plist and `sign.sh` together.
- Bundle layout: `Contents/MacOS/OpenStatHelper` + `Contents/Library/LaunchDaemons/com.openstat.app.helper.plist`
  (`bundle.sh`); `sign.sh` signs the helper with its own identifier before the app.
- Test by hand: `scripts/bundle.sh "<Developer ID identity>"`, open the app, choose Install Helper,
  approve under System Settings > General > Login Items; WindowServer/kernel_task should then appear.

## Architecture Overview

Menu-bar system monitor (iStat Menus alternative). Modular by metric, mirroring exelban/stats.

- `OpenStatKit` — shared contract + infra: `MenuBarModule` protocol (`sample() -> ModuleDisplay?`,
  called off-main), `SamplingScheduler` (background `DispatchSourceTimer` per module),
  `MenuBarController` (owns the `NSStatusItem`s, applies displays on the main thread; left-click =
  SwiftUI dropdown, right-click = menu; `rebuild()` makes the bar match `BarSettings`),
  `BarSettings` (observable model of what the bar shows, saved in `Preferences`), `Readout` (a value
  a module offers for the bar; ids are saved, never rename them), `BarStrip` (draws values as a
  template image), `StatusIcon` (the icon-width glyph: SF Symbol + level bar, template image),
  `ModuleState` (observable latest display per module), `DetailViews`/`SettingsView` (SwiftUI),
  `ProcessSampler` (per-process CPU time + physical footprint for "Top processes"),
  `DetailSnapshot` (offscreen PNGs), `SampleHistory`, `Log`.
- `CPUModule` / `GPUModule` / `MemoryModule` / `NetworkModule` / `SensorsModule` / `DiskModule` / `SoundModule` — one library
  target per metric; each implements a real syscall reader behind a **pure, unit-tested math seam**.
- `SensorKitC` — C bridge exposing the private IOHID + AppleSMC temperature symbols to Swift
  (undeclared in public SDK headers); all CF/IOKit lifetimes are released inside the `.c`.
- `OpenStat` — the executable; `AppDelegate` registers modules and starts the controller
  (accessory / menu-bar-only app, no Dock icon).

Detailed API/technique references live in `docs/` (`metrics-apis.md`, `sensors-gpu.md`,
`menu-bar-stack.md`, `prior-art.md`). The full phased plan + locked decisions are in `PLAN.md`.

**Key constraint:** temperature/GPU reads use private IOKit/SMC/IOHID APIs → the app is **not
sandboxed** and can't ship on the Mac App Store (Developer-ID-notarized + Homebrew cask instead).
None of the metrics need root; the optional helper only widens the process lists.

## UI rules (user decisions, 2026-12-02)

- **Menu bar (2026-12-23, replaces "icons only"):** the default stays one icon per module
  (`StatusIcon`); text is opt-in in Settings > Menu Bar. Either each item gets a look (icon / icon
  and value / value), or ONE combined item shows the values the user picks, in their order, labelled
  by icons, names or nothing. No sparklines in the bar. Text is drawn by `BarStrip` with reserved
  widths, so ticks never shift the bar. A click on a value in the combined item opens that module's
  dropdown, with tabs to every other module.
- **Always a way back in:** `BarSettings` never yields an empty bar, and opening the app again while
  it runs shows Settings (macOS hides items that don't fit, and there is no Dock icon).
- **Dropdowns:** compact (272 pt wide, aim under ~420 pt tall — must fit a laptop screen). Every
  block is a rounded card. Modules describe content only: a `GraphSpec` history (`.area` line, or
  two-series bars `.stacked` / `.mirrored`, with a legend), a stacked `BarSegment` bar for shares of
  a whole (memory), a `MeterCell` strip (CPU cores), meter rows (`DetailRow.fraction`) for levels
  (temps, volumes, swap), plain rows for lists (`iconPath` adds the app icon). Summarize; never
  dump raw data (e.g. one row per temperature device, not per sensor).
- **Reference (2026-12-04):** user benchmarks against iStat Menus' dropdowns for information
  density. Match the usefulness, not the look. Nothing may call outside services (no public-IP
  lookup); the one exception is the update check against GitHub Releases (user request, 2026-12-04).
- **Health (2026-12-04):** Disk shows one "Drive health" card per NVMe drive from the SMART log
  (`SensorKitC/NVMeHealth.c`, no root): verdict, life remaining, temperature, written, powered on.
  CPU shows macOS's thermal pressure; the OS exposes no processor wear figure.
- **Clickable rows (2026-12-04):** `DetailRow.actionID` makes a row a button; the click goes to
  `MenuBarModule.perform(action:)` on the main thread and the module is re-sampled at once.
  `DetailRow.selected` draws the checkmark. Sound (output/input quick select) is the first user.
- **Welcome window (2026-12-04):** `WelcomeView`, shown once on first launch (or with the
  `--welcome` launch argument, e.g. `open build/OpenStat.app --args --welcome`): pick items (applied
  live), open at login, optional helper (both applied on "Get Started"). Right-click menu has About.
- **Update reminders:** a scheduled update found in the background does not pop a window; `Updater`
  publishes `UpdateModel.availableVersion`, shown as a pill above the dropdown footer and as the
  menu item "Install OpenStat X…". Not yet seen live (needs a reachable feed with a newer build).
- **Top processes** (CPU, Memory): scanned only while the dropdown is open
  (`detailVisibilityChanged`); memory = physical footprint (not shared/resident); only the current
  user's processes are readable without root.

## Conventions & Patterns

- **Per-module pattern:** declare `readouts` (headline first) and fill `ModuleDisplay.readings` with
  their text; blocking syscalls in `sample()` (off-main); popover content goes in
  `ModuleDisplay.details` (`DetailSection`/`DetailRow`), so modules never touch UI; factor the derivation into a
  pure `static func` / free function that is unit-tested (delta math, decode, filters). First
  sample that lacks a baseline returns `nil` (no bogus reading). Free kernel buffers on every path.
- **Logging:** every logger line ends with a unique grepable `[OS-XXXnn]` code. No emoji.
- **Anchors:** `AIDEV-NOTE` / `AIDEV-TODO` on brittle/important code; don't remove without reason.
- **Overflow/underflow:** counters use wrapping (`&-`/`&+`); guard division; clamp implausible values.
- **Language mode:** Swift v5 (set per target in `Package.swift`) to keep AppKit + background-queue
  code free of strict-concurrency friction for now.
