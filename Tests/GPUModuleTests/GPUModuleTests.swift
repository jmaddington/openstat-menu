import XCTest
@testable import GPUModule

/// Unit tests for the pure utilization extractor. The IORegistry traversal itself needs real
/// hardware, so we test the seam it feeds: `GPUModule.utilizationPercent(from:)` against synthetic
/// `PerformanceStatistics`-shaped dictionaries (key aliases, typed/missing/invalid values).
final class GPUModuleTests: XCTestCase {

    // MARK: - Primary key & numeric typing

    func testReadsDeviceUtilizationInt() {
        // The shape this box (Apple M1 Max) actually exposes: an Int under "Device Utilization %".
        let stats: [String: Any] = ["Device Utilization %": 25]
        XCTAssertEqual(GPUModule.utilizationPercent(from: stats)!, 25.0, accuracy: 1e-9)
    }

    func testReadsDoubleValue() {
        let stats: [String: Any] = ["Device Utilization %": 42.5]
        XCTAssertEqual(GPUModule.utilizationPercent(from: stats)!, 42.5, accuracy: 1e-9)
    }

    func testReadsNSNumberValue() {
        // IORegistry CFNumbers bridge to NSNumber; make sure that path coerces too.
        let stats: [String: Any] = ["Device Utilization %": NSNumber(value: 73)]
        XCTAssertEqual(GPUModule.utilizationPercent(from: stats)!, 73.0, accuracy: 1e-9)
    }

    func testZeroIsValidIdle() {
        // 0% (GPU idle) is a real reading, not "missing" — must return 0, not nil.
        let stats: [String: Any] = ["Device Utilization %": 0]
        XCTAssertEqual(GPUModule.utilizationPercent(from: stats)!, 0.0, accuracy: 1e-9)
    }

    // MARK: - Alias fallback

    func testFallsBackToGPUActivity() {
        let stats: [String: Any] = ["GPU Activity(%)": 60]
        XCTAssertEqual(GPUModule.utilizationPercent(from: stats)!, 60.0, accuracy: 1e-9)
    }

    func testFallsBackToGPUCoreUtilization() {
        let stats: [String: Any] = ["GPU Core Utilization": 88]
        XCTAssertEqual(GPUModule.utilizationPercent(from: stats)!, 88.0, accuracy: 1e-9)
    }

    func testPrimaryKeyWinsOverAliases() {
        // All three present — the ordered primary "Device Utilization %" must be chosen.
        let stats: [String: Any] = [
            "Device Utilization %": 10,
            "GPU Activity(%)": 20,
            "GPU Core Utilization": 30,
        ]
        XCTAssertEqual(GPUModule.utilizationPercent(from: stats)!, 10.0, accuracy: 1e-9)
    }

    func testSkipsInvalidPrimaryAndUsesAlias() {
        // Primary present but non-numeric (a String) — must fall through to the valid alias.
        let stats: [String: Any] = [
            "Device Utilization %": "n/a",
            "GPU Activity(%)": 55,
        ]
        XCTAssertEqual(GPUModule.utilizationPercent(from: stats)!, 55.0, accuracy: 1e-9)
    }

    // MARK: - Missing / invalid → nil

    func testMissingAllKeysReturnsNil() {
        let stats: [String: Any] = ["Tiler Utilization %": 24, "Renderer Utilization %": 24]
        XCTAssertNil(GPUModule.utilizationPercent(from: stats))
    }

    func testEmptyDictReturnsNil() {
        XCTAssertNil(GPUModule.utilizationPercent(from: [:]))
    }

    func testNonNumericOnlyKeyReturnsNil() {
        let stats: [String: Any] = ["Device Utilization %": "busy"]
        XCTAssertNil(GPUModule.utilizationPercent(from: stats))
    }

    func testNegativeOnlyValueReturnsNil() {
        // A garbage negative reading is rejected (not clamped to 0) so it can't masquerade as idle.
        let stats: [String: Any] = ["Device Utilization %": -5]
        XCTAssertNil(GPUModule.utilizationPercent(from: stats))
    }

    func testNegativePrimaryFallsBackToValidAlias() {
        let stats: [String: Any] = [
            "Device Utilization %": -5,
            "GPU Activity(%)": 40,
        ]
        XCTAssertEqual(GPUModule.utilizationPercent(from: stats)!, 40.0, accuracy: 1e-9)
    }

    // MARK: - Clamping

    func testClampsAbove100() {
        let stats: [String: Any] = ["Device Utilization %": 150]
        XCTAssertEqual(GPUModule.utilizationPercent(from: stats)!, 100.0, accuracy: 1e-9)
    }

    func testExactly100() {
        let stats: [String: Any] = ["Device Utilization %": 100]
        XCTAssertEqual(GPUModule.utilizationPercent(from: stats)!, 100.0, accuracy: 1e-9)
    }
}
