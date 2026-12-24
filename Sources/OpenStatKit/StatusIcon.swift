import AppKit

/// Draws a module's menu-bar glyph: its SF Symbol plus a thin vertical level bar, as a template
/// image (so macOS tints it for light/dark/highlighted menu bars like any system icon).
///
/// AIDEV-NOTE: OS-ICON; the default look, at one fixed icon width (user decision 2026-12-02). Showing
/// values is opt-in since 2026-12-23 and drawn by `BarStrip`. Call on the main thread.
public enum StatusIcon {
    public static let size = NSSize(width: 21, height: 16)
    private static let barWidth: CGFloat = 3
    private static let symbolBox = NSRect(x: 0, y: 0, width: 16, height: 16)

    public static func image(symbolName: String, level: Double) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            drawSymbol(symbolName, in: symbolBox)

            let track = NSRect(x: size.width - barWidth, y: 1, width: barWidth, height: size.height - 2)
            NSColor.black.withAlphaComponent(0.28).setFill()
            NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()

            let clamped = CGFloat(min(1, max(0, level)))
            if clamped > 0 {
                // Keep at least a 2 pt nub so a small non-zero level is still visible.
                let fill = NSRect(x: track.minX, y: track.minY, width: barWidth,
                                  height: max(2, track.height * clamped))
                NSColor.black.setFill()
                NSBezierPath(roundedRect: fill, xRadius: 1.5, yRadius: 1.5).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Draw an SF Symbol centred in `box`, scaled down to fit but keeping its proportions.
    static func drawSymbol(_ name: String, in box: NSRect) {
        let size = symbolSize(name, fitting: box.size)
        symbol(name)?.draw(in: NSRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2,
                                      width: size.width, height: size.height))
    }

    /// The size `drawSymbol` gives a symbol in a box of `box`; zero for an unknown name.
    static func symbolSize(_ name: String, fitting box: NSSize) -> NSSize {
        guard let s = symbol(name)?.size, s.width > 0, s.height > 0 else { return .zero }
        let scale = min(1, min(box.width / s.width, box.height / s.height))
        return NSSize(width: s.width * scale, height: s.height * scale)
    }

    private static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12.5, weight: .regular))
    }
}
