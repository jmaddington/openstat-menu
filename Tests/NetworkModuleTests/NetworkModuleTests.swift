import XCTest
@testable import NetworkModule

final class NetworkModuleTests: XCTestCase {
    private typealias Counters = InterfaceCounters

    // MARK: - Normal deltas

    func testNormalDeltaComputesBytesPerSec() {
        let prev = Counters(inBytes: 1_000, outBytes: 500)
        let cur  = Counters(inBytes: 3_000, outBytes: 1_500)
        // down: (3000 - 1000) / 2 = 1000 B/s; up: (1500 - 500) / 2 = 500 B/s
        let t = computeThroughput(previous: prev, current: cur, interval: 2)!
        XCTAssertEqual(t.downBytesPerSec, 1_000, accuracy: 1e-9)
        XCTAssertEqual(t.upBytesPerSec, 500, accuracy: 1e-9)
        XCTAssertEqual(t.totalBytesPerSec, 1_500, accuracy: 1e-9)
    }

    func testFractionalIntervalScalesRate() {
        let prev = Counters(inBytes: 0, outBytes: 0)
        let cur  = Counters(inBytes: 500, outBytes: 250)
        // interval 0.5 s doubles the per-second rate.
        let t = computeThroughput(previous: prev, current: cur, interval: 0.5)!
        XCTAssertEqual(t.downBytesPerSec, 1_000, accuracy: 1e-9)
        XCTAssertEqual(t.upBytesPerSec, 500, accuracy: 1e-9)
    }

    // MARK: - 64-bit wrap survival (the reason for `&-`)

    func testUInt64WrapProducesSmallTrueDelta() {
        // Counter sits just below UInt64.max and rolls past 0. Wrapping subtraction recovers the
        // true elapsed bytes (200 down, 40 up) instead of a giant negative-mod value.
        let prev = Counters(inBytes: .max - 100, outBytes: .max - 20)
        let cur  = Counters(inBytes: 99, outBytes: 19)
        // down delta = 99 &- (max-100) = 200; up delta = 19 &- (max-20) = 40. interval 2.
        let t = computeThroughput(previous: prev, current: cur, interval: 2)!
        XCTAssertEqual(t.downBytesPerSec, 100, accuracy: 1e-9)
        XCTAssertEqual(t.upBytesPerSec, 20, accuracy: 1e-9)
    }

    // MARK: - Counter-reset clamp

    func testCounterResetClampsToZero() {
        // Interface bounced: the counter jumped DOWN by ~5 GB without wrapping past 2^64. The
        // `&-` delta lands near 2^64 → an absurd rate → clamped to 0 (not a 9e18 B/s spike).
        let prev = Counters(inBytes: 5_000_000_000, outBytes: 4_000_000_000)
        let cur  = Counters(inBytes: 1_000, outBytes: 2_000)
        let t = computeThroughput(previous: prev, current: cur, interval: 2)!
        XCTAssertEqual(t.downBytesPerSec, 0, accuracy: 1e-9)
        XCTAssertEqual(t.upBytesPerSec, 0, accuracy: 1e-9)
    }

    func testRateJustAboveCeilingClampsButBelowPasses() {
        // With a low custom ceiling we can pin the exact boundary behavior.
        let ceiling: Double = 1_000        // 1000 B/s
        let prevOK  = Counters(inBytes: 0, outBytes: 0)
        let curOK   = Counters(inBytes: 2_000, outBytes: 0)   // 2000/2 = 1000 == ceiling → allowed
        let okay = computeThroughput(previous: prevOK, current: curOK, interval: 2, maxBytesPerSec: ceiling)!
        XCTAssertEqual(okay.downBytesPerSec, 1_000, accuracy: 1e-9)

        let curHot = Counters(inBytes: 2_002, outBytes: 0)    // 1001 > ceiling → clamped to 0
        let hot = computeThroughput(previous: prevOK, current: curHot, interval: 2, maxBytesPerSec: ceiling)!
        XCTAssertEqual(hot.downBytesPerSec, 0, accuracy: 1e-9)
    }

    // MARK: - Guards

    func testZeroIntervalReturnsNil() {
        let prev = Counters(inBytes: 0, outBytes: 0)
        let cur  = Counters(inBytes: 1_000, outBytes: 1_000)
        XCTAssertNil(computeThroughput(previous: prev, current: cur, interval: 0))
    }

    func testNegativeIntervalReturnsNil() {
        let prev = Counters(inBytes: 0, outBytes: 0)
        let cur  = Counters(inBytes: 1_000, outBytes: 1_000)
        XCTAssertNil(computeThroughput(previous: prev, current: cur, interval: -2))
    }

    func testNoTrafficIsZeroRate() {
        // Identical snapshots → zero delta → 0 B/s (valid, not nil — interval is positive).
        let same = Counters(inBytes: 42_000, outBytes: 9_000)
        let t = computeThroughput(previous: same, current: same, interval: 2)!
        XCTAssertEqual(t.totalBytesPerSec, 0, accuracy: 1e-9)
    }

    // MARK: - Humanizer

    func testHumanizeRateFormatting() {
        XCTAssertEqual(humanizeRate(0), "0 B/s")
        XCTAssertEqual(humanizeRate(500), "500 B/s")
        XCTAssertEqual(humanizeRate(340_000), "340 KB/s")   // >= 10 → no decimal
        XCTAssertEqual(humanizeRate(1_200_000), "1.2 MB/s") // < 10 → one decimal
        XCTAssertEqual(humanizeRate(12_000_000), "12 MB/s")
        XCTAssertEqual(humanizeRate(2_500_000_000), "2.5 GB/s")
    }

    func testHumanizeRateClampsNegativeToZero() {
        XCTAssertEqual(humanizeRate(-1), "0 B/s")
    }
}
