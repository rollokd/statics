import Foundation
import IOKit

/// Core usage from the kernel's tick counters. Each reading covers the time since the one before.
struct CPUReader {
    struct Ticks: Equatable {
        var user: UInt32, system: UInt32, idle: UInt32, nice: UInt32
    }

    private let layout: (tiers: [CoreTier], tierOfCore: [Int])
    private var last: [Ticks] = []

    init() {
        let count = Self.sysctlInt("hw.logicalcpu") ?? 1
        layout = Self.layout(
            clusters: (0..<count).map(Self.clusterType),
            names: (0..<(Self.sysctlInt("hw.nperflevels") ?? 0)).map { Self.sysctlString("hw.perflevel\($0).name") ?? "" })
    }

    /// Forget the last counts, so the next reading doesn't average over a sleep.
    mutating func reset() { last = [] }

    mutating func read() -> CPUReading? {
        guard let now = Self.ticks() else { return nil }
        defer { last = now }
        return Self.reading(from: last, to: now, tiers: layout.tiers, tierOfCore: layout.tierOfCore)
    }

    static func reading(from old: [Ticks], to new: [Ticks], tiers: [CoreTier], tierOfCore: [Int]) -> CPUReading? {
        guard old.count == new.count, !new.isEmpty else { return nil }
        var user = 0.0, system = 0.0, all = 0.0
        let cores = zip(old, new).enumerated().map { index, pair in
            let (a, b) = pair
            // The counters are 32-bit and wrap.
            let u = Double(b.user &- a.user) + Double(b.nice &- a.nice)
            let s = Double(b.system &- a.system), idle = Double(b.idle &- a.idle)
            let sum = u + s + idle
            user += u; system += s; all += sum
            return CPUReading.Core(tier: index < tierOfCore.count ? tierOfCore[index] : 0, usage: sum > 0 ? (u + s) / sum : 0)
        }
        guard all > 0 else { return nil }
        return CPUReading(user: user / all, system: system / all, cores: cores, tiers: tiers)
    }

    /// Works out which kind each core is.
    /// - Parameters:
    ///   - clusters: the registry's letter for each core. M1 to M4 use E and P. M5 and newer use E, M and P.
    ///   - names: the system's names for the kinds, fastest first.
    static func layout(clusters: [String?], names: [String]) -> (tiers: [CoreTier], tierOfCore: [Int]) {
        let slowestFirst = ["E", "M", "P"]
        let present = slowestFirst.filter { clusters.contains($0) }
        guard !present.isEmpty, clusters.allSatisfy({ $0.map(present.contains) ?? false }) else {
            return ([CoreTier(name: "Cores", role: .performance)], clusters.map { _ in 0 })
        }
        let fallback = ["E": "Efficiency", "M": "Performance", "P": present.contains("M") ? "Super" : "Performance"]
        let systemNames = names.count == present.count && !names.contains("") ? Array(names.reversed()) : present.map { fallback[$0]! }
        let tiers = zip(present, systemNames).map { letter, name in
            let role: CoreTier.Role = switch letter {
            case "E": .efficiency
            case "P" where present.contains("M"): .third
            default: .performance
            }
            return CoreTier(name: name, role: role)
        }
        return (tiers, clusters.map { present.firstIndex(of: $0!)! })
    }

    private static func ticks() -> [Ticks]? {
        var count: natural_t = 0, infoCount: mach_msg_type_number_t = 0
        var info: processor_info_array_t?
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS, let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        return (0..<Int(count)).map { core in
            func value(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[core * Int(CPU_STATE_MAX) + Int(state)]) }
            return Ticks(user: value(CPU_STATE_USER), system: value(CPU_STATE_SYSTEM), idle: value(CPU_STATE_IDLE), nice: value(CPU_STATE_NICE))
        }
    }

    private static func clusterType(core: Int) -> String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus/cpu\(core)")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let data = IORegistryEntryCreateCFProperty(entry, "cluster-type" as CFString, nil, 0)?.takeRetainedValue() as? Data else { return nil }
        return String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0, size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? Int(value) : nil
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}
