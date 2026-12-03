import AppKit

/// Draws a module's menu-bar glyph: its SF Symbol plus a thin vertical level bar, as a template
/// image (so macOS tints it for light/dark/highlighted menu bars like any system icon).
///
/// AIDEV-NOTE: OS-ICON; every item is this fixed icon width on purpose (user decision 2026-12-02:
/// no text or sparklines in the bar; values live in the dropdown + tooltip). Call on the main thread.
public enum StatusIcon {
    public static let size = NSSize(width: 21, height: 16)
    private static let barWidth: CGFloat = 3
    private static let symbolBox = NSRect(x: 0, y: 0, width: 16, height: 16)

    public static func image(symbolName: String, level: Double) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .regular)
            if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(config) {
                // Fit inside the 16 pt box, preserving aspect ratio, centered.
                let s = symbol.size
                let scale = min(1, min(symbolBox.width / s.width, symbolBox.height / s.height))
                let w = s.width * scale, h = s.height * scale
                symbol.draw(in: NSRect(x: symbolBox.midX - w / 2, y: symbolBox.midY - h / 2, width: w, height: h))
            }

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
}
