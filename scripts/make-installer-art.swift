// Draws the installer (DMG) window background:  swift scripts/make-installer-art.swift build/art
// then `make installer-art` joins the 1x and 2x PNGs into Resources/dmg/background.tiff.
// AIDEV-NOTE: OS-DMG-ART; window content is 660x420 pt; the icons sit at (178,196) and (482,196)
// from the top-left (Resources/dmg/DS_Store). Finder draws the icon labels itself, black in light
// mode and white in dark mode, so the band behind them must stay MID-TONE to be readable in both.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/art"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
let space = CGColorSpaceCreateDeviceRGB()
func gradient(_ colors: [CGColor], _ locations: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}

func text(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, centerX: CGFloat, y: CGFloat, tracking: CGFloat = 0) {
    let p = NSMutableParagraphStyle(); p.alignment = .center
    let a = NSAttributedString(string: s, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
        .paragraphStyle: p, .kern: tracking])
    let h = a.size().height
    a.draw(in: CGRect(x: centerX - 300, y: y - h / 2, width: 600, height: h))
}

func draw(_ r: CGRect, _ ctx: CGContext) {
    let w = r.width, h = r.height
    // Navy at the top and bottom, a mid-tone blue-violet band through the icon row.
    ctx.drawLinearGradient(gradient([color(0x141B38), color(0x4C74D8), color(0x7A63D6), color(0x10152C)],
                                    [0, 0.42, 0.66, 1]),
                           start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: 0), options: [])
    // The icon's glows: cool upper left, warm lower right.
    ctx.drawRadialGradient(gradient([color(0x3D6BFF, 0.45), color(0x3D6BFF, 0)]),
                           startCenter: CGPoint(x: 90, y: h - 20), startRadius: 0,
                           endCenter: CGPoint(x: 90, y: h - 20), endRadius: 330, options: [])
    ctx.drawRadialGradient(gradient([color(0xFF4D8D, 0.30), color(0xFF4D8D, 0)]),
                           startCenter: CGPoint(x: w - 70, y: 40), startRadius: 0,
                           endCenter: CGPoint(x: w - 70, y: 40), endRadius: 300, options: [])

    // A row of level bars rising along the bottom edge, like the menu-bar meters.
    let bars = 44, gap: CGFloat = 5
    let bw = (w - 40 - gap * CGFloat(bars - 1)) / CGFloat(bars)
    for i in 0..<bars {
        let x = Double(i)
        let level = 0.45 + 0.30 * sin(x / 3.1 + 0.6) + 0.18 * sin(x / 1.3 + 2.0) + 0.07 * sin(x * 1.9)
        let bh = 10 + CGFloat(max(0.08, min(1, level))) * 46
        let rect = CGRect(x: 20 + CGFloat(i) * (bw + gap), y: 0, width: bw, height: bh)
        let hot = i == 31
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: 0, dy: -3).offsetBy(dx: 0, dy: -3),
                           cornerWidth: 3, cornerHeight: 3, transform: nil))
        ctx.clip()
        ctx.drawLinearGradient(hot ? gradient([color(0xFFB347, 0.95), color(0xFF4D8D, 0.75)])
                                   : gradient([color(0x8FD3FF, 0.55), color(0x3D6BFF, 0.22)]),
                               start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: 0), options: [])
        ctx.restoreGState()
    }

    // Dashed arrow from the app to Applications.
    let y = h - 196
    ctx.setStrokeColor(color(0xFFFFFF, 0.85)); ctx.setLineWidth(3); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.setLineDash(phase: 0, lengths: [0.1, 10])
    ctx.move(to: CGPoint(x: 266, y: y)); ctx.addLine(to: CGPoint(x: 386, y: y)); ctx.strokePath()
    ctx.setLineDash(phase: 0, lengths: [])
    ctx.move(to: CGPoint(x: 384, y: y + 10)); ctx.addLine(to: CGPoint(x: 396, y: y))
    ctx.addLine(to: CGPoint(x: 384, y: y - 10)); ctx.strokePath()

    text("OpenStat", size: 26, weight: .bold, color: .white, centerX: w / 2, y: h - 50)
    text("DRAG TO APPLICATIONS TO INSTALL", size: 10.5, weight: .semibold,
         color: NSColor(white: 1, alpha: 0.72), centerX: w / 2, y: h - 78, tracking: 1.6)
}

func png(scale: Int) -> Data {
    let w = 660, h = 420
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * scale, pixelsHigh: h * scale, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: w, height: h)
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    draw(CGRect(x: 0, y: 0, width: w, height: h), g.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try! png(scale: 1).write(to: URL(fileURLWithPath: "\(out)/dmg-background.png"))
try! png(scale: 2).write(to: URL(fileURLWithPath: "\(out)/dmg-background@2x.png"))
print("Wrote \(out)/dmg-background.png and @2x")
