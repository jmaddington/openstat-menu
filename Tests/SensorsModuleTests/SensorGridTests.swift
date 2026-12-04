import XCTest
@testable import SensorsModule
import OpenStatKit

final class SensorGridTests: XCTestCase {
    private func r(_ name: String, _ cat: SensorCategory, _ c: Double, _ src: SensorSource = .smc) -> TemperatureReading {
        TemperatureReading(name: name, category: cat, celsius: c, source: src)
    }

    func testOneMeterRowPerDeviceInOrderWithAvgAndMax() {
        let sections = SensorsModule.detailSections([
            r("Tm02", .other, 40), r("TCMz", .other, 96),
            r("Tg05", .gpu, 50),
            r("Tp10", .cpu, 60.4), r("Tp02", .cpu, 50),
            r("gas gauge battery", .battery, 30, .iohid),
        ])
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections[0].rows.map(\.label), ["CPU", "GPU", "Battery", "Other"])
        XCTAssertEqual(sections[0].rows.map(\.value), ["55° · max 60°", "50° · max 50°", "30° · max 30°", "68° · max 96°"])
        XCTAssertTrue(sections[0].rows.allSatisfy { $0.fraction != nil && $0.color != nil })
    }

    func testMeterFractionSpansTwentyToCeiling() {
        XCTAssertEqual(SensorsModule.meterFraction(20), 0)
        XCTAssertEqual(SensorsModule.meterFraction(65), 0.5, accuracy: 1e-9)
        XCTAssertEqual(SensorsModule.meterFraction(110), 1)
        XCTAssertEqual(SensorsModule.meterFraction(5), 0)
        XCTAssertEqual(SensorsModule.meterFraction(500), 1)
    }

    func testHeatColorThresholds() {
        XCTAssertEqual(SensorsModule.heatColor(59.9), .systemGreen)
        XCTAssertEqual(SensorsModule.heatColor(60), .systemOrange)
        XCTAssertEqual(SensorsModule.heatColor(85), .systemRed)
    }

    func testImplausibleReadingsDroppedAndEmptyCategoriesOmitted() {
        let sections = SensorsModule.detailSections([r("Tp01", .cpu, 55), r("Tg0X", .gpu, -40), r("Ts00", .soc, 300)])
        XCTAssertEqual(sections[0].rows.map(\.label), ["CPU"])
        XCTAssertTrue(SensorsModule.detailSections([]).isEmpty)
        XCTAssertTrue(SensorsModule.detailSections([r("Ts00", .soc, 300)]).isEmpty)
    }
}
