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
        let view = ModuleDetailView(state: state, openSettings: {}, quit: {}, interactive: false)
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

    /// The menu-bar strip as it would look: every module's icon side by side on a bar-like background.
    public static func menuBarPNG(for states: [ModuleState], dark: Bool, scale: CGFloat = 2) -> Data? {
        let pad: CGFloat = 9, gap: CGFloat = 14, height: CGFloat = 24
        let width = pad * 2 + CGFloat(states.count) * StatusIcon.size.width + CGFloat(max(0, states.count - 1)) * gap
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
        for state in states {
            // Template images carry only alpha; tint them the way the menu bar would.
            let icon = StatusIcon.image(symbolName: state.symbolName, level: state.level)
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
