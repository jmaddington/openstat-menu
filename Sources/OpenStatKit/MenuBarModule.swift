import AppKit

/// A metric shown as its own item in the menu bar.
///
/// AIDEV-NOTE: `sample()` is called on a BACKGROUND queue — do the (blocking) sensor reads there.
/// The controller renders/updates the `NSStatusItem` on the main thread. Modules are stateful:
/// they persist across ticks so a reader can keep the previous sample for delta computation.
public protocol MenuBarModule: AnyObject {
    /// Stable identifier, e.g. "cpu".
    var id: String { get }
    /// Human-readable name for menus/settings.
    var displayName: String { get }
    /// Sampling period in seconds.
    var sampleInterval: TimeInterval { get }
    /// SF Symbol drawn in the menu bar.
    var symbolName: String { get }
    /// The short values this module can show in the bar, headline first. Never empty.
    var readouts: [Readout] { get }
    /// Called off the main thread every `sampleInterval`. Return what to show, or nil to skip redraw.
    func sample() -> ModuleDisplay?
    /// Called on the main thread when this module's dropdown opens/closes, so expensive detail-only
    /// work (e.g. the process scan) runs only while someone is looking. Default: no-op.
    func detailVisibilityChanged(_ visible: Bool)
    /// Called on the main thread when the user clicks a row that carries this `actionID`. The
    /// controller re-samples right after, so the dropdown shows the result. Default: no-op.
    func perform(action: String)
}

public extension MenuBarModule {
    func detailVisibilityChanged(_ visible: Bool) {}
    func perform(action: String) {}
}

/// What a module wants shown in its menu-bar item on a given tick.
public struct ModuleDisplay {
    /// Headline value, e.g. "42%". Shown in the dropdown header and the item's tooltip.
    public var title: String?
    /// Menu-bar text for each of the module's `readouts`, by readout id. Leave out what couldn't be
    /// read this tick; the bar shows a dash for it.
    public var readings: [String: String]
    public var graph: GraphSpec?
    /// 0...1 fill of the menu-bar icon's level bar. nil → falls back to the newest graph value.
    public var level: Double?
    /// Breakdown shown in the dropdown (empty → dropdown shows title + graph only).
    public var details: [DetailSection]
    public init(title: String? = nil, readings: [String: String] = [:], graph: GraphSpec? = nil,
                level: Double? = nil, details: [DetailSection] = []) {
        self.title = title
        self.readings = readings
        self.graph = graph
        self.level = level
        self.details = details
    }
}

/// A titled group in a module's dropdown: an optional stacked "share of a whole" bar (with its
/// legend) followed by label/value rows.
public struct DetailSection: Equatable {
    public var title: String?
    public var bar: [BarSegment]
    /// A strip of small vertical meters (e.g. one per CPU core), drawn above the rows.
    public var cells: [MeterCell]
    public var rows: [DetailRow]
    public init(title: String? = nil, bar: [BarSegment] = [], cells: [MeterCell] = [],
                rows: [DetailRow] = []) {
        self.title = title
        self.bar = bar
        self.cells = cells
        self.rows = rows
    }
}

/// One slice of a stacked bar; also rendered as a legend entry (dot, label, value).
public struct BarSegment: Equatable {
    public var label: String
    public var value: String
    /// Share of the bar, 0...1. Segments are drawn in order; any remainder is left as empty track.
    public var fraction: Double
    public var color: NSColor
    public init(_ label: String, _ value: String, fraction: Double, color: NSColor) {
        self.label = label
        self.value = value
        self.fraction = fraction
        self.color = color
    }
}

/// One small vertical meter in a section's `cells` strip.
public struct MeterCell: Equatable {
    /// Fill, 0...1.
    public var fraction: Double
    public var color: NSColor
    public init(fraction: Double, color: NSColor) {
        self.fraction = fraction
        self.color = color
    }
}

/// One label/value line. `fraction` (0...1) adds a thin meter under the line, tinted with `color`;
/// without a fraction, `color` tints a leading dot (nil → no dot).
public struct DetailRow: Equatable {
    public var label: String
    public var value: String
    public var color: NSColor?
    public var fraction: Double?
    /// File whose Finder icon leads the row (an app bundle or executable, for process lists). The
    /// view resolves it on the main thread, so modules stay free of AppKit image work.
    public var iconPath: String?
    /// Non-nil makes the row one choice in a list: true leads it with a checkmark, false leaves the
    /// checkmark's space empty so labels line up.
    public var selected: Bool?
    /// Non-nil makes the row clickable; the id is handed to `MenuBarModule.perform(action:)`.
    public var actionID: String?
    public init(_ label: String, _ value: String, color: NSColor? = nil, fraction: Double? = nil,
                iconPath: String? = nil, selected: Bool? = nil, actionID: String? = nil) {
        self.label = label
        self.value = value
        self.color = color
        self.fraction = fraction
        self.iconPath = iconPath
        self.selected = selected
        self.actionID = actionID
    }
}

/// Recent history for the dropdown's graph (and, via its newest value, the menu-bar level bar).
public struct GraphSpec: Equatable {
    public enum Style: Equatable {
        /// One series as a filled line.
        case area
        /// Two series as bars stacked on each other (values + secondary share the 0...1 scale).
        case stacked
        /// Two series as bars growing up (values) and down (secondary) from a centre line.
        case mirrored
    }
    /// Normalized samples in 0...1, oldest → newest.
    public var values: [Double]
    public var color: NSColor
    /// Second series for `.stacked` / `.mirrored`; same length and scale as `values`.
    public var secondary: [Double]
    public var secondaryColor: NSColor
    public var style: Style
    /// Dot/label/value entries shown under the graph (fractions are ignored).
    public var legend: [BarSegment]
    public init(values: [Double], color: NSColor, secondary: [Double] = [],
                secondaryColor: NSColor = .systemPink, style: Style = .area, legend: [BarSegment] = []) {
        self.values = values
        self.color = color
        self.secondary = secondary
        self.secondaryColor = secondaryColor
        self.style = style
        self.legend = legend
    }
}
