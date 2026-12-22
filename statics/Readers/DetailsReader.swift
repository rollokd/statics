import CoreWLAN
import Foundation

/// The readings that are only worth taking while the dropdown is open.
final class DetailsReader {
    // Set up on first use, so Statics costs nothing extra until the dropdown is first opened.
    private lazy var speeds = IOReport()
    private lazy var sensors = SMC()

    /// Starts measuring speeds. They are averages between two readings, so they need this first.
    func begin() {
        speeds?.reset()
        _ = speeds?.read()
    }

    /// Speeds are averages since the last reading, so a reading straight after `begin` leaves them out.
    func read(interface: String?, measuresSpeeds: Bool = true) -> (details: Details, gpuActive: Double?) {
        let speed = measuresSpeeds ? speeds?.read() : nil
        var details = Details()
        details.cpuClock = speed?.cpuClock
        details.gpuClock = speed?.gpuClock
        details.gpuWatts = speed?.gpuWatts
        details.sensors = sensors?.read()
        details.cpuTemperature = details.sensors?.temperature(.cpu)
        details.gpuTemperature = details.sensors?.temperature(.gpu)
        details.batteryTemperature = BatteryDetailsReader.temperature()
        details.link = interface.map(Self.link)
        details.powerModes = PowerModeSwitch.read()
        details.abilities = .init(
            cpuClock: speeds != nil, cpuTemperature: sensors?.hasCPU ?? false, gpuSpeeds: speeds != nil, gpuTemperature: sensors?.hasGPU ?? false)
        return (details, speed?.gpuActive)
    }

    private static func link(_ interface: String) -> NetworkLink {
        var link = NetworkLink(address: address(of: interface))
        // The network's name would need permission to use location, so it isn't asked for.
        if let wifi = CWWiFiClient.shared().interface(withName: interface), wifi.powerOn() {
            let signal = wifi.rssiValue(), rate = wifi.transmitRate()
            link.signal = signal < 0 ? .init(decibels: signal) : nil
            link.speed = rate > 0 ? rate : nil
        } else {
            link.speed = NetworkReader.linkSpeed(interface: interface)
        }
        return link
    }

    /// The IPv4 address, or an IPv6 one if there is no other.
    private static func address(of interface: String) -> String? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return nil }
        defer { freeifaddrs(first) }
        var fallback: String?
        for entry in sequence(first: first, next: { $0?.pointee.ifa_next }) {
            guard let entry, let address = entry.pointee.ifa_addr, String(cString: entry.pointee.ifa_name) == interface else { continue }
            let family = Int32(address.pointee.sa_family)
            guard family == AF_INET || family == AF_INET6 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let text = String(decoding: host.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            if family == AF_INET { return text }
            if !text.hasPrefix("fe80") { fallback = fallback ?? text }
        }
        return fallback
    }
}
