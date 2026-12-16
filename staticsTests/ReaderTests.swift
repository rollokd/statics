import Foundation
import IOKit.ps
import Testing
@testable import statics

struct CPUReaderTests {
    typealias Ticks = CPUReader.Ticks
    let tiers = [CoreTier(name: "Efficiency", role: .efficiency), CoreTier(name: "Performance", role: .performance)]

    @Test func measuresEachCoreAndTheTotal() throws {
        let old = [Ticks(user: 100, system: 100, idle: 100, nice: 0), Ticks(user: 0, system: 0, idle: 0, nice: 0)]
        let new = [Ticks(user: 130, system: 120, idle: 150, nice: 0), Ticks(user: 0, system: 0, idle: 100, nice: 0)]
        let reading = try #require(CPUReader.reading(from: old, to: new, tiers: tiers, tierOfCore: [0, 1]))
        #expect(reading.cores.map(\.usage) == [0.5, 0])
        #expect(reading.cores.map(\.tier) == [0, 1])
        #expect(reading.user == 0.15)
        #expect(reading.system == 0.1)
    }

    @Test func survivesCountersWrapping() throws {
        let old = [Ticks(user: .max - 9, system: 0, idle: 0, nice: 0)], new = [Ticks(user: 40, system: 0, idle: 50, nice: 0)]
        #expect(try #require(CPUReader.reading(from: old, to: new, tiers: tiers, tierOfCore: [0])).user == 0.5)
    }

    @Test func hasNoReadingWithoutTwoCounts() {
        let now = [Ticks(user: 1, system: 1, idle: 1, nice: 0)]
        #expect(CPUReader.reading(from: [], to: now, tiers: tiers, tierOfCore: [0]) == nil)
        #expect(CPUReader.reading(from: now, to: now, tiers: tiers, tierOfCore: [0]) == nil)
    }

    @Test func knowsTwoKindsOfCore() {
        let layout = CPUReader.layout(clusters: ["E", "E", "P"], names: ["Performance", "Efficiency"])
        #expect(layout.tiers == tiers)
        #expect(layout.tierOfCore == [0, 0, 1])
    }

    @Test func knowsThreeKindsOfCoreInAnyOrder() {
        let layout = CPUReader.layout(clusters: ["E", "P", "M"], names: ["Super", "Performance", "Efficiency"])
        #expect(layout.tiers.map(\.name) == ["Efficiency", "Performance", "Super"])
        #expect(layout.tiers.map(\.role) == [.efficiency, .performance, .third])
        #expect(layout.tierOfCore == [0, 2, 1])
    }

    @Test func treatsUnknownCoresAsOneKind() {
        let layout = CPUReader.layout(clusters: ["E", nil], names: [])
        #expect(layout.tiers.count == 1)
        #expect(layout.tierOfCore == [0, 0])
    }
}

struct MemoryReaderTests {
    @Test func splitsMemoryLikeActivityMonitor() {
        let reading = MemoryReader.reading(internalPages: 60, purgeable: 10, wired: 20, compressed: 5, pageSize: 2, total: 400)
        #expect(reading.app == 100)
        #expect(reading.used == 150)
        #expect(reading.available == 250)
        #expect(reading.usedShare == 0.375)
    }
}

struct NetworkReaderTests {
    typealias Count = NetworkReader.Count
    let start = Count(interface: "en0", down: 1000, up: 500, time: 10)

    @Test func dividesByTheRealElapsedTime() {
        let speed = NetworkReader.speed(from: start, to: Count(interface: "en0", down: 6000, up: 1000, time: 12.5))
        #expect(speed == .init(down: 2000, up: 200))
    }

    @Test(arguments: [
        Count(interface: "en0", down: 10, up: 600, time: 12), // the counter started again
        Count(interface: "en7", down: 6000, up: 1000, time: 12), // another connection
        Count(interface: "en0", down: 6000, up: 1000, time: 10), // no time has passed
    ])
    func doesNotInventASpike(next: Count) {
        #expect(NetworkReader.speed(from: start, to: next) == nil)
    }
}

struct BatteryReaderTests {
    func details(_ changes: [String: Any]) -> [String: Any] {
        [kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSCurrentCapacityKey: 43, kIOPSMaxCapacityKey: 100,
         kIOPSPowerSourceStateKey: kIOPSACPowerValue, kIOPSIsChargingKey: false].merging(changes) { $1 }
    }

    @Test func readsTimeLeftOnBattery() {
        let reading = BatteryReader.reading(from: details([kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue, kIOPSTimeToEmptyKey: 321]))
        #expect(reading == BatteryReading(charge: 0.43, state: .onBattery, minutesLeft: 321))
    }

    @Test func treatsMinusOneAsStillCalculating() {
        let reading = BatteryReader.reading(from: details([kIOPSIsChargingKey: true, kIOPSTimeToFullChargeKey: -1]))
        #expect(reading == BatteryReading(charge: 0.43, state: .charging, minutesLeft: nil))
    }

    @Test func pluggedInIsNotTheSameAsCharging() {
        #expect(BatteryReader.reading(from: details([:]))?.state == .pluggedInNotCharging)
        #expect(BatteryReader.reading(from: details([kIOPSIsChargedKey: true]))?.state == .full)
    }

    @Test func ignoresOtherPowerSources() {
        #expect(BatteryReader.reading(from: details([kIOPSTypeKey: "UPS"])) == nil)
    }
}
