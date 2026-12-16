import Testing
@testable import statics

struct PacingTests {
    @Test(arguments: [
        (Pacing(), 2),
        (Pacing(chosen: 1, lowPowerMode: true), 5),
        (Pacing(chosen: 10, lowPowerMode: true), 10),
        (Pacing(chosen: 1, displayAsleep: true), 60),
    ])
    func picksTheInterval(pacing: Pacing, seconds: Int) { #expect(pacing.seconds == seconds) }
}

struct FormatTests {
    @Test(arguments: [
        (0, "0 KB/s"), (999_499, "999 KB/s"), (999_500, "1.0 MB/s"), (18_300_000, "18.3 MB/s"),
        (99_950_000, "100 MB/s"), (1_250_000_000, "1.2 GB/s"),
    ] as [(Double, String)])
    func speeds(bytes: Double, text: String) { #expect(Format.speed(bytes) == text) }

    @Test func battery() {
        #expect(Format.battery(.init(charge: 0.43, state: .onBattery, minutesLeft: 321)) == "43%  ·  5:21 left")
        #expect(Format.battery(.init(charge: 0.43, state: .onBattery, minutesLeft: nil)) == "43%  ·  Calculating")
    }
}

struct MenuBarContentTests {
    let tiers = [CoreTier(name: "Efficiency", role: .efficiency)]
    func content(core: Double, memory: UInt64 = 50) -> MenuBarContent {
        MenuBarContent(
            cpu: CPUReading(user: core, system: 0, cores: [.init(tier: 0, usage: core)], tiers: tiers),
            memory: MemoryReading(app: memory, wired: 0, compressed: 0, total: 1000), network: nil, battery: nil)
    }

    @Test func ignoresChangesTooSmallToSee() {
        #expect(content(core: 0.5) == content(core: 0.505))
        #expect(content(core: 0.5, memory: 500) == content(core: 0.5, memory: 502))
    }

    @Test func noticesVisibleChanges() {
        #expect(content(core: 0.5) != content(core: 0.6))
        #expect(content(core: 0.5, memory: 500) != content(core: 0.5, memory: 510))
    }

    @Test func showsMissingReadingsAsMissing() {
        let empty = MenuBarContent(cpu: nil, memory: nil, network: nil, battery: nil)
        #expect(empty.cores == nil && empty.memory == nil && empty.up == nil && empty.battery == nil)
    }
}
