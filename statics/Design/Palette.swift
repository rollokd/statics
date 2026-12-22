import SwiftUI

/// The colour sets from docs/spec.md.
struct Palette: Equatable, Sendable {
    let set: ColourSet
    /// Increase Contrast is on, so quiet colours get stronger.
    var strong = false

    enum Series { case first, second, third }

    func colour(_ metric: Metric, _ series: Series = .first, dark: Bool) -> NSColor {
        switch (set, series) {
        case (.spectrum, .first):
            switch metric {
            case .cpu: Self.hex(dark ? 0x338CED : 0x257DE0)
            case .gpu: Self.hex(dark ? 0x9887EF : 0x6A4CE2)
            case .memory: Self.hex(dark ? 0xE76624 : 0xF47230)
            case .network: Self.hex(dark ? 0x00A888 : 0x00B894)
            case .storage: Self.hex(dark ? 0xE24D8B : 0xEE7FAC)
            case .battery: Self.hex(dark ? 0x0AAC23 : 0x008A17)
            case .sensors: Self.hex(dark ? 0xF05252 : 0xD83A3A)
            }
        case (.spectrum, .second), (.mono, .third): Self.primary(strong ? 0.7 : 0.42, dark)
        case (.spectrum, .third): Self.primary(strong ? 0.5 : 0.24, dark)
        case (.duo, .first), (.mono, .second): Self.hex(dark ? 0x3D8BFF : 0x0A6CFF)
        case (.duo, .second): Self.hex(dark ? 0xF0568F : 0xE0417F)
        case (.duo, .third): Self.hex(dark ? 0x8F74F5 : 0x7A5CF0)
        case (.mono, .first): Self.primary(strong ? 1 : 0.82, dark)
        }
    }

    func colour(_ role: CoreTier.Role, dark: Bool) -> NSColor {
        switch role {
        case .performance: colour(.cpu, dark: dark)
        case .third: colour(.cpu, .third, dark: dark)
        case .efficiency: set == .spectrum ? colour(.network, dark: dark) : colour(.cpu, .third, dark: dark)
        }
    }

    /// How much a peak fades behind its average.
    var peakOpacity: Double { strong ? 0.55 : 0.32 }
    /// The unfilled part of rings and meters.
    var track: Color { .primary.opacity(strong ? 0.28 : 0.13) }

    func color(_ metric: Metric, _ series: Series = .first) -> Color { Self.adaptive { colour(metric, series, dark: $0) } }
    func color(_ role: CoreTier.Role) -> Color { Self.adaptive { colour(role, dark: $0) } }

    private static func adaptive(_ colour: @escaping @Sendable (_ dark: Bool) -> NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { colour($0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua) })
    }

    private static func primary(_ opacity: Double, _ dark: Bool) -> NSColor { NSColor(white: dark ? 1 : 0, alpha: opacity) }

    private static func hex(_ value: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}
