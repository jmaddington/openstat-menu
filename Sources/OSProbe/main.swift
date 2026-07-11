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

print("OpenStat probe — live readings on this machine:")
var anyNil = false
for module in modules {
    let title = module.sample()?.title ?? "(nil)"
    if title == "(nil)" { anyNil = true }
    print("  \(module.displayName.padding(toLength: 6, withPad: " ", startingAt: 0))  \(title)")
}

// Non-zero exit if any reader produced nothing, so CI/`make probe` can gate on it.
exit(anyNil ? 1 : 0)
