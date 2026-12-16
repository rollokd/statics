import CoreGraphics

/// Works out where the dropdown goes. Coordinates have their origin at the bottom left, as in AppKit.
enum Placement {
    /// The tallest the glass may be below the menu bar on this screen.
    static func maximumHeight(visibleFrame: CGRect) -> CGFloat {
        visibleFrame.height - Layout.menuBarGap - Layout.screenMargin
    }

    /// The window frame for glass of `size` under `item`, including the clear margin for its shadow.
    /// The glass is centred on the item, then pushed back onto the screen if needed.
    static func windowFrame(glass size: CGSize, item: CGRect, visibleFrame: CGRect) -> CGRect {
        let lowest = visibleFrame.minX + Layout.screenMargin
        let highest = max(lowest, visibleFrame.maxX - Layout.screenMargin - size.width)
        let x = min(max(item.midX - size.width / 2, lowest), highest)
        let y = visibleFrame.maxY - Layout.menuBarGap - size.height
        return CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
            .insetBy(dx: -Layout.shadowMargin, dy: -Layout.shadowMargin)
    }
}
