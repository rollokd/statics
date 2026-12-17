import AppKit
import SwiftUI

/// Everything the dropdown shows. Readings only arrive while it is open.
@MainActor @Observable
final class DropdownModel {
    private(set) var sample = Sample()
    private(set) var recent: [Metric: [GraphBar?]] = [:]
    private(set) var details = Details()
    /// False for the first moment after opening, when dashes stand in for readings that are on their way.
    private(set) var hasDetails = false
    private(set) var history = History()
    /// The minute the history graphs end at.
    private(set) var historyMinute = 0
    private(set) var totals: DayTotals?
    private(set) var powerChange: PowerTracker.Change?
    var facts = Facts()
    /// The last list for each card, shown on going back to it until a new one arrives.
    private var appLists: [Metric: (apps: [AppUse], at: ContinuousClock.Instant)] = [:]

    private(set) var isOpen = false
    private(set) var focus = CardFocus()
    /// The graph bar under the pointer, or chosen with the keyboard.
    var bar: Int?
    /// Where things are, in the window's coordinates with y going down.
    var sectionFrames: [Metric: CGRect] = [:]
    var columnFrame = CGRect.zero
    var cardSize = CGSize.zero

    let preferences: Preferences
    let bootDate: Date?
    @ObservationIgnored var onCardChange: (Metric?) -> Void = { _ in }
    @ObservationIgnored var onClose: () -> Void = {}
    @ObservationIgnored private var timer: Task<Void, Never>?

    init(preferences: Preferences) {
        self.preferences = preferences
        var boot = timeval(), size = MemoryLayout<timeval>.size
        bootDate = sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0 ? Date(timeIntervalSince1970: Double(boot.tv_sec)) : nil
    }

    /// The metrics in the column. The battery is left out on a Mac without one.
    var sections: [Metric] {
        preferences.dropdown.filter { $0.isOn && ($0.metric != .battery || sample.battery != nil) }.map(\.metric)
    }

    var card: Metric? { focus.shown.flatMap { sections.contains($0) ? $0 : nil } }

    // MARK: Readings

    func show(_ live: LiveReadings, power: PowerTracker.Change?) {
        if sample != live.sample { sample = live.sample }
        if recent != live.recent { recent = live.recent }
        if powerChange != power { powerChange = power }
    }

    func show(_ details: Details) {
        hasDetails = true
        if self.details != details { self.details = details }
    }

    func show(_ history: History, _ totals: DayTotals?) {
        self.history = history
        self.totals = totals
        historyMinute = History.minute(of: .now)
    }

    func show(_ list: [AppUse], for metric: Metric) {
        appLists[metric] = (list, .now)
    }

    /// Nil until the list has been read.
    func apps(for metric: Metric) -> [AppUse]? { appLists[metric]?.apps }

    /// Lists older than a minute say too little about now.
    func forgetOldApps(at time: ContinuousClock.Instant = .now) {
        appLists = appLists.filter { time - $0.value.at < .seconds(60) }
    }

    // MARK: Opening and closing

    func open(cardIsOnLeft: Bool) {
        isOpen = true
        focus = CardFocus()
        focus.cardIsOnLeft = cardIsOnLeft
        bar = nil
    }

    func close() {
        isOpen = false
        timer?.cancel()
        change(animated: false) { $0 = CardFocus() }
        details = Details()
        hasDetails = false
    }

    // MARK: Pointer and keys

    func pointerMoved(to point: CGPoint) {
        let target: CardFocus.Target = if let hit = sectionFrames.first(where: { sections.contains($0.key) && $0.value.contains(point) && columnFrame.contains(point) }) {
            .section(hit.key)
        } else if card != nil, cardFrame.contains(point) { .card } else { .outside }
        change { $0.pointerMoved(to: point, over: target, at: ProcessInfo.processInfo.systemUptime) }
    }

    func clicked(_ metric: Metric) { change { $0.clicked(metric) } }

    /// Returns false for keys the dropdown doesn't use.
    func keyPressed(_ key: CardFocus.Key) -> Bool {
        var response = CardFocus.Response.ignored
        let zone = focus.zone
        change { response = $0.keyPressed(key, sections: sections) }
        if focus.zone == .graph, zone != .graph { bar = card.map { preferences.range($0).barCount - 1 } }
        if focus.zone != .graph, zone == .graph { bar = nil }
        switch response {
        case .done: break
        case .ignored: return false
        case .closeDropdown: onClose()
        case .moveBar(let step): move(step, from: bar, count: card.map { preferences.range($0).barCount } ?? 0) { bar = $0 }
        case .moveRange(let step):
            guard let card else { break }
            move(step, from: HistoryRange.allCases.firstIndex(of: preferences.range(card)), count: HistoryRange.allCases.count) {
                preferences.setRange(HistoryRange.allCases[$0], for: card)
            }
        }
        return true
    }

    /// Going left past the first one leads back to the column.
    private func move(_ step: Int, from index: Int?, count: Int, _ choose: (Int) -> Void) {
        let next = (index ?? count) + step
        if next < 0 {
            bar = nil
            change { $0.returnToColumn() }
        } else if next < count { choose(next) }
    }

    /// The open card's glass.
    var cardFrame: CGRect {
        let x = focus.cardIsOnLeft ? columnFrame.minX - Layout.gap - cardSize.width : columnFrame.maxX + Layout.gap
        return CGRect(origin: CGPoint(x: x, y: columnFrame.minY + cardOffset), size: cardSize)
    }

    /// The card lines up with its section but stays within the column's height.
    var cardOffset: CGFloat {
        guard let card, let section = sectionFrames[card] else { return 0 }
        return max(0, min(section.minY - Layout.panelPadding - columnFrame.minY, columnFrame.height - cardSize.height))
    }

    private func change(animated: Bool = true, _ body: (inout CardFocus) -> Void) {
        let before = card
        var next = focus
        body(&next)
        if next.shown != focus.shown {
            // Before the new card is drawn. It would miss a change made in the same moment, and show what was there before.
            bar = nil
            forgetOldApps()
        }
        if next != focus {
            // Only opening and closing a card move. Sliding from card to card took six times the GPU time.
            let moves = animated && (next.shown == nil) != (focus.shown == nil) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            withAnimation(moves ? .snappy(duration: 0.16) : nil) { focus = next }
        }
        if card != before { onCardChange(card) }
        timer?.cancel()
        guard let deadline = focus.deadline else { return }
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, deadline - ProcessInfo.processInfo.systemUptime))) } catch { return }
            self?.change { $0.timePassed(to: max(deadline, ProcessInfo.processInfo.systemUptime)) }
        }
    }
}
