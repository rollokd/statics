import AppKit
import SwiftUI

/// A borderless window that takes keyboard input without making Statics the active app.
final class DropdownPanel: NSPanel {
    private let model: DropdownModel
    var onSettings: () -> Void = {}
    private let pointer = PointerTracker()

    init(model: DropdownModel, content: NSViewController) {
        self.model = model
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        contentViewController = content
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false // the glass draws its own
        level = .popUpMenu
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        setAccessibilityLabel("Statics")
        pointer.onMove = { [weak self] in self?.pointerMoved($0) }
        content.view.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: pointer))
    }

    override var canBecomeKey: Bool { true }

    /// Passes the pointer's place on, with y going down as in SwiftUI.
    private func pointerMoved(_ event: NSEvent) {
        guard let view = contentView else { return }
        let point = view.convert(event.locationInWindow, from: nil)
        model.pointerMoved(to: view.isFlipped ? point : CGPoint(x: point.x, y: view.bounds.height - point.y))
    }

    /// The dropdown's own keys come first, because nothing in it takes typing.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, keyPressed(event) { return }
        super.sendEvent(event)
    }

    private func keyPressed(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            guard event.charactersIgnoringModifiers == "," else { return false }
            onSettings()
            return true
        }
        let key: CardFocus.Key? = switch event.specialKey {
        case .upArrow: .up
        case .downArrow: .down
        case .leftArrow: .left
        case .rightArrow: .right
        case .carriageReturn, .enter: .enter
        case .tab, .backTab: .tab
        default: event.keyCode == 53 ? .escape : nil
        }
        return key.map(model.keyPressed) ?? false
    }

    override func cancelOperation(_ sender: Any?) { _ = model.keyPressed(.escape) }

    /// The window's clear margin may overlap the menu bar, so keep AppKit from moving it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class PointerTracker: NSResponder {
    var onMove: (NSEvent) -> Void = { _ in }
    override func mouseMoved(with event: NSEvent) { onMove(event) }
    override func mouseEntered(with event: NSEvent) { onMove(event) }
    override func mouseExited(with event: NSEvent) { onMove(event) }
}
