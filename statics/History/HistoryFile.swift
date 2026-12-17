import Foundation
import OSLog

private let log = Logger(subsystem: "com.rollokd.statics", category: "history")

/// Where history and today's network totals are kept. It never leaves the Mac.
struct HistoryFile: Sendable {
    let folder: URL

    static let standard = HistoryFile(folder: URL.applicationSupportDirectory.appending(path: Bundle.main.bundleIdentifier ?? "com.rollokd.statics"))

    private var history: URL { folder.appending(path: "history.data") }
    private var totals: URL { folder.appending(path: "network-today.json") }

    func load() -> (history: History, totals: DayTotals?) {
        let saved = try? Data(contentsOf: history)
        let history = saved.flatMap { History($0) }
        if saved != nil, history == nil { log.error("the history file could not be read, so recording starts again") }
        return (history ?? History(), (try? Data(contentsOf: totals)).flatMap { try? JSONDecoder().decode(DayTotals.self, from: $0) })
    }

    func save(_ history: History, _ totals: DayTotals?) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try history.encoded().write(to: self.history, options: .atomic)
            if let totals { try JSONEncoder().encode(totals).write(to: self.totals, options: .atomic) }
        } catch { log.error("history was not saved: \(error)") }
    }
}
