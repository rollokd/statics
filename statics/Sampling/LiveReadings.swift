import Foundation
import Observation

/// Everything read at one moment. Nil means there was no reading.
struct Sample: Sendable, Equatable {
    var cpu: CPUReading?
    var gpu: GPUReading?
    var memory: MemoryReading?
    var network: NetworkReading?
    var storage: StorageSpeed?
    /// The startup drive first.
    var volumes: [Volume] = []
    var battery: BatteryReading?
}

/// The latest readings and the last 44 updates, for the menu bar item and the column's graphs.
@MainActor @Observable
final class LiveReadings {
    static let count = 44

    private(set) var sample = Sample()
    private(set) var recent: [Metric: [GraphBar?]] = [:]
    /// Only read while the menu bar item shows it, or the dropdown is open.
    var gpuWatts: Double?
    /// Only read while the menu bar item shows a sensor.
    var sensors: SensorReading?
    var isLowPowerMode = false

    /// - Parameter isUpdate: false for a change between updates, such as plugging in a charger, which isn't added to the graphs.
    func apply(_ sample: Sample, isUpdate: Bool) {
        if self.sample != sample { self.sample = sample }
        guard isUpdate else { return }
        var recent = recent
        for metric in Metric.allCases where metric != .battery && metric != .sensors {
            recent[metric] = (recent[metric, default: []] + [metric.bar(sample)]).suffix(Self.count)
        }
        self.recent = recent
    }
}

extension Metric {
    /// This metric's bar in a live graph.
    func bar(_ sample: Sample) -> GraphBar? {
        switch self {
        case .cpu: sample.cpu.map { GraphBar(first: $0.user, second: $0.system) }
        case .gpu: sample.gpu.map { GraphBar(first: $0.usage) }
        case .memory: sample.memory.map { GraphBar(first: $0.usedShare) }
        case .network: sample.network?.speed.map { GraphBar(first: $0.down, second: $0.up) }
        case .storage: sample.storage.map { GraphBar(first: $0.read, second: $0.write) }
        case .battery: sample.battery.map { GraphBar(first: $0.charge) }
        case .sensors: nil
        }
    }
}

extension Sample {
    /// What history keeps of this moment.
    var lanes: [Lane: Double] {
        var lanes: [Lane: Double] = [:]
        if let cpu { lanes[.cpuUser] = cpu.user; lanes[.cpuSystem] = cpu.system; lanes[.cpuTotal] = cpu.total }
        if let gpu { lanes[.gpu] = gpu.usage }
        if let memory { lanes[.memory] = memory.usedShare }
        if let speed = network?.speed { lanes[.download] = speed.down; lanes[.upload] = speed.up }
        if let storage { lanes[.read] = storage.read; lanes[.write] = storage.write }
        if let battery { lanes[.charge] = battery.charge; lanes[.pluggedIn] = battery.state == .onBattery ? 0 : 1 }
        return lanes
    }
}
