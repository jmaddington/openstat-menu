import AppKit

/// Owns one `NSStatusItem` per registered module, drives sampling on a background scheduler, and
/// applies each module's `ModuleDisplay` to its item on the main thread.
///
/// AIDEV-NOTE: main-thread class (no actor annotation in v5 mode). All public methods and `apply`
/// run on the main thread; only `MenuBarModule.sample()` runs on the scheduler's background queue.
public final class MenuBarController {
    private let statusBar = NSStatusBar.system
    private var items: [String: NSStatusItem] = [:]
    private let scheduler = SamplingScheduler()
    private var modules: [MenuBarModule] = []
    private let preferences: Preferences

    public init(preferences: Preferences = .shared) {
        self.preferences = preferences
    }

    public func register(_ module: MenuBarModule) {
        modules.append(module)
    }

    public func start() {
        // AIDEV-NOTE: OS-CTRL-PREF; only start modules the user hasn't disabled (Preferences).
        for module in modules where preferences.isEnabled(module.id) {
            let item = statusBar.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.title = module.displayName
            item.menu = makeMenu(for: module)
            items[module.id] = item

            scheduler.schedule(id: module.id, interval: module.sampleInterval) { [weak self, weak module] in
                guard let module, let display = module.sample() else { return }
                let moduleID = module.id
                DispatchQueue.main.async {
                    self?.apply(display, to: moduleID)
                }
            }
        }
        Log.general.info("MenuBarController started \(self.items.count, privacy: .public) of \(self.modules.count, privacy: .public) modules [OS-CTRL01]")
    }

    public func stop() {
        scheduler.cancelAll()
        for item in items.values { statusBar.removeStatusItem(item) }
        items.removeAll()
        Log.general.info("MenuBarController stopped [OS-CTRL02]")
    }

    private func apply(_ display: ModuleDisplay, to id: String) {
        guard let button = items[id]?.button else { return }
        if let graph = display.graph {
            let image = GraphRenderer.sparkline(values: graph.values, color: graph.color, size: graph.size)
            image.isTemplate = false
            button.image = image
            button.imagePosition = display.title == nil ? .imageOnly : .imageLeft
        } else {
            button.image = nil
            button.imagePosition = .noImage
        }
        button.title = display.title ?? ""
    }

    private func makeMenu(for module: MenuBarModule) -> NSMenu {
        let menu = NSMenu()
        let header = NSMenuItem(title: module.displayName, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit OpenStat",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        return menu
    }
}
