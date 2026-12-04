import CoreAudio
import XCTest
@testable import SoundModule

final class SoundModuleTests: XCTestCase {
    private let devices = [
        AudioDevice(id: 71, name: "MacBook Pro Speakers", hasInput: false, hasOutput: true, kind: "Built-in"),
        AudioDevice(id: 64, name: "AirPods Pro", hasInput: true, hasOutput: true, kind: "Bluetooth"),
        AudioDevice(id: 80, name: "MacBook Pro Microphone", hasInput: true, hasOutput: false, kind: "Built-in"),
    ]

    func testTitle() {
        XCTAssertEqual(SoundModule.title(volume: 0.654, muted: false), "65%")
        XCTAssertEqual(SoundModule.title(volume: 0.65, muted: true), "Muted")
        XCTAssertEqual(SoundModule.title(volume: nil, muted: false), "On")
    }

    func testSectionsListEachDirectionSortedWithCurrentChecked() {
        let s = SoundModule.sections(devices: devices, output: 71, input: 64, volume: 0.5, muted: false)
        XCTAssertEqual(s.map(\.title), [nil, "Output", "Input"])
        XCTAssertEqual(s[0].rows[0].fraction, 0.5)
        XCTAssertEqual(s[1].rows.map(\.label), ["AirPods Pro", "MacBook Pro Speakers"])
        XCTAssertEqual(s[1].rows.map(\.selected), [false, true])
        XCTAssertEqual(s[1].rows.map(\.actionID), ["output:64", "output:71"])
        XCTAssertEqual(s[2].rows.map(\.label), ["AirPods Pro", "MacBook Pro Microphone"])
        XCTAssertEqual(s[2].rows.map(\.selected), [true, false])
        XCTAssertEqual(s[2].rows[1].value, "Built-in")
    }

    func testNoVolumeRowWhenDeviceHasNoVolumeAndMutedMeterIsEmpty() {
        XCTAssertEqual(SoundModule.sections(devices: devices, output: 71, input: nil, volume: nil, muted: false).count, 2)
        let muted = SoundModule.sections(devices: devices, output: 71, input: nil, volume: 0.8, muted: true)
        XCTAssertEqual(muted[0].rows[0].fraction, 0)
        XCTAssertEqual(muted[0].rows[0].value, "Muted")
    }

    func testParseAction() {
        let out = SoundModule.parse(action: SoundModule.outputAction(71))
        XCTAssertEqual(out?.selector, kAudioHardwarePropertyDefaultOutputDevice)
        XCTAssertEqual(out?.device, 71)
        XCTAssertEqual(SoundModule.parse(action: "input:64")?.selector, kAudioHardwarePropertyDefaultInputDevice)
        XCTAssertNil(SoundModule.parse(action: "output:abc"))
        XCTAssertNil(SoundModule.parse(action: "volume:3"))
        XCTAssertNil(SoundModule.parse(action: "output"))
    }

    func testKind() {
        XCTAssertEqual(SoundModule.kind(transport: kAudioDeviceTransportTypeBluetooth), "Bluetooth")
        XCTAssertEqual(SoundModule.kind(transport: 0), "")
    }
}
