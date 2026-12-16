import AppKit
import OSLog

private let log = Logger(subsystem: "com.rollokd.statics", category: "menu bar")

/// The single item in the menu bar: live readings drawn as one image, redrawn only when something visible changes.
@MainActor
final class MenuBarItem: NSObject {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu: AppMenu
    private let live: LiveReadings
    private var drawn: (content: MenuBarContent, dark: Bool)?
    private var appearance: NSKeyValueObservation?
    /// How many times the image has been drawn, to check that unchanged readings cost nothing.
    private(set) var drawCount = 0
    /// Called on a left click on macOS 26. On macOS 27 the system starts a session instead.
    var onClick: () -> Void = {}
    /// Called before a right-click opens the menu, so the dropdown gets out of the way.
    var willOpenMenu: () -> Void = {}

    init(menu: AppMenu, live: LiveReadings) {
        self.menu = menu
        self.live = live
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

    private func draw() {
        let content = MenuBarContent(live)
        guard let button = statusItem.button else { return }
        let dark = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        if let drawn, drawn == (content, dark) { return }
        drawn = (content, dark)
        drawCount += 1
        button.image = MenuBarImage(dark: dark).image(content)
        button.setAccessibilityLabel(MenuBarContent.spoken(cpu: live.cpu, memory: live.memory, network: live.network, battery: live.battery))
    }

    @objc private func clicked(_ button: NSStatusBarButton) {
        log.debug("action, event type \(NSApp.currentEvent?.type.rawValue ?? 0)")
        guard NSApp.currentEvent?.type == .rightMouseUp else { return onClick() }
        willOpenMenu()
        menu.popUp(below: button)
    }
}
