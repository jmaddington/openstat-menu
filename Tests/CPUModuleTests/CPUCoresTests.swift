import XCTest
@testable import CPUModule

final class CPUCoresTests: XCTestCase {
    private func ticks(_ user: UInt32, _ system: UInt32, _ idle: UInt32) -> CPUModule.CoreTicks {
        CPUModule.CoreTicks(user: user, system: system, idle: idle, nice: 0)
    }

    func testPerCorePercentIsIndependentPerCore() {
        let previous = [ticks(0, 0, 0), ticks(100, 100, 100)]
        let current = [ticks(50, 25, 25), ticks(100, 100, 300)]
        XCTAssertEqual(CPUModule.perCorePercent(previous: previous, current: current), [75, 0])
    }

    func testPerCorePercentSurvivesCounterWrap() {
        let previous = [ticks(UInt32.max - 9, 0, 0)]
        let current = [ticks(10, 0, 20)]   // user advanced 20 across the wrap
        XCTAssertEqual(CPUModule.perCorePercent(previous: previous, current: current), [50])
    }

    func testPerCorePercentNoElapsedTicksReadsZeroAndMismatchIsNil() {
        XCTAssertEqual(CPUModule.perCorePercent(previous: [ticks(5, 5, 5)], current: [ticks(5, 5, 5)]), [0])
        XCTAssertNil(CPUModule.perCorePercent(previous: [], current: [ticks(1, 1, 1)]))
        XCTAssertNil(CPUModule.perCorePercent(previous: [], current: []))
    }

    func testFormatUptime() {
        XCTAssertEqual(CPUModule.formatUptime(0), "0m")
        XCTAssertEqual(CPUModule.formatUptime(59 * 60 + 59), "59m")
        XCTAssertEqual(CPUModule.formatUptime(3 * 3600 + 5 * 60), "3h 5m")
        XCTAssertEqual(CPUModule.formatUptime(8 * 86400 + 12 * 3600 + 40 * 60), "8d 12h")
        XCTAssertEqual(CPUModule.formatUptime(-5), "0m")
    }
}
