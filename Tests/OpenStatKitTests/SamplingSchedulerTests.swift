import XCTest
@testable import OpenStatKit

final class SamplingSchedulerTests: XCTestCase {
    func testSchedulerFiresRepeatedly() {
        let scheduler = SamplingScheduler()
        let exp = expectation(description: "fires at least twice")
        exp.expectedFulfillmentCount = 2
        exp.assertForOverFulfill = false
        scheduler.schedule(id: "t", interval: 0.05) { exp.fulfill() }
        wait(for: [exp], timeout: 3)
        scheduler.cancelAll()
    }

    func testCancelStopsFiring() {
        let scheduler = SamplingScheduler()
        let lock = NSLock()
        var count = 0
        scheduler.schedule(id: "t", interval: 0.05) { lock.lock(); count += 1; lock.unlock() }
        Thread.sleep(forTimeInterval: 0.25)
        scheduler.cancel(id: "t")
        lock.lock(); let atCancel = count; lock.unlock()
        Thread.sleep(forTimeInterval: 0.25)
        lock.lock(); let afterWait = count; lock.unlock()
        XCTAssertEqual(atCancel, afterWait, "no further fires after cancel")
    }
}
