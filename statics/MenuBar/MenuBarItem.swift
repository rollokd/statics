import AppKit
import OSLog

private let log = Logger(subsystem: "com.rollokd.statics", category: "menu bar")

/// The single item in the menu bar. Shows the statics icon until readings arrive in step 2 of the build order.
@MainActor
final class MenuBarItem: NSObject {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu: AppMenu
    /// Called on a left click on macOS 26. On macOS 27 the system starts a session instead.
    var onClick: () -> Void = {}
    /// Called before a right-click opens the menu, so the dropdown gets out of the way.
    var willOpenMenu: () -> Void = {}

    init(menu: AppMenu) {
        self.menu = menu
        super.init()
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: "chart.bar.fill", accessibilityDescription: "statics")
        button.setAccessibilityLabel("statics")
        button.target = self
        button.action = #selector(clicked)
        if #available(macOS 27, *) {
            button.sendAction(on: .rightMouseUp)
        } else {
            button.sendAction(on: [.leftMouseDown, .rightMouseUp])
        }
        // No tooltip: they can get stuck on screen on macOS 27.
    }

    @objc private func clicked(_ button: NSStatusBarButton) {
        log.debug("action, event type \(NSApp.currentEvent?.type.rawValue ?? 0)")
        guard NSApp.currentEvent?.type == .rightMouseUp else { return onClick() }
        willOpenMenu()
        menu.popUp(below: button)
    }
}
