import Foundation
import IOKit

/// Temperatures from the Mac's system controller. Apple publishes no list of sensors, so they are found by name.
final class SMC {
    private let connection: io_connect_t
    private let cpuKeys: [UInt32]
    private let gpuKeys: [UInt32]

    var hasCPU: Bool { !cpuKeys.isEmpty }
    var hasGPU: Bool { !gpuKeys.isEmpty }

    /// Looks through every sensor once, which takes around a tenth of a second.
    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
        self.connection = connection
        var cpu: [UInt32] = [], gpu: [UInt32] = []
        let count = Self.call(connection, key: Self.code("#KEY"), size: 4, command: .read).map { $0.loadBigEndian(at: 48) } ?? 0
        for index in 0..<min(count, 10_000) {
            guard let key = Self.call(connection, index: index, command: .keyAtIndex)?.load(at: 0) else { continue }
            let group = key >> 16
            guard [Self.prefix("Tp"), Self.prefix("Te"), Self.prefix("Tg")].contains(group),
                  let info = Self.call(connection, key: key, command: .info),
                  info.load(at: 28) == 4, info.load(at: 32) == Self.code("flt ") else { continue }
            if group == Self.prefix("Tg") { gpu.append(key) } else { cpu.append(key) }
        }
        cpuKeys = cpu
        gpuKeys = gpu
    }

    deinit { IOServiceClose(connection) }

    /// Average over the sensors that are reporting, in °C. Nil while none are.
    func cpuTemperature() -> Double? { average(cpuKeys) }
    /// The GPU's sensors stop reporting while it is idle.
    func gpuTemperature() -> Double? { average(gpuKeys) }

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
    private static func prefix(_ text: String) -> UInt32 { code(text) }
}
