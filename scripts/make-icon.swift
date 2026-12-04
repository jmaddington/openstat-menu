// Draws the OpenStat app icon and writes an .iconset directory (then: iconutil -c icns).
//   swift scripts/make-icon.swift build/AppIcon.iconset && iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
// AIDEV-NOTE: OS-ICON; the icon is code, not an asset from a design tool — edit here and re-run
// `make icon`. Everything is drawn on a 1024 pt canvas and scaled, so all sizes stay vector-sharp.
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
let space = CGColorSpaceCreateDeviceRGB()
func gradient(_ colors: [CGColor]) -> CGGradient { CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)! }

func draw(in ctx: CGContext) {
    // macOS icon grid: 824 pt rounded square centred on a 1024 pt canvas, soft drop shadow.
    let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: plate, cornerWidth: 186, cornerHeight: 186, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.45))
    ctx.addPath(shape); ctx.setFillColor(color(0x0A0E1C)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    // Deep navy backdrop with a cool glow in the upper left and a warm one behind the tallest bar.
    ctx.drawLinearGradient(gradient([color(0x1D2748), color(0x070913)]),
                           start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.drawRadialGradient(gradient([color(0x3D6BFF, 0.42), color(0x3D6BFF, 0)]),
                           startCenter: CGPoint(x: 280, y: 860), startRadius: 0,
                           endCenter: CGPoint(x: 280, y: 860), endRadius: 560, options: [])
    ctx.drawRadialGradient(gradient([color(0xFF4D8D, 0.30), color(0xFF4D8D, 0)]),
                           startCenter: CGPoint(x: 700, y: 420), startRadius: 0,
                           endCenter: CGPoint(x: 700, y: 420), endRadius: 380, options: [])
    // Faint graph-paper lines.
    ctx.setStrokeColor(color(0xFFFFFF, 0.055)); ctx.setLineWidth(3)
    for y in stride(from: 330.0, through: 780.0, by: 150.0) {
        ctx.move(to: CGPoint(x: 100, y: y)); ctx.addLine(to: CGPoint(x: 924, y: y))
    }
    ctx.strokePath()

    // Five level bars; the tallest is the hot one.
    let heights: [CGFloat] = [190, 320, 250, 450, 370]
    let width: CGFloat = 88, gap: CGFloat = 34, baseline: CGFloat = 236
    let startX = 512 - (CGFloat(heights.count) * width + CGFloat(heights.count - 1) * gap) / 2
    var tops: [CGPoint] = []
    for (i, h) in heights.enumerated() {
        let rect = CGRect(x: startX + CGFloat(i) * (width + gap), y: baseline, width: width, height: h)
        let hot = i == 3
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 36, color: hot ? color(0xFF5A7A, 0.75) : color(0x2FD9E0, 0.55))
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 26, cornerHeight: 26, transform: nil))
        ctx.setFillColor(hot ? color(0xFF5A7A) : color(0x2F8BFF)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 26, cornerHeight: 26, transform: nil)); ctx.clip()
        ctx.drawLinearGradient(
            gradient(hot ? [color(0xFFC24D), color(0xFF3D8B)] : [color(0x45F0D2), color(0x2B62FF)]),
            start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [])
        // Glassy left edge.
        ctx.setFillColor(color(0xFFFFFF, 0.16))
        ctx.fill(CGRect(x: rect.minX, y: rect.minY, width: 14, height: rect.height))
        ctx.restoreGState()
        tops.append(CGPoint(x: rect.midX, y: rect.maxY + 74))
    }

    // Live trace riding above the bars, ending in a bright "now" dot.
    let trace = CGMutablePath()
    let first = CGPoint(x: 100, y: tops[0].y - 40), last = CGPoint(x: tops[4].x + 70, y: tops[4].y + 30)
    let points = [first] + tops + [last]
    trace.move(to: points[0])
    for i in 1..<points.count {
        let a = points[i - 1], b = points[i], mid = (a.x + b.x) / 2
        trace.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
    }
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 30, color: color(0x7FE9FF, 0.9))
    ctx.addPath(trace); ctx.setStrokeColor(color(0xFFFFFF, 0.96)); ctx.setLineWidth(17)
    ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.strokePath()
    ctx.setFillColor(color(0xFFFFFF))
    ctx.fillEllipse(in: CGRect(x: last.x - 27, y: last.y - 27, width: 54, height: 54))
    ctx.restoreGState()

    // Top sheen.
    ctx.drawLinearGradient(gradient([color(0xFFFFFF, 0.13), color(0xFFFFFF, 0)]),
                           start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 640), options: [])
    ctx.restoreGState()
    // Hairline rim so the plate reads on dark backgrounds.
    ctx.addPath(CGPath(roundedRect: plate.insetBy(dx: 2, dy: 2), cornerWidth: 184, cornerHeight: 184, transform: nil))
    ctx.setStrokeColor(color(0xFFFFFF, 0.14)); ctx.setLineWidth(4); ctx.strokePath()
}

func png(pixels: Int) -> Data {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    draw(in: ctx)
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

guard CommandLine.arguments.count == 2 else { fatalError("usage: make-icon.swift <out.iconset>") }
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try png(pixels: points * scale).write(to: out.appendingPathComponent(name))
}
