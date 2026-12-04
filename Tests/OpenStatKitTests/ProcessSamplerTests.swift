import XCTest
@testable import OpenStatKit

final class ProcessSamplerTests: XCTestCase {
    private func u(cpuMs: UInt64, mb: UInt64 = 0) -> ProcessUsage {
        ProcessUsage(cpuTimeNs: cpuMs * 1_000_000, footprintBytes: mb * 1_048_576)
    }

    func testTopCPUIsPercentOfOneCoreSortedDescending() {
        let previous: [pid_t: ProcessUsage] = [1: u(cpuMs: 0), 2: u(cpuMs: 1000), 3: u(cpuMs: 500)]
        let current: [pid_t: ProcessUsage] = [1: u(cpuMs: 4000), 2: u(cpuMs: 2000), 3: u(cpuMs: 500)]
        let top = ProcessSampler.topCPU(previous: previous, current: current, elapsed: 2, limit: 5)
        XCTAssertEqual(top.map(\.pid), [1, 2])              // pid 3 was idle → dropped
        XCTAssertEqual(top[0].percent, 200, accuracy: 1e-9)  // 4 s CPU in 2 s wall = two cores
        XCTAssertEqual(top[1].percent, 50, accuracy: 1e-9)
    }

    func testTopCPUSkipsNewProcessesAndPidReuseAndHonorsLimit() {
        let previous: [pid_t: ProcessUsage] = [1: u(cpuMs: 9000), 2: u(cpuMs: 0), 3: u(cpuMs: 0)]
        let current: [pid_t: ProcessUsage] = [
            1: u(cpuMs: 10),      // counter went backwards: pid reused by a new process
            2: u(cpuMs: 100), 3: u(cpuMs: 300),
            4: u(cpuMs: 5000),    // not in previous: just launched, no baseline
        ]
        let top = ProcessSampler.topCPU(previous: previous, current: current, elapsed: 1, limit: 1)
        XCTAssertEqual(top.map(\.pid), [3])
    }

    func testTopCPUEmptyForBadInput() {
        let snap: [pid_t: ProcessUsage] = [1: u(cpuMs: 10)]
        XCTAssertTrue(ProcessSampler.topCPU(previous: snap, current: snap, elapsed: 0, limit: 5).isEmpty)
        XCTAssertTrue(ProcessSampler.topCPU(previous: snap, current: snap, elapsed: 1, limit: 0).isEmpty)
    }

    func testTopMemoryByFootprintWithStableTieBreak() {
        let snap: [pid_t: ProcessUsage] = [7: u(cpuMs: 0, mb: 100), 3: u(cpuMs: 0, mb: 900), 5: u(cpuMs: 0, mb: 100), 9: u(cpuMs: 0, mb: 0)]
        let top = ProcessSampler.topMemory(snap, limit: 3)
        XCTAssertEqual(top.map(\.pid), [3, 5, 7])           // ties broken by pid; zero-footprint dropped
        XCTAssertEqual(top[0].bytes, 900 * 1_048_576)
    }

    func testLiveSnapshotSeesThisProcess() {
        let snap = ProcessSampler.snapshot()
        let me = snap[getpid()]
        XCTAssertNotNil(me)
        XCTAssertGreaterThan(me?.footprintBytes ?? 0, 0)
        XCTAssertFalse(ProcessSampler.name(of: getpid()).isEmpty)
    }

    func testModuleStateLevelFallsBackToNewestGraphValueAndClamps() {
        let state = ModuleState(id: "x", displayName: "X", symbolName: "cpu")
        state.update(with: ModuleDisplay(title: "a", graph: GraphSpec(values: [0.2, 0.7], color: .systemBlue)))
        XCTAssertEqual(state.level, 0.7, accuracy: 1e-9)
        state.update(with: ModuleDisplay(title: "b", level: 3))
        XCTAssertEqual(state.level, 1)
    }

    func testSchedulerRunNowFiresHandlerOnce() {
        let scheduler = SamplingScheduler()
        let fired = expectation(description: "handler ran")
        scheduler.schedule(id: "t", interval: 3600) { fired.fulfill() }
        scheduler.runNow(id: "t")
        scheduler.runNow(id: "missing")   // unknown id: no-op, no crash
        wait(for: [fired], timeout: 2)
        scheduler.cancelAll()
    }

    func testBundlePathUsesOutermostApp() {
        XCTAssertEqual(ProcessSampler.bundlePath(
            forExecutable: "/Applications/Foo.app/Contents/Frameworks/Foo Helper (Renderer).app/Contents/MacOS/Foo Helper (Renderer)"),
            "/Applications/Foo.app")
        XCTAssertEqual(ProcessSampler.bundlePath(forExecutable: "/usr/libexec/duetexpertd"), "/usr/libexec/duetexpertd")
    }
}
