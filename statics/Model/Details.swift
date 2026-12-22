import Foundation

/// Readings taken only while the dropdown is open.
struct Details: Sendable, Equatable {
    /// GHz, averaged over the cores that were active. An estimate: it read up to 14% high with several performance cores busy.
    var cpuClock: Double?
    /// °C.
    var cpuTemperature: Double?
    var gpuClock: Double?
    var gpuTemperature: Double?
    /// An estimate: it can read low on rapid on/off work.
    var gpuWatts: Double?
    var batteryTemperature: Double?
    var link: NetworkLink?
    var sensors: SensorReading?
    /// Nil on a Mac with only Automatic.
    var powerModes: PowerModes?
    /// What this Mac can report at all. Anything else is hidden instead of showing a dash.
    var abilities = Abilities()

    struct Abilities: Sendable, Equatable {
        var cpuClock = false
        var cpuTemperature = false
        var gpuSpeeds = false
        var gpuTemperature = false
    }
}

struct NetworkLink: Sendable, Equatable {
    enum Signal: String, Sendable {
        case strong = "Strong", fair = "Fair", weak = "Weak"

        init(decibels: Int) { self = decibels >= -60 ? .strong : decibels >= -70 ? .fair : .weak }
    }

    /// Nil unless on Wi-Fi.
    var signal: Signal?
    /// Megabits a second.
    var speed: Double?
    var address: String?
}

/// Facts that barely change, read when the dropdown first opens and then once a day.
struct Facts: Sendable, Equatable {
    /// 0 to 1.
    var batteryHealth: Double?
    var batteryCycles: Int?
    /// 0 to 1, the share of the drive's rated life that is left.
    var driveHealth: Double?
}

/// Bytes moved since midnight, counted only while Statics is running.
struct DayTotals: Sendable, Equatable, Codable {
    var day: Date
    var received: UInt64 = 0
    var sent: UInt64 = 0

    mutating func add(_ speed: NetworkReading.Speed, seconds: Double, at date: Date, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: date)
        if today != day { self = DayTotals(day: today) }
        received += UInt64(max(0, speed.down * seconds))
        sent += UInt64(max(0, speed.up * seconds))
    }
}

/// One row of an app list.
struct AppUse: Sendable, Equatable, Identifiable {
    /// The app's path, or the process's name when it isn't part of an app.
    let id: String
    let name: String
    /// What to get an icon from, if anything.
    let path: String?
    /// In the card's own unit: share of one core, share of GPU time, bytes, bytes a second or watts.
    var value: Double
}

/// Fans, named temperatures and power, from the system controller.
struct SensorReading: Sendable, Equatable {
    /// Only groups that can be named with confidence. Most of the Mac's sensors have no published meaning.
    enum Group: String, CaseIterable, Sendable {
        case cpu = "CPU", gpu = "GPU", ssd = "SSD", battery = "Battery", wifi = "Wi-Fi"

        /// Sorts a sensor's four-letter name into a group, as Apple silicon Macs name them.
        init?(key: String) {
            if key.hasPrefix("Tp") || key.hasPrefix("Te") { self = .cpu }
            else if key.hasPrefix("Tg") { self = .gpu }
            else if key.hasPrefix("TH0") { self = .ssd }
            else if key.hasPrefix("TB"), key.hasSuffix("T") { self = .battery }
            else if key == "TW0P" { self = .wifi }
            else { return nil }
        }
    }

    struct Temperature: Sendable, Equatable {
        let group: Group
        /// The average of the group's sensors.
        let celsius: Double
    }

    struct Fan: Sendable, Equatable {
        /// Zero while the fan is off.
        let rpm: Double
        let minimum: Double?
        let maximum: Double?
    }

    var temperatures: [Temperature] = []
    /// Empty on a Mac without fans.
    var fans: [Fan] = []
    /// What the whole Mac is drawing.
    var macWatts: Double?
    /// What the charger is supplying. Zero on battery.
    var chargerWatts: Double?

    func temperature(_ group: Group) -> Double? { temperatures.first { $0.group == group }?.celsius }
    /// The fastest fan, for the menu bar.
    var fastestFan: Double? { fans.map(\.rpm).max() }
}
