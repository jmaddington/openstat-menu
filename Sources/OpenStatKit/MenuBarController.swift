import AppKit
import SwiftUI

/// Owns one `NSStatusItem` per enabled module, drives sampling on a background scheduler, and
/// applies each module's `ModuleDisplay` to its item (and its popover state) on the main thread.
///
/// AIDEV-NOTE: main-thread class (no actor annotation in v5 mode). All public methods and `apply`
/// run on the main thread; only `MenuBarModule.sample()` runs on the scheduler's background queue.
/// Every item is icon-width (StatusIcon: symbol + level bar); the value is in the tooltip and the
/// dropdown. Click model: LEFT click toggles the module's dropdown; RIGHT (or ctrl) click pops the
/// small menu (About / Settings / Launch at Login / Check for Updates / Quit).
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
    private var welcomeWindow: NSWindow?
    /// Set by the app when it can update itself; adds Settings > Updates and "Check for Updates…".
    public var updates: UpdateModel?

    public init(preferences: Preferences = .shared) {
        self.preferences = preferences
        super.init()
    }

    public func register(_ module: MenuBarModule) {
        modules.append(module)
        states[module.id] = ModuleState(id: module.id, displayName: module.displayName,
                                        symbolName: module.symbolName)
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
            applyButton(to: moduleID)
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
            button.title = ""
            button.imagePosition = .imageOnly
            button.image = StatusIcon.image(symbolName: module.symbolName, level: 0)
            button.toolTip = module.displayName
            button.setAccessibilityLabel(module.displayName)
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
        applyButton(to: id)
    }

    /// Redraw one item's icon + tooltip from its latest state.
    private func applyButton(to id: String) {
        guard let button = items[id]?.button, let state = states[id] else { return }
        button.image = StatusIcon.image(symbolName: state.symbolName, level: state.level)
        let summary = state.title.map { "\(state.displayName): \($0)" } ?? state.displayName
        button.toolTip = summary
        button.setAccessibilityLabel(summary)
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
        // Tell the module someone is looking (enables detail-only work such as the process scan),
        // and sample right away so that detail appears without waiting a full interval.
        modules.first { $0.id == id }?.detailVisibilityChanged(true)
        scheduler.runNow(id: id)
        let view = ModuleDetailView(
            state: state,
            openSettings: { [weak self] in self?.popover?.close(); self?.showSettings() },
            quit: { NSApp.terminate(nil) },
            perform: { [weak self] action in
                // Row click: let the module act, then re-sample so the dropdown shows the result.
                self?.modules.first { $0.id == id }?.perform(action: action)
                self?.scheduler.runNow(id: id)
            },
            updates: updates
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

    // MARK: - Welcome window

    /// Show the first-launch welcome (main thread). `completion` runs after "Get Started" with the
    /// user's choices already applied.
    public func showWelcome() {
        if welcomeWindow == nil {
            let helper = PrivilegedHelper.shared
            let view = WelcomeView(
                items: modules.map { .init(id: $0.id, name: $0.displayName, symbol: $0.symbolName) },
                isEnabled: { [weak self] in self?.items[$0] != nil },
                setEnabled: { [weak self] id, on in self?.setEnabled(on, moduleID: id) },
                helperAvailable: helper.state == .off || helper.state == .needsApproval,
                finish: { [weak self] launchAtLogin, installHelper in
                    self?.welcomeWindow?.close()
                    self?.welcomeWindow = nil
                    if launchAtLogin { LaunchAtLogin.setEnabled(true) }
                    if installHelper { helper.setEnabled(true) }
                    Log.general.info("Welcome finished login=\(launchAtLogin, privacy: .public) helper=\(installHelper, privacy: .public) [OS-CTRL04]")
                }
            )
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.center()
            welcomeWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        welcomeWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    // MARK: - Settings window

    @objc public func showSettings() {
        if settingsWindow == nil {
            let view = SettingsView(
                entries: modules.map { .init(id: $0.id, name: $0.displayName) },
                isEnabled: { [weak self] in self?.items[$0] != nil },
                setEnabled: { [weak self] id, on in self?.setEnabled(on, moduleID: id) },
                updates: updates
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
        let about = NSMenuItem(title: "About OpenStat", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        menu.addItem(.separator())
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
        if let updates {
            let title = updates.availableVersion.map { "Install OpenStat \($0)…" } ?? "Check for Updates…"
            let check = NSMenuItem(title: title, action: #selector(checkForUpdates), keyEquivalent: "")
            check.target = self
            check.isEnabled = updates.canCheck
            menu.addItem(check)
        }
        menu.addItem(.separator())

        menu.addItem(NSMenuItem(title: "Quit OpenStat",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        return menu
    }

    @objc private func checkForUpdates() {
        updates?.check()
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        LaunchAtLogin.setEnabled(!LaunchAtLogin.isEnabled)
    }
}

extension MenuBarController: NSPopoverDelegate {
    public func popoverDidClose(_ notification: Notification) {
        if (notification.object as? NSPopover) === popover {
            if let id = popoverModuleID {
                modules.first { $0.id == id }?.detailVisibilityChanged(false)
            }
            popover = nil
            popoverModuleID = nil
        }
    }
}
