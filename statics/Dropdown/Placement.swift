import CoreGraphics

/// Works out where the dropdown goes. Coordinates have their origin at the bottom left, as in AppKit.
struct Placement: Equatable {
    /// The window, which has clear space for the card and for shadows.
    let window: CGRect
    /// Cards open on the right only when there is no room on the left.
    let cardIsOnLeft: Bool

    /// The column is centred under `item`, then pushed back onto the screen if needed. The window is as tall as the screen allows.
    init(item: CGRect, visibleFrame: CGRect) {
        let lowest = visibleFrame.minX + Layout.screenMargin
        let highest = max(lowest, visibleFrame.maxX - Layout.screenMargin - Layout.columnGlassWidth)
        let column = min(max(item.midX - Layout.columnGlassWidth / 2, lowest), highest).rounded()
        let cardSpace = Layout.cardGlassWidth + Layout.gap
        cardIsOnLeft = column - cardSpace >= lowest
        window = CGRect(
            x: cardIsOnLeft ? column - cardSpace : column, y: visibleFrame.minY + Layout.screenMargin,
            width: Layout.columnGlassWidth + cardSpace, height: visibleFrame.height - Layout.menuBarGap - Layout.screenMargin)
            .insetBy(dx: -Layout.shadowMargin, dy: -Layout.shadowMargin)
    }
}
