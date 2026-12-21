import Foundation

/// The battery's past, from macOS's own power log, which keeps one file a day for about a week.
/// Asking `pmset` for the log prints all of it, which grew to 20 seconds of processor time on a busy Mac.
/// Reading the newest files directly, and only the records that mention the charge, takes about a second.
enum PowerHistory {
    struct Entry: Equatable, Sendable {
        let date: Date
        let onBattery: Bool
        /// 0 to 1.
        let charge: Double
    }

    private static let folder = "/var/log/powermanagement"

    /// Oldest first. Reads back to `start`, and further, up to a week, until it finds when the charger was last plugged in or unplugged.
    static func read(since start: Date) async -> [Entry] {
        await Task.detached(priority: .utility) { readFiles(since: start) }.value
    }

    private nonisolated static func readFiles(since start: Date) -> [Entry] {
        guard let log = Log.shared, let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return [] }
        // Named by day, as in 2026.12.21.asl, so the newest sort last.
        var entries: [Entry] = []
        for name in names.filter({ $0.hasSuffix(".asl") }).sorted().reversed().prefix(8) {
            entries = log.records(in: folder + "/" + name).compactMap(entry) + entries
            if let first = entries.first, first.date <= start, let last = entries.last, entries.contains(where: { $0.onBattery != last.onBattery }) { break }
        }
        return entries.sorted { $0.date < $1.date }
    }

    /// A record such as "Summary- [System: PrevIdle kDisp] Using AC(Charge: 91)" or "Entering Sleep state ... Using Batt (Charge:71%)".
    nonisolated static func entry(_ record: (date: Date, message: String)) -> Entry? {
        guard let match = record.message.firstMatch(of: /Using (AC|Batt|BATT) ?\(Charge: ?(\d+)/), let charge = Double(match.2), charge <= 100 else { return nil }
        return Entry(date: record.date, onBattery: match.1 != "AC", charge: charge / 100)
    }

    /// When the charger was last plugged in or unplugged: the first entry since then.
    static func lastChange(in entries: [Entry]) -> (date: Date, onBattery: Bool)? {
        guard let now = entries.last else { return nil }
        let first = entries.lastIndex { $0.onBattery != now.onBattery }.map { entries[$0 + 1] } ?? entries[0]
        return (first.date, now.onBattery)
    }
}

/// macOS's older log store, which the power log still uses. Its functions are deprecated, so they are looked up by name.
private struct Log: @unchecked Sendable {
    typealias Object = OpaquePointer
    private let open: @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>?, UInt32) -> Object?
    private let new: @convention(c) (UInt32) -> Object?
    private let setQuery: @convention(c) (Object?, UnsafePointer<CChar>, UnsafePointer<CChar>?, UInt32) -> Int32
    private let search: @convention(c) (Object?, Object?) -> Object?
    private let next: @convention(c) (Object?) -> Object?
    private let get: @convention(c) (Object?, UnsafePointer<CChar>) -> UnsafePointer<CChar>?
    private let release: @convention(c) (Object?) -> Void

    static let shared = Log()

    private init?() {
        guard let library = dlopen("/usr/lib/system/libsystem_asl.dylib", RTLD_LAZY) else { return nil }
        func load<T>(_ name: String) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: T.self) } }
        guard let open: @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>?, UInt32) -> Object? = load("asl_open_path"),
              let new: @convention(c) (UInt32) -> Object? = load("asl_new"),
              let setQuery: @convention(c) (Object?, UnsafePointer<CChar>, UnsafePointer<CChar>?, UInt32) -> Int32 = load("asl_set_query"),
              let search: @convention(c) (Object?, Object?) -> Object? = load("asl_search"),
              let next: @convention(c) (Object?) -> Object? = load("aslresponse_next"),
              let get: @convention(c) (Object?, UnsafePointer<CChar>) -> UnsafePointer<CChar>? = load("asl_get"),
              let release: @convention(c) (Object?) -> Void = load("asl_release") else { return nil }
        (self.open, self.new, self.setQuery, self.search, self.next, self.get, self.release) = (open, new, setQuery, search, next, get, release)
    }

    /// Records whose message mentions the charge, in the order they were written.
    func records(in path: String) -> [(date: Date, message: String)] {
        guard let file = open(path, nil, 0) else { return [] }
        defer { release(file) }
        let query = new(1) // a query
        defer { release(query) }
        // Equal, as a substring.
        _ = setQuery(query, "Message", "(Charge:", 0x0001 | 0x0060)
        guard let response = search(file, query) else { return [] }
        defer { release(response) }
        var records: [(date: Date, message: String)] = []
        while let record = next(response) {
            guard let time = get(record, "Time").flatMap({ Double(String(cString: $0)) }), let message = get(record, "Message") else { continue }
            records.append((Date(timeIntervalSince1970: time), String(cString: message)))
        }
        return records
    }
}
