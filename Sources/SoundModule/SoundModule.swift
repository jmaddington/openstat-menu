import AppKit
import AudioToolbox
import CoreAudio
import OpenStatKit

/// One audio device as the Sound dropdown lists it.
struct AudioDevice: Equatable {
    var id: UInt32
    var name: String
    var hasInput: Bool
    var hasOutput: Bool
    /// "Built-in", "Bluetooth", "USB", … (empty when unknown).
    var kind: String
}

/// Sound devices: lists outputs and inputs, marks the ones in use, and switches on click.
///
/// AIDEV-NOTE: OS-SOUND; the first module with clickable rows (`DetailRow.actionID` ->
/// `perform(action:)`). Polls CoreAudio every 2 s (cheap property reads, no listeners to leak);
/// a click re-samples immediately. Reads nothing from the audio stream itself, so no microphone
/// permission is involved.
public final class SoundModule: MenuBarModule {
    public let id = "sound"
    public let displayName = "Sound"
    public let symbolName = "speaker.wave.2"
    public let sampleInterval: TimeInterval = 2
    public let readouts = [
        Readout("volume", name: "Volume", label: "Vol", widest: "100%"),
        Readout("output", name: "Sound output device", label: "Out"),
        Readout("input", name: "Sound input device", label: "In"),
    ]

    public init() {}

    public func sample() -> ModuleDisplay? {
        let devices = Self.readDevices()
        let output = Self.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)
        let input = Self.defaultDevice(kAudioHardwarePropertyDefaultInputDevice)
        let volume = output.flatMap(Self.outputVolume)
        let muted = output.map(Self.isMuted) ?? false
        let title = Self.title(volume: volume, muted: muted)
        var readings = ["volume": title]
        readings["output"] = devices.first { $0.id == output }?.name
        readings["input"] = devices.first { $0.id == input }?.name
        return ModuleDisplay(
            title: title,
            readings: readings,
            level: muted ? 0 : (volume ?? 0),
            details: Self.sections(devices: devices, output: output, input: input, volume: volume, muted: muted)
        )
    }

    public func perform(action: String) {
        guard let (selector, device) = Self.parse(action: action) else {
            Log.modules.error("SoundModule ignored unknown action \(action, privacy: .public) [OS-SND02]")
            return
        }
        var address = Self.address(selector)
        var value = device
        let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                                UInt32(MemoryLayout<AudioDeviceID>.size), &value)
        if status != noErr {
            Log.modules.error("SoundModule could not switch device, status \(status, privacy: .public) [OS-SND01]")
        }
    }

    // MARK: - Pure (unit-tested)

    static func title(volume: Double?, muted: Bool) -> String {
        if muted { return "Muted" }
        guard let volume else { return "On" }   // e.g. HDMI: volume is set on the display
        return "\(Int((volume * 100).rounded()))%"
    }

    static func outputAction(_ id: UInt32) -> String { "output:\(id)" }
    static func inputAction(_ id: UInt32) -> String { "input:\(id)" }

    /// Which system default an action sets, and to which device. nil for anything unrecognised.
    static func parse(action: String) -> (selector: AudioObjectPropertySelector, device: UInt32)? {
        let parts = action.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let device = UInt32(parts[1]) else { return nil }
        switch parts[0] {
        case "output": return (kAudioHardwarePropertyDefaultOutputDevice, device)
        case "input": return (kAudioHardwarePropertyDefaultInputDevice, device)
        default: return nil
        }
    }

    /// Volume meter, then one clickable row per output and per input, the current one checked.
    static func sections(devices: [AudioDevice], output: UInt32?, input: UInt32?,
                         volume: Double?, muted: Bool) -> [DetailSection] {
        let byName: (AudioDevice, AudioDevice) -> Bool = {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        let outputs = devices.filter(\.hasOutput).sorted(by: byName)
        let inputs = devices.filter(\.hasInput).sorted(by: byName)
        var result: [DetailSection] = []
        if let volume {
            result.append(DetailSection(rows: [
                DetailRow("Volume", title(volume: volume, muted: muted),
                          color: muted ? .systemGray : .systemBlue, fraction: muted ? 0 : volume),
            ]))
        }
        if !outputs.isEmpty {
            result.append(DetailSection(title: "Output", rows: outputs.map {
                DetailRow($0.name, $0.kind, selected: $0.id == output, actionID: outputAction($0.id))
            }))
        }
        if !inputs.isEmpty {
            result.append(DetailSection(title: "Input", rows: inputs.map {
                DetailRow($0.name, $0.kind, selected: $0.id == input, actionID: inputAction($0.id))
            }))
        }
        return result
    }

    static func kind(transport: UInt32) -> String {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "Built-in"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "Bluetooth"
        case kAudioDeviceTransportTypeUSB: return "USB"
        case kAudioDeviceTransportTypeHDMI: return "HDMI"
        case kAudioDeviceTransportTypeDisplayPort: return "DisplayPort"
        case kAudioDeviceTransportTypeAirPlay: return "AirPlay"
        case kAudioDeviceTransportTypeThunderbolt: return "Thunderbolt"
        case kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless:
            return "iPhone"
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: return "Virtual"
        default: return ""
        }
    }

    // MARK: - CoreAudio readers

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                               scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = address(selector, scope: scope)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(object, &address),
              AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func hasStreams(_ device: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        var address = address(kAudioDevicePropertyStreams, scope: scope)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func name(_ device: AudioDeviceID) -> String? {
        var address = address(kAudioObjectPropertyName)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> UInt32? {
        guard let id = uint32(AudioObjectID(kAudioObjectSystemObject), selector), id != kAudioObjectUnknown else { return nil }
        return id
    }

    private static func outputVolume(_ device: UInt32) -> Double? {
        var address = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return Double(min(1, max(0, value)))
    }

    private static func isMuted(_ device: UInt32) -> Bool {
        uint32(device, kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput) == 1
    }

    /// Every device with at least one stream that macOS doesn't mark hidden.
    private static func readDevices() -> [AudioDevice] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else {
            Log.modules.error("SoundModule could not list audio devices [OS-SND03]")
            return []
        }
        ids.removeLast(ids.count - min(ids.count, Int(size) / MemoryLayout<AudioDeviceID>.size))
        return ids.compactMap { id in
            let input = hasStreams(id, scope: kAudioDevicePropertyScopeInput)
            let output = hasStreams(id, scope: kAudioDevicePropertyScopeOutput)
            guard input || output, uint32(id, kAudioDevicePropertyIsHidden) != 1, let name = name(id) else { return nil }
            return AudioDevice(id: id, name: name, hasInput: input, hasOutput: output,
                               kind: kind(transport: uint32(id, kAudioDevicePropertyTransportType) ?? 0))
        }
    }
}
