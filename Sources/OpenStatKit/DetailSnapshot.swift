import AppKit
import SwiftUI

/// Renders a module's detail popover to PNG without a menu bar or window — used by `OSProbe
/// --snapshot DIR` to eyeball popover layout headlessly (CI, full-screen dev box, screenshots).
///
/// AIDEV-NOTE: OS-SNAPSHOT; must run on the main thread (ImageRenderer is main-actor). Draws on an
/// opaque window-background color since a popover's vibrancy doesn't exist offscreen. Footer buttons
/// still render as yellow placeholder boxes (AppKit-backed controls) — expected, not a bug.
@MainActor
public enum DetailSnapshot {
    public static func png(for state: ModuleState, dark: Bool, scale: CGFloat = 2) -> Data? {
        let view = ModuleDetailView(state: state, openSettings: {}, quit: {}, scrollable: false)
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
}
