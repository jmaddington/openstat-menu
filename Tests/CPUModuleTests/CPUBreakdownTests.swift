import XCTest
@testable import CPUModule

final class CPUBreakdownTests: XCTestCase {
    private typealias Ticks = CPUModule.CoreTicks

    func testSplitSumsToHundredAndCountsNiceAsUser() {
        let prev = [Ticks(user: 0, system: 0, idle: 0, nice: 0)]
        let cur  = [Ticks(user: 200, system: 100, idle: 650, nice: 50)]
        let b = CPUModule.breakdown(previous: prev, current: cur)!
        XCTAssertEqual(b.user, 25, accuracy: 1e-9)    // (200 + 50) / 1000
        XCTAssertEqual(b.system, 10, accuracy: 1e-9)
        XCTAssertEqual(b.idle, 65, accuracy: 1e-9)
        XCTAssertEqual(b.user + b.system + b.idle, 100, accuracy: 1e-9)
    }

    func testBusyPortionMatchesAggregatePercent() {
        let prev = [Ticks(user: 10, system: 5, idle: 100, nice: 1), Ticks(user: 0, system: 0, idle: 0, nice: 0)]
        let cur  = [Ticks(user: 90, system: 25, idle: 400, nice: 3), Ticks(user: 500, system: 100, idle: 400, nice: 0)]
        let b = CPUModule.breakdown(previous: prev, current: cur)!
        let agg = CPUModule.aggregatePercent(previous: prev, current: cur)!
        XCTAssertEqual(b.user + b.system, agg, accuracy: 1e-9)
    }

    func testWrappingCounters() {
        let prev = [Ticks(user: UInt32.max - 9, system: 0, idle: 0, nice: 0)]
        let cur  = [Ticks(user: 10, system: 0, idle: 80, nice: 0)]   // user delta wraps to 20
        let b = CPUModule.breakdown(previous: prev, current: cur)!
        XCTAssertEqual(b.user, 20, accuracy: 1e-9)
    }

    func testNilOnMismatchEmptyOrNoElapsedTicks() {
        let t = Ticks(user: 1, system: 1, idle: 1, nice: 1)
        XCTAssertNil(CPUModule.breakdown(previous: [], current: []))
        XCTAssertNil(CPUModule.breakdown(previous: [t], current: [t, t]))
        XCTAssertNil(CPUModule.breakdown(previous: [t], current: [t]))
    }
}
