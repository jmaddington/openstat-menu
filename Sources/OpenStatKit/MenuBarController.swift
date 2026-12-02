import AppKit
import SwiftUI

/// Owns one `NSStatusItem` per enabled module, drives sampling on a background scheduler, and
/// applies each module's `ModuleDisplay` to its item (and its popover state) on the main thread.
///
/// AIDEV-NOTE: main-thread class (no actor annotation in v5 mode). All public methods and `apply`
/// run on the main thread; only `MenuBarModule.sample()` runs on the scheduler's background queue.
/// Click model: LEFT click toggles the module's detail popover; RIGHT (or ctrl) click pops the
/// small menu (Settings / Launch at Login / Quit).
public final class MenuBarController: NSObject {
    private let statusBar = NSStatusBar.system
    private var items: [String: NSStatusItem] = [:]
    private var states: [String: ModuleState] = [:]
    private let scheduler = SamplingScheduler()
    private var modules: [MenuBarModule] = []
    private let preferences: Preferences
    private var popover: NSPopover?
    private var popoverModuleID: String?
    private var settingsWindow: NSWindow?

    public init(preferences: Preferences = .shared) {
        self.preferences = preferences
        super.init()
    }

    public func register(_ module: MenuBarModule) {
        modules.append(module)
        states[module.id] = ModuleState(id: module.id, displayName: module.displayName)
    }

    public func start() {
        // AIDEV-NOTE: OS-CTRL-PREF; only start modules the user hasn't disabled (Preferences).
        // If every module is disabled (e.g. hand-edited defaults) show all, so the app stays reachable.
        let anyEnabled = modules.contains { preferences.isEnabled($0.id) }
        for module in modules where !anyEnabled || preferences.isEnabled(module.id) {
            show(module)
        }
        Log.general.info("MenuBarController started \(self.items.count, privacy: .public) of \(self.modules.count, privacy: .public) modules [OS-CTRL01]")
    }

    public func stop() {
        scheduler.cancelAll()
        popover?.close()
        for item in items.values { statusBar.removeStatusItem(item) }
        items.removeAll()
        Log.general.info("MenuBarController stopped [OS-CTRL02]")
    }

    /// Show or hide a module's menu-bar item at runtime and persist the choice.
    public func setEnabled(_ enabled: Bool, moduleID: String) {
        preferences.setEnabled(enabled, for: moduleID)
        guard let module = modules.first(where: { $0.id == moduleID }) else { return }
        if enabled {
            guard items[moduleID] == nil else { return }
            show(module)
            // Repaint immediately from the last sample instead of waiting a full interval.
            if let state = states[moduleID], state.hasSample {
                applyButton(title: state.title, values: state.graphValues, color: state.graphColor, to: moduleID)
            }
        } else {
            hide(moduleID)
        }
        Log.general.info("Module \(moduleID, privacy: .public) enabled=\(enabled, privacy: .public) [OS-CTRL03]")
    }

    // MARK: - Item lifecycle

    private func show(_ module: MenuBarModule) {
        let item = statusBar.statusItem(withLength: NSStatusItem.variableLength)
        // AIDEV-NOTE: OS-CTRL-AUTOSAVE; autosaveName makes macOS remember each item's position
        // (incl. user cmd-drags) across hide/show and relaunch, so we never reorder items manually.
        item.autosaveName = "openstat.\(module.id)"
        if let button = item.button {
            button.title = module.displayName
            button.identifier = NSUserInterfaceItemIdentifier(module.id)
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        items[module.id] = item

        scheduler.schedule(id: module.id, interval: module.sampleInterval) { [weak self, weak module] in
            guard let module, let display = module.sample() else { return }
            let moduleID = module.id
            DispatchQueue.main.async {
                self?.apply(display, to: moduleID)
            }
        }
    }

    private func hide(_ moduleID: String) {
        scheduler.cancel(id: moduleID)
        if popoverModuleID == moduleID { popover?.close() }
        if let item = items.removeValue(forKey: moduleID) {
            statusBar.removeStatusItem(item)
        }
    }

    // MARK: - Rendering

    private func apply(_ display: ModuleDisplay, to id: String) {
        states[id]?.update(with: display)
        applyButton(title: display.title, values: display.graph?.values, color: display.graph?.color,
                    size: display.graph?.size ?? NSSize(width: 36, height: 16), to: id)
    }

    private func applyButton(title: String?, values: [Double]?, color: NSColor?,
                             size: NSSize = NSSize(width: 36, height: 16), to id: String) {
        guard let button = items[id]?.button else { return }
        if let values, let color, !values.isEmpty {
            let image = GraphRenderer.sparkline(values: values, color: color, size: size)
            image.isTemplate = false
            button.image = image
            button.imagePosition = title == nil ? .imageOnly : .imageLeft
        } else {
            button.image = nil
            button.imagePosition = .noImage
        }
        button.title = title ?? ""
    }

    // MARK: - Clicks

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        guard let id = sender.identifier?.rawValue, let item = items[id] else { return }
        let event = NSApp.currentEvent
        let isSecondary = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if isSecondary {
            popover?.close()
            // AIDEV-NOTE: attach the menu only for this click; a permanently-set item.menu would
            // swallow left clicks and the popover could never open.
            item.menu = makeMenu()
            sender.performClick(nil)
            item.menu = nil
        } else {
            togglePopover(for: id, relativeTo: sender)
        }
    }

    private func togglePopover(for id: String, relativeTo button: NSStatusBarButton) {
        if let popover, popover.isShown {
            let wasSame = popoverModuleID == id
            popover.close()
            if wasSame { return }
        }
        guard let state = states[id] else { return }
        let view = ModuleDetailView(
            state: state,
            openSettings: { [weak self] in self?.popover?.close(); self?.showSettings() },
            quit: { NSApp.terminate(nil) }
        )
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = .preferredContentSize
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = hosting
        popover.delegate = self
        self.popover = popover
        popoverModuleID = id
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    // MARK: - Settings window

    @objc public func showSettings() {
        if settingsWindow == nil {
            let view = SettingsView(
                entries: modules.map { .init(id: $0.id, name: $0.displayName) },
                isEnabled: { [weak self] in self?.items[$0] != nil },
                setEnabled: { [weak self] id, on in self?.setEnabled(on, moduleID: id) }
            )
            let hosting = NSHostingController(rootView: view)
            let window = NSWindow(contentViewController: hosting)
            window.title = "OpenStat Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        // AIDEV-NOTE: OS-CTRL-LOGIN; menu is rebuilt per right-click so the checkmark is always fresh.
        let launchItem = NSMenuItem(title: "Launch at Login",
                                    action: #selector(toggleLaunchAtLogin(_:)),
                                    keyEquivalent: "")
        launchItem.target = self
        launchItem.state = LaunchAtLogin.isEnabled ? .on : .off
        menu.addItem(launchItem)
        menu.addItem(.separator())

        menu.addItem(NSMenuItem(title: "Quit OpenStat",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        return menu
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        LaunchAtLogin.setEnabled(!LaunchAtLogin.isEnabled)
    }
}

extension MenuBarController: NSPopoverDelegate {
    public func popoverDidClose(_ notification: Notification) {
        if (notification.object as? NSPopover) === popover {
            popover = nil
            popoverModuleID = nil
        }
    }
}
