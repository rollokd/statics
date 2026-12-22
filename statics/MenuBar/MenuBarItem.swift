import AppKit
import OSLog

private let log = Logger(subsystem: "com.rollokd.statics", category: "menu bar")

/// The single item in the menu bar: live readings drawn as one image, redrawn only when something visible changes.
@MainActor
final class MenuBarItem: NSObject {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu: AppMenu
    private let live: LiveReadings
    private let preferences: Preferences
    private var drawn: (content: MenuBarContent, dark: Bool)?
    private var appearance: NSKeyValueObservation?
    /// How many times the image has been drawn, to check that unchanged readings cost nothing.
    private(set) var drawCount = 0
    /// Called on a left click on macOS 26. On macOS 27 the system starts a session instead.
    var onClick: () -> Void = {}
    /// Called before a right-click opens the menu, so the dropdown gets out of the way.
    var willOpenMenu: () -> Void = {}

    init(menu: AppMenu, live: LiveReadings, preferences: Preferences) {
        self.menu = menu
        self.live = live
        self.preferences = preferences
        super.init()
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(clicked)
        if #available(macOS 27, *) {
            button.sendAction(on: .rightMouseUp)
        } else {
            button.sendAction(on: [.leftMouseDown, .rightMouseUp])
        }
        // No tooltip: they can get stuck on screen on macOS 27.
        appearance = button.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.draw() }
        }
        follow()
    }

    /// Draws now, and again whenever a reading changes.
    private func follow() {
        withObservationTracking { draw() } onChange: { [weak self] in
            // Runs just before the change, so wait for it to land.
            DispatchQueue.main.async { self?.follow() }
        }
    }

    /// In points.
    var width: CGFloat { statusItem.button?.image?.size.width ?? 0 }

    /// How much of the item sits behind the notch, in points. Zero on a screen without one.
    var hiddenWidth: CGFloat {
        guard let window = statusItem.button?.window, let right = window.screen?.auxiliaryTopRightArea else { return 0 }
        return max(0, min(right.minX - window.frame.minX, window.frame.width)).rounded()
    }

    /// What the item shows now.
    var content: MenuBarContent {
        let choices = preferences.menuBar
        // Looking at recent readings means redrawing with every update, so only do it for a graph.
        let hasGraph = choices.contains { $0.isOn && $0.style == .graph }
        return MenuBarContent(
            sample: live.sample, recent: hasGraph ? live.recent : [:], watts: live.gpuWatts, sensors: live.sensors, unit: preferences.temperatureUnit,
            isLowPowerMode: live.isLowPowerMode, choices: choices,
            labels: preferences.menuBarLabels, colours: preferences.colours, isOneColour: preferences.menuBarOneColour)
    }

    private func draw() {
        let content = content
        guard let button = statusItem.button else { return }
        let dark = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        if let drawn, drawn == (content, dark) { return }
        drawn = (content, dark)
        drawCount += 1
        button.image = MenuBarImage(content, dark: dark).image()
        button.setAccessibilityLabel(Spoken.menuBar(live.sample, content.parts.map(\.metric), sensors: live.sensors, unit: preferences.temperatureUnit))
    }

    @objc private func clicked(_ button: NSStatusBarButton) {
        log.debug("action, event type \(NSApp.currentEvent?.type.rawValue ?? 0)")
        guard NSApp.currentEvent?.type == .rightMouseUp else { return onClick() }
        willOpenMenu()
        menu.popUp(below: button)
    }
}
