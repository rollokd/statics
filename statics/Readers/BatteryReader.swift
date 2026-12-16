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
