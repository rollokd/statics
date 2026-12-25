/// What the readers return. A reader returns nil when it has nothing to report, never a made-up 0.

/// A kind of CPU core. Chips have two or three, listed slowest first.
struct CoreTier: Sendable, Equatable {
    enum Role: Sendable, Equatable { case efficiency, performance, third }
    let name: String
    let role: Role
}

struct CPUReading: Sendable, Equatable {
    struct Core: Sendable, Equatable {
        /// Index into `tiers`.
        let tier: Int
        /// 0 to 1.
        let usage: Double
    }

    /// 0 to 1, averaged over all cores.
    let user: Double
    let system: Double
    let cores: [Core]
    let tiers: [CoreTier]

    var total: Double { min(1, user + system) }
}

struct GPUReading: Sendable, Equatable {
    /// 0 to 1.
    let usage: Double
    /// Bytes of the Mac's memory in use by the GPU.
    let memory: UInt64?
}

/// Bytes.
struct MemoryReading: Sendable, Equatable {
    let app: UInt64
    let wired: UInt64
    let compressed: UInt64
    let total: UInt64
    var cached: UInt64 = 0
    var swap: UInt64?
    /// 0 to 1, the figure behind Activity Monitor's pressure graph.
    var pressure: Double?

    var used: UInt64 { min(total, app + wired + compressed) }
    /// Includes cached files that macOS can reclaim.
    var available: UInt64 { total - used }
    var usedShare: Double { total == 0 ? 0 : Double(used) / Double(total) }
}

struct NetworkReading: Sendable, Equatable {
    enum Connection: Sendable, Equatable {
        case wifi, ethernet, other, none

        var name: String {
            switch self {
            case .wifi: "Wi-Fi"
            case .ethernet: "Ethernet"
            case .other: "Connected"
            case .none: "Not connected"
            }
        }
    }

    struct Speed: Sendable, Equatable {
        /// Bytes a second.
        let down: Double
        let up: Double
    }

    let connection: Connection
    /// Nil with no connection, or before two counts have been taken.
    let speed: Speed?
}

struct BatteryReading: Sendable, Equatable {
    enum State: Sendable, Equatable {
        case onBattery, charging, pluggedInNotCharging, full
    }

    /// 0 to 1.
    let charge: Double
    let state: State
    /// Minutes until empty, or until full while charging. Nil while macOS is working it out.
    let minutesLeft: Int?

    /// macOS will give a time, but has none yet. Normal for a few minutes after waking or changing the charger.
    var isCalculatingTime: Bool { minutesLeft == nil && (state == .onBattery || state == .charging) }
}

struct StorageSpeed: Sendable, Equatable {
    /// Bytes a second.
    let read: Double
    let write: Double
}

/// Bytes.
struct Volume: Sendable, Equatable {
    let name: String
    let total: Int64
    /// Includes purgeable space, which macOS clears when it is needed.
    let free: Int64
    let purgeable: Int64

    var used: Int64 { total - free }
    var usedShare: Double { total == 0 ? 0 : Double(used) / Double(total) }
}
