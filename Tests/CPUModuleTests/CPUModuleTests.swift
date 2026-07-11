import XCTest
@testable import CPUModule

final class CPUModuleTests: XCTestCase {
    private typealias Ticks = CPUModule.CoreTicks

    // MARK: - Basic math

    func testSingleCoreQuarterBusy() {
        let prev = [Ticks(user: 0, system: 0, idle: 0, nice: 0)]
        let cur  = [Ticks(user: 250, system: 0, idle: 750, nice: 0)]
        // inUse = 250, total = 1000 -> 25%
        XCTAssertEqual(CPUModule.aggregatePercent(previous: prev, current: cur)!, 25.0, accuracy: 1e-9)
    }

    func testCountsUserSystemNiceAsBusy() {
        let prev = [Ticks(user: 100, system: 50, idle: 850, nice: 0)]
        let cur  = [Ticks(user: 150, system: 70, idle: 1780, nice: 0)]
        // deltas: user 50, system 20, nice 0, idle 930 -> inUse 70, total 1000 -> 7%
        XCTAssertEqual(CPUModule.aggregatePercent(previous: prev, current: cur)!, 7.0, accuracy: 1e-9)
    }

    // MARK: - Aggregation is total-weighted, not a per-core mean

    func testAggregateIsTotalWeightedAcrossCores() {
        let prev = [
            Ticks(user: 0, system: 0, idle: 0, nice: 0),
            Ticks(user: 0, system: 0, idle: 0, nice: 0),
        ]
        let cur = [
            Ticks(user: 500, system: 0, idle: 500, nice: 0),  // 50% busy
            Ticks(user: 0, system: 0, idle: 1000, nice: 0),   // 0% busy
        ]
        // Per-core mean would be 25%. Total-weighted: Σ inUse 500 / Σ total 2000 = 25% here too,
        // but with unequal totals it diverges — verify the total-weighted definition explicitly below.
        XCTAssertEqual(CPUModule.aggregatePercent(previous: prev, current: cur)!, 25.0, accuracy: 1e-9)
    }

    func testTotalWeightedDivergesFromPerCoreMean() {
        let prev = [
            Ticks(user: 0, system: 0, idle: 0, nice: 0),
            Ticks(user: 0, system: 0, idle: 0, nice: 0),
        ]
        let cur = [
            Ticks(user: 100, system: 0, idle: 0, nice: 0),    // core0: 100% busy, total 100
            Ticks(user: 0, system: 0, idle: 900, nice: 0),    // core1: 0% busy, total 900
        ]
        // Per-core mean = (100 + 0)/2 = 50%. Total-weighted = 100 / 1000 = 10%.
        XCTAssertEqual(CPUModule.aggregatePercent(previous: prev, current: cur)!, 10.0, accuracy: 1e-9)
    }

    // MARK: - UInt32 wrap survival (the reason for `&-`)

    func testUInt32OverflowWrapsCorrectly() {
        // Each counter is near .max in the previous sample and has wrapped past 0 in the current one.
        // user:  .max - 5 -> 4   => elapsed 10
        // system: 100     -> 110 => elapsed 10
        // idle:  .max - 3 -> 6   => elapsed 10
        let prev = [Ticks(user: .max - 5, system: 100, idle: .max - 3, nice: 0)]
        let cur  = [Ticks(user: 4,        system: 110, idle: 6,        nice: 0)]
        // inUse = 10 + 10 + 0 = 20; total = 20 + 10 = 30 -> 66.666...%
        XCTAssertEqual(CPUModule.aggregatePercent(previous: prev, current: cur)!,
                       200.0 / 3.0, accuracy: 1e-9)
    }

    func testEveryFieldWrappedToZeroDeltaIsFullyBusy() {
        // All-but-idle wrap by exactly 1 tick; idle unchanged -> 100% busy.
        let prev = [Ticks(user: .max, system: .max, idle: 500, nice: .max)]
        let cur  = [Ticks(user: 0, system: 0, idle: 500, nice: 0)]
        // deltas: user 1, system 1, nice 1, idle 0 -> inUse 3, total 3 -> 100%
        XCTAssertEqual(CPUModule.aggregatePercent(previous: prev, current: cur)!, 100.0, accuracy: 1e-9)
    }

    // MARK: - Guards

    func testMismatchedCountReturnsNil() {
        let prev = [Ticks(user: 0, system: 0, idle: 0, nice: 0)]
        let cur  = [Ticks(user: 1, system: 0, idle: 0, nice: 0),
                    Ticks(user: 1, system: 0, idle: 0, nice: 0)]
        XCTAssertNil(CPUModule.aggregatePercent(previous: prev, current: cur))
    }

    func testEmptyReturnsNil() {
        XCTAssertNil(CPUModule.aggregatePercent(previous: [], current: []))
    }

    func testNoElapsedTicksReturnsNil() {
        // Identical snapshots -> every delta is 0 -> total 0 -> nil (avoids 0/0).
        let same = [Ticks(user: 42, system: 7, idle: 1000, nice: 3)]
        XCTAssertNil(CPUModule.aggregatePercent(previous: same, current: same))
    }
}
