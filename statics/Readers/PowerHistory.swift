import Foundation

/// Finds when the charger was last plugged in or unplugged, from macOS's own power log.
/// It takes about five seconds of processor time, so it is used only when statics wasn't watching.
enum PowerHistory {
    static func lastChange() async -> (date: Date, onBattery: Bool)? {
        await Shell.run("/usr/bin/pmset", ["-g", "log"]).flatMap(lastChange(inLog:))
    }

    static func lastChange(inLog log: String) -> (date: Date, onBattery: Bool)? {
        // 2026-12-16 09:10:41 +0000 Sleep   Entering Sleep state due to ... Using Batt (Charge:71%)
        var latest: (line: Substring, onBattery: Bool)?
        for line in log.split(separator: "\n") {
            let onBattery: Bool
            if line.contains("Using AC") { onBattery = false } else if line.contains("Using Batt") || line.contains("Using BATT") { onBattery = true } else { continue }
            if latest?.onBattery != onBattery { latest = (line, onBattery) }
        }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        guard let latest, let date = format.date(from: String(latest.line.prefix(25))) else { return nil }
        return (date, latest.onBattery)
    }
}
