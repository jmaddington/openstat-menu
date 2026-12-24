import Foundation

/// One short value a module can put in the menu bar. Declared up front (not per sample) so Settings
/// can list every value before anything has been measured; the text arrives in `ModuleDisplay.readings`.
///
/// AIDEV-NOTE: OS-READOUT; `id`s are saved in the user's preferences ("cpu.usage"), so never rename
/// or reuse one. A module's FIRST readout is its headline: what its own item shows as a value.
public struct Readout: Equatable {
    /// Unique within the module, no dots.
    public let id: String
    /// Name in Settings; must make sense on its own, e.g. "CPU temperature".
    public let name: String
    /// Short prefix in the bar when values are labelled by name, e.g. "CPU".
    public let label: String
    /// The widest text this value commonly takes ("88%", not "100%"). Its width is reserved so the
    /// menu bar doesn't shuffle on every tick; a rare wider text just takes more room. nil → use the text's own width (device names and the like).
    public let widest: String?
    /// False when the text identifies itself ("↓ 4.1 MB/s"), so the combined item needs no icon for it.
    public let needsIcon: Bool

    public init(_ id: String, name: String, label: String, widest: String? = nil, needsIcon: Bool = true) {
        self.id = id
        self.name = name
        self.label = label
        self.widest = widest
        self.needsIcon = needsIcon
    }
}

/// Names one readout of one module; stored as "module.readout".
public struct ReadoutKey: Hashable {
    public let moduleID: String
    public let readoutID: String

    public init(_ moduleID: String, _ readoutID: String) {
        self.moduleID = moduleID
        self.readoutID = readoutID
    }

    public init?(string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        self.init(String(parts[0]), String(parts[1]))
    }

    public var string: String { "\(moduleID).\(readoutID)" }
}
