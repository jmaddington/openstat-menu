import AppKit

/// Renders a sparkline into an `NSImage` for a menu-bar item.
public enum GraphRenderer {
    /// Render normalized values (0...1, oldest → newest) as a line sparkline.
    /// AIDEV-NOTE: call on the main thread — uses NSImage lockFocus / AppKit drawing.
    public static func sparkline(values: [Double], color: NSColor, size: NSSize) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }
        guard values.count > 1, size.width > 0, size.height > 0 else { return image }

        let path = NSBezierPath()
        let stepX = size.width / CGFloat(values.count - 1)
        func y(_ v: Double) -> CGFloat { CGFloat(min(1, max(0, v))) * (size.height - 1) + 0.5 }

        path.move(to: NSPoint(x: 0, y: y(values[0])))
        for i in 1..<values.count {
            path.line(to: NSPoint(x: stepX * CGFloat(i), y: y(values[i])))
        }
        color.setStroke()
        path.lineWidth = 1
        path.stroke()
        return image
    }
}
