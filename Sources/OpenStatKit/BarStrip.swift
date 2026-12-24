import AppKit

/// Draws a run of values ("[cpu] 34%  [thermometer] 58°") as one template image, for items that show
/// text: a module's own item in a value style, and the combined item.
///
/// AIDEV-NOTE: OS-STRIP; drawn as an image rather than the button's title so widths can be reserved
/// (no jitter), clicks can be mapped back to a segment, and OSProbe can render it offscreen.
public enum BarStrip {
    public struct Segment: Equatable {
        /// What a click on this segment opens.
        public var moduleID: String
        public var symbolName: String?
        public var label: String?
        public var text: String
        /// Reserve at least this text's width (see `Readout.widest`).
        public var widest: String?
        /// Sits closer to the segment before it: both belong under the same icon or name.
        public var joined: Bool

        public init(moduleID: String, symbolName: String? = nil, label: String? = nil, text: String,
                    widest: String? = nil, joined: Bool = false) {
            self.moduleID = moduleID
            self.symbolName = symbolName
            self.label = label
            self.text = text
            self.widest = widest
            self.joined = joined
        }
    }

    static let height: CGFloat = 18
    static let missing = "–"
    private static let symbolBox: CGFloat = 16
    private static let symbolGap: CGFloat = 3
    private static let labelGap: CGFloat = 4
    /// Between values. Tight on purpose (user request 2026-12-23): room in the bar is scarce.
    private static let gap: CGFloat = 8
    private static let joinedGap: CGFloat = 5
    /// Longest text drawn in full (device names can be any length).
    private static let maxCharacters = 22

    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    private static let labelFont = NSFont.systemFont(ofSize: 11, weight: .medium)

    // MARK: - Content

    /// The combined item's segments. An icon or name is drawn once for a run of values that share it.
    static func segments(for choices: [BarSettings.Choice], labels: BarLabels,
                         reading: (ReadoutKey) -> String?) -> [Segment] {
        var previous: String?
        return choices.map { choice in
            let tag: String?
            switch labels {
            // Tagged apart from its module's icon, so a value that does need the icon still gets it.
            case .icons: tag = choice.module.symbolName + (choice.readout.needsIcon ? "" : "/own")
            case .names: tag = choice.readout.label
            case .none: tag = nil
            }
            let joined = tag != nil && tag == previous
            previous = tag
            return Segment(moduleID: choice.module.id,
                           symbolName: labels == .icons && !joined && choice.readout.needsIcon ? tag : nil,
                           label: labels == .names && !joined ? tag : nil,
                           text: reading(choice.key) ?? missing, widest: choice.readout.widest, joined: joined)
        }
    }

    // MARK: - Layout

    /// Horizontal extent of each segment, left to right.
    static func spans(_ segments: [Segment]) -> [ClosedRange<CGFloat>] {
        var x: CGFloat = 0
        return segments.enumerated().map { i, segment in
            if i > 0 { x += segment.joined ? joinedGap : gap }
            let start = x
            x += width(segment)
            return start...x
        }
    }

    /// The segment at `x`; a click in a gap or past an end goes to the nearest one.
    static func index(at x: CGFloat, in spans: [ClosedRange<CGFloat>]) -> Int? {
        func distance(_ span: ClosedRange<CGFloat>) -> CGFloat {
            max(span.lowerBound - x, x - span.upperBound, 0)
        }
        return spans.indices.min { distance(spans[$0]) < distance(spans[$1]) }
    }

    private static func prefixWidth(_ segment: Segment) -> CGFloat {
        (segment.symbolName.map { symbolWidth($0) + symbolGap } ?? 0)
            + (segment.label.map { measure($0, labelFont) + labelGap } ?? 0)
    }

    private static func width(_ segment: Segment) -> CGFloat {
        let text = measure(shortened(segment.text), valueFont)
        return prefixWidth(segment) + max(text, segment.widest.map { measure($0, valueFont) } ?? 0)
    }

    /// Narrow symbols (the thermometer) take only their own width, not the full box.
    private static func symbolWidth(_ name: String) -> CGFloat {
        ceil(StatusIcon.symbolSize(name, fitting: NSSize(width: symbolBox, height: symbolBox)).width)
    }

    private static func measure(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    static func shortened(_ text: String) -> String {
        text.count <= maxCharacters
            ? text : text.prefix(maxCharacters - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    // MARK: - Drawing

    /// Main thread. The image is a template, so macOS tints it like any other menu-bar icon.
    public static func image(_ segments: [Segment]) -> NSImage {
        let spans = spans(segments)
        let size = NSSize(width: max(1, spans.last?.upperBound ?? 0), height: height)
        let image = NSImage(size: size, flipped: false) { _ in
            for (segment, span) in zip(segments, spans) {
                var x = span.lowerBound
                if let symbolName = segment.symbolName {
                    let width = symbolWidth(symbolName)
                    StatusIcon.drawSymbol(symbolName, in: NSRect(x: x, y: (height - symbolBox) / 2,
                                                                 width: width, height: symbolBox))
                    x += width + symbolGap
                }
                if let label = segment.label {
                    draw(label, labelFont, x: x)
                    x += measure(label, labelFont) + labelGap
                }
                draw(shortened(segment.text), valueFont, x: x)
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Text sits on one shared baseline that centres the digits' height in the strip.
    private static func draw(_ text: String, _ font: NSFont, x: CGFloat) {
        let baseline = ((height - valueFont.capHeight) / 2).rounded()
        (text as NSString).draw(at: NSPoint(x: x, y: baseline + font.descender),
                                withAttributes: [.font: font, .foregroundColor: NSColor.black])
    }
}
