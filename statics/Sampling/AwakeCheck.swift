import Foundation

/// Notices time that passed without the app running: the Mac slept, or its clock was changed.
struct AwakeCheck {
    private var date: Date
    /// Seconds since the Mac started, not counting sleep.
    private var uptime: TimeInterval

    init(date: Date = .now, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        self.date = date
        self.uptime = uptime
    }

    /// False if the clock moved on by much more, or less, than the time spent awake since the last check.
    mutating func stayedAwake(date: Date = .now, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        defer { self = AwakeCheck(date: date, uptime: uptime) }
        return abs(date.timeIntervalSince(self.date) - (uptime - self.uptime)) < 5
    }
}
