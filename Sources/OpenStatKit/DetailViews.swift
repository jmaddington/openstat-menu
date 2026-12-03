import SwiftUI

/// Dropdown for one module: icon header + headline value, history graph, then sections built from
/// three shared pieces — a stacked "share of a whole" bar with legend, meter rows, and plain rows.
///
/// AIDEV-NOTE: OS-POPOVER; design rules (user feedback 2026-12-02): COMPACT (must fit a laptop
/// screen: 272 pt wide, aim under ~300 pt tall), one visual language across modules, and modules
/// describe content only (DetailSection/BarSegment/DetailRow) — never layout.
struct ModuleDetailView: View {
    @ObservedObject var state: ModuleState
    var openSettings: () -> Void
    var quit: () -> Void
    /// False only for offscreen snapshots: ImageRenderer can't draw AppKit-backed ScrollView/Button
    /// (they render as yellow placeholder boxes), so DetailSnapshot draws static stand-ins.
    var interactive = true

    static let width: CGFloat = 272
    private static let maxSectionsHeight: CGFloat = 320
    private static let scrollThresholdRows = 16

    private var tint: Color { Color(nsColor: state.graphColor) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if state.graphValues.count > 1 {
                HistoryGraph(values: state.graphValues, color: tint).frame(height: 40)
            }
            if !state.hasSample {
                Text("Collecting first sample…").font(.system(size: 11)).foregroundColor(.secondary)
            } else if !state.details.isEmpty {
                sections
            }
            footer
        }
        .padding(12)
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
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Divider()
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
        }
    }

    @ViewBuilder private var sections: some View {
        let content = VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(state.details.enumerated()), id: \.offset) { _, section in
                SectionView(section: section, tint: tint)
            }
        }
        // Only scroll when a module overflows its budget, so normal dropdowns size to content.
        if interactive, state.details.reduce(0, { $0 + $1.rows.count }) > Self.scrollThresholdRows {
            ScrollView { content }.frame(height: Self.maxSectionsHeight)
        } else {
            content
        }
    }
}

private struct SectionView: View {
    let section: DetailSection
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let title = section.title {
                Text(title.uppercased())
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.4)
                    .foregroundColor(.secondary)
            }
            if !section.bar.isEmpty {
                StackedBar(segments: section.bar).frame(height: 6)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())],
                          alignment: .leading, spacing: 3) {
                    ForEach(Array(section.bar.enumerated()), id: \.offset) { _, segment in
                        LegendItem(segment: segment)
                    }
                }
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

private struct RowView: View {
    let row: DetailRow
    let tint: Color

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 5) {
                if row.fraction == nil, let color = row.color {
                    Circle().fill(Color(nsColor: color)).frame(width: 6, height: 6)
                }
                Text(row.label).foregroundColor(row.fraction == nil ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Text(row.value).monospacedDigit().lineLimit(1)
                    .foregroundColor(row.fraction == nil ? .primary : .secondary)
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

/// Filled area + line history graph over normalized 0...1 values, oldest → newest.
struct HistoryGraph: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.05))
                // Mid gridline gives the eye a 50% reference without axis labels.
                Path { p in
                    p.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
                }
                .stroke(Color.primary.opacity(0.07), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                if values.count > 1 {
                    area(in: geo.size).fill(
                        LinearGradient(colors: [color.opacity(0.30), color.opacity(0.04)],
                                       startPoint: .top, endPoint: .bottom))
                    line(in: geo.size).stroke(color, style: StrokeStyle(lineWidth: 1.25, lineJoin: .round))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 5))
        }
    }

    private func point(_ i: Int, _ size: CGSize) -> CGPoint {
        let x = size.width * CGFloat(i) / CGFloat(values.count - 1)
        let v = CGFloat(min(1, max(0, values[i])))
        return CGPoint(x: x, y: size.height - v * (size.height - 3) - 1.5)
    }

    private func line(in size: CGSize) -> Path {
        Path { p in
            p.move(to: point(0, size))
            for i in 1..<values.count { p.addLine(to: point(i, size)) }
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
