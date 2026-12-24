import AppKit
import SwiftUI

/// Renders a module's detail popover to PNG without a menu bar or window — used by `OSProbe
/// --snapshot DIR` to eyeball popover layout headlessly (CI, full-screen dev box, screenshots).
///
/// AIDEV-NOTE: OS-SNAPSHOT; must run on the main thread (ImageRenderer is main-actor). Draws on an
/// opaque window-background color since a popover's vibrancy doesn't exist offscreen; the view swaps
/// its AppKit-backed controls for static stand-ins (`interactive: false`).
@MainActor
public enum DetailSnapshot {
    public static func png(for state: ModuleState, dark: Bool, scale: CGFloat = 2) -> Data? {
        render(ModuleDetailView(state: state, openSettings: {}, quit: {}, interactive: false),
               dark: dark, scale: scale)
    }

    private static func render(_ content: some View, dark: Bool, scale: CGFloat) -> Data? {
        let view = content
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        var image: NSImage?
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            image = renderer.nsImage
        }
        guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }

    /// The combined item's dropdown: the same detail under a strip of tabs.
    public static func combinedPNG(for states: [ModuleState], selectedID: String, dark: Bool,
                                   scale: CGFloat = 2) -> Data? {
        render(DetailPanel(tabs: DetailTabs(states: states, selectedID: selectedID), showsTabs: true,
                           openSettings: {}, quit: {}, interactive: false), dark: dark, scale: scale)
    }

    /// The menu bar as it would look with every module's own item in `style`.
    public static func menuBarPNG(for states: [ModuleState], modules: [MenuBarModule], style: BarStyle = .icon,
                                  dark: Bool, scale: CGFloat = 2) -> Data? {
        strip(states.map { state in
            let headline = modules.first { $0.id == state.id }?.readouts.first
            guard style != .icon, let headline else {
                return StatusIcon.image(symbolName: state.symbolName, level: state.level)
            }
            return BarStrip.image([BarStrip.Segment(
                moduleID: state.id, symbolName: style == .iconAndValue ? state.symbolName : nil,
                text: state.readings[headline.id] ?? BarStrip.missing, widest: headline.widest)])
        }, dark: dark, scale: scale)
    }

    /// The combined item showing `readouts` ("cpu.usage", ...; nil = the default set).
    public static func combinedBarPNG(for states: [ModuleState], modules: [MenuBarModule], readouts: [String]? = nil,
                                      labels: BarLabels, dark: Bool, scale: CGFloat = 2) -> Data? {
        let segments = barSettings(modules, readouts: readouts).visibleReadouts
        return strip([BarStrip.image(BarStrip.segments(for: segments, labels: labels) { key in
            states.first { $0.id == key.moduleID }?.readings[key.readoutID]
        })], dark: dark, scale: scale)
    }

    /// The Settings window's Menu Bar pane in either mode. Real controls, so this goes through an
    /// offscreen window (ImageRenderer can't draw them).
    public static func settingsPNG(modules: [MenuBarModule], mode: BarMode, dark: Bool) -> Data? {
        let settings = barSettings(modules, readouts: nil)
        settings.setMode(mode)
        let hosting = NSHostingView(rootView: SettingsView(bar: settings, updates: nil))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: hosting.fittingSize), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        // Grouped forms lay out lazily; give them a moment.
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        window.setContentSize(hosting.fittingSize)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    /// A settings model that resolves readouts exactly as the app does, over a suite that is never
    /// the user's own preferences.
    private static func barSettings(_ modules: [MenuBarModule], readouts: [String]?) -> BarSettings {
        let suite = "openstat.snapshot"
        let defaults = UserDefaults(suiteName: suite)!   // nil only for the app's own domain
        defaults.removePersistentDomain(forName: suite)
        let preferences = Preferences(defaults: defaults)
        if let readouts { preferences.combinedReadouts = readouts }
        let settings = BarSettings(preferences: preferences)
        for module in modules {
            settings.add(.init(id: module.id, name: module.displayName, symbolName: module.symbolName,
                               readouts: module.readouts))
        }
        return settings
    }

    /// Template images side by side on a bar-like background, tinted the way the menu bar would.
    private static func strip(_ images: [NSImage], dark: Bool, scale: CGFloat) -> Data? {
        let pad: CGFloat = 9, gap: CGFloat = 14, height: CGFloat = 24
        let width = pad * 2 + images.reduce(0) { $0 + $1.size.width } + CGFloat(max(0, images.count - 1)) * gap
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale),
                                         pixelsHigh: Int(height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        var x = pad
        for icon in images {
            // Template images carry only alpha.
            let tinted = NSImage(size: icon.size, flipped: false) { rect in
                icon.draw(in: rect)
                (dark ? NSColor.white : NSColor.black).set()
                rect.fill(using: .sourceIn)
                return true
            }
            tinted.draw(in: NSRect(x: x, y: (height - icon.size.height) / 2,
                                   width: icon.size.width, height: icon.size.height))
            x += icon.size.width + gap
        }
        return rep.representation(using: .png, properties: [:])
    }
}
