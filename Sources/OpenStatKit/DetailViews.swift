import SwiftUI

/// Click-through detail popover for one module: headline value, large history graph, breakdown rows,
/// and a footer with Settings / Quit.
///
/// AIDEV-NOTE: OS-POPOVER; width is fixed so NSHostingController's preferredContentSize only grows
/// vertically (the Temp module can have dozens of sensor rows — the rows list scrolls past maxHeight).
struct ModuleDetailView: View {
    @ObservedObject var state: ModuleState
    var openSettings: () -> Void
    var quit: () -> Void
    /// False only for offscreen snapshots: ImageRenderer can't draw AppKit-backed ScrollView/Button
    /// (they render as yellow placeholder boxes), so DetailSnapshot lays every row out flat.
    var scrollable = true

    static let width: CGFloat = 300
    private static let maxRowsHeight: CGFloat = 420

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.displayName).font(.headline)
                Spacer()
                Text(state.title ?? "—")
                    .font(.system(.title3, design: .rounded).monospacedDigit())
                    .foregroundColor(Color(nsColor: state.graphColor))
            }

            HistoryGraph(values: state.graphValues, color: Color(nsColor: state.graphColor))
                .frame(height: 64)

            if !state.hasSample {
                Text("Collecting first sample…").font(.caption).foregroundColor(.secondary)
            } else if !state.details.isEmpty {
                rows
            }

            Divider()
            HStack {
                Button("Settings…", action: openSettings)
                Spacer()
                Button("Quit OpenStat", action: quit)
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(14)
        .frame(width: Self.width)
    }

    @ViewBuilder private var rows: some View {
        let content = VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(state.details.enumerated()), id: \.offset) { _, section in
                VStack(alignment: .leading, spacing: 3) {
                    if let title = section.title {
                        Text(title.uppercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.secondary)
                    }
                    ForEach(Array(section.rows.enumerated()), id: \.offset) { _, row in
                        DetailRowView(row: row)
                    }
                }
            }
        }
        // Only scroll when there are many rows, so short popovers size to their content.
        if scrollable, state.details.reduce(0, { $0 + $1.rows.count }) > 14 {
            ScrollView { content }.frame(height: Self.maxRowsHeight)
        } else {
            content
        }
    }
}

private struct DetailRowView: View {
    let row: DetailRow
    var body: some View {
        HStack(spacing: 6) {
            if let color = row.color {
                Circle().fill(Color(nsColor: color)).frame(width: 7, height: 7)
            }
            Text(row.label).foregroundColor(.secondary)
            Spacer(minLength: 8)
            Text(row.value).monospacedDigit()
        }
        .font(.callout)
    }
}

/// Filled area + line history graph over normalized 0...1 values, oldest → newest.
struct HistoryGraph: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05))
                if values.count > 1 {
                    area(in: geo.size).fill(color.opacity(0.18))
                    line(in: geo.size).stroke(color, lineWidth: 1.5)
                }
            }
        }
    }

    private func point(_ i: Int, _ size: CGSize) -> CGPoint {
        let x = size.width * CGFloat(i) / CGFloat(values.count - 1)
        let v = CGFloat(min(1, max(0, values[i])))
        return CGPoint(x: x, y: size.height - v * (size.height - 4) - 2)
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
