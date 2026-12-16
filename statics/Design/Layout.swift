import CoreGraphics

/// Sizes from docs/spec.md, in points.
enum Layout {
    static let columnWidth: CGFloat = 272
    static let cardWidth: CGFloat = 380
    static let panelPadding: CGFloat = 10
    static let panelRadius: CGFloat = 30
    static let sectionRadius: CGFloat = 20
    static let sectionPadding: CGFloat = 11
    static let cardPadding: CGFloat = 16
    static let gap: CGFloat = 8

    /// Widths of the two sheets of glass, with their padding.
    static let columnGlassWidth = columnWidth + panelPadding * 2
    static let cardGlassWidth = cardWidth + panelPadding * 2

    /// Clear space around the glass, so its shadow isn't cut off by the window's edge.
    static let shadowMargin: CGFloat = 30
    /// Distance from the menu bar to the glass.
    static let menuBarGap: CGFloat = 6
    /// Smallest distance between the glass and the screen's edges.
    static let screenMargin: CGFloat = 8

    static let smoke = 0.22
}
