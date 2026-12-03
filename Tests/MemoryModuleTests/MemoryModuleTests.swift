import XCTest
@testable import MemoryModule

final class MemoryModuleTests: XCTestCase {
    // Shared synthetic input: resident = 220 pages, cached (purgeable+external) = 20 pages.
    private let pages = MemoryPageCounts(
        active: 100, inactive: 50, speculative: 10,
        wired: 40, compressed: 20, purgeable: 5, external: 15
    )

    func testComputeMemoryUsageSyntheticInput() {
        let pageSize: UInt64 = 16384          // Apple Silicon page size.
        let total: UInt64 = 500 * 16384       // 500 pages' worth of RAM.

        let usage = computeMemoryUsage(pages: pages, pageSize: pageSize, totalBytes: total)

        // used = resident(220) - cached(20) = 200 pages.
        XCTAssertEqual(usage.usedBytes, 200 * 16384)
        // app = used - (wired 40 + compressed 20) = 140 pages.
        XCTAssertEqual(usage.appBytes, 140 * 16384)
        // free = total(500) - used(200) = 300 pages.
        XCTAssertEqual(usage.freeBytes, 300 * 16384)
        XCTAssertEqual(usage.wiredBytes, 40 * 16384)
        XCTAssertEqual(usage.compressedBytes, 20 * 16384)
        XCTAssertEqual(usage.totalBytes, total)
        XCTAssertEqual(usage.usedFraction, 0.4, accuracy: 1e-9)
    }

    // AIDEV-NOTE: guards the classic 4x page-size bug — Apple Silicon is 16384, not 4096.
    func testPageSize16384ScalesFourTimesVersus4096() {
        let total: UInt64 = 500 * 16384

        let used16k = computeMemoryUsage(pages: pages, pageSize: 16384, totalBytes: total).usedBytes
        let used4k = computeMemoryUsage(pages: pages, pageSize: 4096, totalBytes: total).usedBytes

        XCTAssertEqual(used16k, 200 * 16384)
        XCTAssertEqual(used4k, 200 * 4096)
        XCTAssertEqual(used16k, used4k * 4, "16 KB page must scale 4x vs a hardcoded 4096")
    }

    func testUnderflowClampsToZero() {
        // purgeable + external dwarf the resident sum → used/app must clamp to 0, no trap.
        let starved = MemoryPageCounts(
            active: 1, inactive: 1, speculative: 0,
            wired: 1, compressed: 1, purgeable: 1000, external: 1000
        )
        let total: UInt64 = 500 * 16384
        let usage = computeMemoryUsage(pages: starved, pageSize: 16384, totalBytes: total)

        XCTAssertEqual(usage.usedBytes, 0)
        XCTAssertEqual(usage.appBytes, 0)
        XCTAssertEqual(usage.freeBytes, total)
        XCTAssertEqual(usage.usedFraction, 0)
    }

    func testUsedClampedToTotal() {
        // resident far exceeds total → used clamps to total, free never underflows.
        let total: UInt64 = 10 * 16384
        let usage = computeMemoryUsage(pages: pages, pageSize: 16384, totalBytes: total)

        XCTAssertEqual(usage.usedBytes, total)
        XCTAssertEqual(usage.freeBytes, 0)
        XCTAssertEqual(usage.usedFraction, 1.0, accuracy: 1e-9)
    }

    func testZeroTotalYieldsZeroFraction() {
        // hw.memsize read failure (total = 0) must not divide-by-zero or clamp used to 0.
        let usage = computeMemoryUsage(pages: pages, pageSize: 16384, totalBytes: 0)

        XCTAssertEqual(usage.usedBytes, 200 * 16384)
        XCTAssertEqual(usage.freeBytes, 0)
        XCTAssertEqual(usage.usedFraction, 0)
    }

    func testPressureLevelMapping() {
        XCTAssertEqual(MemoryPressure(rawLevel: 1), .normal)
        XCTAssertEqual(MemoryPressure(rawLevel: 2), .warning)
        XCTAssertEqual(MemoryPressure(rawLevel: 4), .critical)
        XCTAssertEqual(MemoryPressure(rawLevel: 0), .normal)   // unknown level → normal
        XCTAssertEqual(MemoryPressure(rawLevel: 99), .normal)
    }
}

final class MemoryFormatTests: XCTestCase {
    func testFormatBytesIsShortBinaryUnits() {
        XCTAssertEqual(MemoryModule.formatBytes(64 * 1_073_741_824), "64 GB")
        XCTAssertEqual(MemoryModule.formatBytes(17_716_740_096), "16.5 GB")
        XCTAssertEqual(MemoryModule.formatBytes(512 * 1_048_576), "512 MB")
        XCTAssertEqual(MemoryModule.formatBytes(0), "0 MB")
    }
}
