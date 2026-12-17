import AppKit
import OSLog

private let log = Logger(subsystem: "com.rollokd.statics", category: "dropdown")

/// Opens and closes the dropdown. The only part that knows how macOS 26 and 27 differ:
/// - macOS 27 runs a session. The system says when to show and hide, and we close by cancelling the session.
/// - macOS 26 has no session, so the menu bar item's action shows and hides the window directly.
@MainActor
final class PanelPresenter: NSObject {
    private let item: NSStatusItem
    private let panel: DropdownPanel
    private var monitors: [Any] = []
    private var reopen = ReopenGuard()
    /// True once the item is pressed while the dropdown is open, so releasing the opening click doesn't close it.
    private var itemPressed = false

    var isOpen: Bool { panel.isVisible }
    /// Called just before the dropdown shows, and after it hides.
    var willOpen: (Placement) -> Void = { _ in }
    var didClose: () -> Void = {}

    init(item: NSStatusItem, panel: DropdownPanel) {
        self.item = item
        self.panel = panel
        super.init()
        if #available(macOS 27, *) { item.expandedInterfaceDelegate = self }

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(shouldClose), name: NSWindow.didResignKeyNotification, object: panel)
        center.addObserver(self, selector: #selector(shouldClose), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(shouldClose), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    /// For macOS 26, and for opening without a click on any version.
    func toggle() { isOpen ? close() : show() }

    func open() { if !isOpen { show() } }

    func close() {
        if #available(macOS 27, *), let session = item.expandedInterfaceSession {
            session.cancel() // the delegate call below hides the window
        } else {
            hide()
        }
    }

    @objc private func shouldClose(_ notification: Notification) {
        guard isOpen else { return }
        log.debug("closing after \(notification.name.rawValue)")
        close()
    }

    private func show() {
        guard !isOpen, let button = item.button, let itemWindow = button.window,
              let screen = itemWindow.screen ?? NSScreen.main else { return }
        let itemFrame = itemWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let placement = Placement(item: itemFrame, visibleFrame: visibleFrame(of: screen))
        willOpen(placement)
        panel.setFrame(placement.window, display: true)
        panel.makeKeyAndOrderFront(nil)
        itemPressed = false
        watchForClicks()
        log.debug("shown, has keyboard: \(self.panel.isKeyWindow)")
    }

    /// The part of the screen that the dropdown may use. Debug runs can pretend the screen is short with `-height <points>`.
    private func visibleFrame(of screen: NSScreen) -> CGRect {
        var frame = screen.visibleFrame
        #if DEBUG
        let height = UserDefaults.standard.double(forKey: "height")
        if height > 0, height < frame.height { frame = CGRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height) }
        #endif
        return frame
    }

    private func hide() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        panel.orderOut(nil)
        didClose()
        log.debug("hidden")
    }

    private func watchForClicks() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown]
        // Clicks in other apps, and in the menu bar on macOS 27.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.clickedOutside(event.type) }
        }) { monitors.append(monitor) }
        // Clicks in our other windows. Menus open at the same level as the dropdown and must not close it.
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            MainActor.assumeIsolated {
                if let self, event.window !== self.panel, event.window?.level != .popUpMenu { self.clickedOutside(event.type) }
            }
            return event
        }) { monitors.append(monitor) }
    }

    private func clickedOutside(_ type: NSEvent.EventType) {
        if let frame = item.button?.window?.frame, frame.contains(NSEvent.mouseLocation) {
            clickedItem(type)
        } else if type != .leftMouseUp {
            log.debug("closing after an outside click")
            close()
        }
    }

    /// macOS 27 doesn't report a second click on the item while a session is running, so close the dropdown here.
    /// Waiting for the button's release keeps the press from starting a new session.
    /// On macOS 26 the item's own action closes it.
    private func clickedItem(_ type: NSEvent.EventType) {
        if type == .leftMouseDown { itemPressed = true }
        guard #available(macOS 27, *), type == .leftMouseUp, itemPressed else { return }
        log.debug("closing after a click on the item")
        reopen.itemClickClosed(at: ProcessInfo.processInfo.systemUptime)
        close()
    }
}

@available(macOS 27, *)
extension PanelPresenter: @MainActor NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession) {
        log.debug("session began")
        let sameClick = reopen.blocksOpening(at: ProcessInfo.processInfo.systemUptime)
        guard isOpen || sameClick else { return show() }
        // Already open without a session, or just closed by this click: either way the click means close. Cancel once the session has finished starting.
        DispatchQueue.main.async { expandedInterfaceSession.cancel() }
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        log.debug("session ended")
        hide()
    }
}
