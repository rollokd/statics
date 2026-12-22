import AppKit

/// Starts the sampler, keeps its pace right as the Mac sleeps, wakes or enters Low Power Mode, and passes readings on.
@MainActor
final class SamplingController {
    let live = LiveReadings()
    /// Everything the dropdown shows. Only updated while it is open, so a closed dropdown costs no drawing.
    let dropdown: DropdownModel
    private let sampler: Sampler
    private let apps: AppLists
    private let power = PowerTracker()
    private var pacing = Pacing()
    private var batteryWatcher: BatteryWatcher?
    private var powerLookup: Task<Void, Never>?
    private var factsReadAt: Date?
    private var observers: [Any] = []

    init(file: HistoryFile, dropdown: DropdownModel) {
        self.dropdown = dropdown
        let live = live, power = power
        sampler = Sampler(file: file) { output in
            switch output {
            case .update(let sample), .change(let sample):
                var isUpdate = false
                if case .update = output { isUpdate = true }
                live.apply(sample, isUpdate: isUpdate)
                power.update(sample.battery)
                if dropdown.isOpen { dropdown.show(live, power: power.change) }
            case .gpuWatts(let watts): if live.gpuWatts != watts { live.gpuWatts = watts }
            case .sensors(let sensors): if live.sensors != sensors { live.sensors = sensors }
            case .details(let details): if dropdown.isOpen { dropdown.show(details) }
            case .history(let history, let totals): if dropdown.isOpen { dropdown.show(history, totals) }
            }
        }
        apps = AppLists { metric, list in dropdown.show(list, for: metric) }
    }

    func start(every seconds: Int) {
        pacing.chosen = seconds
        pacing.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        live.isLowPowerMode = pacing.lowPowerMode
        Task { [sampler, pacing] in await sampler.start(pacing) }
        batteryWatcher = BatteryWatcher { [sampler] in Task { await sampler.batteryChanged() } }

        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.update { $0.displayAsleep = true } }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.update { $0.displayAsleep = false } }
        observe(workspace, NSWorkspace.didWakeNotification) { controller in
            controller.power.macWoke()
            Task { [sampler = controller.sampler] in await sampler.startAfresh() }
        }
        observe(.default, .NSProcessInfoPowerStateDidChange) { controller in
            let isOn = ProcessInfo.processInfo.isLowPowerModeEnabled
            controller.live.isLowPowerMode = isOn
            controller.update { $0.lowPowerMode = isOn }
        }
    }

    func setInterval(_ seconds: Int) { update { $0.chosen = seconds } }

    func setNeedsWatts(_ needed: Bool) { Task { [sampler] in await sampler.setNeedsWatts(needed) } }
    func setNeedsSensors(_ needed: Bool) { Task { [sampler] in await sampler.setNeedsSensors(needed) } }

    func setOpen(_ open: Bool) {
        if open {
            dropdown.show(live, power: power.change)
            readFacts()
        } else { watchApps(nil) }
        Task { [sampler] in await sampler.setOpen(open) }
    }

    /// Reads the busiest apps for the card that is open.
    func watchApps(_ metric: Metric?) {
        powerLookup?.cancel()
        if metric == .battery {
            powerLookup = Task { [power, live, dropdown, sampler] in
                // Not for a card the pointer only passes.
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                let entries = await power.lookUpIfNeeded()
                await sampler.fillCharge(entries)
                if dropdown.isOpen { dropdown.show(live, power: power.change) }
            }
        }
        Task { [apps, pacing] in await apps.watch(metric, every: pacing.seconds) }
    }

    /// Saves history without needing the main thread.
    var save: @Sendable () async -> Void { { [sampler] in await sampler.save() } }

    /// Health figures take a moment and barely change, so once a day is enough.
    private func readFacts() {
        guard factsReadAt.map({ Date.now.timeIntervalSince($0) > 86_400 }) ?? true else { return }
        factsReadAt = .now
        Task { [dropdown] in
            let used = await Task.detached(priority: .utility) { StaticsDriveLifeUsed() }.value
            let cycles = BatteryDetailsReader.cycles()
            dropdown.facts = Facts(batteryCycles: cycles, driveHealth: used < 0 ? nil : max(0, 1 - Double(used) / 100))
            if cycles != nil { dropdown.facts.batteryHealth = await BatteryDetailsReader.health() }
        }
    }

    private func update(_ change: (inout Pacing) -> Void) {
        change(&pacing)
        Task { [sampler, pacing] in await sampler.change(to: pacing) }
    }

    /// Low Power Mode changes can arrive on any thread, so everything is delivered on the main one.
    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (SamplingController) -> Void) {
        observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        })
    }
}

/// Remembers when the charger was last plugged in or unplugged.
@MainActor
final class PowerTracker {
    struct Change: Equatable { let date: Date; let onBattery: Bool }

    /// Nil until it is known. Never guessed.
    private(set) var change: Change?
    private var isOnBattery: Bool?
    private var slept = false
    private var needsLookup = true

    /// Nil battery means the Mac has none, or it couldn't be read.
    func update(_ battery: BatteryReading?) {
        guard let battery else { return }
        let onBattery = battery.state == .onBattery
        if let isOnBattery, isOnBattery != onBattery {
            // If it happened during a sleep, only macOS knows when.
            change = slept ? nil : Change(date: .now, onBattery: onBattery)
            needsLookup = slept
        }
        isOnBattery = onBattery
        slept = false
    }

    func macWoke() { slept = true }

    /// Looks in macOS's power log if we weren't watching. That is slow, so it waits until the battery card is opened.
    /// Returns everything it read, or nothing if there was no need.
    func lookUpIfNeeded() async -> [PowerHistory.Entry] {
        guard needsLookup, isOnBattery != nil else { return [] }
        needsLookup = false
        let entries = await PowerHistory.read(since: .now - 86_400)
        if change == nil, let found = PowerHistory.lastChange(in: entries), found.onBattery == isOnBattery {
            change = Change(date: found.date, onBattery: found.onBattery)
        }
        return entries
    }
}
