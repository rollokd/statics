import AppKit

/// Takes all regular readings on one timer, away from the main thread.
actor Sampler {
    private var cpu = CPUReader()
    private let memory = MemoryReader()
    private var network = NetworkReader()
    private let battery = BatteryReader()

    private var pacing = Pacing()
    private var loop: Task<Void, Never>?
    private var sample = Sample()
    private var batteryReadAt: ContinuousClock.Instant?
    private let deliver: @MainActor (Sample) -> Void

    init(deliver: @escaping @MainActor (Sample) -> Void) { self.deliver = deliver }

    func start(_ pacing: Pacing) {
        self.pacing = pacing
        // CPU and network need two counts, so take the first pair quickly instead of waiting a full interval.
        _ = cpu.read()
        _ = network.read()
        run(after: .milliseconds(500))
    }

    func change(to pacing: Pacing) {
        guard pacing != self.pacing else { return }
        let wokeUp = self.pacing.displayAsleep && !pacing.displayAsleep
        self.pacing = pacing
        if wokeUp { startAfresh() } else { run(after: .seconds(pacing.seconds)) }
    }

    /// After a sleep, the old counts would give a misleading average.
    func startAfresh() {
        cpu.reset()
        network.reset()
        start(pacing)
    }

    func batteryChanged() async {
        batteryReadAt = .now
        sample.battery = battery.read()
        await deliver(sample)
    }

    private func run(after delay: Duration) {
        loop?.cancel()
        loop = Task(priority: .utility) { [weak self] in
            var delay = delay
            while true {
                do { try await Task.sleep(for: delay, tolerance: delay / 10) } catch { return }
                guard let next = await self?.tick() else { return }
                delay = next
            }
        }
    }

    private func tick() async -> Duration {
        sample.cpu = cpu.read()
        sample.memory = memory.read()
        sample.network = network.read()
        // macOS tells us about battery changes. Once a minute is a safety net.
        if batteryReadAt.map({ .now - $0 > .seconds(60) }) ?? true {
            batteryReadAt = .now
            sample.battery = battery.read()
        }
        await deliver(sample)
        return .seconds(pacing.seconds)
    }
}

/// Starts the sampler and keeps its pace right as the Mac sleeps, wakes or enters Low Power Mode.
@MainActor
final class SamplingController {
    let live = LiveReadings()
    private let sampler: Sampler
    private var pacing = Pacing()
    private var batteryWatcher: BatteryWatcher?

    init() {
        let live = live
        sampler = Sampler { live.apply($0) }
    }

    func start() {
        pacing.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        Task { [sampler, pacing] in await sampler.start(pacing) }
        batteryWatcher = BatteryWatcher { [sampler] in Task { await sampler.batteryChanged() } }

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(displaySlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(macWoke), name: NSWorkspace.didWakeNotification, object: nil)
        // Low Power Mode changes can arrive on any thread.
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update { $0.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled } }
        }
    }

    @objc private func displaySlept() { update { $0.displayAsleep = true } }
    @objc private func displayWoke() { update { $0.displayAsleep = false } }
    @objc private func macWoke() { Task { [sampler] in await sampler.startAfresh() } }

    private func update(_ change: (inout Pacing) -> Void) {
        change(&pacing)
        Task { [sampler, pacing] in await sampler.change(to: pacing) }
    }
}
