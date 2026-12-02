import SwiftUI

/// Click-through detail popover for one module: headline value, history graph, breakdown rows, and
/// an icon footer (Settings / Quit).
///
/// AIDEV-NOTE: OS-POPOVER; deliberately COMPACT (user feedback 2026-12-02: the first version was too
/// tall for a laptop screen). Budget: 232 pt wide, ~200 pt tall for a typical module. Modules should
/// keep to roughly 6 rows; summarize (e.g. one row per temperature device) rather than list raw data.
struct ModuleDetailView: View {
    @ObservedObject var state: ModuleState
    var openSettings: () -> Void
    var quit: () -> Void
    /// False only for offscreen snapshots: ImageRenderer can't draw AppKit-backed ScrollView/Button
    /// (they render as yellow placeholder boxes), so DetailSnapshot lays every row out flat.
    var scrollable = true

    static let width: CGFloat = 232
    private static let maxRowsHeight: CGFloat = 220
    private static let scrollThresholdRows = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.displayName).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(state.title ?? "—")
                    .font(.system(size: 13, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundColor(Color(nsColor: state.graphColor))
            }

            HistoryGraph(values: state.graphValues, color: Color(nsColor: state.graphColor))
                .frame(height: 34)

            if !state.hasSample {
                Text("Collecting first sample…").font(.system(size: 11)).foregroundColor(.secondary)
            } else if !state.details.isEmpty {
                rows
            }

            Divider().padding(.top, 2)
            HStack(spacing: 12) {
                Button(action: openSettings) { Image(systemName: "gearshape") }
                    .help("Settings…")
                Spacer()
                Button(action: quit) { Image(systemName: "power") }
                    .help("Quit OpenStat")
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
        }
        .padding(10)
        .frame(width: Self.width)
    }

    @ViewBuilder private var rows: some View {
        let content = VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(state.details.enumerated()), id: \.offset) { _, section in
                VStack(alignment: .leading, spacing: 1) {
                    if let title = section.title {
                        Text(title.uppercased())
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    ForEach(Array(section.rows.enumerated()), id: \.offset) { _, row in
                        DetailRowView(row: row)
                    }
                }
            }
        }
        // Only scroll when a module overflows its row budget, so short popovers size to content.
        if scrollable, state.details.reduce(0, { $0 + $1.rows.count }) > Self.scrollThresholdRows {
            ScrollView { content }.frame(height: Self.maxRowsHeight)
        } else {
            content
        }
    }
}

private struct DetailRowView: View {
    let row: DetailRow
    var body: some View {
        HStack(spacing: 5) {
            if let color = row.color {
                Circle().fill(Color(nsColor: color)).frame(width: 6, height: 6)
            }
            Text(row.label).foregroundColor(.secondary).lineLimit(1)
            Spacer(minLength: 6)
            Text(row.value).monospacedDigit().lineLimit(1)
        }
        .font(.system(size: 11))
    }
}

/// Filled area + line history graph over normalized 0...1 values, oldest → newest.
struct HistoryGraph: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.05))
                if values.count > 1 {
                    area(in: geo.size).fill(color.opacity(0.18))
                    line(in: geo.size).stroke(color, lineWidth: 1.25)
                }
            }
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
