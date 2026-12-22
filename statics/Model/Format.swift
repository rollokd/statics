import Foundation

/// Turns readings into the text shown on screen.
enum Format {
    /// A number and its unit, so the unit can be drawn smaller.
    struct Quantity: Equatable {
        let value: String
        let unit: String
        var text: String { unit.isEmpty ? value : value + " " + unit }
        static func missing(_ unit: String = "") -> Quantity { Quantity(value: "–", unit: unit) }
    }

    static func number(_ share: Double) -> String { "\(Int((share * 100).rounded()))" }
    static func percent(_ share: Double) -> String { number(share) + "%" }

    /// Bytes a second, in the decimal units used for network and drive speeds.
    static func speed(_ bytes: Double) -> Quantity {
        if bytes < 999_500 { return Quantity(value: "\(Int((bytes / 1e3).rounded()))", unit: "KB/s") }
        if bytes < 99_950_000 { return Quantity(value: String(format: "%.1f", bytes / 1e6), unit: "MB/s") }
        if bytes < 999_500_000 { return Quantity(value: "\(Int((bytes / 1e6).rounded()))", unit: "MB/s") }
        return Quantity(value: String(format: "%.1f", bytes / 1e9), unit: "GB/s")
    }

    /// Gigabytes of memory, in the binary units that Macs are sold with.
    static func memory(_ bytes: UInt64) -> String { String(format: "%.1f", Double(bytes) / 1_073_741_824) }
    static func wholeMemory(_ bytes: UInt64) -> String { "\(Int((Double(bytes) / 1_073_741_824).rounded())) GB" }
    /// One app's memory.
    static func appMemory(_ bytes: Double) -> String {
        bytes < 1_020_054_733 ? "\(Int((bytes / 1_048_576).rounded())) MB" : String(format: "%.1f GB", bytes / 1_073_741_824)
    }

    /// Drive space and data totals, in the decimal units that Finder uses.
    static func space(_ bytes: Int64) -> Quantity {
        let bytes = Double(bytes)
        if bytes < 999_500 { return Quantity(value: "\(Int((bytes / 1e3).rounded()))", unit: "KB") }
        if bytes < 999_500_000 { return Quantity(value: "\(Int((bytes / 1e6).rounded()))", unit: "MB") }
        if bytes < 9_950_000_000 { return Quantity(value: String(format: "%.1f", bytes / 1e9), unit: "GB") }
        if bytes < 999_500_000_000 { return Quantity(value: "\(Int((bytes / 1e9).rounded()))", unit: "GB") }
        return Quantity(value: String(format: "%.1f", bytes / 1e12), unit: "TB")
    }

    /// 10:14, in hours and minutes.
    static func time(minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

    /// 3h 12m, or 2d 4h for anything over a day.
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 1440 { return "\(minutes / 60)h \(minutes % 60)m" }
        return "\(minutes / 1440)d \(minutes % 1440 / 60)h"
    }

    static func clockSpeed(_ gigahertz: Double) -> Quantity { Quantity(value: String(format: gigahertz < 1 ? "%.2f" : "%.1f", gigahertz), unit: "GHz") }

    /// "Off", or a whole number of revolutions a minute such as "2,400 rpm".
    static func fan(_ rpm: Double) -> String { rpm < 1 ? "Off" : rpm.rounded().formatted(.number.grouping(.automatic)) + " rpm" }

    static func watts(_ watts: Double) -> String { String(format: watts < 9.95 ? "%.1f" : "%.0f", watts) }

    static func temperature(_ celsius: Double, _ unit: TemperatureUnit) -> String {
        let wanted: UnitTemperature = switch unit {
        case .system: UnitTemperature(forLocale: .current)
        case .celsius: .celsius
        case .fahrenheit: .fahrenheit
        }
        return "\(Int(Measurement(value: celsius, unit: UnitTemperature.celsius).converted(to: wanted).value.rounded()))°"
    }

    static func linkSpeed(_ megabits: Double) -> String {
        megabits < 10_000 ? "\(Int(megabits.rounded()).formatted()) Mbps" : "\(Int((megabits / 1000).rounded())) Gbps"
    }

    static func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// What to show beside the battery's charge.
    static func batteryState(_ battery: BatteryReading) -> String {
        switch battery.state {
        case .onBattery: battery.minutesLeft.map { time(minutes: $0) + " left" } ?? "Calculating"
        case .charging: battery.minutesLeft.map { time(minutes: $0) + " until full" } ?? "Calculating"
        case .pluggedInNotCharging: "Not charging"
        case .full: "Full"
        }
    }

    /// The figure beside an app in a card's list.
    /// For the CPU, `value` is in cores' worth of time.
    static func appUse(_ value: Double, _ metric: Metric, cpuScale: CPUScale = .perCore) -> String {
        let value = metric == .cpu ? cpuScale.shown(cores: value) : value
        switch metric {
        case .cpu, .gpu: return value < 0.0995 ? String(format: "%.1f%%", value * 100) : percent(value)
        case .memory: return appMemory(value)
        case .network, .storage: return speed(value).text
        // Starting values, to adjust with real use.
        case .battery: return value >= 1 ? "High" : value >= 0.25 ? "Medium" : "Low"
        case .sensors: return ""
        }
    }
}
