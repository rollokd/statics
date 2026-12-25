import CoreGraphics

/// Exactly what the menu bar item shows, rounded to what can be seen. If it hasn't changed, there is nothing to redraw.
struct MenuBarContent: Equatable {
    struct Bar: Equatable {
        /// In half points, the smallest step a Retina display shows.
        let halfPoints: Int
        let role: CoreTier.Role
    }

    enum Drawing: Equatable {
        case cores([Bar])
        /// Bar heights in half points, oldest first. Nil heights were not recorded.
        case graph([Int?])
        /// Second series above the middle, first below, as in the speeds style.
        case mirroredGraph([Pair?])
        /// `widest` keeps the width steady as the value changes.
        case text(String, widest: String)
        /// In 48ths.
        case ring(Int)
        /// In half points.
        case level(Int)
        case speeds(up: String, down: String)
        /// `time` is until full while charging, and until empty on battery. `unknownTime` while macOS works it out.
        case battery(percent: Int, pluggedIn: Bool, number: Bool, look: BatteryLook, time: String?)
    }

    /// Shaped like a time, so it's clear what is missing. Not 0:00, which would look like an empty battery.
    static let unknownTime = "–:––"

    /// Yellow in Low Power Mode, and otherwise red when low, as Apple's is.
    enum BatteryLook: Equatable { case normal, low, lowPowerMode }

    struct Pair: Equatable { let up: Int; let down: Int }

    struct Part: Equatable {
        let metric: Metric
        let drawing: Drawing
        var labels = MenuBarLabels.text
        /// The text label, read top to bottom.
        var label: String { metric == .sensors ? (isFan ? "FAN" : "SEN") : metric.shortName }
        /// The icon label.
        var symbol: String { metric == .sensors ? (isFan ? "fan.fill" : "thermometer.medium") : metric.symbol }
        var isFan = false
    }

    /// The space for bars inside a box, in points.
    static let barHeight: CGFloat = 13
    static let graphBars = 16
    private static let full = Int(barHeight * 2)

    /// Empty when everything is turned off, which shows the Statics icon.
    let parts: [Part]
    let colours: ColourSet
    let isOneColour: Bool

    /// The image can't take the menu bar's colour then.
    var hasColouredBattery: Bool {
        parts.contains { if case .battery(_, _, _, let look, _) = $0.drawing { look != .normal } else { false } }
    }

    init(
        sample: Sample, recent: [Metric: [GraphBar?]], watts: Double? = nil, sensors: SensorReading? = nil, unit: TemperatureUnit = .system, cpuScale: CPUScale = .wholeChip,
        isLowPowerMode: Bool = false, choices: [MenuBarChoice], colours: ColourSet, isOneColour: Bool
    ) {
        parts = choices.filter(\.isOn).compactMap { choice in
            Self.drawing(choice, sample, recent[choice.metric] ?? [], watts, sensors, unit, cpuScale, isLowPowerMode)
                .map { Part(metric: choice.metric, drawing: $0, labels: choice.labels, isFan: choice.style == .fanSpeed) }
        }
        self.colours = colours
        self.isOneColour = isOneColour
    }

    /// Nil only for a battery on a Mac without one. A reading that is missing for now shows a dash.
    private static func drawing(
        _ choice: MenuBarChoice, _ sample: Sample, _ recent: [GraphBar?], _ watts: Double?, _ sensors: SensorReading?, _ unit: TemperatureUnit, _ cpuScale: CPUScale, _ isLowPowerMode: Bool
    ) -> Drawing? {
        func percentage(_ share: Double?) -> Drawing { .text(share.map(Format.percent) ?? "–", widest: "88%") }
        let dash = Drawing.text("–", widest: "88%")
        switch (choice.metric, choice.style) {
        case (.cpu, .coreBars):
            guard let cpu = sample.cpu else { return dash }
            return .cores(cpu.cores.map { Bar(halfPoints: height($0.usage, atLeast: 3), role: cpu.tiers[$0.tier].role) })
        case (.network, .graph):
            let shown = recent.suffix(graphBars)
            let top = max(BarGraph.quietSpeed, shown.compactMap { $0 }.map { max($0.first, $0.second) }.max() ?? 0)
            return .mirroredGraph(padded(shown.map { bar in
                bar.map { Pair(up: max(2, Int(($0.second / top * 12).rounded())), down: max(2, Int(($0.first / top * 12).rounded()))) }
            }))
        case (_, .graph): return .graph(padded(recent.suffix(graphBars).map { $0.map { height($0.first + $0.second, atLeast: 2) } }))
        case (.cpu, _): return .text(sample.cpu.map { Format.percent(cpuScale.shown(ofChip: $0.total)) } ?? "–", widest: cpuScale.widest)
        case (.gpu, .watts): return .text(watts.map { "\(Int($0.rounded())) W" } ?? "–", widest: "88 W")
        case (.gpu, _): return percentage(sample.gpu?.usage)
        case (.memory, .ring): return sample.memory.map { .ring(Int(($0.usedShare * 48).rounded())) } ?? dash
        case (.memory, .bar): return sample.memory.map { .level(height($0.usedShare, atLeast: 2)) } ?? dash
        case (.memory, _): return percentage(sample.memory?.usedShare)
        case (.network, _):
            let speed = sample.network?.speed
            return .speeds(up: speed.map { Format.speed($0.up).text } ?? "–", down: speed.map { Format.speed($0.down).text } ?? "–")
        case (.storage, .freeSpace): return .text(sample.volumes.first.map { Format.space($0.free).text } ?? "–", widest: "888 GB")
        case (.storage, .bar): return sample.volumes.first.map { .level(height($0.usedShare, atLeast: 2)) } ?? dash
        case (.storage, _): return percentage(sample.volumes.first?.usedShare)
        case (.sensors, .fanSpeed): return .text(sensors?.fastestFan.map(Format.fan) ?? "–", widest: "8,888 rpm")
        case (.sensors, _): return .text(sensors?.temperature(.cpu).map { Format.temperature($0, unit) } ?? "–", widest: "188°")
        case (.battery, let style):
            return sample.battery.map { battery in
                let percent = Int((battery.charge * 100).rounded()), pluggedIn = battery.state != .onBattery
                let look: BatteryLook = isLowPowerMode ? .lowPowerMode : percent <= 20 && !pluggedIn ? .low : .normal
                let counts = choice.showsTime && (battery.state == .charging || battery.state == .onBattery)
                let time = counts ? battery.minutesLeft.map { Format.time(minutes: $0) } ?? unknownTime : nil
                return .battery(percent: percent, pluggedIn: pluggedIn, number: style != .batteryOnly, look: look, time: time)
            }
        }
    }

    private static func height(_ share: Double, atLeast least: Int) -> Int { max(least, Int((Double(full) * min(1, share)).rounded())) }
    private static func padded<Value>(_ values: [Value?]) -> [Value?] { Array(repeating: nil, count: graphBars - values.count) + values }
}
