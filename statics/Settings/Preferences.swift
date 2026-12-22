import Foundation
import Observation

/// How one metric looks in the menu bar.
enum MenuBarStyle: String, Codable, Sendable {
    case coreBars, graph, percentage, ring, bar, speeds, watts, freeSpace, batteryWithNumber, batteryOnly, temperature, fanSpeed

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
        case .temperature: "CPU temperature"
        case .fanSpeed: "Fan speed"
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
        case .sensors: [.temperature, .fanSpeed]
        }
    }
}

struct MenuBarChoice: Codable, Equatable, Identifiable, Sendable {
    let metric: Metric
    var isOn: Bool
    var style: MenuBarStyle
    var labels = MenuBarLabels.text
    /// For the battery: the time until full, or until empty, beside it.
    var showsTime = false
    var id: Metric { metric }

    /// The battery draws itself as a battery, so it never has a label.
    var hasLabel: Bool { metric != .battery }

    static let standard: [MenuBarChoice] = [
        .init(metric: .cpu, isOn: true, style: .coreBars), .init(metric: .memory, isOn: true, style: .percentage),
        .init(metric: .network, isOn: true, style: .speeds), .init(metric: .battery, isOn: true, style: .batteryWithNumber),
        .init(metric: .gpu, isOn: false, style: .percentage), .init(metric: .storage, isOn: false, style: .percentage),
        .init(metric: .sensors, isOn: false, style: .temperature),
    ]
}

extension MenuBarChoice {
    private enum CodingKeys: CodingKey { case metric, isOn, style, labels, showsTime }

    // Choices saved before labels and time were added still load.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        metric = try values.decode(Metric.self, forKey: .metric)
        isOn = try values.decode(Bool.self, forKey: .isOn)
        style = try values.decode(MenuBarStyle.self, forKey: .style)
        labels = try values.decodeIfPresent(MenuBarLabels.self, forKey: .labels) ?? .text
        showsTime = try values.decodeIfPresent(Bool.self, forKey: .showsTime) ?? false
    }
}

struct DropdownChoice: Codable, Equatable, Identifiable, Sendable {
    let metric: Metric
    var isOn: Bool
    var id: Metric { metric }

    static let standard = Metric.allCases.map { DropdownChoice(metric: $0, isOn: true) }
}

enum MenuBarLabels: String, CaseIterable, Codable, Sendable {
    case none, icons, text
    var name: String { rawValue.capitalized }
}

enum ColourSet: String, CaseIterable, Sendable {
    case spectrum, duo, mono
    var name: String { rawValue.capitalized }
}

/// What 100% CPU means.
enum CPUScale: String, CaseIterable, Sendable {
    /// Every core busy is 100%.
    case wholeChip
    /// Each busy core adds 100%, as in Activity Monitor.
    case perCore

    var name: String {
        switch self {
        case .wholeChip: "Out of 100%"
        case .perCore: "100% per core"
        }
    }

    static let cores = max(1, ProcessInfo.processInfo.activeProcessorCount)

    /// A share of the whole chip, as shown.
    func shown(ofChip share: Double) -> Double { self == .perCore ? share * Double(Self.cores) : share }
    /// Cores' worth of time, as app lists count it, as shown.
    func shown(cores: Double) -> Double { self == .perCore ? cores : cores / Double(Self.cores) }
    /// The widest percentage there can be, to keep the menu bar steady.
    var widest: String { self == .perCore ? String(repeating: "8", count: String(Self.cores * 100).count) + "%" : "88%" }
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
    var cpuScale: CPUScale { didSet { store.set(cpuScale.rawValue, forKey: "cpuScale") } }
    var menuBar: [MenuBarChoice] { didSet { save(menuBar, "menuBar") } }
    var menuBarOneColour: Bool { didSet { store.set(menuBarOneColour, forKey: "menuBarOneColour") } }
    var dropdown: [DropdownChoice] { didSet { save(dropdown, "dropdown") } }
    /// How much time the graphs on the cards cover. One choice for all of them.
    var range: HistoryRange { didSet { store.set(range.rawValue, forKey: "range") } }
    var hasSeenWelcome: Bool { didSet { store.set(hasSeenWelcome, forKey: "hasSeenWelcome") } }

    private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        let interval = store.integer(forKey: "interval")
        self.interval = Self.intervals.contains(interval) ? interval : 2
        colours = store.string(forKey: "colours").flatMap(ColourSet.init) ?? .spectrum
        temperatureUnit = store.string(forKey: "temperatureUnit").flatMap(TemperatureUnit.init) ?? .system
        cpuScale = store.string(forKey: "cpuScale").flatMap(CPUScale.init) ?? .wholeChip
        menuBar = Self.load(store, "menuBar", MenuBarChoice.standard)
            .map { choice in
                var choice = choice
                if !choice.metric.menuBarStyles.contains(choice.style) { choice.style = choice.metric.menuBarStyles[0] }
                return choice
            }
        menuBarOneColour = store.bool(forKey: "menuBarOneColour")
        dropdown = Self.load(store, "dropdown", DropdownChoice.standard)
        range = HistoryRange(rawValue: store.integer(forKey: "range")) ?? .hour
        hasSeenWelcome = store.bool(forKey: "hasSeenWelcome")
        // Labels used to be one choice for the whole item. It becomes every item's choice.
        if let labels = store.string(forKey: "menuBarLabels").flatMap(MenuBarLabels.init) {
            menuBar = menuBar.map { var choice = $0; choice.labels = labels; return choice }
            save(menuBar, "menuBar")
            store.removeObject(forKey: "menuBarLabels")
        }
    }

    private func save(_ value: some Encodable, _ key: String) { store.set(try? JSONEncoder().encode(value), forKey: key) }

    /// Saved choices, with each metric exactly once even if the saved list is out of date.
    private static func load<Choice: Codable & Identifiable>(_ store: UserDefaults, _ key: String, _ standard: [Choice]) -> [Choice] where Choice.ID == Metric {
        let saved = store.data(forKey: key).flatMap { try? JSONDecoder().decode([Choice].self, from: $0) } ?? []
        var seen: Set<Metric> = []
        return (saved + standard).filter { seen.insert($0.id).inserted }
    }
}
