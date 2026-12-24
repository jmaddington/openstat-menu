import AppKit
import Combine

/// Latest display for one module, observed by its SwiftUI detail popover.
///
/// AIDEV-NOTE: OS-STATE; mutate ONLY on the main thread (MenuBarController.apply does). The popover
/// re-renders from this, so it stays live while open without the module knowing about any UI.
public final class ModuleState: ObservableObject {
    public let id: String
    public let displayName: String
    public let symbolName: String
    /// 0...1 fill of the menu-bar icon's level bar.
    @Published public private(set) var level: Double = 0
    @Published public private(set) var title: String?
    /// Latest menu-bar text by readout id (see `Readout`).
    @Published public private(set) var readings: [String: String] = [:]
    @Published public private(set) var graphValues: [Double] = []
    @Published public private(set) var graphColor: NSColor = .controlAccentColor
    /// The full latest graph (series, style, legend); graphValues/graphColor mirror its first series.
    @Published public private(set) var graph: GraphSpec?
    @Published public private(set) var details: [DetailSection] = []
    /// True once the first real sample has landed (modules skip their baseline tick).
    @Published public private(set) var hasSample = false

    public init(id: String, displayName: String, symbolName: String = "gauge.medium") {
        self.id = id
        self.displayName = displayName
        self.symbolName = symbolName
    }

    public func update(with display: ModuleDisplay) {
        title = display.title
        readings = display.readings
        if let graph = display.graph {
            self.graph = graph
            graphValues = graph.values
            graphColor = graph.color
        }
        if let explicit = display.level ?? display.graph?.values.last {
            level = min(1, max(0, explicit))
        }
        details = display.details
        hasSample = true
    }
}
