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

/// Bytes moved since midnight, counted only while statics is running.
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
