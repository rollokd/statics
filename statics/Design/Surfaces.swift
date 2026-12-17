import SwiftUI

extension View {
    /// The one sheet of Liquid Glass behind a surface. Never put this inside another glass panel.
    func glassPanel() -> some View { modifier(GlassPanel()) }

    /// A translucent fill that sits on a glass panel.
    func sectionFill() -> some View { modifier(SectionFill()) }
}

private struct GlassPanel: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    /// Debug runs can use `-opaque YES`, to see what Reduce Transparency looks like without changing the Mac's settings.
    private static var isForcedOpaque: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "opaque")
        #else
        false
        #endif
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Layout.panelRadius, style: .continuous)
        let padded = content.padding(Layout.panelPadding).clipShape(shape)
        if reduceTransparency || Self.isForcedOpaque {
            padded
                .background(Color(nsColor: .windowBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.2), lineWidth: 1))
        } else {
            padded
                .background(Color(white: colorScheme == .dark ? 0.07 : 1).opacity(Layout.smoke), in: shape)
                .glassEffect(.regular, in: shape)
        }
    }
}

private struct SectionFill: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Layout.sectionRadius, style: .continuous)
        let strong = contrast == .increased
        content
            .background(Color.primary.opacity(reduceTransparency ? 0.09 : 0.055), in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(strong ? 0.5 : 0.07), lineWidth: strong ? 1 : 0.5))
    }
}
