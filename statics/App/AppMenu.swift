import AppKit

/// Settings, About and Quit. Shared by the gear in the dropdown and a right-click on the menu bar item.
@MainActor
final class AppMenu: NSObject {
    /// Called before About opens, so the dropdown gets out of the way.
    var willOpenWindow: () -> Void = {}
    var onSettings: () -> Void = {}

    func make() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "About statics", action: #selector(about), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit statics", action: #selector(quit), keyEquivalent: "q").target = self
        return menu
    }

    func popUp(below view: NSView) {
        let below = NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 4 : -4)
        make().popUp(positioning: nil, at: below, in: view)
    }

    @objc private func settings() { onSettings() }

    @objc private func about() {
        willOpenWindow()
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
