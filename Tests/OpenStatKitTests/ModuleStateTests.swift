import XCTest
@testable import OpenStatKit

final class ModuleStateTests: XCTestCase {
    func testUpdateCopiesDisplayAndMarksSampled() {
        let state = ModuleState(id: "cpu", displayName: "CPU")
        XCTAssertFalse(state.hasSample)
        state.update(with: ModuleDisplay(
            title: "42%",
            graph: GraphSpec(values: [0.1, 0.4], color: .systemBlue),
            details: [DetailSection(title: "Usage", rows: [DetailRow("User", "30%")])]
        ))
        XCTAssertTrue(state.hasSample)
        XCTAssertEqual(state.title, "42%")
        XCTAssertEqual(state.graphValues, [0.1, 0.4])
        XCTAssertEqual(state.graphColor, .systemBlue)
        XCTAssertEqual(state.details.first?.rows.first, DetailRow("User", "30%"))
    }

    func testDisplayWithoutGraphKeepsPreviousGraph() {
        let state = ModuleState(id: "x", displayName: "X")
        state.update(with: ModuleDisplay(title: "a", graph: GraphSpec(values: [0.5, 0.6], color: .systemRed)))
        state.update(with: ModuleDisplay(title: "b"))
        XCTAssertEqual(state.title, "b")
        XCTAssertEqual(state.graphValues, [0.5, 0.6])
        XCTAssertTrue(state.details.isEmpty)
    }

    func testKeepsFullGraphSpecAndLastGraphWhenATickHasNone() {
        let state = ModuleState(id: "x", displayName: "X")
        let spec = GraphSpec(values: [0.1, 0.2], color: .systemTeal, secondary: [0.3, 0.4],
                             secondaryColor: .systemPurple, style: .mirrored,
                             legend: [BarSegment("Read", "1 MB/s", fraction: 0, color: .systemTeal)])
        state.update(with: ModuleDisplay(title: "a", graph: spec))
        XCTAssertEqual(state.graph, spec)
        state.update(with: ModuleDisplay(title: "b"))
        XCTAssertEqual(state.graph, spec)
    }
}
