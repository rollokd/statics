import SwiftUI

extension EnvironmentValues {
    /// The palette in use, with Increase Contrast taken into account.
    @Entry var palette = Palette(set: .spectrum)
}

/// A large number with a small unit.
struct BigNumber: View {
    let quantity: Format.Quantity
    var size: CGFloat = 28

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(quantity.value).font(.system(size: size, weight: .medium, design: .rounded)).monospacedDigit()
            Text(quantity.unit).font(.system(size: max(10, size * 0.46), weight: .medium, design: .rounded)).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// A coloured dot, a name, and a value at the far end.
struct KeyRow: View {
    let colour: Color
    let name: String
    var value: String?

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(colour).frame(width: 7, height: 7)
            Text(name).foregroundStyle(.secondary)
            if let value {
                Spacer(minLength: 4)
                Text(value).fontWeight(.medium).monospacedDigit()
            }
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value.map { "\(name), \($0)" } ?? name)
    }
}

struct FactRow: View {
    let name: String
    /// Nil shows a dash.
    let value: String?
    var help = ""

    var body: some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(value ?? "–").fontWeight(.medium).monospacedDigit()
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(value ?? "no reading")")
        .accessibilityAddTraits(.isStaticText)
        .help(help)
    }
}

/// One or more shares drawn around a circle, clockwise from the top. Drawn without animation, which is costly on glass.
struct Ring: View {
    let parts: [(share: Double, colour: Color)]
    let width: CGFloat
    @Environment(\.palette) private var palette

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: width / 2, dy: width / 2)
            Self.draw(parts, width: width, track: palette.track, in: rect, &context)
        }
    }

    static func draw(_ parts: [(share: Double, colour: Color)], width: CGFloat, track: Color, in rect: CGRect, _ context: inout GraphicsContext) {
        context.stroke(Path(ellipseIn: rect), with: .color(track), lineWidth: width)
        var start = 0.0
        for (index, part) in parts.enumerated() {
            let from = start + (index > 0 ? 0.012 : 0), to = min(1, start + max(0.015, part.share))
            start += part.share
            guard to > from else { continue }
            var arc = Path()
            arc.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2, startAngle: .degrees(from * 360 - 90), endAngle: .degrees(to * 360 - 90), clockwise: false)
            context.stroke(arc, with: .color(part.colour), style: StrokeStyle(lineWidth: width, lineCap: parts.count == 1 ? .round : .butt))
        }
    }
}

/// A small ring for each core, coloured by its kind.
struct CoreRings: View {
    let cpu: CPUReading
    let size: CGFloat
    @Environment(\.palette) private var palette

    var body: some View {
        Canvas { context, area in
            let count = cpu.cores.count
            // Macs with many cores get smaller rings, so they all fit on one line.
            let size = min(size, area.width / CGFloat(count) - 1), width = size * 0.17
            let step = count > 1 ? min((area.width - size) / CGFloat(count - 1), size * 1.6) : 0
            for (index, core) in cpu.cores.enumerated() {
                let rect = CGRect(x: CGFloat(index) * step, y: (area.height - size) / 2, width: size, height: size).insetBy(dx: width / 2, dy: width / 2)
                Ring.draw([(core.usage, palette.color(cpu.tiers[core.tier].role))], width: width, track: palette.track, in: rect, &context)
            }
        }
        .frame(height: size)
        .accessibilityHidden(true) // the averages for each kind of core say the same
    }
}

struct Meter: View {
    let parts: [(share: Double, colour: Color)]
    var height: CGFloat = 8
    @Environment(\.palette) private var palette

    var body: some View {
        Canvas { context, size in
            context.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(palette.track))
            var x: CGFloat = 0
            for part in parts {
                let width = size.width * part.share
                context.fill(Path(CGRect(x: x, y: 0, width: max(2, width - (parts.count > 1 ? 2 : 0)), height: size.height)), with: .color(part.colour))
                x += width
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Bars for a live or recorded graph. Missing bars stay empty.
struct BarGraph: View {
    enum Style { case single, stacked, mirrored }

    let bars: [GraphBar?]
    let style: Style
    let first: Color
    var second = Color.clear
    var showsPeaks = false
    var highlighted: Int?
    /// For battery: shades time on the charger and turns low bars red, as Apple's battery graph does.
    /// Tall graphs also get a strip underneath with a bolt for each time on the charger.
    var showsCharging = false
    /// The smallest amount that fills a mirrored graph, so idle chatter doesn't look busy.
    nonisolated static let quietSpeed = 50_000.0
    @Environment(\.palette) private var palette

    var body: some View {
        Canvas { context, size in
            guard !bars.isEmpty else { return }
            let step = size.width / CGFloat(bars.count), width = max(1, step - (step > 4 ? 1.6 : 1)), radius = min(width / 2, 2)
            // Room under the bars for the charger strip.
            let strip: CGFloat = showsCharging && size.height > 60 ? 10 : 0
            let size = CGSize(width: size.width, height: size.height - strip)
            if showsCharging { drawCharging(step: step, size: size, strip: strip, &context) }
            let seen = bars.compactMap { $0 }
            // Mirrored graphs share one scale, set by the busiest moment in view. The rest always go up to 100%.
            let up = style == .mirrored ? max(Self.quietSpeed, seen.map { showsPeaks ? $0.firstPeak : $0.first }.max() ?? 0) : 1
            let down = max(up * 0.3, seen.map { showsPeaks ? $0.secondPeak : $0.second }.max() ?? 0)
            let middle = style == .mirrored ? size.height * up / (up + down) : size.height
            let scale = (middle - (style == .mirrored ? 1 : 0)) / up

            for (index, bar) in bars.enumerated() {
                guard let bar else { continue }
                let opacity = highlighted == nil || highlighted == index ? 1 : 0.45
                func draw(y: CGFloat, height: CGFloat, _ colour: Color, _ strength: Double = 1) {
                    let rect = CGRect(x: CGFloat(index) * step, y: y, width: width, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(colour.opacity(opacity * strength)))
                }
                let base = style == .mirrored ? middle - 1 : middle
                let height = min(base, max(1.5, scale * bar.first))
                if showsPeaks {
                    let peak = min(base, max(height, scale * bar.firstPeak))
                    draw(y: base - peak, height: peak, first, palette.peakOpacity)
                }
                let isLow = showsCharging && !bar.isPluggedIn && bar.first <= Self.lowCharge
                draw(y: base - height, height: height, isLow ? .red : first)
                switch style {
                case .single: break
                case .stacked:
                    let top = max(1.5, scale * bar.second)
                    draw(y: max(0, base - height - 1 - top), height: top, second)
                case .mirrored:
                    if showsPeaks { draw(y: middle + 1, height: max(1.5, scale * bar.secondPeak), second, palette.peakOpacity * 1.25) }
                    draw(y: middle + 1, height: max(1.5, scale * bar.second), second)
                }
            }
        }
    }

    /// Below this, a bar on battery is red. The same as the menu bar battery.
    nonisolated static let lowCharge = 0.2

    /// The runs of bars on the charger, as ranges of bar indices.
    nonisolated static func chargingRuns(_ bars: [GraphBar?]) -> [Range<Int>] {
        var runs: [Range<Int>] = [], start: Int?
        for (index, bar) in bars.enumerated() {
            if bar?.isPluggedIn == true { start = start ?? index; continue }
            if let from = start { runs.append(from..<index); start = nil }
        }
        if let from = start { runs.append(from..<bars.count) }
        return runs
    }

    private func drawCharging(step: CGFloat, size: CGSize, strip: CGFloat, _ context: inout GraphicsContext) {
        for run in Self.chargingRuns(bars) {
            let x = CGFloat(run.lowerBound) * step - 0.8, width = CGFloat(run.count) * step
            context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height + strip / 2)), with: .color(first.opacity(0.3)))
            guard strip > 0 else { continue }
            let middle = size.height + strip / 2, centre = x + width / 2
            let pill = CGRect(x: x, y: middle - 2, width: width, height: 4)
            // Leave a gap for the bolt when there is room for it.
            let gap: CGFloat = width >= 26 ? 12 : 0
            for part in gap > 0 ? [pill.divided(atDistance: width / 2 - gap / 2, from: .minXEdge).slice, pill.divided(atDistance: width / 2 - gap / 2, from: .maxXEdge).slice] : [pill] {
                context.fill(Path(roundedRect: part, cornerRadius: 2), with: .color(first))
            }
            if gap > 0 {
                context.draw(Text(Image(systemName: "bolt.fill")).font(.system(size: 10, weight: .bold)).foregroundColor(first), at: CGPoint(x: centre, y: middle))
            }
        }
    }
}

/// A row of choices in a capsule, like the graph's time periods.
struct Segments<Value: Hashable>: View {
    let values: [Value]
    let chosen: Value?
    let name: (Value) -> String
    let spokenName: (Value) -> String
    let choose: (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(values, id: \.self) { value in
                Text(name(value))
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .foregroundStyle(value == chosen ? .primary : .secondary)
                    .background(Color.primary.opacity(value == chosen ? 0.13 : 0), in: Capsule())
                    .contentShape(Capsule())
                    .onTapGesture { choose(value) }
                    .accessibilityLabel(spokenName(value))
                    .accessibilityAddTraits(value == chosen ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { choose(value) }
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }
}

/// Shows where the keyboard is.
struct FocusOutline: View {
    let isShown: Bool
    let radius: CGFloat

    var body: some View {
        if isShown { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2) }
    }
}
