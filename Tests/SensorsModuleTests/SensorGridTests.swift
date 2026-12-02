import XCTest
@testable import SensorsModule
import OpenStatKit

final class SensorGridTests: XCTestCase {
    private func r(_ name: String, _ cat: SensorCategory, _ c: Double, _ src: SensorSource = .smc) -> TemperatureReading {
        TemperatureReading(name: name, category: cat, celsius: c, source: src)
    }

    func testOneRowPerDeviceInOrderWithAvgAndMax() {
        let sections = SensorsModule.detailSections([
            r("Tm02", .other, 40), r("TCMz", .other, 96),
            r("Tg05", .gpu, 50),
            r("Tp10", .cpu, 60.4), r("Tp02", .cpu, 50),
            r("gas gauge battery", .battery, 30, .iohid),
        ])
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections[0].rows.map(\.label), ["CPU (2)", "GPU (1)", "Battery (1)", "Other (2)"])
        XCTAssertEqual(sections[0].rows.map(\.value), ["55° · max 60°", "50° · max 50°", "30° · max 30°", "68° · max 96°"])
    }

    func testHeadlineCategoryRowIsTinted() {
        let rows = SensorsModule.detailSections([r("Tp01", .cpu, 55), r("Tg01", .gpu, 50)])[0].rows
        XCTAssertNotNil(rows[0].color)
        XCTAssertNil(rows[1].color)
    }

    func testImplausibleReadingsDroppedAndEmptyCategoriesOmitted() {
        let sections = SensorsModule.detailSections([r("Tp01", .cpu, 55), r("Tg0X", .gpu, -40), r("Ts00", .soc, 300)])
        XCTAssertEqual(sections[0].rows.map(\.label), ["CPU (1)"])
        XCTAssertTrue(SensorsModule.detailSections([]).isEmpty)
        XCTAssertTrue(SensorsModule.detailSections([r("Ts00", .soc, 300)]).isEmpty)
    }
}
