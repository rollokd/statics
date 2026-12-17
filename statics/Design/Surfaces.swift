import SwiftUI

extension View {
    /// The one sheet of Liquid Glass behind a surface. Never put this inside another glass panel.
    func glassPanel() -> some View { modifier(GlassPanel()) }

    /// A translucent fill that sits on a glass panel.
    func sectionFill() -> some View { modifier(SectionFill()) }

    /// Reads the Mac's display settings for everything inside.
    func followsDisplaySettings() -> some View { modifier(DisplaySettings()) }
}

extension EnvironmentValues {
    /// Solid backgrounds instead of glass, for Reduce Transparency.
    @Entry var isSolid = false
    /// Stronger borders and colours, for Increase Contrast.
    @Entry var isStrong = false
}

private struct DisplaySettings: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .environment(\.isSolid, reduceTransparency || Self.isForced("solid"))
            .environment(\.isStrong, contrast == .increased || Self.isForced("strong"))
    }

    /// Debug runs can use `-solid YES` and `-strong YES`, to see these without changing the Mac's settings.
    private static func isForced(_ name: String) -> Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: name)
        #else
        false
        #endif
    }
}

private struct GlassPanel: ViewModifier {
    @Environment(\.isSolid) private var isSolid
    @Environment(\.isStrong) private var isStrong
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Layout.panelRadius, style: .continuous)
        let padded = content.padding(Layout.panelPadding).clipShape(shape)
        if isSolid {
            padded
                .background(Color(nsColor: .windowBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(isStrong ? 0.6 : 0.2), lineWidth: 1))
        } else {
            padded
                .background(Color(white: colorScheme == .dark ? 0.07 : 1).opacity(isStrong ? 0.7 : Layout.smoke), in: shape)
                .glassEffect(.regular, in: shape)
        }
    }
}

private struct SectionFill: ViewModifier {
    @Environment(\.isSolid) private var isSolid
    @Environment(\.isStrong) private var isStrong

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Layout.sectionRadius, style: .continuous)
        content
            .background(Color.primary.opacity(isSolid ? 0.09 : 0.055), in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(isStrong ? 0.5 : 0.07), lineWidth: isStrong ? 1 : 0.5))
    }
}
