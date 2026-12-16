/// How often to take readings.
struct Pacing: Equatable, Sendable {
    /// Seconds between updates, as chosen in settings: 1, 2, 5 or 10.
    var chosen = 2
    var lowPowerMode = false
    var displayAsleep = false

    var seconds: Int {
        if displayAsleep { return 60 }
        return lowPowerMode ? max(5, chosen) : chosen
    }
}
