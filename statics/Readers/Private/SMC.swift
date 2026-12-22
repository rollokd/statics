import Foundation
import IOKit

/// Temperatures, fans and power from the Mac's system controller. Apple publishes no list of sensors, so they are found by name.
final class SMC {
    private let connection: io_connect_t
    /// The keys for each named group of temperatures, in the order they are shown.
    private let groups: [(group: SensorReading.Group, keys: [UInt32])]
    private let fanCount: Int
    private let floats: Set<UInt32>

    var hasCPU: Bool { !keys(.cpu).isEmpty }
    var hasGPU: Bool { !keys(.gpu).isEmpty }

    /// Looks through every sensor once, which takes under a tenth of a second.
    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
        self.connection = connection
        var found: [SensorReading.Group: [UInt32]] = [:], floats: Set<UInt32> = []
        let count = Self.call(connection, key: Self.code("#KEY"), size: 4, command: .read).map { $0.loadBigEndian(at: 48) } ?? 0
        for index in 0..<min(count, 10_000) {
            guard let key = Self.call(connection, index: index, command: .keyAtIndex)?.load(at: 0),
                  let info = Self.call(connection, key: key, command: .info),
                  info.load(at: 28) == 4, info.load(at: 32) == Self.code("flt ") else { continue }
            floats.insert(key)
            if let group = SensorReading.Group(key: Self.name(key)) { found[group, default: []].append(key) }
        }
        groups = SensorReading.Group.allCases.compactMap { group in found[group].map { (group, $0) } }
        self.floats = floats
        // A one-byte count. Macs without fans have none, or report zero.
        fanCount = Int(Self.call(connection, key: Self.code("FNum"), size: 1, command: .read)?.bytes[48] ?? 0)
    }

    deinit { IOServiceClose(connection) }

    /// Average over the sensors that are reporting, in °C. Nil while none are.
    func cpuTemperature() -> Double? { average(keys(.cpu)) }
    /// The GPU's sensors stop reporting while it is idle.
    func gpuTemperature() -> Double? { average(keys(.gpu)) }

    func read() -> SensorReading {
        var reading = SensorReading()
        reading.temperatures = groups.compactMap { group in average(group.keys).map { .init(group: group.group, celsius: $0) } }
        reading.fans = (0..<fanCount).compactMap { index in
            guard let speed = float("F\(index)Ac") else { return nil }
            return .init(rpm: Double(speed), minimum: float("F\(index)Mn").map(Double.init), maximum: float("F\(index)Mx").map(Double.init))
        }
        reading.macWatts = float("PSTR").map(Double.init).flatMap { $0 > 0 ? $0 : nil }
        reading.chargerWatts = float("PDTR").map(Double.init)
        return reading
    }

    private func keys(_ group: SensorReading.Group) -> [UInt32] { groups.first { $0.group == group }?.keys ?? [] }

    private func float(_ name: String) -> Float? {
        let key = Self.code(name)
        guard floats.contains(key) else { return nil }
        return Self.call(connection, key: key, size: 4, command: .read).map { Float(bitPattern: $0.load(at: 48)) }.flatMap { $0.isFinite ? $0 : nil }
    }

    private func average(_ keys: [UInt32]) -> Double? {
        Self.average(keys.compactMap { Self.call(connection, key: $0, size: 4, command: .read)?.load(at: 48) }.map { Float(bitPattern: $0) })
    }

    /// Sensors of sleeping parts read up to 10 °C, which isn't a temperature.
    static func average(_ values: [Float]) -> Double? {
        let real = values.filter { $0 > 10 && $0 < 130 }
        return real.isEmpty ? nil : Double(real.reduce(0, +)) / Double(real.count)
    }

    // MARK: The controller's message format

    private enum Command: UInt8 { case read = 5, keyAtIndex = 8, info = 9 }

    /// An 80-byte message. The fields used are: 0 key, 28 size, 32 type, 40 result, 42 command, 44 index, 48 value.
    private struct Message {
        var bytes = [UInt8](repeating: 0, count: 80)
        func load(at offset: Int) -> UInt32 { bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) } }
        func loadBigEndian(at offset: Int) -> UInt32 { UInt32(bigEndian: load(at: offset)) }
        mutating func store(_ value: UInt32, at offset: Int) { bytes.withUnsafeMutableBytes { $0.storeBytes(of: value, toByteOffset: offset, as: UInt32.self) } }
    }

    private static func call(_ connection: io_connect_t, key: UInt32 = 0, size: UInt32 = 0, index: UInt32 = 0, command: Command) -> Message? {
        var input = Message(), output = Message()
        input.store(key, at: 0)
        input.store(size, at: 28)
        input.store(index, at: 44)
        input.bytes[42] = command.rawValue
        var length = 80
        let result = IOConnectCallStructMethod(connection, 2, &input.bytes, 80, &output.bytes, &length)
        return result == KERN_SUCCESS && output.bytes[40] == 0 ? output : nil
    }

    private static func code(_ text: String) -> UInt32 { text.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
    private static func name(_ key: UInt32) -> String { String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: key >> $0) }, as: UTF8.self) }
}
