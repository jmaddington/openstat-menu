import XCTest
import OpenStatKit
@testable import DiskModule

final class DiskModuleTests: XCTestCase {
    private func v(_ name: String, total: Int64, free: Int64, boot: Bool = false) -> VolumeInfo {
        VolumeInfo(name: name, totalBytes: total, availableBytes: free, isBoot: boot)
    }

    func testUsedFractionClampsAndHandlesZeroTotal() {
        XCTAssertEqual(v("a", total: 1000, free: 250).usedFraction, 0.75, accuracy: 1e-9)
        XCTAssertEqual(v("a", total: 0, free: 0).usedFraction, 0)
        XCTAssertEqual(v("a", total: 100, free: 500).usedFraction, 0)   // bogus free > total
    }

    func testBootVolumeSortsFirstThenNaturalNameOrder() {
        let sorted = DiskModule.sorted([
            v("Backup 10", total: 1, free: 1), v("backup 2", total: 1, free: 1),
            v("Macintosh HD", total: 1, free: 1, boot: true), v("Archive", total: 1, free: 1),
        ])
        XCTAssertEqual(sorted.map(\.name), ["Macintosh HD", "Archive", "backup 2", "Backup 10"])
    }

    func testFormatUsesDecimalUnits() {
        XCTAssertEqual(DiskModule.format(994_662_584_320), "995 GB")
        XCTAssertEqual(DiskModule.format(2_000_000_000_000), "2.0 TB")
        XCTAssertEqual(DiskModule.format(5_400_000_000), "5.4 GB")
        XCTAssertEqual(DiskModule.format(512_000_000), "512 MB")
        XCTAssertEqual(DiskModule.format(-5), "0 KB")
    }

    func testOneMeterRowPerVolume() {
        let sections = DiskModule.detailSections([
            v("Macintosh HD", total: 1_000_000_000_000, free: 50_000_000_000, boot: true),
            v("T7", total: 2_000_000_000_000, free: 1_500_000_000_000),
        ])
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections[0].title, "2 volumes")
        XCTAssertEqual(sections[0].rows.map(\.label), ["Macintosh HD", "T7"])
        XCTAssertEqual(sections[0].rows[0].value, "50 GB free of 1.0 TB")
        XCTAssertEqual(sections[0].rows[0].fraction!, 0.95, accuracy: 1e-9)
        XCTAssertEqual(sections[0].rows[0].color, .systemRed)      // 95% used
        XCTAssertEqual(sections[0].rows[1].color, .systemBlue)     // 25% used
        XCTAssertTrue(DiskModule.detailSections([]).isEmpty)
    }

    func testFullnessThresholds() {
        XCTAssertEqual(DiskModule.fullnessColor(0.79), .systemBlue)
        XCTAssertEqual(DiskModule.fullnessColor(0.80), .systemOrange)
        XCTAssertEqual(DiskModule.fullnessColor(0.90), .systemRed)
    }

    func testIORatesDivideDeltaByInterval() {
        let rates = DiskModule.ioRates(previous: DiskCounters(readBytes: 1_000, writeBytes: 5_000),
                                       current: DiskCounters(readBytes: 5_000, writeBytes: 5_000), interval: 2)
        XCTAssertEqual(rates?.read, 2_000)
        XCTAssertEqual(rates?.write, 0)
    }

    func testIORatesTreatDroppedSumAsZeroNotASpike() {
        // A drive was unplugged: the summed counter went DOWN.
        let rates = DiskModule.ioRates(previous: DiskCounters(readBytes: 9_000_000, writeBytes: 10),
                                       current: DiskCounters(readBytes: 1_000, writeBytes: 30), interval: 2)
        XCTAssertEqual(rates?.read, 0)
        XCTAssertEqual(rates?.write, 10)
    }

    func testIORatesNilWithoutElapsedTime() {
        let c = DiskCounters(readBytes: 1, writeBytes: 1)
        XCTAssertNil(DiskModule.ioRates(previous: c, current: c, interval: 0))
    }

    func testFormatRate() {
        XCTAssertEqual(DiskModule.formatRate(15_000_000), "15 MB/s")
        XCTAssertEqual(DiskModule.formatRate(0), "0 KB/s")
    }
}
