import Foundation
import IOKit.ps

/// The built-in battery. Nil on a Mac without one.
struct BatteryReader {
    func read() -> BatteryReading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            if let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
               let reading = Self.reading(from: details) { return reading }
        }
        return nil
    }

    static func reading(from details: [String: Any]) -> BatteryReading? {
        guard details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              details[kIOPSIsPresentKey] as? Bool ?? true,
              let current = details[kIOPSCurrentCapacityKey] as? Int,
              let maximum = details[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { return nil }
        let charge = min(1, max(0, Double(current) / Double(maximum)))
        let state: BatteryReading.State
        if details[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue { state = .onBattery }
        else if details[kIOPSIsChargingKey] as? Bool == true { state = .charging }
        else if details[kIOPSIsChargedKey] as? Bool == true { state = .full }
        else { state = .pluggedInNotCharging }
        // Below 0 means macOS is still working it out.
        let minutes: Int? = switch state {
        case .onBattery: details[kIOPSTimeToEmptyKey] as? Int
        case .charging: details[kIOPSTimeToFullChargeKey] as? Int
        case .full, .pluggedInNotCharging: nil
        }
        return BatteryReading(charge: charge, state: state, minutesLeft: minutes.flatMap { $0 > 0 ? $0 : nil })
    }
}

/// Battery details that only exist in undocumented places, so each one can be missing.
enum BatteryDetailsReader {
    /// °C, of the battery pack. The key moved in macOS 27, so both places are tried.
    static func temperature() -> Double? {
        var hundredths: Int?
        Registry.each("AppleSmartBattery") { hundredths = Registry.property($0, "Temperature") }
        if hundredths == nil {
            Registry.each("AppleSmartBatteryPack") { pack in
                hundredths = Registry.property(pack, "BatteryData", as: [String: Any].self)?["Temperature"] as? Int
            }
        }
        return hundredths.flatMap { $0 > 0 ? Double($0) / 100 : nil }
    }

    static func cycles() -> Int? {
        var cycles: Int?
        Registry.each("AppleSmartBattery") { cycles = Registry.property($0, "CycleCount") }
        return cycles
    }

    /// 0 to 1, the same figure as System Information. Our own sum from the raw capacities came out up to 3 points different.
    static func health() async -> Double? {
        await Shell.run("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"]).flatMap(health(fromReport:))
    }

    static func health(fromReport report: String) -> Double? {
        guard let match = report.firstMatch(of: /"sppower_battery_health_maximum_capacity"\s*:\s*"(\d+)\s*%"/) else { return nil }
        return Double(match.1).map { $0 / 100 }
    }
}

/// Calls back on the main thread whenever macOS reports a battery or charger change.
@MainActor
final class BatteryWatcher {
    private let onChange: () -> Void
    private var source: CFRunLoopSource?

    /// Lives as long as the app, so it never removes itself from the run loop.
    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        let me = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let watcher = Unmanaged<BatteryWatcher>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.onChange() }
        }, me)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }
}
