import Foundation
import OpenStatKit
import CPUModule
import GPUModule
import MemoryModule
import NetworkModule
import SensorsModule

// AIDEV-NOTE: OS-PROBE; end-to-end smoke test. Exercises each real reader on THIS machine without
// any GUI/NSStatusItem, so it doesn't touch the menu bar. Delta-based readers (CPU, Network) need
// two ticks, so we sample once to seed the baseline, wait, then sample again and print the title.
let modules: [MenuBarModule] = [
    CPUModule(), GPUModule(), SensorsModule(), MemoryModule(), NetworkModule(),
]

// Seed baselines for delta-based readers.
for module in modules { _ = module.sample() }
Thread.sleep(forTimeInterval: 1.5)

// `--snapshot DIR` also renders each module's detail popover (light + dark) to PNGs in DIR.
let args = CommandLine.arguments
let snapshotDir: URL? = args.firstIndex(of: "--snapshot").flatMap { i in
    i + 1 < args.count ? URL(fileURLWithPath: args[i + 1], isDirectory: true) : nil
}
if let snapshotDir {
    try? FileManager.default.createDirectory(at: snapshotDir, withIntermediateDirectories: true)
}

print("OpenStat probe — live readings on this machine:")
var anyNil = false
for module in modules {
    let display = module.sample()
    let title = display?.title ?? "(nil)"
    if title == "(nil)" { anyNil = true }
    print("  \(module.displayName.padding(toLength: 6, withPad: " ", startingAt: 0))  \(title)")
    if let snapshotDir, let display {
        let state = ModuleState(id: module.id, displayName: module.displayName)
        state.update(with: display)
        for dark in [false, true] {
            let url = snapshotDir.appendingPathComponent("\(module.id)-\(dark ? "dark" : "light").png")
            // Top-level code runs on the main thread; assert that for the main-actor renderer.
            if let data = MainActor.assumeIsolated({ DetailSnapshot.png(for: state, dark: dark) }) {
                try? data.write(to: url)
            } else {
                print("  snapshot failed: \(url.lastPathComponent)")
            }
        }
    }
}

// Non-zero exit if any reader produced nothing, so CI/`make probe` can gate on it.
exit(anyNil ? 1 : 0)
