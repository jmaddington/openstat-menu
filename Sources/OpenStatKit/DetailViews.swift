import SwiftUI

/// Dropdown for one module: icon header + headline value, a history-graph card, then one card per
/// section built from shared pieces — a stacked "share of a whole" bar with legend, a strip of small
/// meters, meter rows, and plain rows (optionally led by an app icon).
///
/// AIDEV-NOTE: OS-POPOVER; design rules (user feedback 2026-12-02): COMPACT (must fit a laptop
/// screen: 272 pt wide, aim under ~420 pt tall), one visual language across modules, and modules
/// describe content only (DetailSection/BarSegment/DetailRow) — never layout.
struct ModuleDetailView: View {
    @ObservedObject var state: ModuleState
    var openSettings: () -> Void
    var quit: () -> Void
    /// False only for offscreen snapshots: ImageRenderer can't draw AppKit-backed ScrollView/Button
    /// (they render as yellow placeholder boxes), so DetailSnapshot draws static stand-ins.
    var interactive = true
    /// Runs a clickable row's action (see `DetailRow.actionID`).
    var perform: (String) -> Void = { _ in }
    /// When an update is waiting, the footer shows a pill that opens the updater.
    var updates: UpdateModel?

    static let width: CGFloat = 272
    private static let maxSectionsHeight: CGFloat = 340
    private static let scrollThresholdRows = 16

    private var tint: Color { Color(nsColor: state.graphColor) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let graph = state.graph, graph.values.count > 1 {
                Card {
                    HistoryGraph(spec: graph).frame(height: 44)
                    if !graph.legend.isEmpty { Legend(items: graph.legend) }
                }
            }
            if !state.hasSample {
                Text("Collecting first sample…").font(.system(size: 11)).foregroundColor(.secondary)
            } else if !state.details.isEmpty {
                sections
            }
            if interactive, let updates { UpdatePill(updates: updates) }
            footer
        }
        .padding(10)
        .frame(width: Self.width)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 6) {
            Image(systemName: state.symbolName)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(tint)
                .frame(width: 16)
            Text(state.displayName).font(.system(size: 13, weight: .semibold))
            Spacer()
            Text(state.title ?? "—")
                .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .layoutPriority(1)
        }
        .padding(.horizontal, 2)
    }

    private var footer: some View {
        HStack {
            if interactive {
                Button(action: openSettings) { Label("Settings", systemImage: "gearshape") }
                Spacer()
                Button(action: quit) { Label("Quit", systemImage: "power") }
            } else {
                Label("Settings", systemImage: "gearshape")
                Spacer()
                Label("Quit", systemImage: "power")
            }
        }
        .buttonStyle(.borderless)
        .labelStyle(.titleAndIcon)
        .font(.system(size: 11))
        .foregroundColor(.secondary)
        .padding(.horizontal, 2)
        .padding(.top, 1)
    }

    @ViewBuilder private var sections: some View {
        let content = VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(state.details.enumerated()), id: \.offset) { _, section in
                Card { SectionView(section: section, tint: tint) }
            }
        }
        .environment(\.rowAction, interactive ? perform : nil)
        // Only scroll when a module overflows its budget, so normal dropdowns size to content.
        if interactive, state.details.reduce(0, { $0 + $1.rows.count }) > Self.scrollThresholdRows {
            ScrollView { content }.frame(height: Self.maxSectionsHeight)
        } else {
            content
        }
    }
}

/// Which module the open dropdown shows, out of all of them.
final class DetailTabs: ObservableObject {
    let states: [ModuleState]
    @Published private(set) var selectedID: String
    var onSelect: (String) -> Void = { _ in }

    init(states: [ModuleState], selectedID: String) {
        self.states = states
        self.selectedID = selectedID
    }

    var selected: ModuleState? { states.first { $0.id == selectedID } }

    func select(_ id: String) {
        selectedID = id
        onSelect(id)
    }
}

/// A status item's dropdown: one module's detail and, for the combined item, tabs to every other
/// module (including those with no value in the bar).
struct DetailPanel: View {
    @ObservedObject var tabs: DetailTabs
    let showsTabs: Bool
    var openSettings: () -> Void
    var quit: () -> Void
    var interactive = true
    var perform: (String) -> Void = { _ in }
    var updates: UpdateModel?

    var body: some View {
        VStack(spacing: 0) {
            if showsTabs {
                HStack(spacing: 2) {
                    ForEach(tabs.states, id: \.id) { state in
                        TabButton(state: state, isSelected: state.id == tabs.selectedID, interactive: interactive) {
                            tabs.select(state.id)
                        }
                    }
                }
                .padding(.horizontal, 10).padding(.top, 10)
            }
            if let state = tabs.selected {
                ModuleDetailView(state: state, openSettings: openSettings, quit: quit,
                                 interactive: interactive, perform: perform, updates: updates)
            }
        }
        .frame(width: ModuleDetailView.width)
    }
}

private struct TabButton: View {
    let state: ModuleState
    let isSelected: Bool
    let interactive: Bool
    let select: () -> Void
    @State private var hovering = false

    var body: some View {
        if interactive {
            Button(action: select) { label.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .onHover { hovering = $0 }
                .help(state.displayName)
                .accessibilityLabel(state.displayName)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            label
        }
    }

    private var label: some View {
        Image(systemName: state.symbolName)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(isSelected ? .primary : .secondary)
            .frame(maxWidth: .infinity).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(isSelected ? 0.12 : (hovering ? 0.06 : 0))))
    }
}

/// The rounded panel every block of a dropdown sits in.
private struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) { content }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.055)))
    }
}

private struct SectionView: View {
    let section: DetailSection
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title = section.title {
                Text(title.uppercased())
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.4)
                    .foregroundColor(.secondary)
            }
            if !section.bar.isEmpty {
                StackedBar(segments: section.bar).frame(height: 6)
                Legend(items: section.bar)
            }
            if !section.cells.isEmpty {
                MeterStrip(cells: section.cells).frame(height: 28)
            }
            if !section.rows.isEmpty {
                VStack(spacing: 4) {
                    ForEach(Array(section.rows.enumerated()), id: \.offset) { _, row in
                        RowView(row: row, tint: tint)
                    }
                }
            }
        }
    }
}

/// Two-column dot/label/value legend, shared by stacked bars and graphs.
private struct Legend: View {
    let items: [BarSegment]
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())],
                  alignment: .leading, spacing: 3) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, segment in
                LegendItem(segment: segment)
            }
        }
    }
}

/// Equal-width vertical meters filling from the bottom (one per CPU core).
private struct MeterStrip: View {
    let cells: [MeterCell]
    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: cells.count > 16 ? 2 : 3) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2.5).fill(Color.primary.opacity(0.08))
                        RoundedRectangle(cornerRadius: 2.5).fill(Color(nsColor: cell.color))
                            .frame(height: max(2, geo.size.height * CGFloat(min(1, max(0, cell.fraction)))))
                    }
                }
            }
        }
    }
}

/// Segments drawn left → right by share; any unclaimed remainder stays as empty track.
private struct StackedBar: View {
    let segments: [BarSegment]
    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    Rectangle()
                        .fill(Color(nsColor: segment.color))
                        .frame(width: max(0, geo.size.width * CGFloat(min(1, max(0, segment.fraction))) - 1))
                }
                Spacer(minLength: 0)
            }
            .background(Color.primary.opacity(0.08))
            .clipShape(Capsule())
        }
    }
}

private struct LegendItem: View {
    let segment: BarSegment
    var body: some View {
        // AIDEV-NOTE: spacing 0 + explicit gaps: default HStack spacing around the Spacer cost ~8 pt
        // per half-width column, which was enough to truncate "Compressed".
        HStack(spacing: 0) {
            Circle().fill(Color(nsColor: segment.color)).frame(width: 6, height: 6).padding(.trailing, 4)
            Text(segment.label).foregroundColor(.secondary).lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength: 3)
            Text(segment.value).monospacedDigit().lineLimit(1).layoutPriority(1)
        }
        .font(.system(size: 11))
    }
}

/// Finder icons for process rows, cached by path. Main thread only (views resolve icons).
private enum IconCache {
    private static var icons: [String: NSImage] = [:]
    static func icon(forPath path: String) -> NSImage {
        if let cached = icons[path] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        if icons.count > 300 { icons.removeAll() }   // processes churn; keep the cache bounded
        icons[path] = icon
        return icon
    }
}

/// Handler for clickable rows; nil in offscreen snapshots (ImageRenderer can't draw buttons).
private struct RowActionKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}

extension EnvironmentValues {
    var rowAction: ((String) -> Void)? {
        get { self[RowActionKey.self] }
        set { self[RowActionKey.self] = newValue }
    }
}

private struct RowView: View {
    let row: DetailRow
    let tint: Color
    @Environment(\.rowAction) private var rowAction
    @State private var hovering = false

    var body: some View {
        if let actionID = row.actionID, let rowAction {
            Button { rowAction(actionID) } label: { content.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .padding(.vertical, 2).padding(.horizontal, 4)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.09 : 0)))
                .padding(.vertical, -2).padding(.horizontal, -4)
                .onHover { hovering = $0 }
        } else {
            content
        }
    }

    private var content: some View {
        VStack(spacing: 2) {
            HStack(spacing: 5) {
                if let selected = row.selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.accentColor)
                        .opacity(selected ? 1 : 0)
                        .frame(width: 10)
                }
                if let path = row.iconPath {
                    Image(nsImage: IconCache.icon(forPath: path))
                        .resizable().interpolation(.high).frame(width: 14, height: 14)
                } else if row.fraction == nil, let color = row.color {
                    Circle().fill(Color(nsColor: color)).frame(width: 6, height: 6)
                }
                Text(row.label)
                    .foregroundColor(row.fraction == nil && row.iconPath == nil && row.selected == nil ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Text(row.value).monospacedDigit().lineLimit(1)
                    .foregroundColor(row.fraction == nil && row.selected == nil ? .primary : .secondary)
                    .layoutPriority(1)
            }
            .font(.system(size: 11))
            if let fraction = row.fraction {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule().fill(row.color.map { Color(nsColor: $0) } ?? tint)
                            .frame(width: max(3, geo.size.width * CGFloat(min(1, max(0, fraction)))))
                    }
                }
                .frame(height: 3)
            }
        }
    }
}

/// History graph over normalized 0...1 values, oldest → newest: a filled line (`.area`), or bars for
/// two series — stacked on each other, or mirrored around a centre line.
struct HistoryGraph: View {
    let spec: GraphSpec

    /// Bar graphs reserve this many slots so bars keep one width while history fills in from the right.
    private static let minSlots = 60

    private var color: Color { Color(nsColor: spec.color) }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                switch spec.style {
                case .area:
                    // Mid gridline gives the eye a 50% reference without axis labels.
                    midline(geo.size).stroke(Color.primary.opacity(0.09), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    if spec.values.count > 1 {
                        area(in: geo.size).fill(
                            LinearGradient(colors: [color.opacity(0.30), color.opacity(0.04)],
                                           startPoint: .top, endPoint: .bottom))
                        line(in: geo.size).stroke(color, style: StrokeStyle(lineWidth: 1.25, lineJoin: .round))
                    }
                case .stacked:
                    bars(in: geo.size, series: spec.values, base: nil, up: true, full: geo.size.height).fill(color)
                    bars(in: geo.size, series: spec.secondary, base: spec.values, up: true, full: geo.size.height)
                        .fill(Color(nsColor: spec.secondaryColor))
                case .mirrored:
                    bars(in: geo.size, series: spec.values, base: nil, up: true, full: geo.size.height / 2).fill(color)
                    bars(in: geo.size, series: spec.secondary, base: nil, up: false, full: geo.size.height / 2)
                        .fill(Color(nsColor: spec.secondaryColor))
                    midline(geo.size).stroke(Color.primary.opacity(0.18), lineWidth: 0.5)
                }
            }
        }
    }

    private func midline(_ size: CGSize) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: size.height / 2))
            p.addLine(to: CGPoint(x: size.width, y: size.height / 2))
        }
    }

    /// One rect per sample. `full` = height of a 1.0 bar; bars grow up from the bottom (stacked) or
    /// from the centre line (mirrored: `full` is half the height, `up` picks the direction). `base`
    /// lifts each bar by another series' value (stacking).
    private func bars(in size: CGSize, series: [Double], base: [Double]?, up: Bool, full: CGFloat) -> Path {
        let slots = max(series.count, Self.minSlots)
        let step = size.width / CGFloat(slots)
        let width = max(1, step - 1)
        let origin: CGFloat = spec.style == .mirrored ? size.height / 2 : size.height
        return Path { p in
            for (i, raw) in series.enumerated() {
                let v = CGFloat(min(1, max(0, raw)))
                let lift = CGFloat(min(1, max(0, base.flatMap { i < $0.count ? $0[i] : nil } ?? 0))) * full
                let h = min(v * full, max(0, full - lift))
                guard h > 0 else { continue }
                let x = CGFloat(slots - series.count + i) * step
                let y = up ? origin - lift - h : origin
                p.addRect(CGRect(x: x, y: y, width: width, height: h))
            }
        }
    }

    private func point(_ i: Int, _ size: CGSize) -> CGPoint {
        let x = size.width * CGFloat(i) / CGFloat(spec.values.count - 1)
        let v = CGFloat(min(1, max(0, spec.values[i])))
        return CGPoint(x: x, y: size.height - v * (size.height - 3) - 1.5)
    }

    private func line(in size: CGSize) -> Path {
        Path { p in
            p.move(to: point(0, size))
            for i in 1..<spec.values.count { p.addLine(to: point(i, size)) }
        }
    }

    private func area(in size: CGSize) -> Path {
        var p = line(in: size)
        p.addLine(to: CGPoint(x: size.width, y: size.height))
        p.addLine(to: CGPoint(x: 0, y: size.height))
        p.closeSubpath()
        return p
    }
}

/// "Update available" strip above the dropdown footer; hidden unless an update is waiting.
///
/// AIDEV-NOTE: OS-UPDATE-PILL; this is the gentle reminder for scheduled updates. A menu-bar-only
/// app's update window can open unnoticed behind other windows, so the news goes where the user looks.
private struct UpdatePill: View {
    @ObservedObject var updates: UpdateModel

    var body: some View {
        if let version = updates.availableVersion {
            Button { updates.check() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill")
                    Text("OpenStat \(version) is available")
                    Spacer()
                    Text("Update").fontWeight(.semibold)
                }
                .font(.system(size: 11))
                .foregroundColor(.white)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.accentColor))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
