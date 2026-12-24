import AppKit
import SwiftUI

/// Owns the menu-bar items (one per visible module, or a single combined one), drives sampling on a
/// background scheduler, and applies each module's `ModuleDisplay` on the main thread.
///
/// AIDEV-NOTE: main-thread class (no actor annotation in v5 mode). All public methods and `apply`
/// run on the main thread; only `MenuBarModule.sample()` runs on the scheduler's background queue.
/// What is shown comes from `BarSettings`; `rebuild()` makes the bar match it after any change.
/// Click model: LEFT click toggles a module's dropdown (in the combined item: that of the value
/// under the pointer, with tabs for the rest); RIGHT (or ctrl) click pops the small menu (About /
/// Settings / Launch at Login / Check for Updates / Quit).
public final class MenuBarController: NSObject {
    private static let combinedID = "combined"

    private let statusBar = NSStatusBar.system
    /// Separate items by module id.
    private var items: [String: NSStatusItem] = [:]
    private var combinedItem: NSStatusItem?
    private var combinedSegments: [BarStrip.Segment] = []
    private var states: [String: ModuleState] = [:]
    private let scheduler = SamplingScheduler()
    private var sampledIDs: Set<String> = []
    private var modules: [MenuBarModule] = []
    private let settings: BarSettings
    private var popover: NSPopover?
    private var popoverModuleID: String?
    private var popoverTabs: DetailTabs?
    /// Watch for reasons to close the open dropdown (see `watchForDismissal`).
    private var dismissMonitors: [Any] = []
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    /// Set by the app when it can update itself; adds Settings > Updates and "Check for Updates…".
    public var updates: UpdateModel?

    public init(preferences: Preferences = .shared) {
        settings = BarSettings(preferences: preferences)
        super.init()
    }

    public func register(_ module: MenuBarModule) {
        modules.append(module)
        states[module.id] = ModuleState(id: module.id, displayName: module.displayName,
                                        symbolName: module.symbolName)
        settings.add(.init(id: module.id, name: module.displayName, symbolName: module.symbolName,
                           readouts: module.readouts))
    }

    public func start() {
        settings.onChange = { [weak self] in self?.rebuild() }
        rebuild()
        Log.general.info("MenuBarController started mode=\(self.settings.mode.rawValue, privacy: .public) sampling \(self.sampledIDs.count, privacy: .public) of \(self.modules.count, privacy: .public) modules [OS-CTRL01]")
    }

    public func stop() {
        settings.onChange = {}
        scheduler.cancelAll()
        sampledIDs.removeAll()
        popover?.close()
        for item in items.values { statusBar.removeStatusItem(item) }
        items.removeAll()
        if let combinedItem { statusBar.removeStatusItem(combinedItem) }
        combinedItem = nil
        Log.general.info("MenuBarController stopped [OS-CTRL02]")
    }

    // MARK: - Item lifecycle

    /// Make the menu bar match `settings`: add and remove items, restyle the rest, and sample
    /// exactly the modules something on screen needs.
    private func rebuild() {
        let combined = settings.mode == .combined
        let wanted = combined ? [] : settings.visibleModuleIDs

        // A dropdown whose item is going away would be left pointing at nothing.
        if let id = popoverModuleID, (popoverTabs != nil) != combined || (!combined && !wanted.contains(id)) {
            popover?.close()
        }
        // Add before removing, so the app always has at least one item.
        for id in wanted where items[id] == nil { items[id] = makeItem(id: id) }
        if combined, combinedItem == nil {
            combinedSegments = []
            combinedItem = makeItem(id: Self.combinedID)
        }
        for id in items.keys where !wanted.contains(id) {
            if let item = items.removeValue(forKey: id) { remove(item) }
        }
        if !combined, let item = combinedItem {
            remove(item)
            combinedItem = nil
        }

        updateSampling()
        for id in items.keys { applyButton(to: id) }
        applyCombined()
        Log.general.info("Menu bar rebuilt mode=\(self.settings.mode.rawValue, privacy: .public) items=\(self.items.count, privacy: .public) [OS-CTRL03]")
    }

    private func makeItem(id: String) -> NSStatusItem {
        let item = statusBar.statusItem(withLength: NSStatusItem.variableLength)
        // AIDEV-NOTE: OS-CTRL-AUTOSAVE; autosaveName makes macOS remember each item's position
        // (incl. user cmd-drags) across relaunch, and `remove` keeps it across hide/show, so we
        // never reorder items manually.
        item.autosaveName = "openstat.\(id)"
        if let button = item.button {
            button.title = ""
            button.imagePosition = .imageOnly
            button.identifier = NSUserInterfaceItemIdentifier(id)
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        return item
    }

    /// AIDEV-NOTE: OS-CTRL-POSITION; removeStatusItem deletes the autosaved position (seen on macOS
    /// 27), so put it back: the user's arrangement must survive hiding an item or switching modes.
    private func remove(_ item: NSStatusItem) {
        let key = "NSStatusItem Preferred Position \(item.autosaveName ?? "")"
        let position = UserDefaults.standard.object(forKey: key)
        statusBar.removeStatusItem(item)
        if let position { UserDefaults.standard.set(position, forKey: key) }
    }

    /// Start and stop module timers so that only modules in the bar or in the open dropdown run. A
    /// module that starts is sampled at once: its value shows without waiting a full interval.
    private func updateSampling() {
        var needed = Set(items.keys)
        if combinedItem != nil { needed.formUnion(settings.visibleReadouts.map(\.module.id)) }
        if let popoverModuleID { needed.insert(popoverModuleID) }

        for id in sampledIDs.subtracting(needed) { scheduler.cancel(id: id) }
        for module in modules where needed.contains(module.id) && !sampledIDs.contains(module.id) {
            scheduler.schedule(id: module.id, interval: module.sampleInterval) { [weak self, weak module] in
                guard let module, let display = module.sample() else { return }
                let moduleID = module.id
                DispatchQueue.main.async {
                    self?.apply(display, to: moduleID)
                }
            }
            scheduler.runNow(id: module.id)
        }
        sampledIDs = needed
    }

    // MARK: - Rendering

    private func apply(_ display: ModuleDisplay, to id: String) {
        states[id]?.update(with: display)
        applyButton(to: id)
        applyCombined()
    }

    /// Redraw one module's own item and its tooltip from its latest state.
    private func applyButton(to id: String) {
        guard let button = items[id]?.button, let state = states[id],
              let headline = modules.first(where: { $0.id == id })?.readouts.first else { return }
        let style = settings.style(for: id)
        if style == .icon {
            button.image = StatusIcon.image(symbolName: state.symbolName, level: state.level)
        } else {
            button.image = BarStrip.image([BarStrip.Segment(
                moduleID: id, symbolName: style == .iconAndValue ? state.symbolName : nil,
                text: state.readings[headline.id] ?? BarStrip.missing, widest: headline.widest)])
        }
        let summary = state.title.map { "\(state.displayName): \($0)" } ?? state.displayName
        button.toolTip = summary
        button.setAccessibilityLabel(summary)
    }

    /// Redraw the combined item if anything it shows has changed.
    private func applyCombined() {
        guard let button = combinedItem?.button else { return }
        let choices = settings.visibleReadouts
        func reading(_ key: ReadoutKey) -> String? { states[key.moduleID]?.readings[key.readoutID] }
        let segments = BarStrip.segments(for: choices, labels: settings.labels, reading: reading)
        guard segments != combinedSegments else { return }
        combinedSegments = segments
        button.image = BarStrip.image(segments)
        let lines = choices.map { "\($0.readout.name): \(reading($0.key) ?? BarStrip.missing)" }
        button.toolTip = lines.joined(separator: "\n")
        button.setAccessibilityLabel("OpenStat, " + lines.joined(separator: ", "))
    }

    // MARK: - Clicks

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        guard let id = sender.identifier?.rawValue,
              let item = id == Self.combinedID ? combinedItem : items[id] else { return }
        let event = NSApp.currentEvent
        let isSecondary = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if isSecondary {
            popover?.close()
            // AIDEV-NOTE: attach the menu only for this click; a permanently-set item.menu would
            // swallow left clicks and the popover could never open.
            item.menu = makeMenu()
            sender.performClick(nil)
            item.menu = nil
        } else if id == Self.combinedID {
            let (moduleID, rect) = combinedTarget(in: sender)
            if let moduleID { togglePopover(for: moduleID, relativeTo: rect, of: sender, tabs: true) }
        } else {
            togglePopover(for: id, relativeTo: sender.bounds, of: sender, tabs: false)
        }
    }

    /// Which module's value was clicked in the combined item, and where that value is. Anything but
    /// a real mouse click (VoiceOver, for one) gets the first value.
    ///
    /// AIDEV-NOTE: OS-CTRL-CLICK; use the pointer's position, not `event.locationInWindow`: macOS 27
    /// draws status items in another process and hands us an event placed at the item's centre.
    private func combinedTarget(in button: NSStatusBarButton) -> (String?, NSRect) {
        let spans = BarStrip.spans(combinedSegments)
        let origin = (button.bounds.width - (button.image?.size.width ?? 0)) / 2   // the image is centred
        var index = spans.indices.first
        if let window = button.window {
            let pointer = button.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            if button.bounds.insetBy(dx: 0, dy: -8).contains(pointer) {
                index = BarStrip.index(at: pointer.x - origin, in: spans)
            }
        }
        guard let index else { return (nil, button.bounds) }
        let span = spans[index]
        return (combinedSegments[index].moduleID,
                NSRect(x: origin + span.lowerBound, y: button.bounds.minY,
                       width: span.upperBound - span.lowerBound, height: button.bounds.height))
    }

    /// `tabs`: add a strip for switching to any other module (the combined item's dropdown).
    private func togglePopover(for id: String, relativeTo rect: NSRect, of button: NSStatusBarButton, tabs: Bool) {
        if let popover, popover.isShown {
            let wasSame = popoverModuleID == id
            popover.close()
            if wasSame { return }
        }
        guard states[id] != nil else { return }
        let model = DetailTabs(states: modules.compactMap { states[$0.id] }, selectedID: id)
        model.onSelect = { [weak self] in self?.lookAt($0) }
        let view = DetailPanel(
            tabs: model,
            showsTabs: tabs,
            openSettings: { [weak self] in self?.popover?.close(); self?.showSettings() },
            quit: { NSApp.terminate(nil) },
            perform: { [weak self] action in
                // Row click: let the module act, then re-sample so the dropdown shows the result.
                guard let self, let id = self.popoverModuleID else { return }
                self.modules.first { $0.id == id }?.perform(action: action)
                self.scheduler.runNow(id: id)
            },
            updates: updates
        )
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = .preferredContentSize
        let popover = NSPopover()
        popover.behavior = .applicationDefined   // closed by watchForDismissal
        popover.animates = false
        popover.contentViewController = hosting
        popover.delegate = self
        self.popover = popover
        popoverTabs = tabs ? model : nil
        lookAt(id)
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: rect, of: button, preferredEdge: .minY)
        watchForDismissal()
    }

    /// Close the dropdown on a click elsewhere, Esc, or a switch to another app.
    ///
    /// AIDEV-NOTE: OS-CTRL-DISMISS; does the job of `.transient` by hand. A transient popover also
    /// reacts to clicks on our own items: on macOS 27 it then either swallowed the click (another
    /// value didn't open) or closed just before the click's action, which opened it again. Clicks on
    /// our items are left to `statusItemClicked` alone.
    private func watchForDismissal() {
        stopWatchingForDismissal()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let elsewhere = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            self?.dismissUnlessOnOwnItem()
        }
        let inApp = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown)) { [weak self] event in
            guard let self, let popover = self.popover else { return event }
            if event.type == .keyDown {
                guard event.keyCode == 53 else { return event }   // Esc
                popover.close()
                return nil
            }
            if event.window !== popover.contentViewController?.view.window { self.dismissUnlessOnOwnItem() }
            return event
        }
        dismissMonitors = [elsewhere, inApp].compactMap { $0 }
        NotificationCenter.default.addObserver(self, selector: #selector(appResignedActive),
                                               name: NSApplication.didResignActiveNotification, object: nil)
    }

    private func stopWatchingForDismissal() {
        dismissMonitors.forEach(NSEvent.removeMonitor)
        dismissMonitors = []
        NotificationCenter.default.removeObserver(self, name: NSApplication.didResignActiveNotification, object: nil)
    }

    @objc private func appResignedActive() {
        // With a button down this may be a click on one of our items; otherwise it's an app switch.
        if NSEvent.pressedMouseButtons == 0 { popover?.close() } else { dismissUnlessOnOwnItem() }
    }

    private func dismissUnlessOnOwnItem() {
        let own = (Array(items.values) + [combinedItem].compactMap { $0 }).compactMap { $0.button?.window?.frame }
        if !own.contains(where: { $0.contains(NSEvent.mouseLocation) }) { popover?.close() }
    }

    /// Record which module the open dropdown shows (nil = closed). The module is told someone is
    /// looking, which enables detail-only work such as the process scan, and is sampled right away
    /// so that detail appears without waiting a full interval.
    private func lookAt(_ id: String?) {
        guard id != popoverModuleID else { return }
        let previous = popoverModuleID
        popoverModuleID = id
        modules.first { $0.id == previous }?.detailVisibilityChanged(false)
        modules.first { $0.id == id }?.detailVisibilityChanged(true)
        let wasSampled = id.map(sampledIDs.contains) ?? false
        updateSampling()   // samples a module that wasn't running yet
        if let id, wasSampled { scheduler.runNow(id: id) }
    }

    // MARK: - Welcome window

    /// Show the first-launch welcome (main thread). `completion` runs after "Get Started" with the
    /// user's choices already applied.
    public func showWelcome() {
        if welcomeWindow == nil {
            let helper = PrivilegedHelper.shared
            let view = WelcomeView(
                items: modules.map { .init(id: $0.id, name: $0.displayName, symbol: $0.symbolName) },
                isEnabled: { [settings] in settings.isVisible($0) },
                setEnabled: { [settings] id, on in
                    // The welcome's chips are separate items; picking one leaves the combined view.
                    if settings.mode == .combined { settings.setMode(.separate) }
                    settings.setEnabled(on, moduleID: id)
                },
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
            let hosting = NSHostingController(rootView: SettingsView(bar: settings, updates: updates))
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
            popover = nil
            popoverTabs = nil
            stopWatchingForDismissal()
            lookAt(nil)
        }
    }
}
