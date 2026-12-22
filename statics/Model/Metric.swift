/// The seven things Statics measures, in their default order in the dropdown.
enum Metric: String, CaseIterable, Identifiable, Sendable, Codable {
    case cpu, gpu, memory, network, storage, battery, sensors

    var id: Self { self }

    var name: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "Memory"
        case .network: "Network"
        case .storage: "Storage"
        case .battery: "Battery"
        case .sensors: "Sensors"
        }
    }

    /// The label in the menu bar. The battery never has one, and sensors are labelled by what they show.
    var shortName: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "MEM"
        case .network: "NET"
        case .storage: "SSD"
        case .battery: "BAT"
        // Sensors are labelled by what they show, in the menu bar.
        case .sensors: ""
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "square.stack.3d.up.fill"
        case .memory: "memorychip"
        case .network: "arrow.up.arrow.down"
        case .storage: "internaldrive"
        case .battery: "battery.75percent"
        case .sensors: "thermometer.medium"
        }
    }

    /// Sensors have no history, so their card has no graph.
    var hasHistory: Bool { self != .sensors }
}
