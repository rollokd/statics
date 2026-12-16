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
    private let fittingSize: (CGSize) -> CGSize
    private var monitors: [Any] = []

    var isOpen: Bool { panel.isVisible }

    /// - Parameter fittingSize: the size the glass wants, given the most space it may use.
    init(item: NSStatusItem, panel: DropdownPanel, fittingSize: @escaping (CGSize) -> CGSize) {
        self.item = item
        self.panel = panel
        self.fittingSize = fittingSize
        super.init()
        panel.onCancel = { [weak self] in self?.close() }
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
        let space = CGSize(width: screen.visibleFrame.width, height: Placement.maximumHeight(visibleFrame: screen.visibleFrame))
        let frame = Placement.windowFrame(glass: fittingSize(space), item: itemFrame, visibleFrame: screen.visibleFrame)
        panel.setFrame(frame, display: true)
        panel.makeKeyAndOrderFront(nil)
        watchForOutsideClicks()
        log.debug("shown, has keyboard: \(self.panel.isKeyWindow)")
    }

    private func hide() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        panel.orderOut(nil)
        log.debug("hidden")
    }

    private func watchForOutsideClicks() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        // Clicks in other apps.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.closeUnlessOnItem() }
        }) { monitors.append(monitor) }
        // Clicks in our other windows.
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            MainActor.assumeIsolated {
                if let self, event.window !== self.panel, event.window?.level != .popUpMenu { self.closeUnlessOnItem() }
            }
            return event
        }) { monitors.append(monitor) }
    }

    /// A click on the menu bar item already closes the dropdown. Closing it here too would make that click reopen it.
    private func closeUnlessOnItem() {
        if let frame = item.button?.window?.frame, frame.contains(NSEvent.mouseLocation) { return }
        log.debug("closing after an outside click")
        close()
    }
}

@available(macOS 27, *)
extension PanelPresenter: @MainActor NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession) {
        log.debug("session began")
        guard isOpen else { return show() }
        // Already open without a session, so this click means close. Cancel once the session has finished starting.
        DispatchQueue.main.async { expandedInterfaceSession.cancel() }
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        log.debug("session ended")
        hide()
    }
}
