import Foundation
import Observation

/// How one metric looks in the menu bar.
enum MenuBarStyle: String, Codable, Sendable {
    case coreBars, graph, percentage, ring, bar, speeds, watts, freeSpace, batteryWithNumber, batteryOnly

    var name: String {
        switch self {
        case .coreBars: "Core bars"
        case .graph: "Graph"
        case .percentage: "Percentage"
        case .ring: "Ring"
        case .bar: "Bar"
        case .speeds: "Speeds"
        case .watts: "Watts"
        case .freeSpace: "Free space"
        case .batteryWithNumber: "Battery with number"
        case .batteryOnly: "Battery without number"
        }
    }
}

extension Metric {
    /// The styles on offer, default first.
    var menuBarStyles: [MenuBarStyle] {
        switch self {
        case .cpu: [.coreBars, .graph, .percentage]
        case .gpu: [.percentage, .graph, .watts]
        case .memory: [.percentage, .ring, .bar]
        case .network: [.speeds, .graph]
        case .storage: [.percentage, .freeSpace, .bar]
        case .battery: [.batteryWithNumber, .batteryOnly]
        }
    }
}

struct MenuBarChoice: Codable, Equatable, Identifiable, Sendable {
    let metric: Metric
    var isOn: Bool
    var style: MenuBarStyle
    var id: Metric { metric }

    static let standard: [MenuBarChoice] = [
        .init(metric: .cpu, isOn: true, style: .coreBars), .init(metric: .memory, isOn: true, style: .percentage),
        .init(metric: .network, isOn: true, style: .speeds), .init(metric: .battery, isOn: true, style: .batteryWithNumber),
        .init(metric: .gpu, isOn: false, style: .percentage), .init(metric: .storage, isOn: false, style: .percentage),
    ]
}

struct DropdownChoice: Codable, Equatable, Identifiable, Sendable {
    let metric: Metric
    var isOn: Bool
    var id: Metric { metric }

    static let standard = Metric.allCases.map { DropdownChoice(metric: $0, isOn: true) }
}

enum MenuBarLabels: String, CaseIterable, Sendable {
    case none, icons, text
    var name: String { rawValue.capitalized }
}

enum ColourSet: String, CaseIterable, Sendable {
    case spectrum, duo, mono
    var name: String { rawValue.capitalized }
}

enum TemperatureUnit: String, CaseIterable, Sendable {
    case system, celsius, fahrenheit

    var name: String {
        switch self {
        case .system: "Same as this Mac"
        case .celsius: "Celsius"
        case .fahrenheit: "Fahrenheit"
        }
    }
}

/// Everything people can choose. Changes are saved and used straight away.
@MainActor @Observable
final class Preferences {
    static let intervals = [1, 2, 5, 10]

    /// Seconds between updates.
    var interval: Int { didSet { store.set(interval, forKey: "interval") } }
    var colours: ColourSet { didSet { store.set(colours.rawValue, forKey: "colours") } }
    var temperatureUnit: TemperatureUnit { didSet { store.set(temperatureUnit.rawValue, forKey: "temperatureUnit") } }
    var menuBar: [MenuBarChoice] { didSet { save(menuBar, "menuBar") } }
    var menuBarLabels: MenuBarLabels { didSet { store.set(menuBarLabels.rawValue, forKey: "menuBarLabels") } }
    var menuBarOneColour: Bool { didSet { store.set(menuBarOneColour, forKey: "menuBarOneColour") } }
    var dropdown: [DropdownChoice] { didSet { save(dropdown, "dropdown") } }
    private var ranges: [String: Int] { didSet { store.set(ranges, forKey: "ranges") } }
    var hasSeenWelcome: Bool { didSet { store.set(hasSeenWelcome, forKey: "hasSeenWelcome") } }

    private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        let interval = store.integer(forKey: "interval")
        self.interval = Self.intervals.contains(interval) ? interval : 2
        colours = store.string(forKey: "colours").flatMap(ColourSet.init) ?? .spectrum
        temperatureUnit = store.string(forKey: "temperatureUnit").flatMap(TemperatureUnit.init) ?? .system
        menuBar = Self.load(store, "menuBar", MenuBarChoice.standard)
            .map { $0.metric.menuBarStyles.contains($0.style) ? $0 : .init(metric: $0.metric, isOn: $0.isOn, style: $0.metric.menuBarStyles[0]) }
        menuBarLabels = store.string(forKey: "menuBarLabels").flatMap(MenuBarLabels.init) ?? .text
        menuBarOneColour = store.bool(forKey: "menuBarOneColour")
        dropdown = Self.load(store, "dropdown", DropdownChoice.standard)
        ranges = store.dictionary(forKey: "ranges") as? [String: Int] ?? [:]
        hasSeenWelcome = store.bool(forKey: "hasSeenWelcome")
    }

    /// How much time a card's graph covers. Each card remembers its own.
    func range(_ metric: Metric) -> HistoryRange {
        ranges[metric.rawValue].flatMap(HistoryRange.init) ?? (metric == .battery ? .day : .hour)
    }

    func setRange(_ range: HistoryRange, for metric: Metric) { ranges[metric.rawValue] = range.rawValue }

    private func save(_ value: some Encodable, _ key: String) { store.set(try? JSONEncoder().encode(value), forKey: key) }

    /// Saved choices, with each metric exactly once even if the saved list is out of date.
    private static func load<Choice: Codable & Identifiable>(_ store: UserDefaults, _ key: String, _ standard: [Choice]) -> [Choice] where Choice.ID == Metric {
        let saved = store.data(forKey: key).flatMap { try? JSONDecoder().decode([Choice].self, from: $0) } ?? []
        var seen: Set<Metric> = []
        return (saved + standard).filter { seen.insert($0.id).inserted }
    }
}
