import AppKit

/// Spectrum, the default colour set, from docs/spec.md. Duo and Mono arrive with settings in step 6.
enum Palette {
    static func colour(_ metric: Metric, dark: Bool) -> NSColor {
        switch metric {
        case .cpu: hex(dark ? 0x338CED : 0x257DE0)
        case .gpu: hex(dark ? 0x9887EF : 0x6A4CE2)
        case .memory: hex(dark ? 0xE76624 : 0xF47230)
        case .network: hex(dark ? 0x00A888 : 0x00B894)
        case .storage: hex(dark ? 0xE24D8B : 0xEE7FAC)
        case .battery: hex(dark ? 0x0AAC23 : 0x008A17)
        }
    }

    static func colour(_ role: CoreTier.Role, dark: Bool) -> NSColor {
        switch role {
        case .efficiency: hex(dark ? 0x00A888 : 0x00B894)
        case .performance: colour(.cpu, dark: dark)
        case .third: NSColor(white: dark ? 1 : 0, alpha: 0.42)
        }
    }

    private static func hex(_ value: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}
