import XCTest
@testable import OpenStatKit

final class BarSettingsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUp() {
        suite = "openstat.test.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    /// A fresh model over the same defaults, i.e. what the next launch sees.
    private func settings() -> BarSettings {
        let s = BarSettings(preferences: Preferences(defaults: defaults))
        s.add(.init(id: "cpu", name: "CPU", symbolName: "cpu", readouts: [
            Readout("usage", name: "CPU usage", label: "CPU"), Readout("load", name: "Load", label: "Load")]))
        s.add(.init(id: "memory", name: "Memory", symbolName: "memorychip", readouts: [
            Readout("percent", name: "Memory used", label: "Mem")]))
        return s
    }

    private func shown(_ s: BarSettings) -> [String] { s.visibleReadouts.map(\.key.string) }

    func testDefaultsKeepTheIconOnlyBar() {
        let s = settings()
        XCTAssertEqual(s.mode, .separate)
        XCTAssertEqual(s.style(for: "cpu"), .icon)
        XCTAssertEqual(s.visibleModuleIDs, ["cpu", "memory"])
    }

    func testChoicesSurviveRelaunch() {
        let s = settings()
        s.setMode(.combined)
        s.setLabels(.names)
        s.setStyle(.iconAndValue, moduleID: "cpu")
        s.addReadout(ReadoutKey("cpu", "load"))
        let next = settings()
        XCTAssertEqual(next.mode, .combined)
        XCTAssertEqual(next.labels, .names)
        XCTAssertEqual(next.style(for: "cpu"), .iconAndValue)
        XCTAssertEqual(next.style(for: "memory"), .icon)
        XCTAssertEqual(shown(next), ["cpu.usage", "memory.percent", "cpu.load"])
    }

    func testUnknownStoredValuesFallBack() {
        defaults.set("sideways", forKey: "bar.mode")
        defaults.set("huge", forKey: "module.cpu.style")
        defaults.set(["gone.value", "nonsense", "cpu.load"], forKey: "combined.readouts")
        let s = settings()
        XCTAssertEqual(s.mode, .separate)
        XCTAssertEqual(s.style(for: "cpu"), .icon)
        XCTAssertEqual(shown(s), ["cpu.load"])
    }

    func testNothingLeftToShowFallsBackSoTheAppStaysReachable() {
        defaults.set(["gone.value"], forKey: "combined.readouts")
        defaults.set(false, forKey: "module.cpu.enabled")
        defaults.set(false, forKey: "module.memory.enabled")
        let s = settings()
        XCTAssertEqual(shown(s), ["cpu.usage", "memory.percent"])
        XCTAssertEqual(s.visibleModuleIDs, ["cpu", "memory"])
    }

    func testLastItemAndLastReadoutStay() {
        let s = settings()
        s.setEnabled(false, moduleID: "cpu")
        XCTAssertTrue(s.isLastVisible("memory"))
        XCTAssertFalse(s.isLastVisible("cpu"))
        s.removeReadout(ReadoutKey("cpu", "usage"))
        s.removeReadout(ReadoutKey("memory", "percent"))
        XCTAssertEqual(shown(s), ["memory.percent"])
    }

    func testReorderStopsAtTheEnds() {
        let s = settings()
        let memory = ReadoutKey("memory", "percent")
        s.moveReadout(memory, by: 1)
        XCTAssertEqual(shown(s), ["cpu.usage", "memory.percent"])
        s.moveReadout(memory, by: -1)
        XCTAssertEqual(shown(s), ["memory.percent", "cpu.usage"])
        s.moveReadout(memory, by: -1)
        XCTAssertEqual(shown(s), ["memory.percent", "cpu.usage"])
    }

    func testAddingTwiceAddsOnce() {
        let s = settings()
        s.addReadout(ReadoutKey("cpu", "usage"))
        XCTAssertEqual(shown(s), ["cpu.usage", "memory.percent"])
    }

    func testEveryChangeIsReported() {
        let s = settings()
        var changes = 0
        s.onChange = { changes += 1 }
        s.setMode(.combined)
        s.setLabels(.none)
        s.setStyle(.value, moduleID: "cpu")
        s.setEnabled(false, moduleID: "cpu")
        s.addReadout(ReadoutKey("cpu", "load"))
        s.moveReadout(ReadoutKey("cpu", "load"), by: -1)
        s.removeReadout(ReadoutKey("cpu", "load"))
        XCTAssertEqual(changes, 7)
    }

    func testReadoutKeyParsing() {
        XCTAssertEqual(ReadoutKey(string: "cpu.usage"), ReadoutKey("cpu", "usage"))
        for bad in ["", "cpu", "cpu.", ".usage", "a.b.c"] { XCTAssertNil(ReadoutKey(string: bad), bad) }
    }
}
