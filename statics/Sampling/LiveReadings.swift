import Observation

/// The latest readings, for the menu bar item and the dropdown.
@MainActor @Observable
final class LiveReadings {
    private(set) var cpu: CPUReading?
    private(set) var memory: MemoryReading?
    private(set) var network: NetworkReading?
    private(set) var battery: BatteryReading?

    func apply(_ sample: Sample) {
        if cpu != sample.cpu { cpu = sample.cpu }
        if memory != sample.memory { memory = sample.memory }
        if network != sample.network { network = sample.network }
        if battery != sample.battery { battery = sample.battery }
    }
}

/// Everything read at one moment.
struct Sample: Sendable, Equatable {
    var cpu: CPUReading?
    var memory: MemoryReading?
    var network: NetworkReading?
    var battery: BatteryReading?
}
