import CoreGraphics

/// Exactly what the menu bar item shows, rounded to what can be seen. If it hasn't changed, there is nothing to redraw.
struct MenuBarContent: Equatable {
    struct Bar: Equatable {
        /// In half points, the smallest step a Retina display shows.
        let halfPoints: Int
        let role: CoreTier.Role
    }

    struct Battery: Equatable {
        let percent: Int
        let charging: Bool
        var isLow: Bool { percent <= 20 && !charging }
    }

    /// The tallest a core bar can be, in points.
    static let barHeight: CGFloat = 13

    /// Nil while there is no reading.
    var cores: [Bar]?
    var memory: String?
    var up: String?
    var down: String?
    /// Nil on a Mac without a battery, which leaves it out.
    var battery: Battery?

    @MainActor init(_ live: LiveReadings) {
        self.init(cpu: live.cpu, memory: live.memory, network: live.network, battery: live.battery)
    }

    init(cpu: CPUReading?, memory: MemoryReading?, network: NetworkReading?, battery: BatteryReading?) {
        cores = cpu.map { cpu in
            cpu.cores.map { Bar(halfPoints: max(3, Int((Self.barHeight * 2 * $0.usage).rounded())), role: cpu.tiers[$0.tier].role) }
        }
        self.memory = memory.map { Format.percent($0.usedShare) }
        up = network?.speed.map { Format.speed($0.up) }
        down = network?.speed.map { Format.speed($0.down) }
        self.battery = battery.map { Battery(percent: Int(($0.charge * 100).rounded()), charging: $0.state == .charging) }
    }

    /// One sentence for VoiceOver.
    static func spoken(cpu: CPUReading?, memory: MemoryReading?, network: NetworkReading?, battery: BatteryReading?) -> String {
        var parts: [String] = []
        if let cpu { parts.append("CPU \(Format.percent(cpu.total))") }
        if let memory { parts.append("memory \(Format.percent(memory.usedShare))") }
        if let speed = network?.speed { parts.append("download \(Format.speed(speed.down)), upload \(Format.speed(speed.up))") }
        if let battery { parts.append("battery \(Format.percent(battery.charge))\(battery.state == .charging ? ", charging" : "")") }
        return parts.isEmpty ? "statics" : "statics: " + parts.joined(separator: ", ")
    }
}
