/// Sentences for VoiceOver.
@MainActor
enum Spoken {
    /// One section of the dropdown, such as "87 percent, 3.4 gigahertz".
    static func summary(_ metric: Metric, _ model: DropdownModel) -> String {
        let sample = model.sample, details = model.details
        var parts: [String?]
        switch metric {
        case .cpu: parts = [sample.cpu.map { percent(model.preferences.cpuScale.shown(ofChip: $0.total)) }, details.cpuClock.map { Format.clockSpeed($0).value + " gigahertz" }]
        case .gpu:
            parts = [sample.gpu.map { percent($0.usage) }, details.gpuWatts.map { Format.watts($0) + " watts" },
                     details.gpuTemperature.map { Format.temperature($0, model.preferences.temperatureUnit) }]
        case .memory: parts = [sample.memory.map { percent($0.usedShare) + " used, \(Format.memory($0.used)) of \(Format.wholeMemory($0.total))" }]
        case .network:
            parts = [sample.network?.connection.name, sample.network?.speed.map { "download \(Format.speed($0.down).text), upload \(Format.speed($0.up).text)" }]
        case .storage:
            parts = [sample.volumes.first.map { Format.space($0.free).text + " free" },
                     sample.storage.map { "reading \(Format.speed($0.read).text), writing \(Format.speed($0.write).text)" }]
        case .battery: parts = [sample.battery.map { percent($0.charge) + ", " + Format.batteryState($0) }]
        case .sensors: parts = sensors(details.sensors, model.preferences.temperatureUnit)
        }
        let known = parts.compactMap { $0 }
        return known.isEmpty ? "No reading" : known.joined(separator: ", ")
    }

    /// The menu bar item as one sentence, with only the metrics it shows.
    static func menuBar(_ sample: Sample, _ metrics: [Metric], sensors: SensorReading? = nil, unit: TemperatureUnit = .system, cpuScale: CPUScale = .wholeChip) -> String {
        let parts = metrics.compactMap { metric -> String? in
            switch metric {
            case .cpu: sample.cpu.map { "CPU " + percent(cpuScale.shown(ofChip: $0.total)) }
            case .gpu: sample.gpu.map { "GPU " + percent($0.usage) }
            case .memory: sample.memory.map { "memory " + percent($0.usedShare) }
            case .network: sample.network?.speed.map { "download \(Format.speed($0.down).text), upload \(Format.speed($0.up).text)" }
            case .storage: sample.volumes.first.map { "storage \(Format.space($0.free).text) free" }
            case .battery: sample.battery.map { "battery " + percent($0.charge) + ($0.state == .charging ? ", charging" : "") }
            case .sensors: sensors.flatMap { sensors in
                [sensors.temperature(.cpu).map { "CPU " + Format.temperature($0, unit) }, sensors.fastestFan.map { "fan " + Format.fan($0) }].compactMap { $0 }.first
            }
            }
        }
        return parts.isEmpty ? "Statics" : "Statics: " + parts.joined(separator: ", ")
    }

    private static func sensors(_ sensors: SensorReading?, _ unit: TemperatureUnit) -> [String?] {
        guard let sensors else { return [] }
        let fans: String? = sensors.fans.isEmpty ? nil : sensors.fans.allSatisfy { $0.rpm < 1 } ? "fans off" : "fans " + sensors.fans.map { Format.fan($0.rpm) }.joined(separator: " and ")
        return [sensors.temperature(.cpu).map { "CPU " + Format.temperature($0, unit) }, fans, sensors.macWatts.map { "Mac using " + Format.watts($0) + " watts" }]
    }

    private static func percent(_ share: Double) -> String { Format.number(share) + " percent" }
}
