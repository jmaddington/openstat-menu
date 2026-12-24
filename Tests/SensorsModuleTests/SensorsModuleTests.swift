import XCTest
@testable import SensorsModule

/// Unit tests for the pure temperature seams. The SMC/IOHID calls need real hardware, so we test the
/// logic they feed: SMC byte decode (`flt`/`sp78`), sensor classification, the plausibility filter,
/// and representative-value selection. Sample identifiers/values are the ones this M1 Max exposes
/// (verified via a live probe): CPU `Tp0T`, GPU `Tg0T`, SOC `Ts01`, IOHID `PMU tdie`/`gas gauge`.
final class SensorsModuleTests: XCTestCase {

    // MARK: - SMC data-type decode (docs/sensors-gpu.md §1a)

    func testDecodeFltMatchesIEEEFloat() {
        // 45.908 C = Tp0T on this box. flt is 4-byte little-endian IEEE-754.
        let expected: Float = 45.908
        let bits = expected.bitPattern
        let bytes: [UInt8] = [
            UInt8(bits & 0xff), UInt8((bits >> 8) & 0xff),
            UInt8((bits >> 16) & 0xff), UInt8((bits >> 24) & 0xff),
        ]
        let v = SensorMath.decodeSMC(type: SensorMath.fourCharCode("flt "), bytes: bytes)
        XCTAssertEqual(v!, Double(expected), accuracy: 1e-4)
    }

    func testDecodeSp78HalvesAt256() {
        // sp78: signed fixed point, value = rawBigEndianInt16 / 256. 0x2E00 = 46.0 C.
        let v = SensorMath.decodeSMC(type: SensorMath.fourCharCode("sp78"), bytes: [0x2E, 0x00])
        XCTAssertEqual(v!, 46.0, accuracy: 1e-9)
    }

    func testDecodeSp78FractionalAndSigned() {
        // 0x2E80 = 0x2E80/256 = 46.5 C.
        XCTAssertEqual(SensorMath.decodeSMC(type: SensorMath.fourCharCode("sp78"), bytes: [0x2E, 0x80])!,
                       46.5, accuracy: 1e-9)
        // 0xFF00 = -256/256 = -1.0 C (two's complement) — decode is honest; the filter rejects it.
        XCTAssertEqual(SensorMath.decodeSMC(type: SensorMath.fourCharCode("sp78"), bytes: [0xFF, 0x00])!,
                       -1.0, accuracy: 1e-9)
    }

    func testDecodeUnknownTypeReturnsNil() {
        // The 8-byte `ioft` GPU keys (TG0B etc.) are not temperatures — must decode to nil, not junk.
        XCTAssertNil(SensorMath.decodeSMC(type: SensorMath.fourCharCode("ioft"),
                                          bytes: [0, 0, 0, 0x1B, 0x00, 0x00, 0x00, 0x00]))
        XCTAssertNil(SensorMath.decodeSMC(type: SensorMath.fourCharCode("ui8 "), bytes: [42]))
    }

    func testDecodeShortBufferReturnsNil() {
        XCTAssertNil(SensorMath.decodeSMC(type: SensorMath.fourCharCode("flt "), bytes: [0x00, 0x00]))
        XCTAssertNil(SensorMath.decodeSMC(type: SensorMath.fourCharCode("sp78"), bytes: [0x2E]))
    }

    func testFourCharCodePacksMSBFirst() {
        XCTAssertEqual(SensorMath.fourCharCode("flt "), 0x666C7420)
        XCTAssertEqual(SensorMath.fourCharCode("bad"), 0) // non-4-char → 0
    }

    // MARK: - Plausibility filter (docs/sensors-gpu.md §1/§4)

    func testPlausibilityBounds() {
        XCTAssertTrue(SensorMath.isPlausible(45.9))   // typical CPU
        XCTAssertTrue(SensorMath.isPlausible(10.0))   // inclusive lower bound
        XCTAssertTrue(SensorMath.isPlausible(110.0))  // inclusive upper bound
        XCTAssertFalse(SensorMath.isPlausible(9.9))   // below → disconnected/PMU noise
        XCTAssertFalse(SensorMath.isPlausible(0.0))   // TH1a/TVMD-style dead sensor
        XCTAssertFalse(SensorMath.isPlausible(-1.0))  // negative PMU tdev*
        XCTAssertFalse(SensorMath.isPlausible(110.1)) // above ceiling
        XCTAssertFalse(SensorMath.isPlausible(.nan))
        XCTAssertFalse(SensorMath.isPlausible(1.68e14)) // mis-typed ioft garbage
    }

    // MARK: - SMC key classification (case-sensitive 2nd char)

    func testClassifySMCCPUCores() {
        XCTAssertEqual(SensorClassifier.classifySMC(key: "Tp0T"), .cpu) // P-core
        XCTAssertEqual(SensorClassifier.classifySMC(key: "Tp02"), .cpu)
        XCTAssertEqual(SensorClassifier.classifySMC(key: "Te02"), .cpu) // E-core
    }

    func testClassifySMCGPUAndSOCAndBattery() {
        XCTAssertEqual(SensorClassifier.classifySMC(key: "Tg0T"), .gpu)
        XCTAssertEqual(SensorClassifier.classifySMC(key: "Tg05"), .gpu)
        XCTAssertEqual(SensorClassifier.classifySMC(key: "Ts01"), .soc)
        XCTAssertEqual(SensorClassifier.classifySMC(key: "TB0T"), .battery)
    }

    func testClassifySMCUppercaseIsNotCPUorGPU() {
        // Uppercase 2nd char are unrelated zones (power delivery, ioft) — must NOT be CPU/GPU.
        XCTAssertEqual(SensorClassifier.classifySMC(key: "TPD0"), .other) // not Tp*
        XCTAssertEqual(SensorClassifier.classifySMC(key: "TG0B"), .other) // not Tg* (8-byte ioft)
        XCTAssertEqual(SensorClassifier.classifySMC(key: "TC10"), .other)
    }

    // MARK: - IOHID name classification (forward-portable across M-series)

    func testClassifyHIDThisBox() {
        // What this M1 Max actually exposes over IOHID.
        XCTAssertEqual(SensorClassifier.classifyHID(name: "gas gauge battery"), .battery)
        XCTAssertEqual(SensorClassifier.classifyHID(name: "NAND CH0 temp"), .ssd)
        XCTAssertEqual(SensorClassifier.classifyHID(name: "PMU tdie3"), .other)
        XCTAssertEqual(SensorClassifier.classifyHID(name: "PMU tdev4"), .other)
    }

    func testClassifyHIDOtherMSeriesNames() {
        // Machines that DO expose the nicer names must still classify correctly.
        XCTAssertEqual(SensorClassifier.classifyHID(name: "pACC MTR Temp Sensor"), .cpu)
        XCTAssertEqual(SensorClassifier.classifyHID(name: "eACC MTR Temp Sensor"), .cpu)
        XCTAssertEqual(SensorClassifier.classifyHID(name: "GPU MTR Temp Sensor"), .gpu)
        XCTAssertEqual(SensorClassifier.classifyHID(name: "SOC MTR Temp Sensor"), .soc)
    }

    // MARK: - Representative selection

    private func r(_ name: String, _ cat: SensorCategory, _ c: Double) -> TemperatureReading {
        TemperatureReading(name: name, category: cat, celsius: c, source: .smc)
    }

    func testRepresentativeAveragesCategory() {
        let readings = [
            r("Tp01", .cpu, 47.0), r("Tp02", .cpu, 57.0), r("Te02", .cpu, 58.0),
            r("Tg0T", .gpu, 47.0),
        ]
        // CPU = mean(47,57,58) = 54.0; picks only the CPU category.
        XCTAssertEqual(SensorMath.representative(readings, category: .cpu)!, 54.0, accuracy: 1e-9)
        XCTAssertEqual(SensorMath.representative(readings, category: .gpu)!, 47.0, accuracy: 1e-9)
    }

    func testRepresentativeExcludesImplausibleThenAverages() {
        let readings = [
            r("Tp00", .cpu, 47.0), r("Tdead", .cpu, 0.0), r("Tp02", .cpu, 53.0),
        ]
        // 0.0 dropped by the filter → mean(47,53) = 50.0.
        XCTAssertEqual(SensorMath.representative(readings, category: .cpu)!, 50.0, accuracy: 1e-9)
    }

    func testRepresentativeNilWhenNoPlausibleReadingInCategory() {
        let readings = [r("Tg0T", .gpu, 47.0), r("Tp00", .cpu, 5.0)] // only cpu present is implausible
        XCTAssertNil(SensorMath.representative(readings, category: .cpu))
        XCTAssertNil(SensorMath.representative([], category: .cpu))
    }

    // MARK: - FourCharCode round-trip (reader helper)

    func testFourCharStringRoundTrip() {
        XCTAssertEqual(SensorsReader.fourCharString(SensorMath.fourCharCode("Tp0T")), "Tp0T")
        XCTAssertEqual(SensorsReader.fourCharString(SensorMath.fourCharCode("Tg0T")), "Tg0T")
    }

    func testBarReadingsAverageEachDeviceAndSkipMissingOnes() {
        let readings = [
            TemperatureReading(name: "Tp01", category: .cpu, celsius: 50, source: .smc),
            TemperatureReading(name: "Tp02", category: .cpu, celsius: 61, source: .smc),
            TemperatureReading(name: "Tg01", category: .gpu, celsius: 48, source: .smc),
            TemperatureReading(name: "TB0T", category: .battery, celsius: -20, source: .smc),
        ]
        XCTAssertEqual(SensorsModule.barReadings(readings), ["cpu": "56°", "gpu": "48°"])
        XCTAssertEqual(SensorsModule().readouts.first?.id, "cpu")
    }
}
