import Foundation

/// The Mac's power mode, which macOS keeps separately for battery and charger.
enum PowerMode: Int, CaseIterable, Sendable {
    // The numbers are the ones `pmset powermode` takes.
    case low = 1, automatic = 0, high = 2

    var name: String {
        switch self {
        case .low: "Low"
        case .automatic: "Auto"
        case .high: "High"
        }
    }

    var spokenName: String {
        switch self {
        case .low: "Low Power"
        case .automatic: "Automatic"
        case .high: "High Power"
        }
    }
}

struct PowerModes: Sendable, Equatable {
    struct Source: Sendable, Equatable {
        var mode: PowerMode
        /// The modes this Mac offers here, in the order they are shown.
        var choices: [PowerMode]
    }

    var battery: Source?
    var charger: Source?

    func source(onBattery: Bool) -> Source? { onBattery ? battery : charger }
}

/// Reads the power mode from macOS's power settings, and switches it with `pmset`.
/// Switching needs an admin, so the first switch asks for a password once and adds a sudo rule that allows only these commands.
enum PowerModeSwitch {
    private static let batteryKey = "Battery Power", chargerKey = "AC Power"

    // MARK: Reading

    private typealias CopyPreferences = @convention(c) () -> Unmanaged<CFDictionary>?
    private typealias IsAvailable = @convention(c) (CFString, CFString) -> Bool
    // Private IOKit functions, the ones `pmset` uses to read its settings.
    private static let functions: (copyPreferences: CopyPreferences, isAvailable: IsAvailable)? = {
        guard let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let copy = dlsym(library, "IOPMCopyActivePMPreferences"), let available = dlsym(library, "IOPMFeatureIsAvailable") else { return nil }
        return (unsafeBitCast(copy, to: CopyPreferences.self), unsafeBitCast(available, to: IsAvailable.self))
    }()

    /// Nil on a Mac that only has Automatic.
    static func read() -> PowerModes? {
        guard let (copyPreferences, isAvailable) = functions,
              let preferences = copyPreferences()?.takeRetainedValue() as? [String: [String: Any]] else { return nil }
        func source(_ key: String) -> PowerModes.Source? {
            guard let settings = preferences[key] else { return nil }
            let choices = [PowerMode.low, .automatic, .high].filter {
                $0 == .automatic || isAvailable(($0 == .low ? "LowPowerMode" : "HighPowerMode") as CFString, key as CFString)
            }
            guard choices.count > 1 else { return nil }
            return .init(mode: mode(settings), choices: choices)
        }
        let modes = PowerModes(battery: source(batteryKey), charger: source(chargerKey))
        return modes.battery == nil && modes.charger == nil ? nil : modes
    }

    static func mode(_ settings: [String: Any]) -> PowerMode {
        // Since macOS 27, LowPowerMode holds the whole mode, as `pmset powermode` numbers it, and HighPowerMode stays 0.
        let low = settings["LowPowerMode"] as? Int ?? 0, high = settings["HighPowerMode"] as? Int ?? 0
        if low == PowerMode.high.rawValue || high != 0 { return .high }
        return low == PowerMode.low.rawValue ? .low : .automatic
    }

    // MARK: Switching

    enum Failure: Error { case cancelled, failed }

    static let rulePath = "/etc/sudoers.d/statics"

    static func command(_ mode: PowerMode, onBattery: Bool) -> [String] {
        ["/usr/bin/pmset", onBattery ? "-b" : "-c", "powermode", String(mode.rawValue)]
    }

    /// The sudo rule: this user may run the six switching commands as root, and nothing else.
    static func rule(userID: uid_t) -> String {
        let commands = [true, false].flatMap { onBattery in
            [PowerMode.automatic, .low, .high].map { command($0, onBattery: onBattery).joined(separator: " ") }
        }
        return """
        # Lets Statics switch the power mode without asking for a password. Delete this file to undo.
        #\(userID) ALL=(root) NOPASSWD: \(commands.joined(separator: ", "))

        """
    }

    /// Asks for a password the first time, then switches.
    static func set(_ mode: PowerMode, onBattery: Bool) async throws(Failure) {
        if await run(mode, onBattery: onBattery) { return }
        // With the rule in place, asking for a password again wouldn't help.
        guard !hasRule else { throw .failed }
        try await installRule()
        guard await run(mode, onBattery: onBattery) else { throw .failed }
    }

    private static func run(_ mode: PowerMode, onBattery: Bool) async -> Bool {
        // -n: fail instead of asking for a password, if the rule isn't there.
        // pmset prints nothing when it works, so only its exit status says.
        await Shell.status("/usr/bin/sudo", ["-n"] + command(mode, onBattery: onBattery))?.status == 0
    }

    private static func installRule() async throws(Failure) {
        // The rule is written by root, checked by visudo, then moved into place. sudo skips names with a dot, so the draft is never read.
        // Every tool has its full path, as the shell starts without a search path.
        let draft = "/etc/sudoers.d/.statics-draft"
        let script = """
        umask 0337; printf '%s' '\(rule(userID: getuid()))' > \(draft) && \
        /usr/sbin/visudo -cqf \(draft) && /usr/sbin/chown root:wheel \(draft) && /bin/mv -f \(draft) \(rulePath) || { /bin/rm -f \(draft); exit 1; }
        """
        try await administrator(script)
    }

    /// Removes the rule, so switching asks for a password again.
    static func removeRule() async throws(Failure) {
        try await administrator("/bin/rm -f \(rulePath)")
    }

    static var hasRule: Bool { FileManager.default.fileExists(atPath: rulePath) }

    private static func administrator(_ script: String) async throws(Failure) {
        let escaped = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n")
        let prompt = "Statics wants to switch power modes without asking each time."
        let result = await Shell.status("/usr/bin/osascript", ["-e", "do shell script \"\(escaped)\" with prompt \"\(prompt)\" with administrator privileges"])
        guard let result else { throw .failed }
        if result.status == 0 { return }
        // AppleScript's error -128 means the person clicked Cancel.
        throw result.error.contains("-128") ? .cancelled : .failed
    }
}
