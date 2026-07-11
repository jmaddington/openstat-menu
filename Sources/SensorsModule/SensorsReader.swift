import Foundation
import OpenStatKit
import SensorKitC

/// Reads all temperature sensors this Apple-Silicon box exposes, from both private sources:
///   * AppleSMC — primary. Clean, prefix-classifiable keys (`Tp*` CPU, `Tg*` GPU, `Ts*` SOC) in the
///     `flt` format on M-series. Connection stays open for the reader's lifetime; the temperature
///     key set is discovered once and cached (it is stable for a boot).
///   * IOHID sensor hub — secondary augment. On this M1 Max it only adds generic `PMU …`, battery
///     and NAND zones (no labeled CPU/GPU), so it is NOT used for the headline CPU/GPU value.
///
/// AIDEV-NOTE: OS-SEN-READER; not unit-tested directly (needs real hardware). The testable logic —
/// decode, classify, filter, representative — lives in `SensorMath`/`SensorClassifier`, which this
/// only orchestrates. All C-side CF/IOKit lifetimes are handled inside SensorKitC.
public final class SensorsReader {

    private var smcConn: UInt32 = 0
    private var smcOpenAttempted = false
    private var smcKeys: [SKSMCKeyDesc]?   // discovered + cached on first successful read
    private var loggedNoSMC = false
    private var loggedNoHID = false

    private static let smcKeyCap = 512
    private static let hidCap = 128

    public init() {}

    deinit {
        if smcConn != 0 { sk_smc_close(smcConn) }
    }

    /// All plausible temperature readings discovered this tick (SMC first, then IOHID). Implausible
    /// values (<10 or >110 C — see `SensorMath.isPlausible`) are already filtered out.
    public func readAll() -> [TemperatureReading] {
        var readings = readSMC()
        readings.append(contentsOf: readHID())
        return readings
    }

    // MARK: - SMC

    private func readSMC() -> [TemperatureReading] {
        guard ensureSMC() else { return [] }
        guard let keys = smcKeys, !keys.isEmpty else { return [] }

        var out: [TemperatureReading] = []
        out.reserveCapacity(keys.count)
        var raw = [UInt8](repeating: 0, count: 32)

        for desc in keys {
            let n = raw.withUnsafeMutableBufferPointer { buf in
                sk_smc_read_value(smcConn, desc.key, desc.type, desc.size, buf.baseAddress)
            }
            guard n > 0,
                  let celsius = SensorMath.decodeSMC(type: desc.type, bytes: raw),
                  SensorMath.isPlausible(celsius) else { continue }

            let keyStr = Self.fourCharString(desc.key)
            out.append(TemperatureReading(name: keyStr,
                                          category: SensorClassifier.classifySMC(key: keyStr),
                                          celsius: celsius,
                                          source: .smc))
        }
        return out
    }

    /// Open the SMC connection (once) and discover + cache the temperature key set (once).
    private func ensureSMC() -> Bool {
        if smcConn == 0 {
            if smcOpenAttempted { return false } // don't hammer a failed open every tick
            smcOpenAttempted = true
            smcConn = sk_smc_open()
            guard smcConn != 0 else {
                Log.modules.error("SensorsReader AppleSMC open failed; SMC source disabled [OS-SEN01]")
                return false
            }
        }
        if smcKeys == nil {
            var buf = [SKSMCKeyDesc](repeating: SKSMCKeyDesc(), count: Self.smcKeyCap)
            let count = buf.withUnsafeMutableBufferPointer { p in
                sk_smc_copy_temp_keys(smcConn, p.baseAddress, Int32(p.count))
            }
            guard count > 0 else {
                if !loggedNoSMC {
                    loggedNoSMC = true
                    Log.modules.error("SensorsReader no SMC temperature keys (count=\(count, privacy: .public)) [OS-SEN02]")
                }
                return false
            }
            smcKeys = Array(buf.prefix(Int(count)))
            Log.modules.info("SensorsReader cached \(count, privacy: .public) SMC temperature keys [OS-SEN03]")
        }
        return true
    }

    // MARK: - IOHID

    // AIDEV-TODO(SensorsReader): sk_hid_copy_temperatures creates + releases an
    //   IOHIDEventSystemClient on every tick. At 5 s cadence this is fine, but for a faster grid
    //   (Phase 4) keep one client open for the reader's lifetime (mirror the SMC-conn caching) to
    //   avoid re-matching services each read. Deferred: current per-call ownership is leak-free and
    //   simplest; measure before optimizing.
    private func readHID() -> [TemperatureReading] {
        var buf = [SKHIDReading](repeating: SKHIDReading(), count: Self.hidCap)
        let count = buf.withUnsafeMutableBufferPointer { p in
            sk_hid_copy_temperatures(p.baseAddress, Int32(p.count))
        }
        guard count > 0 else {
            if count < 0, !loggedNoHID {
                loggedNoHID = true
                Log.modules.error("SensorsReader IOHID client create failed; HID source disabled [OS-SEN04]")
            }
            return []
        }

        var out: [TemperatureReading] = []
        out.reserveCapacity(Int(count))
        for i in 0..<Int(count) {
            let reading = buf[i]
            guard SensorMath.isPlausible(reading.celsius) else { continue }
            let name = Self.productName(reading)
            out.append(TemperatureReading(name: name,
                                          category: SensorClassifier.classifyHID(name: name),
                                          celsius: reading.celsius,
                                          source: .iohid))
        }
        return out
    }

    // MARK: - Small C-interop helpers

    /// Unpack a FourCharCode SMC key (MSB-first) back to its 4-char ASCII string.
    static func fourCharString(_ key: UInt32) -> String {
        let bytes = [UInt8((key >> 24) & 0xff), UInt8((key >> 16) & 0xff),
                     UInt8((key >> 8) & 0xff), UInt8(key & 0xff)]
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Copy the IOHID sensor's fixed C `char[64]` product name into a Swift String. Swift imports the
    /// C array as a 64-element tuple; we read its raw bytes and stop at the first NUL (the C side
    /// zero-fills, so short names are always terminated; a hypothetical full-64 name is truncated).
    static func productName(_ reading: SKHIDReading) -> String {
        var reading = reading
        return withUnsafeBytes(of: &reading.name) { raw -> String in
            let bytes = raw.bindMemory(to: UInt8.self)
            let end = bytes.firstIndex(of: 0) ?? bytes.endIndex
            return String(decoding: bytes[bytes.startIndex..<end], as: UTF8.self)
        }
    }
}
