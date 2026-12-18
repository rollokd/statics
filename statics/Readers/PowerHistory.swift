import Foundation

/// The battery's past, from macOS's own power log, which goes back about a week.
/// Reading it takes about five seconds of processor time, so it is used only for what Statics didn't see itself.
enum PowerHistory {
    struct Entry: Equatable, Sendable {
        let date: Date
        let onBattery: Bool
        /// 0 to 1.
        let charge: Double
    }

    /// Oldest first.
    static func read() async -> [Entry] {
        await Shell.run("/usr/bin/pmset", ["-g", "log"]).map { entries(inLog: lines(of: $0, containing: "(Charge:")) } ?? []
    }

    /// The log has over 100,000 lines, so this looks at bytes, which is far quicker than comparing text.
    static func lines(of log: String, containing word: String) -> String {
        let bytes = Data(log.utf8), word = Data(word.utf8), newline = UInt8(ascii: "\n")
        var result = Data(), from = bytes.startIndex
        while let found = bytes.range(of: word, in: from..<bytes.endIndex) {
            let start = bytes[..<found.lowerBound].lastIndex(of: newline).map { $0 + 1 } ?? bytes.startIndex
            let end = bytes[found.upperBound...].firstIndex(of: newline) ?? bytes.endIndex
            result += bytes[start..<end] + [newline]
            from = end
        }
        return String(decoding: result, as: UTF8.self)
    }

    static func entries(inLog log: String) -> [Entry] {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        // 2026-12-16 09:10:41 +0000 Sleep   Entering Sleep state due to ... Using Batt (Charge:71%)
        return log.split(separator: "\n").compactMap { line in
            guard let match = line.firstMatch(of: /Using (AC|Batt|BATT) ?\(Charge: ?(\d+)/), let charge = Double(match.2), charge <= 100,
                  let date = format.date(from: String(line.prefix(25))) else { return nil }
            return Entry(date: date, onBattery: match.1 != "AC", charge: charge / 100)
        }
    }

    /// When the charger was last plugged in or unplugged: the first entry since then.
    static func lastChange(in entries: [Entry]) -> (date: Date, onBattery: Bool)? {
        guard let now = entries.last else { return nil }
        let first = entries.lastIndex { $0.onBattery != now.onBattery }.map { entries[$0 + 1] } ?? entries[0]
        return (first.date, now.onBattery)
    }
}
