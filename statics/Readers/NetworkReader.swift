import Darwin
import Network
import Synchronization

/// Speed of the main connection. With a VPN, this measures the physical connection underneath, so traffic isn't counted twice.
struct NetworkReader {
    struct Count: Equatable {
        let interface: String
        let down: UInt64
        let up: UInt64
        /// Seconds on a clock that stops while the Mac sleeps.
        let time: Double
    }

    private let path = PathWatcher()
    private var last: Count?

    /// The interface being measured, such as "en0".
    var interface: String? { path.current.interface }

    /// Forget the last count, so the next reading doesn't average over a sleep.
    mutating func reset() { last = nil }

    mutating func read() -> NetworkReading {
        let current = path.current
        guard let name = current.interface, let bytes = Self.bytes(interface: name) else {
            last = nil
            return NetworkReading(connection: current.interface == nil ? .none : current.connection, speed: nil)
        }
        let now = Count(interface: name, down: bytes.down, up: bytes.up, time: Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9)
        defer { last = now }
        return NetworkReading(connection: current.connection, speed: Self.speed(from: last, to: now))
    }

    /// Nil when the counts can't be compared: a different connection, or a counter that went down and so started again.
    static func speed(from old: Count?, to new: Count) -> NetworkReading.Speed? {
        guard let old, old.interface == new.interface, new.time > old.time, new.down >= old.down, new.up >= old.up else { return nil }
        let seconds = new.time - old.time
        return .init(down: Double(new.down - old.down) / seconds, up: Double(new.up - old.up) / seconds)
    }

    /// In megabits a second, for wired connections.
    static func linkSpeed(interface: String) -> Double? {
        data(interface: interface).flatMap { $0.ifi_baudrate > 0 ? Double($0.ifi_baudrate) / 1e6 : nil }
    }

    private static func bytes(interface: String) -> (down: UInt64, up: UInt64)? {
        data(interface: interface).map { ($0.ifi_ibytes, $0.ifi_obytes) }
    }

    /// Uses `IFMIB_IFDATA`. The better known `NET_RT_IFLIST2` wraps at 4 GiB for third-party apps.
    private static func data(interface: String) -> if_data64? {
        let index = if_nametoindex(interface)
        guard index != 0 else { return nil }
        var mib = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
        var data = ifmibdata(), size = MemoryLayout<ifmibdata>.size
        return sysctl(&mib, UInt32(mib.count), &data, &size, nil, 0) == 0 ? data.ifmd_data : nil
    }
}

/// Keeps track of the main physical connection. macOS tells us when it changes, so nothing is polled.
private final class PathWatcher: Sendable {
    struct Current { var interface: String?; var connection = NetworkReading.Connection.none }

    private let monitor = NWPathMonitor()
    private let state = Mutex(Current())

    var current: Current { state.withLock { $0 } }

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            // Interfaces come in order of preference. A VPN is type "other", so it is passed over when there is a physical one.
            let physical = path.status == .satisfied ? path.availableInterfaces.first { [.wifi, .wiredEthernet, .cellular].contains($0.type) } : nil
            let connection: NetworkReading.Connection = switch physical?.type {
            case .wifi: .wifi
            case .wiredEthernet: .ethernet
            case nil: .none
            default: .other
            }
            self?.state.withLock { $0 = Current(interface: physical?.name, connection: connection) }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    deinit { monitor.cancel() }
}
