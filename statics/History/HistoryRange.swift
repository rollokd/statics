/// How much time the graphs on the cards cover.
enum HistoryRange: Int, CaseIterable, Sendable, Codable {
    case hour = 1, sixHours = 6, twelveHours = 12, day = 24

    var name: String { "\(rawValue)h" }
    var spokenName: String { rawValue == 1 ? "1 hour" : "\(rawValue) hours" }
    var minutes: Int { rawValue * 60 }

    var minutesPerBar: Int {
        switch self {
        case .hour: 1
        case .sixHours: 5
        case .twelveHours: 10
        case .day: 20
        }
    }

    var barCount: Int { minutes / minutesPerBar }
}

/// One bar of a graph. `second` is stacked on top, or hangs below in a mirrored graph.
struct GraphBar: Equatable, Sendable {
    var first: Double
    var second = 0.0
    var firstPeak = 0.0
    var secondPeak = 0.0
    /// For battery: on the charger for most of this bar.
    var isPluggedIn = false
}

extension Metric {
    /// Which recorded values this metric's graph shows. Sensors have none, and show no graph.
    var lanes: (first: Lane, second: Lane?) {
        switch self {
        case .cpu: (.cpuUser, .cpuSystem)
        case .gpu: (.gpu, nil)
        case .memory: (.memory, nil)
        case .network: (.download, .upload)
        case .storage: (.read, .write)
        case .battery, .sensors: (.charge, nil)
        }
    }
}

/// The bars for one graph, oldest first.
struct HistoryGraph: Equatable, Sendable {
    /// Nil where nothing was recorded.
    let bars: [GraphBar?]
    /// The first minute of the first bar.
    let start: Int
    let minutesPerBar: Int

    /// Bars start at round times, such as 14:00 and 14:20, so they don't change shape as time passes. The last one is still filling.
    init(_ history: History, metric: Metric, minutes: Int, minutesPerBar: Int, now: Int) {
        let end = (now / minutesPerBar + 1) * minutesPerBar, start = end - minutes
        self.start = start
        self.minutesPerBar = minutesPerBar
        let lanes = metric.lanes
        bars = stride(from: start, to: end, by: minutesPerBar).map { from in
            let range = from..<from + minutesPerBar
            guard let first = history.summary(lanes.first, minutes: range) else { return nil }
            let second = lanes.second.flatMap { history.summary($0, minutes: range) }
            // CPU is a stack, so its peak is the peak of the total.
            let peak = metric == .cpu ? history.summary(.cpuTotal, minutes: range) ?? first : first
            let pluggedIn = metric == .battery && (history.summary(.pluggedIn, minutes: range)?.average ?? 0) >= 0.5
            return GraphBar(first: first.average, second: second?.average ?? 0, firstPeak: peak.peak, secondPeak: second?.peak ?? 0, isPluggedIn: pluggedIn)
        }
    }

    func minutes(ofBar index: Int) -> Range<Int> { start + index * minutesPerBar ..< start + (index + 1) * minutesPerBar }
}
