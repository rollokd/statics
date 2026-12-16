import Foundation

/// Turns readings into the text shown on screen.
enum Format {
    static func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }

    /// Bytes a second, in the decimal units used for network speeds.
    static func speed(_ bytes: Double) -> String {
        if bytes < 999_500 { return "\(Int((bytes / 1e3).rounded())) KB/s" }
        if bytes < 99_950_000 { return String(format: "%.1f MB/s", bytes / 1e6) }
        if bytes < 999_500_000 { return "\(Int((bytes / 1e6).rounded())) MB/s" }
        return String(format: "%.1f GB/s", bytes / 1e9)
    }

    /// Memory in the binary gigabytes that Macs are sold with.
    static func memory(_ bytes: UInt64) -> String { String(format: "%.1f", Double(bytes) / 1_073_741_824) }
    static func wholeMemory(_ bytes: UInt64) -> String { "\(Int((Double(bytes) / 1_073_741_824).rounded())) GB" }

    static func time(minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

    static func battery(_ battery: BatteryReading) -> String {
        let detail = switch battery.state {
        case .onBattery: battery.minutesLeft.map { time(minutes: $0) + " left" } ?? "Calculating"
        case .charging: battery.minutesLeft.map { time(minutes: $0) + " until full" } ?? "Calculating"
        case .pluggedInNotCharging: "Not charging"
        case .full: "Full"
        }
        return percent(battery.charge) + "  ·  " + detail
    }
}
