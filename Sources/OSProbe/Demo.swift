import AppKit
import OpenStatKit

/// Made-up but plausible readings for every module, so `OSProbe --demo --snapshot DIR` renders
/// screenshots (README, website) that contain nothing from the machine they were made on.
///
/// AIDEV-NOTE: OS-DEMO; keep in step with what each module really emits (sections, colors, labels)
/// — these are hand-written ModuleDisplays, not module output. Icons use apps every Mac has.
enum Demo {
    /// Deterministic wobble in 0...1 around `base`.
    private static func wave(_ n: Int, base: Double, swing: Double, seed: Double) -> [Double] {
        (0..<n).map { i in
            let x = Double(i)
            let v = base + swing * (0.55 * sin(x / 4.3 + seed) + 0.3 * sin(x / 1.7 + seed * 2) + 0.15 * sin(x * 1.3 + seed * 5))
            return min(1, max(0, v))
        }
    }

    private static func process(_ name: String, _ value: String, _ path: String) -> DetailRow {
        DetailRow(name, value, iconPath: path)
    }

    static func states() -> [ModuleState] {
        let safari = "/Applications/Safari.app", xcode = "/Applications/Xcode.app"
        let music = "/System/Applications/Music.app", mail = "/System/Applications/Mail.app"
        let photos = "/System/Applications/Photos.app", terminal = "/System/Applications/Utilities/Terminal.app"

        let cpu = ModuleDisplay(
            title: "34%", readings: ["usage": "34%", "load": "3.12"],
            graph: GraphSpec(values: wave(60, base: 0.24, swing: 0.16, seed: 1), color: .systemBlue,
                             secondary: wave(60, base: 0.09, swing: 0.05, seed: 3), secondaryColor: .systemRed,
                             style: .stacked, legend: [
                                BarSegment("User", "25%", fraction: 0, color: .systemBlue),
                                BarSegment("System", "9%", fraction: 0, color: .systemRed)]),
            level: 0.34,
            details: [
                DetailSection(title: "2 efficiency · 8 performance", cells:
                    [0.82, 0.74].map { MeterCell(fraction: $0, color: .systemTeal) }
                    + [0.61, 0.48, 0.37, 0.22, 0.31, 0.12, 0.08, 0.05].map { MeterCell(fraction: $0, color: .systemBlue) }),
                DetailSection(title: "Top processes", rows: [
                    process("Xcode", "112%", xcode), process("Safari", "38%", safari),
                    process("Photos", "21%", photos), process("Music", "6.4%", music),
                    process("Terminal", "2.1%", terminal)]),
                DetailSection(rows: [DetailRow("Load average", "3.12  2.84  2.51"), DetailRow("Uptime", "6d 4h"),
                                     DetailRow("Thermal pressure", "Normal", color: .systemGreen)]),
            ])

        let gpu = ModuleDisplay(
            title: "41%", readings: ["usage": "41%"],
            graph: GraphSpec(values: wave(60, base: 0.38, swing: 0.25, seed: 7), color: .systemPurple),
            details: [DetailSection(title: "Last 2 minutes", rows: [DetailRow("Peak", "78%"), DetailRow("Average", "36%")])])

        let sensors = ModuleDisplay(
            title: "58°C", readings: ["cpu": "58°", "gpu": "54°", "soc": "63°", "battery": "33°", "ssd": "41°"],
            graph: GraphSpec(values: wave(60, base: 0.45, swing: 0.08, seed: 2), color: .systemGreen),
            details: [DetailSection(title: "Average · hottest sensor", rows: [
                DetailRow("CPU", "58° · max 66°", color: .systemGreen, fraction: 0.42),
                DetailRow("GPU", "54° · max 61°", color: .systemGreen, fraction: 0.38),
                DetailRow("SoC", "63° · max 71°", color: .systemOrange, fraction: 0.48),
                DetailRow("Battery", "33° · max 34°", color: .systemGreen, fraction: 0.14),
                DetailRow("SSD", "41° · max 44°", color: .systemGreen, fraction: 0.23)])])

        let memory = ModuleDisplay(
            title: "62%", readings: ["percent": "62%", "used": "19.8 GB", "free": "12.2 GB", "pressure": "Normal"],
            graph: GraphSpec(values: wave(60, base: 0.6, swing: 0.04, seed: 4), color: .systemGreen),
            details: [
                DetailSection(title: "19.8 GB of 32 GB", bar: [
                    BarSegment("App", "13.6 GB", fraction: 0.425, color: .systemBlue),
                    BarSegment("Wired", "3.1 GB", fraction: 0.097, color: .systemOrange),
                    BarSegment("Compressed", "3.1 GB", fraction: 0.097, color: .systemPurple),
                    BarSegment("Free", "12.2 GB", fraction: 0, color: .tertiaryLabelColor)],
                    rows: [DetailRow("Pressure", "Normal", color: .systemGreen)]),
                DetailSection(rows: [DetailRow("Swap", "512 MB of 2 GB", color: .systemBlue, fraction: 0.25)]),
                DetailSection(title: "Top processes", rows: [
                    process("Xcode", "4.2 GB", xcode), process("Safari", "2.8 GB", safari),
                    process("Photos", "1.6 GB", photos), process("Mail", "640 MB", mail),
                    process("Music", "410 MB", music)]),
            ])

        let network = ModuleDisplay(
            title: "4.7 MB/s", readings: ["total": "4.7 MB/s", "down": "↓ 4.1 MB/s", "up": "↑ 620 KB/s"],
            graph: GraphSpec(values: wave(60, base: 0.18, swing: 0.14, seed: 6), color: .systemIndigo,
                             secondary: wave(60, base: 0.5, swing: 0.35, seed: 9), secondaryColor: .systemTeal,
                             style: .mirrored, legend: [
                                BarSegment("Upload", "620 KB/s", fraction: 0, color: .systemIndigo),
                                BarSegment("Download", "4.1 MB/s", fraction: 0, color: .systemTeal)]),
            level: 0.55,
            details: [DetailSection(rows: [
                DetailRow("Interface", "Wi-Fi (en0)"), DetailRow("IP address", "192.168.1.24"),
                DetailRow("Peak, last 2 min", "↓ 7.8 MB/s  ↑ 1.1 MB/s")])])

        let disk = ModuleDisplay(
            title: "412 GB free", readings: ["free": "412 GB free", "read": "R 38 MB/s", "write": "W 12 MB/s"],
            graph: GraphSpec(values: wave(60, base: 0.3, swing: 0.3, seed: 8), color: .systemTeal,
                             secondary: wave(60, base: 0.22, swing: 0.2, seed: 5), secondaryColor: .systemPurple,
                             style: .mirrored, legend: [
                                BarSegment("Read", "38 MB/s", fraction: 0, color: .systemTeal),
                                BarSegment("Write", "12 MB/s", fraction: 0, color: .systemPurple)]),
            level: 0.59,
            details: [DetailSection(title: "3 volumes", rows: [
                DetailRow("Macintosh HD", "412 GB free of 1.0 TB", color: .systemBlue, fraction: 0.59),
                DetailRow("Backup", "310 GB free of 4.0 TB", color: .systemRed, fraction: 0.92),
                DetailRow("Photos SSD", "380 GB free of 2.0 TB", color: .systemOrange, fraction: 0.81)]),
                DetailSection(title: "Drive health", rows: [
                    DetailRow("Health", "Good", color: .systemGreen),
                    DetailRow("Life remaining", "97%", color: .systemGreen, fraction: 0.97),
                    DetailRow("Temperature", "34°"),
                    DetailRow("Written", "21 TB"),
                    DetailRow("Powered on", "212 days")])])

        let sound = ModuleDisplay(
            title: "45%", readings: ["volume": "45%", "output": "MacBook Pro Speakers", "input": "MacBook Pro Microphone"], level: 0.45,
            details: [
                DetailSection(rows: [DetailRow("Volume", "45%", color: .systemBlue, fraction: 0.45)]),
                DetailSection(title: "Output", rows: [
                    DetailRow("AirPods Pro", "Bluetooth", selected: false, actionID: "output:1"),
                    DetailRow("MacBook Pro Speakers", "Built-in", selected: true, actionID: "output:2"),
                    DetailRow("Studio Display Speakers", "USB", selected: false, actionID: "output:3")]),
                DetailSection(title: "Input", rows: [
                    DetailRow("AirPods Pro", "Bluetooth", selected: false, actionID: "input:1"),
                    DetailRow("MacBook Pro Microphone", "Built-in", selected: true, actionID: "input:4"),
                    DetailRow("Studio Display Microphone", "USB", selected: false, actionID: "input:5")]),
            ])

        let all: [(String, String, String, ModuleDisplay)] = [
            ("cpu", "CPU", "cpu", cpu), ("gpu", "GPU", "square.stack.3d.up", gpu),
            ("sensors", "Temperature", "thermometer.medium", sensors), ("memory", "Memory", "memorychip", memory),
            ("network", "Network", "arrow.up.arrow.down", network), ("disk", "Disk", "internaldrive", disk),
            ("sound", "Sound", "speaker.wave.2", sound),
        ]
        return all.map { id, name, symbol, display in
            let state = ModuleState(id: id, displayName: name, symbolName: symbol)
            state.update(with: display)
            return state
        }
    }
}
