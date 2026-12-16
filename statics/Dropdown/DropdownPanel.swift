import AppKit

/// A borderless window that takes keyboard input without making statics the active app.
final class DropdownPanel: NSPanel {
    var onCancel: () -> Void = {}

    init(content: NSViewController) {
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
        setAccessibilityLabel("statics")
    }

    override var canBecomeKey: Bool { true }

    /// Escape arrives here.
    override func cancelOperation(_ sender: Any?) { onCancel() }

    /// The window's clear margin may overlap the menu bar, so keep AppKit from moving it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
