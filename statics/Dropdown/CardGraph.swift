import SwiftUI

/// Recorded history with its times, legend and range picker. The bar under the pointer, or chosen with the arrow keys, shows its figures.
struct CardGraph: View {
    let model: DropdownModel
    let metric: Metric
    @Environment(\.palette) private var palette

    var body: some View {
        let range = model.preferences.range
        let graph = HistoryGraph(model.history, metric: metric, minutes: range.minutes, minutesPerBar: range.minutesPerBar, now: model.historyMinute)
        let bar = model.bar.flatMap { graph.bars.indices.contains($0) ? $0 : nil }
        VStack(spacing: 6) {
            BarGraph(
                bars: graph.bars, style: metric.graphStyle, first: palette.color(metric), second: palette.color(metric, .second),
                showsPeaks: metric != .battery, highlighted: bar, showsCharging: metric == .battery)
                .frame(height: metric == .battery ? 102 : 92)
                .overlay(alignment: .leading) { recordingSince(graph) }
                .overlay(outline(model.focus.zone == .graph, radius: 6).padding(-4))
                .contentShape(Rectangle())
                .modifier(BarHover(model: model, count: graph.bars.count))
                .accessibilityRepresentation {
                    // VoiceOver steps through the bars as it would a slider.
                    Slider(value: Binding { Double(bar ?? graph.bars.count - 1) } set: { model.bar = Int($0.rounded()) }, in: 0...Double(graph.bars.count - 1), step: 1) {
                        Text("\(metric.name) history, last \(range.spokenName)")
                    }
                    .accessibilityValue(spoken(graph, bar))
                }
            HStack {
                Text(time(graph.start))
                Spacer()
                Text(bar.map { time(graph.minutes(ofBar: $0).lowerBound) + "–" + time(graph.minutes(ofBar: $0).upperBound) } ?? time(graph.start + range.minutes / 2))
                    .foregroundStyle(bar == nil ? .secondary : .primary)
                Spacer()
                Text("Now")
            }
            .font(.system(size: 9, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
            legend(graph, bar).frame(height: 15).accessibilityHidden(true)
            RangePicker(model: model)
                .overlay(outline(model.focus.zone == .ranges, radius: 13).padding(-2))
        }
    }

    @ViewBuilder private func outline(_ isShown: Bool, radius: CGFloat) -> some View {
        if isShown { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2) }
    }

    /// Fills the empty part of a new graph, if it is wide enough for the words.
    @ViewBuilder private func recordingSince(_ graph: HistoryGraph) -> some View {
        if let first = model.history.firstMinute, first > graph.start + (graph.bars.count * graph.minutesPerBar) / 2,
           graph.bars.prefix(graph.bars.count / 2).allSatisfy({ $0 == nil }) {
            Text("Recording since \(time(first))").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).allowsHitTesting(false)
        }
    }

    /// Names the colours, and turns into the figures of the chosen bar.
    @ViewBuilder private func legend(_ graph: HistoryGraph, _ bar: Int?) -> some View {
        if let bar {
            HStack(spacing: 10) {
                ForEach(figures(graph.bars[bar]), id: \.self) { Text($0) }
                Spacer(minLength: 0)
            }
            .font(.system(size: metric.graphStyle == .mirrored ? 10 : 11, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(graph.bars[bar] == nil ? .secondary : .primary)
        } else {
            HStack(spacing: 12) {
                let names = metric.seriesNames
                KeyRow(colour: palette.color(metric), name: names.first)
                if let second = names.second { KeyRow(colour: palette.color(metric, .second), name: second) }
                if metric == .battery { KeyRow(colour: palette.color(metric).opacity(0.5), name: "On charger") }
                else { KeyRow(colour: palette.color(metric).opacity(palette.peakOpacity + 0.08), name: "Peak") }
                Spacer()
            }
        }
    }

    private func figures(_ bar: GraphBar?) -> [String] {
        guard let bar else { return ["Nothing recorded"] }
        switch metric {
        case .cpu: return ["User " + Format.percent(bar.first), "System " + Format.percent(bar.second), "Peak " + Format.percent(bar.firstPeak)]
        case .gpu, .memory: return ["Average " + Format.percent(bar.first), "Peak " + Format.percent(bar.firstPeak)]
        case .battery: return [Format.percent(bar.first), bar.isPluggedIn ? "On charger" : "On battery"]
        case .sensors: return []
        case .network, .storage:
            let marks = metric == .network ? ("↓", "↑") : ("R", "W")
            return ["\(marks.0) \(Format.speed(bar.first).text), peak \(Format.speed(bar.firstPeak).text)", "\(marks.1) \(Format.speed(bar.second).text), peak \(Format.speed(bar.secondPeak).text)"]
        }
    }

    private func spoken(_ graph: HistoryGraph, _ bar: Int?) -> String {
        if let bar {
            return "\(time(graph.minutes(ofBar: bar).lowerBound)): " + figures(graph.bars[bar]).joined(separator: ", ")
        }
        let seen = graph.bars.compactMap { $0 }
        guard !seen.isEmpty else { return "Nothing recorded" }
        let count = Double(seen.count)
        // Averaged over the whole graph, only the charge means anything for battery.
        return figures(GraphBar(
            first: seen.map(\.first).reduce(0, +) / count, second: seen.map(\.second).reduce(0, +) / count,
            firstPeak: seen.map(\.firstPeak).max()!, secondPeak: seen.map(\.secondPeak).max()!)).prefix(metric == .battery ? 1 : 3).joined(separator: ", ")
    }

    private func time(_ minute: Int) -> String { Format.clock(History.date(of: minute)) }
}

extension Metric {
    var seriesNames: (first: String, second: String?) {
        switch self {
        case .cpu: ("User", "System")
        case .gpu, .memory: ("Average", nil)
        case .network: ("Download", "Upload")
        case .storage: ("Read", "Write")
        case .battery: ("Charge", nil)
        case .sensors: ("", nil)
        }
    }
}

private struct BarHover: ViewModifier {
    let model: DropdownModel
    let count: Int
    @State private var width: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max(1, $0) }
            .onContinuousHover { phase in
                let bar: Int? = if case .active(let point) = phase { min(count - 1, max(0, Int(point.x / width * CGFloat(count)))) } else { nil }
                if model.bar != bar { model.bar = bar }
            }
    }
}

private struct RangePicker: View {
    let model: DropdownModel

    var body: some View {
        let chosen = model.preferences.range
        HStack(spacing: 2) {
            ForEach(HistoryRange.allCases, id: \.self) { range in
                Text(range.name)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .foregroundStyle(range == chosen ? .primary : .secondary)
                    .background(Color.primary.opacity(range == chosen ? 0.13 : 0), in: Capsule())
                    .contentShape(Capsule())
                    .onTapGesture { model.preferences.range = range }
                    .accessibilityLabel(range.spokenName)
                    .accessibilityAddTraits(range == chosen ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { model.preferences.range = range }
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }
}
