import Foundation
import IOKit

/// GPU usage and memory, from the graphics driver's own statistics.
final class GPUReader {
    private var accelerator: io_registry_entry_t = 0

    init() {
        Registry.each("IOAccelerator") { entry in
            guard accelerator == 0 else { return }
            IOObjectRetain(entry)
            accelerator = entry
        }
    }

    deinit { if accelerator != 0 { IOObjectRelease(accelerator) } }

    func read() -> GPUReading? {
        guard accelerator != 0, let statistics = Registry.property(accelerator, "PerformanceStatistics", as: [String: Any].self) else { return nil }
        return Self.reading(from: statistics)
    }

    static func reading(from statistics: [String: Any]) -> GPUReading? {
        guard let percent = statistics["Device Utilization %"] as? Int else { return nil }
        return GPUReading(usage: min(1, max(0, Double(percent) / 100)), memory: statistics["In use system memory"] as? UInt64)
    }
}
