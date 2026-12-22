import CoreGraphics
import Foundation

/// Decides which card is open, from the pointer, clicks and keys. It knows nothing about views or clocks, so every rule can be tested.
struct CardFocus: Equatable {
    /// What the pointer is over.
    enum Target: Equatable { case section(Metric), card, outside }
    /// What the keyboard is controlling.
    enum Zone: Equatable { case column, graph, ranges, powerModes }
    enum Key { case up, down, left, right, enter, tab, escape }
    /// What the dropdown should do about a key.
    enum Response: Equatable { case done, ignored, closeDropdown, moveBar(Int), moveRange(Int), movePowerMode(Int) }

    static let crossingDelay = 0.14
    static let closingDelay = 0.25

    private(set) var shown: Metric?
    /// Clicking a section keeps its card open.
    private(set) var isPinned = false
    /// The section chosen with the keyboard, which gets an outline.
    private(set) var selected: Metric?
    private(set) var zone = Zone.column
    var cardIsOnLeft = true
    /// The battery card has a power mode switch on a Mac that offers a choice.
    var cardHasPowerModes = false

    private struct Pending: Equatable { let metric: Metric?; let time: TimeInterval }
    private var pending: Pending?
    private var anchor: CGPoint?
    private var heading = CGVector.zero

    /// When `timePassed` should be called, if nothing else happens first.
    var deadline: TimeInterval? { pending?.time }

    mutating func pointerMoved(to point: CGPoint, over target: Target, at time: TimeInterval) {
        if let anchor {
            let move = CGVector(dx: point.x - anchor.x, dy: point.y - anchor.y)
            // Tiny movements don't say where the pointer is going.
            if hypot(move.dx, move.dy) >= 3 { heading = move; self.anchor = point }
        } else { anchor = point }
        guard !isPinned else { return }
        switch target {
        case .card:
            pending = nil
        case .outside:
            if shown != nil, pending == nil || pending?.metric != nil { pending = Pending(metric: nil, time: time + Self.closingDelay) }
        case .section(let metric):
            if metric == shown {
                pending = nil
            } else if shown != nil, isHeadingToCard {
                // Crossing other sections on the way to the card doesn't switch, unless the pointer stops on one.
                pending = Pending(metric: metric, time: time + Self.crossingDelay)
            } else {
                show(metric)
            }
        }
    }

    private var isHeadingToCard: Bool {
        let towards = cardIsOnLeft ? -heading.dx : heading.dx
        return towards > 0 && towards > abs(heading.dy) * 0.35
    }

    mutating func timePassed(to time: TimeInterval) {
        guard let pending, time >= pending.time else { return }
        if let metric = pending.metric { show(metric) } else { closeCard() }
    }

    mutating func clicked(_ metric: Metric) {
        let unpin = isPinned && shown == metric
        show(metric)
        isPinned = !unpin
    }

    mutating func keyPressed(_ key: Key, sections: [Metric]) -> Response {
        switch (key, zone) {
        case (.up, _), (.down, _):
            guard !sections.isEmpty else { return .ignored }
            let current = (selected ?? shown).flatMap(sections.firstIndex)
            let next = current.map { $0 + (key == .down ? 1 : -1) } ?? (key == .down ? 0 : sections.count - 1)
            show(sections[min(max(next, 0), sections.count - 1)])
            selected = shown
            return .done
        case (.right, .column), (.enter, .column), (.tab, .column):
            guard let metric = selected ?? shown ?? sections.first else { return .ignored }
            show(metric)
            selected = metric
            // A card without a graph has nothing to step into.
            if metric.hasHistory { zone = .graph }
            return .done
        case (.tab, .graph): zone = .ranges; return .done
        case (.tab, .ranges): zone = shown == .battery && cardHasPowerModes ? .powerModes : .graph; return .done
        case (.tab, .powerModes): zone = .graph; return .done
        case (.left, .graph): return .moveBar(-1)
        case (.right, .graph): return .moveBar(1)
        case (.left, .ranges): return .moveRange(-1)
        case (.right, .ranges): return .moveRange(1)
        case (.left, .powerModes): return .movePowerMode(-1)
        case (.right, .powerModes): return .movePowerMode(1)
        case (.left, .column), (.enter, _): return .ignored
        case (.escape, _):
            guard shown != nil else { return .closeDropdown }
            closeCard()
            return .done
        }
    }

    mutating func returnToColumn() { zone = .column }

    private mutating func show(_ metric: Metric) {
        if shown != metric { zone = .column; isPinned = false }
        if selected != metric { selected = nil }
        shown = metric
        pending = nil
    }

    private mutating func closeCard() {
        shown = nil
        isPinned = false
        zone = .column
        pending = nil
    }
}
