import Foundation
import OpenStatKit
import CPUModule
import GPUModule
import MemoryModule
import NetworkModule
import SensorsModule
import DiskModule
import SoundModule

// AIDEV-NOTE: OS-PROBE; end-to-end smoke test. Exercises each real reader on THIS machine without
// any GUI/NSStatusItem, so it doesn't touch the menu bar. Delta-based readers (CPU, Network) need
// two ticks, so we sample once to seed the baseline, wait, then sample again and print the title.
let modules: [MenuBarModule] = [
    CPUModule(), GPUModule(), SensorsModule(), MemoryModule(), NetworkModule(), DiskModule(), SoundModule(),
]

// `--snapshot DIR` also renders the menu-bar strip and each module's dropdown (light + dark) to
// PNGs in DIR, with detail-only content (top processes) switched on as if the dropdown were open.
let args = CommandLine.arguments
let snapshotDir: URL? = args.firstIndex(of: "--snapshot").flatMap { i in
    i + 1 < args.count ? URL(fileURLWithPath: args[i + 1], isDirectory: true) : nil
}
if let snapshotDir {
    try? FileManager.default.createDirectory(at: snapshotDir, withIntermediateDirectories: true)
    for module in modules { module.detailVisibilityChanged(true) }
}

// `--demo` (with --snapshot) renders made-up readings instead, for publishable screenshots.
let demo = args.contains("--demo")

// Seed baselines for delta-based readers. Snapshots take extra ticks so history graphs have shape.
for _ in 0..<(demo ? 0 : (snapshotDir == nil ? 1 : 24)) {
    for module in modules { _ = module.sample() }
    Thread.sleep(forTimeInterval: snapshotDir == nil ? 1.5 : 0.6)
}

print("OpenStat probe — live readings on this machine:")
var anyNil = false
var states: [ModuleState] = []
if demo { states = Demo.states() }
for module in (demo ? [] : modules) {
    let display = module.sample()
    let title = display?.title ?? "(nil)"
    if title == "(nil)" { anyNil = true }
    let readings = module.readouts.map { "\($0.id)=\(display?.readings[$0.id] ?? "-")" }.joined(separator: "  ")
    print("  \(module.displayName.padding(toLength: 12, withPad: " ", startingAt: 0))  \(title)  [\(readings)]")
    guard let display else { continue }
    let state = ModuleState(id: module.id, displayName: module.displayName, symbolName: module.symbolName)
    state.update(with: display)
    states.append(state)
}

if let snapshotDir {
    func write(_ data: Data?, _ name: String) {
        if let data {
            try? data.write(to: snapshotDir.appendingPathComponent(name))
        } else {
            print("  snapshot failed: \(name)")
        }
    }
    // Top-level code runs on the main thread; assert that for the main-actor renderer.
    MainActor.assumeIsolated {
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            write(DetailSnapshot.menuBarPNG(for: states, modules: modules, dark: dark), "menubar-\(suffix).png")
            write(DetailSnapshot.menuBarPNG(for: states, modules: modules, style: .iconAndValue, dark: dark),
                  "menubar-values-\(suffix).png")
            write(DetailSnapshot.combinedBarPNG(for: states, modules: modules, labels: .icons, dark: dark),
                  "combined-\(suffix).png")
            write(DetailSnapshot.combinedBarPNG(for: states, modules: modules, labels: .names, dark: dark),
                  "combined-names-\(suffix).png")
            write(DetailSnapshot.combinedPNG(for: states, selectedID: "cpu", dark: dark),
                  "combined-dropdown-\(suffix).png")
            for mode in [BarMode.separate, .combined] {
                write(DetailSnapshot.settingsPNG(modules: modules, mode: mode, dark: dark),
                      "settings-\(mode.rawValue)-\(suffix).png")
            }
            for state in states {
                write(DetailSnapshot.png(for: state, dark: dark), "\(state.id)-\(suffix).png")
            }
        }
    }
}

// Non-zero exit if any reader produced nothing, so CI/`make probe` can gate on it.
exit(anyNil ? 1 : 0)
