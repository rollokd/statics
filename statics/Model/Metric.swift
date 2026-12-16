/// The six things statics tracks, in their default dropdown order.
enum Metric: String, CaseIterable, Identifiable {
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
