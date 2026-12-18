import Darwin
import Foundation

/// Works out which app each process belongs to.
struct ProcessNames {
    struct App: Equatable { let id: String; let name: String; let path: String? }

    private typealias ResponsiblePID = @convention(c) (pid_t) -> pid_t
    /// Private, so it may be missing one day. Then helpers are listed under their own names.
    private static let responsiblePID = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: ResponsiblePID.self) }
    private var known: [pid_t: (path: String, app: App)] = [:]

    mutating func app(for pid: pid_t) -> App? {
        // The kernel has no file or name to read. This is what Activity Monitor calls it.
        if pid == 0 { return App(id: "kernel_task", name: "kernel_task", path: nil) }
        let path = Self.path(of: pid)
        if let known = known[pid], known.path == path { return known.app }
        var app = Self.parent(of: pid) == getpid() ? Self.app(path: Self.path(of: getpid())) : Self.app(path: path)
        // Helpers outside their app's folder, such as Safari's web pages, say which process they work for.
        if path.contains(".xpc/"), app?.path == nil, let owner = Self.responsiblePID?(pid), owner > 0, owner != pid,
           let owning = Self.app(path: Self.path(of: owner)), owning.path != nil { app = owning }
        if app == nil, let name = Self.name(of: pid) { app = App(id: name, name: name, path: nil) }
        if let app { known[pid] = (path, app) }
        return app
    }

    /// Forgets processes that have ended.
    mutating func keep(_ pids: Set<pid_t>) { known = known.filter { pids.contains($0.key) } }

    /// The outermost app a program sits in, or the program itself.
    static func app(path: String) -> App? {
        guard !path.isEmpty else { return nil }
        if let end = path.range(of: ".app/") {
            let bundle = String(path[..<end.lowerBound]) + ".app"
            return App(id: bundle, name: String(bundle.split(separator: "/").last!.dropLast(4)), path: bundle)
        }
        // Some tools name their file after its version, as in "tool/versions/2.1.0". Then the folder has the real name.
        let parts = path.split(separator: "/").map(String.init)
        let name = parts.last { $0.contains(/[^\d.]/) && !["versions", "bin"].contains($0.lowercased()) } ?? parts.last ?? ""
        return App(id: name, name: name, path: nil)
    }

    private static func path(of pid: pid_t) -> String {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : ""
    }

    /// Tools that Statics runs count as Statics.
    private static func parent(of pid: pid_t) -> pid_t? {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        return proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size ? pid_t(info.pbsi_ppid) : nil
    }

    private static func name(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 256)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }
}

/// What macOS reports about our own user's processes. Other users' processes can't be read this way.
enum ProcessUsage {
    struct Usage {
        /// Seconds of processor time.
        let cpu: Double
        let memory: UInt64
        let diskBytes: UInt64
        let joules: Double
    }

    static func all() -> [pid_t: Usage] { read().own }

    static func read() -> (own: [pid_t: Usage], others: [pid_t]) {
        var pids = [pid_t](repeating: 0, count: 8192)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var result: [pid_t: Usage] = [:], others: [pid_t] = []
        for pid in pids.prefix(max(0, count)) where pid > 0 {
            var info = rusage_info_v6()
            let status = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
            }
            guard status == 0 else {
                others.append(pid)
                continue
            }
            result[pid] = Usage(
                cpu: Double(info.ri_user_time + info.ri_system_time) * secondsPerTick, memory: info.ri_phys_footprint,
                diskBytes: info.ri_diskio_bytesread + info.ri_diskio_byteswritten, joules: Double(info.ri_energy_nj) / 1e9)
        }
        return (result, others)
    }

    static let secondsPerTick: Double = {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(base.numer) / Double(base.denom) / 1e9
    }()
}

/// Reads the text printed by Apple's tools, for processes we can't see ourselves.
enum ToolOutput {
    /// `ps -o pid=,uid=,time=`: seconds of processor time for processes of other users.
    static func cpuSeconds(ps text: String, notOwnedBy user: uid_t) -> [pid_t: Double] {
        var result: [pid_t: Double] = [:]
        for line in text.split(separator: "\n") {
            let words = line.split(separator: " ")
            guard words.count == 3, let pid = pid_t(words[0]), let owner = uid_t(words[1]), owner != user else { continue }
            // Minutes can pass 60: "65:00.71". Days and hours appear as "1-02:03:04".
            let days = words[2].split(separator: "-"), clock = (days.last ?? "").split(separator: ":").compactMap { Double($0) }
            guard !clock.isEmpty else { continue }
            result[pid] = clock.reduce(0) { $0 * 60 + $1 } + (days.count == 2 ? (Double(days[0]) ?? 0) * 86400 : 0)
        }
        return result
    }

    /// `top -l 1 -stats pid,mem`: bytes of memory.
    static func memory(top text: String) -> [pid_t: UInt64] {
        var result: [pid_t: UInt64] = [:]
        for line in text.split(separator: "\n") {
            let words = line.split(separator: " ")
            guard words.count == 2, let pid = pid_t(words[0]), let match = words[1].wholeMatch(of: /(\d+)([BKMG])[+-]?/), let number = UInt64(match.1) else { continue }
            result[pid] = number * ["B": 1, "K": 1 << 10, "M": 1 << 20, "G": 1 << 30][match.2]!
        }
        return result
    }

    /// `nettop -P -L 1`: lines such as "apsd.597,9180487,8342849,". Bytes both ways together.
    static func networkBytes(nettop text: String) -> [pid_t: UInt64] {
        var result: [pid_t: UInt64] = [:]
        for line in text.split(separator: "\n") {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count >= 3, let pid = fields[0].split(separator: ".").last.flatMap({ pid_t($0) }),
                  let received = UInt64(fields[1]), let sent = UInt64(fields[2]) else { continue }
            result[pid, default: 0] += received + sent
        }
        return result
    }
}

/// GPU time used by each process, from the graphics driver's list of clients.
enum GPUClients {
    /// Seconds of GPU time by client, with the process it belongs to. Clients come and go.
    static func all() -> [UInt64: (pid: pid_t, seconds: Double)] {
        var result: [UInt64: (pid: pid_t, seconds: Double)] = [:]
        Registry.each("IOAccelerator") { accelerator in
            Registry.eachChild(of: accelerator) { client in
                guard let creator = Registry.property(client, "IOUserClientCreator", as: String.self), let pid = pid(creator: creator),
                      let uses = Registry.property(client, "AppUsage", as: [[String: Any]].self) else { return }
                let time = uses.reduce(0.0) { $0 + Double($1["accumulatedGPUTime"] as? UInt64 ?? 0) }
                result[Registry.identifier(client)] = (pid, time / 1e9)
            }
        }
        return result
    }

    /// "pid 626, WindowServer"
    static func pid(creator: String) -> pid_t? { creator.firstMatch(of: /^pid (\d+)/).flatMap { pid_t($0.1) } }
}
