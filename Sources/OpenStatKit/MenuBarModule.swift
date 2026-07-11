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
    /// Called off the main thread every `sampleInterval`. Return what to show, or nil to skip redraw.
    func sample() -> ModuleDisplay?
}

/// What a module wants shown in its menu-bar item on a given tick.
public struct ModuleDisplay {
    public var title: String?
    public var graph: GraphSpec?
    public init(title: String? = nil, graph: GraphSpec? = nil) {
        self.title = title
        self.graph = graph
    }
}

/// A sparkline to render into the menu-bar item.
public struct GraphSpec {
    /// Normalized samples in 0...1, oldest → newest.
    public var values: [Double]
    public var color: NSColor
    public var size: NSSize
    public init(values: [Double], color: NSColor, size: NSSize = NSSize(width: 36, height: 16)) {
        self.values = values
        self.color = color
        self.size = size
    }
}
