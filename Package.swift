// swift-tools-version: 6.0
import PackageDescription

// AIDEV-NOTE: SPM build (no full Xcode on dev box — see PLAN.md §0). Executable target builds an
// AppKit menu-bar app via NSApp.setActivationPolicy(.accessory). Language mode v5 keeps early
// AppKit + background-queue code free of strict-concurrency friction; tighten to v6 later.
let package = Package(
    name: "OpenStat",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "OpenStat", targets: ["OpenStat"]),
    ],
    dependencies: [
        // AIDEV-NOTE: keep in step with SPARKLE_VERSION in scripts/ci/sparkle-tools.sh (sign_update/appcast).
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .executableTarget(
            name: "OpenStat",
            dependencies: ["OpenStatKit", "CPUModule", "MemoryModule", "NetworkModule", "GPUModule", "SensorsModule", "DiskModule", "SoundModule",
                           .product(name: "Sparkle", package: "Sparkle")],
            swiftSettings: [.swiftLanguageMode(.v5)],
            // Sparkle.framework is embedded in Contents/Frameworks by scripts/bundle.sh.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        // AIDEV-NOTE: OS-PROBE-PKG; headless end-to-end smoke test — drives every real reader on the
        // host hardware (no GUI / NSStatusItem) and prints titles. `swift run OSProbe`.
        .executableTarget(
            name: "OSProbe",
            dependencies: ["OpenStatKit", "CPUModule", "MemoryModule", "NetworkModule", "GPUModule", "SensorsModule", "DiskModule", "SoundModule"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "SoundModule",
            dependencies: ["OpenStatKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SoundModuleTests",
            dependencies: ["SoundModule", "OpenStatKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // AIDEV-NOTE: OS-HELPER; the optional root helper and what it shares with the app. Foundation
        // only: the helper must not link AppKit/SwiftUI.
        .target(
            name: "HelperShared",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "OpenStatHelper",
            dependencies: ["HelperShared"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "HelperSharedTests",
            dependencies: ["HelperShared"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "OpenStatKit",
            dependencies: ["HelperShared"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "CPUModule",
            dependencies: ["OpenStatKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "MemoryModule",
            dependencies: ["OpenStatKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "NetworkModule",
            dependencies: ["OpenStatKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "DiskModule",
            dependencies: ["OpenStatKit", "SensorKitC"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "GPUModule",
            dependencies: ["OpenStatKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // AIDEV-NOTE: OS-SEN-PKG; C bridge for the private IOHID + AppleSMC temperature symbols
        // (undeclared in public SDK headers). Links IOKit; CoreFoundation is auto-linked. SPM
        // synthesizes the module map from include/. See Sources/SensorKitC/include/SensorKitC.h.
        .target(
            name: "SensorKitC",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .target(
            name: "SensorsModule",
            dependencies: ["OpenStatKit", "SensorKitC"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "OpenStatKitTests",
            dependencies: ["OpenStatKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "CPUModuleTests",
            dependencies: ["CPUModule"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "MemoryModuleTests",
            dependencies: ["MemoryModule"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "DiskModuleTests",
            dependencies: ["DiskModule", "OpenStatKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "GPUModuleTests",
            dependencies: ["GPUModule"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "NetworkModuleTests",
            dependencies: ["NetworkModule"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SensorsModuleTests",
            dependencies: ["SensorsModule"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
