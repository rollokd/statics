import Foundation

/// Clock speeds and GPU power from IOReport, a private Apple library. It is loaded by name, so if Apple removes it
/// these readings go missing and everything else carries on.
final class IOReport {
    struct Reading: Equatable, Sendable {
        /// Average clock speed while active, in GHz.
        var cpuClock: Double?
        var gpuClock: Double?
        /// Share of time the GPU was doing anything, 0 to 1.
        var gpuActive: Double?
        var gpuWatts: Double?
    }

    private typealias Dict = CFDictionary
    private typealias CopyChannels = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
    private typealias Subscribe = @convention(c) (
        UnsafeMutableRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?) -> OpaquePointer?
    private typealias CreateSamples = @convention(c) (OpaquePointer, CFMutableDictionary?, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias CreateDelta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias GetText = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias GetInteger = @convention(c) (CFDictionary, Int32) -> Int64
    private typealias GetCount = @convention(c) (CFDictionary) -> Int32
    private typealias GetTextAt = @convention(c) (CFDictionary, Int32) -> Unmanaged<CFString>?

    private let createSamples: CreateSamples, createDelta: CreateDelta
    private let channelName: GetText, unitLabel: GetText
    private let integerValue: GetInteger, stateCount: GetCount, stateName: GetTextAt, residency: GetInteger

    private let subscription: OpaquePointer
    private let channels: CFMutableDictionary
    private let speeds: Speeds
    private var last: (sample: CFDictionary, time: Double)?

    /// Clock speeds in GHz for each performance state, slowest first.
    struct Speeds {
        var efficiency: [Double] = []
        var performance: [Double] = []
        var gpu: [Double] = []
    }

    init?() {
        guard let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY) else { return nil }
        func load<T>(_ name: String, as type: T.Type = T.self) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: type) } }
        guard let copyChannels: CopyChannels = load("IOReportCopyChannelsInGroup"),
              let subscribe: Subscribe = load("IOReportCreateSubscription"),
              let createSamples: CreateSamples = load("IOReportCreateSamples"),
              let createDelta: CreateDelta = load("IOReportCreateSamplesDelta"),
              let channelName: GetText = load("IOReportChannelGetChannelName"),
              let unitLabel: GetText = load("IOReportChannelGetUnitLabel"),
              let integerValue: GetInteger = load("IOReportSimpleGetIntegerValue"),
              let stateCount: GetCount = load("IOReportStateGetCount"),
              let stateName: GetTextAt = load("IOReportStateGetNameForIndex"),
              let residency: GetInteger = load("IOReportStateGetResidency") else { return nil }
        self.createSamples = createSamples; self.createDelta = createDelta
        self.channelName = channelName; self.unitLabel = unitLabel
        self.integerValue = integerValue; self.stateCount = stateCount
        self.stateName = stateName; self.residency = residency

        // Subscribe only to the channels we use. The energy group alone has over a hundred.
        var wanted: [CFDictionary] = []
        var first: CFDictionary?
        func add(_ group: String, _ subgroup: String?, where keep: (String) -> Bool) {
            guard let found = copyChannels(group as CFString, subgroup as CFString?, 0, 0, 0)?.takeRetainedValue() else { return }
            first = first ?? found
            let list = (found as NSDictionary)["IOReportChannels"] as? [CFDictionary] ?? []
            wanted += list.filter { keep((channelName($0)?.takeUnretainedValue() as String?) ?? "") }
        }
        add("Energy Model", nil) { $0 == "GPU Energy" }
        add("GPU Stats", "GPU Performance States") { $0 == "GPUPH" }
        add("CPU Stats", "CPU Core Performance States") { _ in true }
        guard let first, !wanted.isEmpty, let request = CFDictionaryCreateMutableCopy(nil, 0, first) else { return nil }
        (request as NSMutableDictionary)["IOReportChannels"] = wanted
        var subscribed: Unmanaged<CFMutableDictionary>?
        guard let subscription = subscribe(nil, request, &subscribed, 0, nil), let subscribed else { return nil }
        self.subscription = subscription
        channels = subscribed.takeRetainedValue()
        speeds = Self.speeds()
    }

    /// Averages since the previous call. Nil the first time, and after `reset`.
    func read() -> Reading? {
        guard let sample = createSamples(subscription, channels, nil)?.takeRetainedValue() else { return nil }
        let now = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9
        defer { last = (sample, now) }
        guard let last, now - last.time > 0.05, let delta = createDelta(last.sample, sample, nil)?.takeRetainedValue(),
              let list = (delta as NSDictionary)["IOReportChannels"] as? [CFDictionary] else { return nil }
        var reading = Reading()
        var active = 0.0, weighted = 0.0, understood = true
        for channel in list {
            let name = (channelName(channel)?.takeUnretainedValue() as String?) ?? ""
            if name == "GPU Energy" {
                let unit = ((unitLabel(channel)?.takeUnretainedValue() as String?) ?? "").trimmingCharacters(in: .whitespaces)
                let perJoule: Double? = ["mJ": 1e3, "uJ": 1e6, "nJ": 1e9][unit]
                reading.gpuWatts = perJoule.map { max(0, Double(integerValue(channel, 0)) / $0 / (now - last.time)) }
            } else if name == "GPUPH" {
                let use = Self.average(states(channel), speeds: speeds.gpu)
                reading.gpuActive = use.share
                reading.gpuClock = use.clock
            } else if name.contains("CPU") {
                // Newer chips renamed their cores and moved the tables. Show nothing rather than guess.
                let table = name.contains("ECPU") ? speeds.efficiency : name.contains("PCPU") ? speeds.performance : []
                let states = states(channel), use = Self.average(states, speeds: table)
                let time = Double(states.filter { !$0.idle }.reduce(0) { $0 + $1.time })
                guard time > 0 else { continue }
                guard let clock = use.clock else { understood = false; continue }
                active += time
                weighted += time * clock
            }
        }
        if understood, active > 0 { reading.cpuClock = weighted / active }
        return reading
    }

    func reset() { last = nil }

    struct State { let idle: Bool; let time: Int64 }

    private func states(_ channel: CFDictionary) -> [State] {
        (0..<stateCount(channel)).map { index in
            let name = (stateName(channel, index)?.takeUnretainedValue() as String?) ?? ""
            return State(idle: ["IDLE", "DOWN", "OFF"].contains(name), time: residency(channel, index))
        }
    }

    /// The share of time spent active, and the average speed while active. The speed is nil if time was spent in a state the table doesn't cover.
    static func average(_ states: [State], speeds: [Double]) -> (share: Double?, clock: Double?) {
        let all = states.reduce(0) { $0 + $1.time }, working = states.filter { !$0.idle }
        let active = working.reduce(0) { $0 + $1.time }
        guard all > 0 else { return (nil, nil) }
        let share = Double(active) / Double(all)
        guard active > 0 else { return (share, nil) }
        var weighted = 0.0
        for (index, state) in working.enumerated() where state.time > 0 {
            guard index < speeds.count else { return (share, nil) }
            weighted += Double(state.time) * speeds[index]
        }
        return (share, weighted / Double(active))
    }

    private static func speeds() -> Speeds {
        var speeds = Speeds()
        Registry.each("AppleARMIODevice") { entry in
            guard Registry.name(entry) == "pmgr" else { return }
            func table(_ key: String) -> [Double] { Registry.property(entry, key, as: Data.self).map(Self.table) ?? [] }
            speeds = Speeds(efficiency: table("voltage-states1-sram"), performance: table("voltage-states5-sram"), gpu: table("voltage-states9"))
        }
        return speeds
    }

    /// Pairs of 32-bit numbers: a speed, then a voltage. Speeds are in Hz up to M3 and in kHz from M4.
    static func table(_ data: Data) -> [Double] {
        let words = data.withUnsafeBytes { raw in (0..<raw.count / 8).map { raw.loadUnaligned(fromByteOffset: $0 * 8, as: UInt32.self) } }
        let perGigahertz = (words.max() ?? 0) > 50_000_000 ? 1e9 : 1e6
        return words.filter { $0 > 0 }.map { Double($0) / perGigahertz }
    }
}
