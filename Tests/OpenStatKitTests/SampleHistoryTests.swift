import XCTest
@testable import OpenStatKit

final class SampleHistoryTests: XCTestCase {
    func testRespectsCapacity() {
        var h = SampleHistory(capacity: 3)
        [1.0, 2, 3, 4, 5].forEach { h.push($0) }
        XCTAssertEqual(h.values, [3, 4, 5])
    }

    func testNormalizedScalesAndClamps() {
        var h = SampleHistory(capacity: 5)
        [0.0, 50, 100, 150].forEach { h.push($0) }
        XCTAssertEqual(h.normalized(max: 100), [0, 0.5, 1.0, 1.0])
    }

    func testNormalizedHandlesZeroMax() {
        var h = SampleHistory(capacity: 2)
        h.push(5)
        XCTAssertEqual(h.normalized(max: 0), [0])
    }

    func testCapacityFloorIsOne() {
        var h = SampleHistory(capacity: 0)
        h.push(1); h.push(2)
        XCTAssertEqual(h.values, [2])
    }
}
