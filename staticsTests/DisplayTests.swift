import Foundation
import Testing
@testable import statics

struct PacingTests {
    @Test(arguments: [
        (Pacing(), 2),
        (Pacing(chosen: 1, lowPowerMode: true), 5),
        (Pacing(chosen: 10, lowPowerMode: true), 10),
        (Pacing(chosen: 1, displayAsleep: true), 60),
    ])
    func picksTheInterval(pacing: Pacing, seconds: Int) { #expect(pacing.seconds == seconds) }
}

struct FormatTests {
    @Test(arguments: [
        (0, "0 KB/s"), (999_499, "999 KB/s"), (999_500, "1.0 MB/s"), (18_300_000, "18.3 MB/s"),
        (99_950_000, "100 MB/s"), (1_250_000_000, "1.2 GB/s"),
    ] as [(Double, String)])
    func speeds(bytes: Double, text: String) { #expect(Format.speed(bytes).text == text) }

    @Test(arguments: [(8_400_000_000, "8.4 GB"), (364_950_000_000, "365 GB"), (1_200_000_000_000, "1.2 TB")] as [(Int64, String)])
    func space(bytes: Int64, text: String) { #expect(Format.space(bytes).text == text) }

    @Test(arguments: [(59, "0m"), (11_520, "3h 12m"), (187_200, "2d 4h")] as [(Double, String)])
    func durations(seconds: Double, text: String) { #expect(Format.duration(seconds) == text) }

    @Test func battery() {
        #expect(Format.batteryState(.init(charge: 0.43, state: .onBattery, minutesLeft: 321)) == "5:21 left")
        #expect(Format.batteryState(.init(charge: 0.43, state: .onBattery, minutesLeft: nil)) == "Calculating")
        #expect(Format.batteryState(.init(charge: 0.8, state: .pluggedInNotCharging, minutesLeft: nil)) == "Not charging")
    }

    @Test func temperatures() {
        #expect(Format.temperature(59, .celsius) == "59°")
        #expect(Format.temperature(59, .fahrenheit) == "138°")
    }
}

struct MenuBarContentTests {
    let tiers = [CoreTier(name: "Efficiency", role: .efficiency)]

    func content(core: Double = 0.5, memory: UInt64 = 500, battery: BatteryReading? = nil, choices: [MenuBarChoice] = MenuBarChoice.standard) -> MenuBarContent {
        var sample = Sample()
        sample.cpu = CPUReading(user: core, system: 0, cores: [.init(tier: 0, usage: core)], tiers: tiers)
        sample.memory = MemoryReading(app: memory, wired: 0, compressed: 0, total: 1000)
        sample.battery = battery
        return MenuBarContent(sample: sample, recent: [:], choices: choices, colours: .spectrum, isOneColour: false)
    }

    @Test func ignoresChangesTooSmallToSee() {
        #expect(content(core: 0.5) == content(core: 0.505))
        #expect(content(memory: 500) == content(memory: 502))
    }

    @Test func batteryIsYellowInLowPowerMode() {
        func look(_ charge: Double, _ isLowPowerMode: Bool) -> MenuBarContent.BatteryLook? {
            var sample = Sample()
            sample.battery = BatteryReading(charge: charge, state: .onBattery, minutesLeft: nil)
            let content = MenuBarContent(
                sample: sample, recent: [:], isLowPowerMode: isLowPowerMode, choices: [.init(metric: .battery, isOn: true, style: .batteryOnly)],
                colours: .spectrum, isOneColour: true)
            guard case .battery(_, _, _, let look, _) = content.parts.first?.drawing else { return nil }
            return look
        }
        #expect(look(0.5, false) == .normal)
        #expect(look(0.1, false) == .low)
        #expect(look(0.5, true) == .lowPowerMode)
        #expect(look(0.1, true) == .lowPowerMode)
    }

    @Test func noticesVisibleChanges() {
        #expect(content(core: 0.5) != content(core: 0.6))
        #expect(content(memory: 500) != content(memory: 510))
    }

    @Test func showsMissingReadingsAsDashes() {
        let empty = MenuBarContent(sample: Sample(), recent: [:], choices: MenuBarChoice.standard, colours: .spectrum, isOneColour: false)
        #expect(empty.parts.map(\.drawing) == [.text("–", widest: "88%"), .text("–", widest: "88%"), .speeds(up: "–", down: "–")])
    }

    @Test func leavesOutTheBatteryOnAMacWithoutOne() {
        #expect(content().parts.map(\.metric) == [.cpu, .memory, .network])
        #expect(content(battery: .init(charge: 1, state: .full, minutesLeft: nil)).parts.last?.metric == .battery)
    }

    @Test func onlyWarnsAboutLowBatteriesThatAreNotCharging() {
        #expect(content(battery: .init(charge: 0.2, state: .onBattery, minutesLeft: 30)).hasColouredBattery)
        #expect(!content(battery: .init(charge: 0.2, state: .charging, minutesLeft: 30)).hasColouredBattery)
        // The bolt stays once the battery is full, as Apple's does.
        for (state, expected) in [(.onBattery, false), (.charging, true), (.full, true), (.pluggedInNotCharging, true)] as [(BatteryReading.State, Bool)] {
            let drawing = content(battery: .init(charge: 1, state: state, minutesLeft: nil)).parts.last?.drawing
            guard case .battery(_, let pluggedIn, _, _, _) = drawing else { Issue.record("no battery"); continue }
            #expect(pluggedIn == expected)
        }
    }

    @Test func showsTheBatteryTimeOnlyWhileItCounts() {
        func time(_ state: BatteryReading.State, _ minutes: Int?, shown: Bool = true) -> String? {
            let choice = MenuBarChoice(metric: .battery, isOn: true, style: .batteryWithNumber, showsTime: shown)
            guard case .battery(_, _, _, _, let time) = content(battery: .init(charge: 0.5, state: state, minutesLeft: minutes), choices: [choice]).parts.first?.drawing
            else { return "no battery" }
            return time
        }
        #expect(time(.onBattery, 222) == "3:42")
        #expect(time(.charging, 65) == "1:05")
        #expect(time(.onBattery, nil) == "–:––")
        #expect(time(.charging, nil) == "–:––")
        #expect(time(.full, nil) == nil)
        #expect(time(.pluggedInNotCharging, 30) == nil)
        #expect(time(.onBattery, 222, shown: false) == nil)
    }

    @Test func showsCPUUseOnEitherScale() {
        let cores = Double(CPUScale.cores)
        #expect(CPUScale.wholeChip.shown(ofChip: 0.5) == 0.5)
        #expect(CPUScale.perCore.shown(ofChip: 0.5) == 0.5 * cores)
        #expect(CPUScale.perCore.shown(cores: 2) == 2)
        #expect(CPUScale.wholeChip.shown(cores: cores) == 1)
        // App lists count time in cores, so one busy core is 100% per core.
        #expect(Format.appUse(1, .cpu, cpuScale: .perCore) == "100%")
        #expect(Format.appUse(cores, .cpu, cpuScale: .wholeChip) == "100%")
        #expect(CPUScale.wholeChip.widest == "88%")
        #expect(CPUScale.perCore.widest.count == String(CPUScale.cores * 100).count + 1)

        var sample = Sample()
        sample.cpu = CPUReading(user: 0.5, system: 0, cores: [.init(tier: 0, usage: 0.5)], tiers: tiers)
        let choices = [MenuBarChoice(metric: .cpu, isOn: true, style: .percentage)]
        let perCore = MenuBarContent(sample: sample, recent: [:], cpuScale: .perCore, choices: choices, colours: .duo, isOneColour: false)
        #expect(perCore.parts.first?.drawing == .text(Format.percent(0.5 * cores), widest: CPUScale.perCore.widest))
    }

    @Test func eachItemHasItsOwnLabel() {
        let choices = [MenuBarChoice(metric: .cpu, isOn: true, style: .percentage, labels: .icons), .init(metric: .memory, isOn: true, style: .percentage, labels: .none)]
        #expect(content(choices: choices).parts.map(\.labels) == [.icons, .none])
    }

    @MainActor @Test func showsSensorsInTheMenuBar() {
        let sensors = SensorReading(
            temperatures: [.init(group: .cpu, celsius: 52.4)], fans: [.init(rpm: 0, minimum: 1350, maximum: 5349), .init(rpm: 2410, minimum: 1522, maximum: 5777)])
        func text(_ style: MenuBarStyle, _ sensors: SensorReading?) -> MenuBarContent.Drawing? {
            MenuBarContent(sample: Sample(), recent: [:], sensors: sensors, unit: .celsius, choices: [.init(metric: .sensors, isOn: true, style: style)], colours: .duo, isOneColour: false).parts.first?.drawing
        }
        #expect(text(.temperature, sensors) == .text("52°", widest: "188°"))
        #expect(text(.fanSpeed, sensors) == .text("2,410 rpm", widest: "8,888 rpm"))
        #expect(text(.fanSpeed, SensorReading()) == .text("–", widest: "8,888 rpm"))
        #expect(text(.temperature, nil) == .text("–", widest: "188°"))
    }

    @Test func namesSensorGroups() {
        #expect(SensorReading.Group(key: "Tp1A") == .cpu)
        #expect(SensorReading.Group(key: "Te05") == .cpu)
        #expect(SensorReading.Group(key: "Tg0W") == .gpu)
        #expect(SensorReading.Group(key: "TH0x") == .ssd)
        #expect(SensorReading.Group(key: "TB1T") == .battery)
        #expect(SensorReading.Group(key: "TW0P") == .wifi)
        #expect(SensorReading.Group(key: "TaLP") == nil)
        #expect(SensorReading.Group(key: "TBXX") == nil)
        #expect(Format.fan(0) == "Off")
        #expect(Format.fan(2410.4) == "2,410 rpm")
    }

    /// Every style can be drawn with and without readings.
    @MainActor @Test(arguments: Metric.allCases) func drawsEveryStyle(metric: Metric) {
        var sample = Sample()
        sample.gpu = GPUReading(usage: 0.4, memory: nil)
        sample.volumes = [Volume(name: "Disk", total: 100, free: 40, purgeable: 0)]
        sample.battery = BatteryReading(charge: 0.1, state: .onBattery, minutesLeft: nil)
        let recent = [metric: Array(repeating: Optional(GraphBar(first: 0.3, second: 0.2)), count: 44)]
        for style in metric.menuBarStyles {
            for labels in MenuBarLabels.allCases {
                for (sample, recent) in [(sample, recent), (Sample(), [:])] {
                    let content = MenuBarContent(sample: sample, recent: recent, choices: [.init(metric: metric, isOn: true, style: style, labels: labels, showsTime: true)], colours: .duo, isOneColour: false)
                    #expect(MenuBarImage(content, dark: true).image().size.width > 4)
                }
            }
        }
    }
}

@MainActor
final class PreferencesTests {
    /// Tests run at the same time, so each has its own store.
    /// A path keeps it out of the Preferences folder.
    private let name = URL.temporaryDirectory.appending(path: "statics-tests-\(UUID())").path
    private let store: UserDefaults

    init() { store = UserDefaults(suiteName: name)! }

    isolated deinit {
        store.removePersistentDomain(forName: name)
        try? FileManager.default.removeItem(atPath: name + ".plist")
    }

    @Test func startsWithTheDefaults() {
        let preferences = Preferences(store: store)
        #expect(preferences.interval == 2)
        #expect(preferences.menuBar == MenuBarChoice.standard)
        #expect(preferences.range == .hour)
        #expect(!preferences.hasSeenWelcome)
    }

    @Test func remembersChanges() {
        let preferences = Preferences(store: store)
        preferences.interval = 5
        preferences.menuBar.swapAt(0, 1)
        preferences.menuBar[0].style = .ring
        preferences.range = .sixHours
        let reopened = Preferences(store: store)
        #expect(reopened.interval == 5)
        #expect(reopened.menuBar.first == .init(metric: .memory, isOn: true, style: .ring))
        #expect(reopened.range == .sixHours)
    }

    @Test func givesTheOldLabelsChoiceToEveryItem() {
        store.set(Data("[{\"metric\":\"cpu\",\"isOn\":true,\"style\":\"graph\"}]".utf8), forKey: "menuBar")
        store.set("icons", forKey: "menuBarLabels")
        let preferences = Preferences(store: store)
        #expect(preferences.menuBar.first == .init(metric: .cpu, isOn: true, style: .graph, labels: .icons))
        #expect(preferences.menuBar.allSatisfy { $0.labels == .icons })
        #expect(store.string(forKey: "menuBarLabels") == nil)
        #expect(Preferences(store: store).menuBar.allSatisfy { $0.labels == .icons })
    }

    @Test func remembersTheCPUScale() {
        #expect(Preferences(store: store).cpuScale == .wholeChip)
        Preferences(store: store).cpuScale = .perCore
        #expect(Preferences(store: store).cpuScale == .perCore)
    }

    @Test func repairsADamagedList() {
        store.set(Data("[{\"metric\":\"gpu\",\"isOn\":true,\"style\":\"speeds\"}]".utf8), forKey: "menuBar")
        let preferences = Preferences(store: store)
        #expect(preferences.menuBar.count == Metric.allCases.count)
        #expect(preferences.menuBar.first == .init(metric: .gpu, isOn: true, style: .percentage))
    }
}
