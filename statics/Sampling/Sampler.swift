import Foundation

/// Takes all regular readings on one timer, away from the main thread, and records history.
actor Sampler {
    enum Output: Sendable {
        case update(Sample)
        /// Something changed between updates.
        case change(Sample)
        case details(Details)
        case gpuWatts(Double?)
        case sensors(SensorReading?)
        case history(History, DayTotals?)
    }

    private var cpu = CPUReader()
    private let gpu = GPUReader()
    private let memory = MemoryReader()
    private var network = NetworkReader()
    private let storage = StorageSpeedReader()
    private let battery = BatteryReader()
    private lazy var details = DetailsReader()

    private let file: HistoryFile
    private var history: History
    private var totals: DayTotals?

    private var pacing = Pacing()
    private var isOpen = false
    private var lastDetails: Details?
    /// The menu bar item shows GPU watts, which needs one detailed reading even with the dropdown closed.
    private var needsWatts = false
    private lazy var watts = IOReport()
    /// The menu bar item shows a fan or temperature, read with each update.
    private var needsSensors = false
    private lazy var sensors = SMC()
    private var loop: Task<Void, Never>?
    private var sample = Sample()
    /// When the last update was taken. Nil after a sleep, so history isn't filled in for that time.
    private var lastUpdate: Date?
    private var awake = AwakeCheck()
    private var everyMinute: ContinuousClock.Instant?
    private var lastSave = ContinuousClock.now
    private let deliver: @MainActor (Output) -> Void

    init(file: HistoryFile, deliver: @escaping @MainActor (Output) -> Void) {
        self.file = file
        self.deliver = deliver
        (history, totals) = file.load()
    }

    func start(_ pacing: Pacing) {
        self.pacing = pacing
        takeFirstCounts()
        run(after: Self.firstDelay)
    }

    /// Speeds and CPU use need two counts, so the first pair is taken quickly instead of waiting a full interval.
    private static let firstDelay = Duration.milliseconds(500)

    /// Any older counts are dropped. After a sleep, they would give a misleading average.
    private func takeFirstCounts() {
        cpu.reset()
        network.reset()
        storage.reset()
        _ = cpu.read()
        _ = network.read()
        _ = storage.read()
        lastUpdate = .now
        awake = AwakeCheck()
    }

    func change(to pacing: Pacing) {
        guard pacing != self.pacing else { return }
        self.pacing = pacing
        // Waking the display shouldn't wait out the rest of a slow interval.
        run(after: .milliseconds(200))
    }

    func startAfresh() { start(pacing) }

    func batteryChanged() async {
        sample.battery = battery.read()
        await deliver(.change(sample))
    }

    /// Adds what macOS knows about the battery from before Statics was running.
    func fillCharge(_ entries: [PowerHistory.Entry]) async {
        guard !entries.isEmpty else { return }
        let latest = battery.read().map { PowerHistory.Entry(date: .now, onBattery: $0.state == .onBattery, charge: $0.charge) }
        history.fillCharge(entries + (latest.map { [$0] } ?? []), now: .now)
        if isOpen { await deliver(.history(history, totals)) }
    }

    /// Takes the detailed readings only while the dropdown is open.
    func setOpen(_ open: Bool) async {
        guard open != isOpen else { return }
        isOpen = open
        guard open else { return }
        await deliver(.history(history, totals))
        details.begin()
        // Everything but the speeds is up to date at once. The speeds need time to average over.
        await readDetails(measuresSpeeds: false)
        try? await Task.sleep(for: .milliseconds(300))
        await readDetails()
    }

    func setNeedsWatts(_ needed: Bool) {
        needsWatts = needed
        watts?.reset()
    }

    func setNeedsSensors(_ needed: Bool) { needsSensors = needed }

    func save() {
        file.save(history, totals)
        lastSave = .now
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
        // The timer can fire before macOS says the Mac woke up.
        guard awake.stayedAwake() else {
            takeFirstCounts()
            return Self.firstDelay
        }
        sample.cpu = cpu.read()
        sample.gpu = gpu.read()
        sample.memory = memory.read()
        sample.network = network.read()
        sample.storage = storage.read()
        if everyMinute.map({ .now - $0 > .seconds(58) }) ?? true {
            everyMinute = .now
            storage.refreshDrives()
            sample.volumes = VolumeReader.read()
            // macOS reports battery changes itself. This is a safety net.
            sample.battery = battery.read()
        } else if sample.battery?.isCalculatingTime == true {
            // Don't leave the time blank for up to a minute after macOS has it.
            sample.battery = battery.read()
        }
        await record()
        await deliver(.update(sample))
        if needsWatts { await deliver(.gpuWatts(watts?.read()?.gpuWatts)) }
        if needsSensors { await deliver(.sensors(sensors?.read())) }
        if isOpen { await readDetails() }
        return .seconds(pacing.seconds)
    }

    private func record() async {
        let now = Date.now
        defer { lastUpdate = now }
        guard let lastUpdate, now > lastUpdate else { return }
        history.add(sample.lanes, from: lastUpdate, to: now)
        if let speed = sample.network?.speed {
            totals = totals ?? DayTotals(day: Calendar.current.startOfDay(for: now))
            totals?.add(speed, seconds: now.timeIntervalSince(lastUpdate), at: now)
        }
        if .now - lastSave > .seconds(300) { save() }
        if isOpen, History.minute(of: now) != History.minute(of: lastUpdate) { await deliver(.history(history, totals)) }
    }

    private func readDetails(measuresSpeeds: Bool = true) async {
        guard isOpen else { return }
        var (details, gpuActive) = details.read(interface: network.interface, measuresSpeeds: measuresSpeeds)
        if !measuresSpeeds, let last = lastDetails {
            // The last speeds stand in until new ones are measured.
            details.cpuClock = last.cpuClock
            details.gpuClock = last.gpuClock
            details.gpuWatts = last.gpuWatts
        }
        lastDetails = details
        // The driver sometimes reports 0% for a GPU that is fully busy.
        if let usage = sample.gpu?.usage, let gpuActive, usage < 0.03, gpuActive > 0.6 {
            sample.gpu = GPUReading(usage: gpuActive, memory: sample.gpu?.memory)
            await deliver(.change(sample))
        }
        await deliver(.details(details))
    }
}
