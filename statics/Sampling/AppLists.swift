import Foundation

/// Finds the busiest apps for one metric, only while its card is open.
actor AppLists {
    private var names = ProcessNames()
    private var loop: Task<Void, Never>?
    /// The last count for each metric, so going back to a card needs one new reading instead of two.
    private var counts: [Metric: Count] = [:]
    private var coalitions: [pid_t: UInt64] = [:]
    private var otherProcesses = OtherProcesses()
    private var othersMemory: (bytes: [pid_t: UInt64], at: ContinuousClock.Instant)?
    private let deliver: @MainActor (Metric, [AppUse]) -> Void

    init(deliver: @escaping @MainActor (Metric, [AppUse]) -> Void) { self.deliver = deliver }

    /// Starts reading for a metric, or stops if it is nil.
    func watch(_ metric: Metric?, every seconds: Int) {
        loop?.cancel()
        loop = nil
        // Sensors have no app list.
        guard let metric, metric != .sensors else { return }
        loop = Task(priority: .utility) { [weak self] in
            // Reading can mean running one of Apple's tools, so don't start for a card the pointer only passes.
            var delay = await Duration.seconds(self?.delayBeforeReading(metric) ?? 0)
            var isFirst = true
            while true {
                do { try await Task.sleep(for: delay, tolerance: delay / 10) } catch { return }
                guard let isComplete = await self?.read(metric, isFirst: isFirst) else { return }
                isFirst = false
                // Most lists need two readings, so take the second one soon.
                delay = isComplete ? .seconds(seconds) : .milliseconds(600)
            }
        }
    }

    static let passingDelay = 0.15
    /// Rates over less time than this are too rough, and over more time are too old.
    static let usefulGap = 0.5...10.0

    private func delayBeforeReading(_ metric: Metric) -> Double {
        guard metric != .memory, let last = counts[metric] else { return Self.passingDelay }
        return max(Self.passingDelay, Self.usefulGap.lowerBound - (Self.now - last.time))
    }

    /// Returns false if the list needs another reading first.
    private func read(_ metric: Metric, isFirst: Bool) async -> Bool {
        let count = await count(metric)
        // The card may have been open a moment ago, or last week.
        let last = counts[metric].flatMap { !isFirst || Self.usefulGap.contains(count.time - $0.time) ? $0 : nil }
        counts[metric] = count
        guard let list = list(metric, from: last, to: count) else { return false }
        if !Task.isCancelled { await deliver(metric, list) }
        return true
    }

    private static var now: Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

    /// Running totals by process. Memory is not a running total, so it is used as it is.
    struct Count {
        let time: Double
        /// The key is the process, or the GPU client.
        let totals: [UInt64: (pid: pid_t, value: Double)]
    }

    private func count(_ metric: Metric) async -> Count {
        let totals: [UInt64: (pid: pid_t, value: Double)]
        switch metric {
        case .cpu:
            totals = await processorTime()
        case .gpu:
            totals = GPUClients.all().mapValues { ($0.pid, $0.seconds) }
        case .memory:
            let others = await othersMemoryNow().mapValues(Double.init)
            totals = Self.keyed(ProcessUsage.all().mapValues { Double($0.memory) }.merging(others) { own, _ in own })
        case .network:
            let hidden = "time,interface,state,rx_dupe,rx_ooo,re-tx,rtt_avg,rcvsize,tx_win,tc_class,tc_mgt,cc_algo,P,C,R,W,arch"
            let text = await Shell.run("/usr/bin/nettop", ["-P", "-L", "1", "-n", "-x", "-t", "external", "-k", hidden]) ?? ""
            totals = Self.keyed(ToolOutput.networkBytes(nettop: text).mapValues(Double.init))
        case .storage:
            totals = Self.keyed(ProcessUsage.all().mapValues { Double($0.diskBytes) })
        case .battery:
            totals = Self.keyed(ProcessUsage.all().mapValues(\.joules))
        case .sensors:
            totals = [:]
        }
        return Count(time: Self.now, totals: totals)
    }

    func processorTime() async -> [UInt64: (pid: pid_t, value: Double)] {
        let (own, others) = ProcessUsage.read()
        // A process keeps its coalition for life, so each is looked up once.
        var found: [pid_t: UInt64] = [:]
        for pid in Array(own.keys) + others { found[pid] = coalitions[pid] ?? Coalition.of(pid) }
        coalitions = found
        let plan = otherProcesses.plan(
            others.map { .init(pid: $0, coalition: found[$0]) }, own: Set(own.keys.compactMap { found[$0] }), seconds: Coalition.seconds)
        var answers: [pid_t: Double] = [:]
        if !plan.ask.isEmpty {
            let pids = plan.ask.map { String($0.pid) }.joined(separator: ",")
            answers = await Shell.run("/bin/ps", ["-o", "pid=,uid=,time=", "-p", pids]).map { ToolOutput.cpuSeconds(ps: $0, notOwnedBy: getuid()) } ?? [:]
        }
        return Self.keyed(own.mapValues(\.cpu)).merging(otherProcesses.finish(plan, ps: answers)) { own, _ in own }
    }

    private static func keyed(_ values: [pid_t: Double]) -> [UInt64: (pid: pid_t, value: Double)] {
        Dictionary(uniqueKeysWithValues: values.map { (UInt64($0.key), ($0.key, $0.value)) })
    }

    /// `top` is the only tool that can see other users' memory, and one run takes half a second of processor time.
    private func othersMemoryNow() async -> [pid_t: UInt64] {
        if let othersMemory, .now - othersMemory.at < .seconds(60) { return othersMemory.bytes }
        let bytes = await Shell.run("/usr/bin/top", ["-l", "1", "-n", "10000", "-stats", "pid,mem"]).map(ToolOutput.memory) ?? [:]
        othersMemory = (bytes, .now)
        return bytes
    }

    private func list(_ metric: Metric, from old: Count?, to new: Count) -> [AppUse]? {
        var byProcess: [pid_t: Double] = [:]
        if metric == .memory {
            for entry in new.totals.values { byProcess[entry.pid, default: 0] += entry.value }
        } else {
            guard let old, new.time > old.time else { return nil }
            byProcess = Self.rates(from: old, to: new)
        }
        names.keep(Set(new.totals.values.map(\.pid)))
        return Self.busiest(byProcess.compactMap { pid, value in names.app(for: pid).map { ($0, value) } }, atLeast: metric.leastAppUse)
    }

    /// Change each second, by process. Anything new since the last reading waits for the next one.
    static func rates(from old: Count, to new: Count) -> [pid_t: Double] {
        var result: [pid_t: Double] = [:]
        for (key, entry) in new.totals {
            guard let before = old.totals[key], before.pid == entry.pid, entry.value > before.value else { continue }
            result[entry.pid, default: 0] += (entry.value - before.value) / (new.time - old.time)
        }
        return result
    }

    /// Adds up the processes of each app, and keeps the five busiest. Apps that would show as 0 are left out.
    static func busiest(_ processes: [(app: ProcessNames.App, value: Double)], atLeast least: Double = 0) -> [AppUse] {
        var apps: [String: AppUse] = [:]
        for (app, value) in processes {
            apps[app.id, default: AppUse(id: app.id, name: app.name, path: app.path, value: 0)].value += value
        }
        return Array(apps.values.filter { $0.value >= least }.sorted { ($0.value, $1.id) > ($1.value, $0.id) }.prefix(5))
    }
}

private extension Metric {
    /// The smallest use that doesn't round to nothing.
    var leastAppUse: Double {
        switch self {
        case .cpu, .gpu: 0.0005
        case .network, .storage: 500
        case .memory: 1_048_576
        case .battery: 0.005
        case .sensors: 1
        }
    }
}
