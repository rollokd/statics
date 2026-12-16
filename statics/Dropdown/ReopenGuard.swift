import Foundation

/// Stops one click on the menu bar item from closing the dropdown and then opening it again.
/// The system may start a new session for the same click, just after we have closed the dropdown.
struct ReopenGuard {
    static let window: TimeInterval = 0.3
    private var closedAt: TimeInterval?

    mutating func itemClickClosed(at time: TimeInterval) { closedAt = time }

    /// True when an opening this soon must belong to the click that closed the dropdown.
    func blocksOpening(at time: TimeInterval) -> Bool {
        guard let closedAt else { return false }
        return time - closedAt < Self.window
    }
}
