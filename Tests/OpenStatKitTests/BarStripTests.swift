import XCTest
@testable import OpenStatKit

final class BarStripTests: XCTestCase {
    private func choice(_ module: String, _ symbol: String, _ readout: Readout) -> BarSettings.Choice {
        .init(key: ReadoutKey(module, readout.id),
              module: .init(id: module, name: module, symbolName: symbol, readouts: [readout]), readout: readout)
    }

    private lazy var choices = [
        choice("cpu", "cpu", Readout("usage", name: "CPU usage", label: "CPU", widest: "100%")),
        choice("sensors", "thermometer.medium", Readout("cpu", name: "CPU temperature", label: "CPU")),
        choice("sensors", "thermometer.medium", Readout("gpu", name: "GPU temperature", label: "GPU")),
        choice("network", "arrow.up.arrow.down", Readout("total", name: "Traffic", label: "Net")),
        choice("network", "arrow.up.arrow.down", Readout("down", name: "Download", label: "Net", needsIcon: false)),
    ]

    func testIconsAreDrawnOncePerRunAndNotForSelfExplanatoryValues() {
        let s = BarStrip.segments(for: choices, labels: .icons) { _ in "1" }
        XCTAssertEqual(s.map(\.symbolName), ["cpu", "thermometer.medium", nil, "arrow.up.arrow.down", nil])
        XCTAssertEqual(s.map(\.label), [nil, nil, nil, nil, nil])
        XCTAssertEqual(s.map(\.moduleID), ["cpu", "sensors", "sensors", "network", "network"])
    }

    func testAnIconStillAppearsAfterASelfExplanatoryValueOfTheSameModule() {
        let s = BarStrip.segments(for: [choices[4], choices[3]], labels: .icons) { _ in "1" }
        XCTAssertEqual(s.map(\.symbolName), [nil, "arrow.up.arrow.down"])
    }

    func testNamesAreDrawnOncePerRun() {
        let s = BarStrip.segments(for: choices, labels: .names) { _ in "1" }
        XCTAssertEqual(s.map(\.label), ["CPU", nil, "GPU", "Net", nil])
        XCTAssertEqual(s.compactMap(\.symbolName), [])
    }

    func testMissingReadingShowsADash() {
        let s = BarStrip.segments(for: choices, labels: .none) { $0.moduleID == "cpu" ? "34%" : nil }
        XCTAssertEqual(s.map(\.text), ["34%", "–", "–", "–", "–"])
    }

    func testWidthIsReservedSoTicksDoNotMoveTheBar() {
        func width(_ text: String) -> CGFloat {
            BarStrip.image([.init(moduleID: "cpu", symbolName: "cpu", text: text, widest: "100%")]).size.width
        }
        XCTAssertEqual(width("3%"), width("100%"))
        XCTAssertEqual(width("11%"), width("88%"))
        // Text wider than expected is never cut off.
        XCTAssertGreaterThan(width("1000000%"), width("100%"))
    }

    func testImageIsATemplateAsWideAsItsSegments() {
        let s = BarStrip.segments(for: choices, labels: .icons) { _ in "42%" }
        let image = BarStrip.image(s)
        XCTAssertTrue(image.isTemplate)
        XCTAssertEqual(image.size.width, BarStrip.spans(s).last?.upperBound)
    }

    func testClickFindsTheNearestSegment() {
        let spans: [ClosedRange<CGFloat>] = [0...40, 52...90, 97...120]
        XCTAssertEqual(BarStrip.index(at: 10, in: spans), 0)
        XCTAssertEqual(BarStrip.index(at: 60, in: spans), 1)
        XCTAssertEqual(BarStrip.index(at: 43, in: spans), 0)
        XCTAssertEqual(BarStrip.index(at: 50, in: spans), 1)
        XCTAssertEqual(BarStrip.index(at: -8, in: spans), 0)
        XCTAssertEqual(BarStrip.index(at: 500, in: spans), 2)
        XCTAssertNil(BarStrip.index(at: 5, in: []))
    }

    func testLongDeviceNamesAreShortened() {
        XCTAssertEqual(BarStrip.shortened("MacBook Pro Speakers"), "MacBook Pro Speakers")
        XCTAssertEqual(BarStrip.shortened("Jonathan's Living Room HomePod"), "Jonathan's Living Roo…")
    }

    func testNarrowSymbolsTakeOnlyTheirOwnWidth() {
        func width(_ symbol: String) -> CGFloat {
            BarStrip.image([.init(moduleID: "m", symbolName: symbol, text: "58°")]).size.width
        }
        XCTAssertLessThan(width("thermometer.medium"), width("cpu"))
        XCTAssertEqual(StatusIcon.symbolSize("no.such.symbol", fitting: NSSize(width: 16, height: 16)), .zero)
    }
}
