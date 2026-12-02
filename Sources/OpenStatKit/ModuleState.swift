import AppKit
import Combine

/// Latest display for one module, observed by its SwiftUI detail popover.
///
/// AIDEV-NOTE: OS-STATE; mutate ONLY on the main thread (MenuBarController.apply does). The popover
/// re-renders from this, so it stays live while open without the module knowing about any UI.
public final class ModuleState: ObservableObject {
    public let id: String
    public let displayName: String
    @Published public private(set) var title: String?
    @Published public private(set) var graphValues: [Double] = []
    @Published public private(set) var graphColor: NSColor = .controlAccentColor
    @Published public private(set) var details: [DetailSection] = []
    /// True once the first real sample has landed (modules skip their baseline tick).
    @Published public private(set) var hasSample = false

    public init(id: String, displayName: String) {
        self.id = id
        self.displayName = displayName
    }

    public func update(with display: ModuleDisplay) {
        title = display.title
        if let graph = display.graph {
            graphValues = graph.values
            graphColor = graph.color
        }
        details = display.details
        hasSample = true
    }
}
