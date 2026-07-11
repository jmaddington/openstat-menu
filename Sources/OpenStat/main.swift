import AppKit
import OpenStatKit

// AIDEV-NOTE: .accessory activation policy = menu-bar-only app (no Dock icon) — the LSUIElement
// equivalent when building via SPM without an Info.plist. See PLAN.md §0 / docs/menu-bar-stack.md.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let delegate = AppDelegate()
app.delegate = delegate
app.run()
