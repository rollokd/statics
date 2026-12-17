import Darwin

/// Processor time of other users' processes, which macOS won't tell us directly. Asking `ps` about all of them is slow,
/// so most come from coalitions: macOS puts each app or background service in one, and counts the time it uses.
struct OtherProcesses {
    typealias Totals = [UInt64: (pid: pid_t, value: Double)]
    struct Process: Equatable { let pid: pid_t; let coalition: UInt64? }

    private var known: [pid_t: (process: Process, coalitionSeconds: Double, seconds: Double)] = [:]
    /// Coalitions that have had more than one process. They stay with `ps`, so a total never changes its meaning.
    private var shared: Set<UInt64> = []

    /// What a reading found without `ps`, and the processes `ps` is still needed for.
    struct Plan {
        fileprivate(set) var totals: Totals = [:]
        fileprivate(set) var ask: [Process] = []
        fileprivate var coalitionSeconds: [UInt64: Double] = [:]
    }

    /// - Parameters:
    ///   - own: coalitions of the processes we can read ourselves.
    ///   - seconds: the processor time a coalition has used, or nil if macOS won't say.
    mutating func plan(_ others: [Process], own: Set<UInt64>, seconds: (UInt64) -> Double?) -> Plan {
        var plan = Plan(), seen = own
        for coalition in others.compactMap(\.coalition) where !seen.insert(coalition).inserted { shared.insert(coalition) }
        let present = Dictionary(uniqueKeysWithValues: others.map { ($0.pid, $0) })
        known = known.filter { present[$0.key] == $0.value.process }
        shared.formIntersection(seen)
        for process in others {
            guard let coalition = process.coalition, let used = plan.coalitionSeconds[coalition] ?? seconds(coalition) else {
                plan.ask.append(process)
                continue
            }
            plan.coalitionSeconds[coalition] = used
            // The kernel counts its own work with launchd's.
            if coalition != Coalition.kernel, !shared.contains(coalition) {
                plan.totals[coalition | 1 << 63] = (process.pid, used)
            } else if let last = known[process.pid], last.coalitionSeconds == used {
                plan.totals[UInt64(process.pid)] = (process.pid, last.seconds)
            } else {
                plan.ask.append(process)
            }
        }
        return plan
    }

    /// Adds what `ps` said. Processes that ended in between are left out.
    mutating func finish(_ plan: Plan, ps answers: [pid_t: Double]) -> Totals {
        var totals = plan.totals
        for process in plan.ask {
            guard let seconds = answers[process.pid] else { continue }
            totals[UInt64(process.pid)] = (process.pid, seconds)
            if let used = process.coalition.flatMap({ plan.coalitionSeconds[$0] }) { known[process.pid] = (process, used, seconds) }
        }
        // `ps` doesn't list the kernel, but only launchd shares its coalition.
        if let both = plan.coalitionSeconds[Coalition.kernel], let launchd = answers[1] {
            totals[Coalition.kernel | 1 << 63] = (0, both - launchd)
        }
        return totals
    }
}

enum Coalition {
    static let kernel: UInt64 = 1

    /// Private, so it may be missing one day. Then `ps` is asked about every process.
    private typealias Usage = @convention(c) (UInt64, UnsafeMutableRawPointer, Int) -> Int32
    private static let usage = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "coalition_info_resource_usage")
        .map { unsafeBitCast($0, to: Usage.self) }

    /// The coalition that counts a process's resources.
    static func of(_ pid: pid_t) -> UInt64? {
        var ids = [UInt64](repeating: 0, count: 5)
        let size = Int32(ids.count * 8)
        return proc_pidinfo(pid, 20 /* PROC_PIDCOALITIONINFO */, 0, &ids, size) == size && ids[0] > 0 ? ids[0] : nil
    }

    /// Seconds of processor time used by everything that has run in a coalition.
    static func seconds(_ id: UInt64) -> Double? {
        // Tasks started, tasks ended, time not empty, then processor time.
        var values = [UInt64](repeating: 0, count: 4)
        guard let usage, usage(id, &values, values.count * 8) == 0 else { return nil }
        return Double(values[3]) * ProcessUsage.secondsPerTick
    }
}
