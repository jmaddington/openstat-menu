import XCTest
@testable import SensorsModule
import OpenStatKit

final class SensorGridTests: XCTestCase {
    private func r(_ name: String, _ cat: SensorCategory, _ c: Double, _ src: SensorSource = .smc) -> TemperatureReading {
        TemperatureReading(name: name, category: cat, celsius: c, source: src)
    }

    func testSectionsOrderedByDeviceWithMeanInTitle() {
        let sections = SensorsModule.detailSections([
            r("Tm02", .other, 40),
            r("Tg05", .gpu, 50),
            r("Tp10", .cpu, 60),
            r("Tp02", .cpu, 50),
            r("gas gauge battery", .battery, 30, .iohid),
        ])
        XCTAssertEqual(sections.map(\.title), ["CPU · avg 55°C", "GPU · avg 50°C", "Battery · avg 30°C", "Other · avg 40°C"])
    }

    func testRowsSortedNaturallyAndHIDMarked() {
        let sections = SensorsModule.detailSections([
            r("Tp10", .cpu, 61.4), r("Tp2a", .cpu, 59.6), r("PMU tdie1", .cpu, 58, .iohid),
        ])
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections[0].rows.map(\.label), ["PMU tdie1 (HID)", "Tp2a", "Tp10"])
        XCTAssertEqual(sections[0].rows.map(\.value), ["58°C", "60°C", "61°C"])
    }

    func testOtherCollapsesToCountAndHottest() {
        let sections = SensorsModule.detailSections([
            r("Ta00", .other, 40), r("TCMz", .other, 96), r("PMU tdev1", .other, 50, .iohid),
        ])
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections[0].rows, [
            DetailRow("Unclassified sensors", "3"),
            DetailRow("Hottest (TCMz)", "96°C"),
        ])
    }

    func testImplausibleReadingsDroppedAndEmptyCategoriesOmitted() {
        let sections = SensorsModule.detailSections([r("Tp01", .cpu, 55), r("Tg0X", .gpu, -40), r("Ts00", .soc, 300)])
        XCTAssertEqual(sections.map(\.title), ["CPU · avg 55°C"])
        XCTAssertTrue(SensorsModule.detailSections([]).isEmpty)
    }
}
