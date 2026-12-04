import XCTest
@testable import HelperShared

final class HelperSharedTests: XCTestCase {
    func testWireRoundTrip() {
        let processes = [
            ProcessCounters(pid: 0, cpuTimeNs: 1, footprintBytes: 2),
            ProcessCounters(pid: 419, cpuTimeNs: 9_876_543_210_123, footprintBytes: 1 << 40),
            ProcessCounters(pid: Int32.max, cpuTimeNs: .max, footprintBytes: .max),
        ]
        let data = ProcessWire.encode(processes)
        XCTAssertEqual(data.count, 60)
        XCTAssertEqual(ProcessWire.decode(data), processes)
    }

    func testEmptyIsValid() {
        XCTAssertEqual(ProcessWire.decode(Data()), [])
    }

    func testRefusesPartialRecord() {
        XCTAssertNil(ProcessWire.decode(Data(count: 19)))
        XCTAssertNil(ProcessWire.decode(Data(count: 41)))
    }

    func testRefusesNegativePid() {
        var data = ProcessWire.encode([ProcessCounters(pid: 5, cpuTimeNs: 0, footprintBytes: 0)])
        data[3] = 0x80
        XCTAssertNil(ProcessWire.decode(data))
    }

    func testRefusesOversizedPayload() {
        XCTAssertNil(ProcessWire.decode(Data(count: (ProcessWire.maxRecords + 1) * ProcessWire.recordSize)))
    }

    func testScanSeesThisProcess() {
        let me = ProcessScan.all().first { $0.pid == getpid() }
        XCTAssertNotNil(me)
        XCTAssertGreaterThan(me?.footprintBytes ?? 0, 0)
    }

    func testRequirementPinsIdentifierAndTeam() {
        XCTAssertEqual(HelperShared.requirement(identifier: "com.openstat.app"),
                       "identifier \"com.openstat.app\" and anchor apple generic and certificate leaf[subject.OU] = \"9922U2YSY3\"")
    }
}
