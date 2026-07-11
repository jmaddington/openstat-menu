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
Tools, which has **no XCTest**. Full Xcode IS installed at `/Applications/Xcode.app`, so tests run
via `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` — the `Makefile` wraps
this. Plain `swift test` fails with "no such module 'XCTest'". `swift build`/`swift run` work with
either toolchain. CI (GitHub macOS runners) has Xcode selected, so it runs `swift test` directly.

## Architecture Overview

Menu-bar system monitor (iStat Menus alternative). Modular by metric, mirroring exelban/stats.

- `OpenStatKit` — shared contract + infra: `MenuBarModule` protocol (`sample() -> ModuleDisplay?`,
  called off-main), `SamplingScheduler` (background `DispatchSourceTimer` per module),
  `MenuBarController` (owns one `NSStatusItem` per module, applies displays on the main thread),
  `GraphRenderer` (sparklines), `SampleHistory`, `Log`.
- `CPUModule` / `GPUModule` / `MemoryModule` / `NetworkModule` / `SensorsModule` — one library
  target per metric; each implements a real syscall reader behind a **pure, unit-tested math seam**.
- `SensorKitC` — C bridge exposing the private IOHID + AppleSMC temperature symbols to Swift
  (undeclared in public SDK headers); all CF/IOKit lifetimes are released inside the `.c`.
- `OpenStat` — the executable; `AppDelegate` registers modules and starts the controller
  (accessory / menu-bar-only app, no Dock icon).

Detailed API/technique references live in `docs/` (`metrics-apis.md`, `sensors-gpu.md`,
`menu-bar-stack.md`, `prior-art.md`). The full phased plan + locked decisions are in `PLAN.md`.

**Key constraint:** temperature/GPU reads use private IOKit/SMC/IOHID APIs → the app is **not
sandboxed** and can't ship on the Mac App Store (Developer-ID-notarized + Homebrew cask instead).
None of the five metrics need root.

## Conventions & Patterns

- **Per-module pattern:** blocking syscalls in `sample()` (off-main); factor the derivation into a
  pure `static func` / free function that is unit-tested (delta math, decode, filters). First
  sample that lacks a baseline returns `nil` (no bogus reading). Free kernel buffers on every path.
- **Logging:** every logger line ends with a unique grepable `[OS-XXXnn]` code. No emoji.
- **Anchors:** `AIDEV-NOTE` / `AIDEV-TODO` on brittle/important code; don't remove without reason.
- **Overflow/underflow:** counters use wrapping (`&-`/`&+`); guard division; clamp implausible values.
- **Language mode:** Swift v5 (set per target in `Package.swift`) to keep AppKit + background-queue
  code free of strict-concurrency friction for now.
