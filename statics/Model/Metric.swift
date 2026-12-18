/// The six things Statics measures, in their default order in the dropdown.
enum Metric: String, CaseIterable, Identifiable, Sendable, Codable {
    case cpu, gpu, memory, network, storage, battery

    var id: Self { self }

    var name: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "Memory"
        case .network: "Network"
        case .storage: "Storage"
        case .battery: "Battery"
        }
    }

    /// The label in the menu bar. The battery never has one.
    var shortName: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "MEM"
        case .network: "NET"
        case .storage: "SSD"
        case .battery: ""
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
        }
    }
}
