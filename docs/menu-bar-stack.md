# macOS Menu-Bar App: Architecture & Distribution Reference

Modern-stack guide for an open-source iStat Menus / Stats alternative. References:
[exelban/stats](https://github.com/exelban/stats) (MIT), [Bjango iStat Menus](https://bjango.com/mac/istatmenus/) (commercial).

---

## 1. Menu-Bar UI Framework

### MenuBarExtra (SwiftUI, macOS 13+) vs NSStatusItem (AppKit)
| | `MenuBarExtra` (SwiftUI) | `NSStatusItem` (AppKit) |
|---|---|---|
| Min OS | macOS 13 | 10.0+ |
| Bar content | **Text / Image / systemImage only** — no custom UI | Anything: custom `NSImage`, `CALayer`, embedded `NSHostingView` |
| Dropdown | `.menu` or `.window` (SwiftUI popover-window) | Your own `NSMenu`/`NSPopover`/window |
| Multiple bar items | One per scene; awkward for many | Native: N independent `NSStatusItem`s |
| Control | Limited (needs [MenuBarExtraAccess](https://github.com/orchetect/MenuBarExtraAccess)) | Full |

**Decisive constraint:** `MenuBarExtra` is limited to image/text in the bar — no API to embed a
custom-drawing view. That **kills it for live in-bar graphs** ([Apple docs](https://developer.apple.com/documentation/SwiftUI/MenuBarExtra)).

**Proven pattern = NSStatusItem.** Stats and iStat both create **multiple `NSStatusItem`s** (one
per readout), each custom-drawn and timer-updated. Two rendering approaches:
1. **Draw an `NSImage` and assign to the status button** (Stats). Each tick render into
   `NSImage(size:flipped:drawingHandler:)` or a `CGContext`, set `statusItem.button?.image = img`.
   Use `variableLength`; `isTemplate = true` for auto light/dark tinting (false for custom colors).
2. **Embed SwiftUI via `NSHostingView` in the status button** ([Multi: Pushing the limits of
   NSStatusItem](https://multi.app/blog/pushing-the-limits-nsstatusitem)). Report SwiftUI size back
   to AppKit via `GeometryReader` + `PreferenceKey` + Combine; set frame on both the hosting view
   and the button (Auto Layout unreliable here). `ImageRenderer` (macOS 13+) can rasterize a
   SwiftUI graph to `NSImage` if you prefer approach #1 authored in SwiftUI.

Community consensus ([Cindori](https://cindori.com/developer/hands-on-menu-bar),
[Pol Piella](https://www.polpiella.dev/a-menu-bar-only-macos-app-using-appkit/)): use
`NSStatusItem` for anything beyond a static glyph.

### Deployment target
**macOS 13 Ventura minimum** — floor for `SMAppService` + modern SwiftUI; wide install base. The
in-bar graphs use `NSStatusItem` regardless of OS, so target is driven by `SMAppService` + SwiftUI
settings, not the bar. (Stats supports back to macOS 12.)

---

## 2. App Architecture

### Background sampling (OFF main thread)
- Never read sensors on the main thread — SMC/IOKit reads are blocking and "not cheap"; Sensors +
  Bluetooth are Stats' heaviest modules (~50% of app CPU/energy).
- Use a **`DispatchSourceTimer` on a dedicated background queue** (or `NSBackgroundActivityScheduler`
  for coarse coalesced work); sample there, hop to main only to update the status item.
- **Per-module intervals**, user-configurable (1–5 s typical). Cheap modules tick faster than
  expensive sensor sweeps.
- Coalesce: only redraw when a value changed; pause timers when display sleeps / item hidden.

### Popover vs menu vs window
- **Per-metric detail:** **`NSPopover`** anchored to the clicked status item (Stats' choice) hosting
  SwiftUI via `NSHostingController` — expanded graph, history, top processes.
- **Settings:** a **separate standard window** (SwiftUI `Settings` scene / `NSWindow`), not a popover
  — too large; users expect a persistent, tabbed window.

### Preferences & module design
- **Storage:** `UserDefaults` / `@AppStorage`. No database.
- **Modules (mirror Stats):** `Modules/` + shared `Kit`, with `SMC/` and `Widgets/`. Each module
  (CPU, GPU, Memory, Disk, Network, Sensors, Battery, Fans, Bluetooth, Clock) is independent and
  toggleable. Per-module contract: **Reader** (background sampler → typed readings) + **Widget(s)**
  (bar drawing: line/bar/text/grid) + **Settings** view + registration with a central manager that
  owns status items and timers. Lets users disable expensive modules (a real energy lever) and makes
  each module unit-testable.

---

## 3. Distribution & Packaging

### Sandboxing → effectively no Mac App Store
SMC / low-level IOKit / Mach sensor access are private APIs **incompatible with the App Sandbox** —
an app reading `AppleSMC`/`IOReport`/Mach stats **cannot be sandboxed** and therefore **cannot ship
on the Mac App Store**. This is why Stats, iStat Menus, and every serious monitor distribute
**outside** the store. → **Developer ID–signed, notarized, direct download.**

### Code signing & notarization
- Sign with **Developer ID Application** cert; **notarize** + **staple** via `notarytool`.
- Build via Xcode **Product → Archive → Distribute App → Developer ID**.
- **Do NOT `codesign --deep`** — corrupts Sparkle's XPC signatures. Sign inner components
  (Installer.xpc, Downloader.xpc, then framework) in the correct order. ([signing pitfalls](https://steipete.me/posts/2025/code-signing-and-notarization-sparkle-and-tears))

### Auto-updates: Sparkle
- [Sparkle](https://sparkle-project.org/documentation/) is the de-facto standard. Serve appcast over
  **HTTPS**, sign with **EdDSA**; `generate_appcast` for appcast + delta updates. For a menu-bar
  (LSUIElement) app enable **"gentle reminders"** so updates don't steal focus.

### Launch at login: SMAppService (macOS 13+)
- [`SMAppService`](https://developer.apple.com/documentation/servicemanagement/smappservice)
  (`.mainApp.register()`/`.unregister()`) — replaces deprecated `SMLoginItemSetEnabled`. Make it an
  **explicit, default-OFF** setting. Pre-13 fallback: [LaunchAtLogin-Legacy](https://github.com/sindresorhus/LaunchAtLogin-Legacy).

### Homebrew cask
- Ship a cask (`brew install --cask <name>`). Because the app self-updates via Sparkle, set
  **`auto_updates true`** so Homebrew and Sparkle don't fight; add a `livecheck`. PR to
  [Homebrew/homebrew-cask](https://github.com/Homebrew/homebrew-cask).

---

## 4. Language & Project Choice
**Swift, Xcode app project, with local Swift Packages for the modular guts.**
- **Not pure SPM:** needs `Info.plist` (LSUIElement), entitlements, signing, embedded Sparkle XPC,
  archiving — far smoother as an Xcode project. Stats is an `.xcodeproj` (+ Makefile for releases).
- **Local Swift Packages for modularity/testability:** shared `Kit` + each sensor module + a C/Obj-C
  `SMCBridge` (bridging header). Stats is ~92% Swift with small C/C++/Obj-C for exactly this.

### Suggested structure
```
MenuMetrics/
├─ MenuMetrics.xcodeproj      # Info.plist (LSUIElement=YES), entitlements, signing, Sparkle
├─ App/  (AppDelegate, Settings/, Resources/)
├─ Packages/
│  ├─ Kit/        # models, SamplingScheduler (DispatchSourceTimer), StatusItemManager, drawing, PreferencesStore
│  ├─ SMCBridge/  # C/Obj-C IOKit + AppleSMC → Swift
│  └─ Modules/    # CPUModule, GPUModule, MemoryModule, NetworkModule, SensorsModule (Reader+Widgets+Settings each)
├─ Sparkle/       # appcast gen, EdDSA keys (private key gitignored)
├─ Casks/  scripts/  Tests/
```

---

## Recommended stack (summary)
| Decision | Recommendation |
|---|---|
| Bar rendering | AppKit **`NSStatusItem`** (one per readout, `variableLength`), custom `NSImage` or `NSHostingView`. **Not** `MenuBarExtra`. |
| Detail dropdown | **`NSPopover`** hosting SwiftUI |
| Settings | Separate **SwiftUI `Settings` window** (`@AppStorage`) |
| Sampling | **`DispatchSourceTimer` on background queue**, per-module intervals, off-main reads |
| Modules | Independent toggleable (Reader + Widgets + Settings) over shared `Kit` |
| Min macOS | **13 Ventura** |
| Sandbox/store | **Non-sandboxed, no Mac App Store** |
| Distribution | Developer ID **signed + notarized + stapled** DMG |
| Auto-update | **Sparkle** (HTTPS + EdDSA appcast, gentle reminders; no `--deep`) |
| Launch at login | **`SMAppService`**, default-OFF |
| Homebrew | cask with **`auto_updates true`** + `livecheck` |
| Project | **Swift + Xcode** app + **local Swift Packages** (`Kit`, modules, `SMCBridge`) |

### Key references
- [exelban/stats](https://github.com/exelban/stats) · [iStat Menus](https://bjango.com/mac/istatmenus/)
- [Pushing the limits of NSStatusItem](https://multi.app/blog/pushing-the-limits-nsstatusitem) · [MenuBarExtra docs](https://developer.apple.com/documentation/SwiftUI/MenuBarExtra) · [MenuBarExtraAccess](https://github.com/orchetect/MenuBarExtraAccess)
- [Cindori menu-bar walkthrough](https://cindori.com/developer/hands-on-menu-bar) · [Pol Piella AppKit guide](https://www.polpiella.dev/a-menu-bar-only-macos-app-using-appkit/)
- [Sparkle](https://sparkle-project.org/documentation/) · [signing/notarization pitfalls](https://steipete.me/posts/2025/code-signing-and-notarization-sparkle-and-tears) · [Setting up Sparkle](https://mjtsai.com/blog/2023/05/22/setting-up-sparkle/)
- [SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice) · [launch-at-login guide](https://nilcoalescing.com/blog/LaunchAtLoginSetting/) · [Cask Cookbook](https://docs.brew.sh/Cask-Cookbook)
