import AppKit

/// Draws the menu bar item as one image. Sizes are in points, with y going up.
@MainActor
struct MenuBarImage {
    private static let height: CGFloat = 22
    private static let gap: CGFloat = 9
    /// Measured from macOS 27, where it is a little softer than the system yellow.
    private static let lowPowerYellow = NSColor(srgbRed: 251 / 255, green: 221 / 255, blue: 61 / 255, alpha: 1)

    private let dark: Bool
    private let content: MenuBarContent
    private let palette: Palette
    private let ink: NSColor
    private let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
    private let speedFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
    private let labelFont = NSFont.systemFont(ofSize: 6.5, weight: .bold)

    /// - Parameter dark: whether the menu bar is dark, and so needs light text.
    init(_ content: MenuBarContent, dark: Bool) {
        self.content = content
        self.dark = dark
        palette = Palette(set: content.colours)
        ink = dark ? .white : .black
    }

    /// One drawn part: its width, and how to draw it with its left edge at x.
    private struct Piece {
        let width: CGFloat
        let draw: (CGFloat) -> Void
    }

    func image() -> NSImage {
        let pieces = content.parts.isEmpty ? [symbol("chart.bar.fill", size: 13)] : content.parts.map(piece)
        let width = ceil(pieces.reduce(0) { $0 + $1.width } + Self.gap * CGFloat(pieces.count - 1))
        // Drawn once into pixels, so AppKit doesn't run this again each time the menu bar repaints.
        let image = NSImage(size: NSSize(width: width, height: Self.height))
        for scale in [1, 2] as [CGFloat] {
            guard let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(Self.height * scale), bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
                .retagging(with: .sRGB) else { continue }
            bitmap.size = image.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            var x: CGFloat = 0
            for piece in pieces {
                piece.draw(x)
                x += piece.width + Self.gap
            }
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(bitmap)
        }
        // In one colour, macOS can tint the image itself to suit the menu bar.
        image.isTemplate = content.isOneColour && !content.hasColouredBattery
        return image
    }

    private func piece(_ part: MenuBarContent.Part) -> Piece {
        switch part.drawing {
        case .cores(let bars): labelled(part, cores(bars))
        case .graph(let bars): labelled(part, graph(part.metric, bars))
        case .mirroredGraph(let bars): labelled(part, mirroredGraph(part.metric, bars))
        case .text(let text, let widest): labelled(part, value(text, widest: widest))
        case .ring(let share): labelled(part, ring(part.metric, Double(share) / 48))
        case .level(let height): labelled(part, level(part.metric, height))
        // The arrows already say what this is, so it needs no icon.
        case .speeds(let up, let down): part.labels == .text ? labelled(part, speeds(up: up, down: down)) : speeds(up: up, down: down)
        case .battery(let percent, let pluggedIn, let number, let look, let time):
            // Room for times under 10 hours, which nearly all are. Longer ones still fit, a little wider.
            labelled(part, beside(battery(percent: percent, pluggedIn: pluggedIn, number: number, look: look), time.map { value($0, widest: "8:88", faint: $0 == MenuBarContent.unknownTime) }))
        }
    }

    // MARK: Parts

    private func beside(_ first: Piece, _ second: Piece?) -> Piece {
        guard let second else { return first }
        return Piece(width: first.width + 4 + second.width) { x in
            first.draw(x)
            second.draw(x + first.width + 4)
        }
    }

    private func labelled(_ part: MenuBarContent.Part, _ piece: Piece) -> Piece {
        switch part.labels {
        case .none: return piece
        case .icons:
            let icon = symbol(part.symbol, size: 12)
            return Piece(width: icon.width + 4 + piece.width) { x in
                icon.draw(x)
                piece.draw(x + icon.width + 4)
            }
        case .text:
            // Reads top to bottom, to the left of the part.
            return Piece(width: 9 + piece.width) { x in
                for (index, letter) in part.label.enumerated() {
                    let letter = String(letter)
                    text(letter, labelFont, x: x + (6 - width(letter, labelFont)) / 2, middle: 17.5 - CGFloat(index) * 6.5)
                }
                piece.draw(x + 9)
            }
        }
    }

    private func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .medium, colour: NSColor? = nil) -> Piece {
        let style = NSImage.SymbolConfiguration(pointSize: size, weight: weight).applying(.init(paletteColors: [colour ?? ink]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(style) else { return Piece(width: 0) { _ in } }
        return Piece(width: image.size.width) { x in
            image.draw(in: NSRect(x: x, y: (Self.height - image.size.height) / 2, width: image.size.width, height: image.size.height))
        }
    }

    private func value(_ value: String, widest: String, faint: Bool = false) -> Piece {
        Piece(width: max(width(widest, valueFont), width(value, valueFont))) { x in
            text(value, valueFont, colour: faint ? ink.withAlphaComponent(0.55) : nil, x: x, middle: Self.height / 2)
        }
    }

    /// Every graph sits in one outlined box with a faint fill. Draws its contents from the box's inner corner.
    private func boxed(_ width: CGFloat, _ draw: @escaping (NSPoint) -> Void) -> Piece {
        let padding: CGFloat = 2.5, boxHeight = MenuBarContent.barHeight + padding * 2
        return Piece(width: width + padding * 2) { x in
            let box = NSRect(x: x, y: (Self.height - boxHeight) / 2, width: width + padding * 2, height: boxHeight)
            fill(box, ink.withAlphaComponent(0.22), radius: 4)
            let outline = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 3.5, yRadius: 3.5)
            ink.setStroke()
            outline.stroke()
            draw(NSPoint(x: box.minX + padding, y: box.minY + padding))
        }
    }

    /// One bar per core, coloured by its kind.
    private func cores(_ bars: [MenuBarContent.Bar]) -> Piece {
        let bar: CGFloat = 3, step: CGFloat = 4
        return boxed(CGFloat(bars.count) * step - 1) { corner in
            for (index, value) in bars.enumerated() {
                let colour = content.isOneColour ? ink.withAlphaComponent(value.role == .efficiency ? 0.6 : 1) : palette.colour(value.role, dark: dark)
                fill(NSRect(x: corner.x + CGFloat(index) * step, y: corner.y, width: bar, height: CGFloat(value.halfPoints) / 2), colour, radius: 0.8)
            }
        }
    }

    private static let graphStep: CGFloat = 2.5
    private static let graphWidth = CGFloat(MenuBarContent.graphBars) * graphStep - 0.7

    private func graph(_ metric: Metric, _ bars: [Int?]) -> Piece {
        boxed(Self.graphWidth) { corner in
            for (index, height) in bars.enumerated() {
                guard let height else { continue }
                fill(NSRect(x: corner.x + CGFloat(index) * Self.graphStep, y: corner.y, width: 1.8, height: CGFloat(height) / 2), accent(metric), radius: 0.5)
            }
        }
    }

    private func mirroredGraph(_ metric: Metric, _ bars: [MenuBarContent.Pair?]) -> Piece {
        boxed(Self.graphWidth) { corner in
            let middle = corner.y + MenuBarContent.barHeight / 2
            for (index, pair) in bars.enumerated() {
                guard let pair else { continue }
                let x = corner.x + CGFloat(index) * Self.graphStep, up = CGFloat(pair.up) / 2, down = CGFloat(pair.down) / 2
                fill(NSRect(x: x, y: middle + 0.3, width: 1.8, height: up), ink, radius: 0.5)
                fill(NSRect(x: x, y: middle - 0.3 - down, width: 1.8, height: down), accent(metric), radius: 0.5)
            }
        }
    }

    private func ring(_ metric: Metric, _ share: Double) -> Piece {
        Piece(width: 16) { x in
            for (share, colour, cap) in [(1, ink.withAlphaComponent(0.25), .butt), (share, accent(metric), .round)] as [(Double, NSColor, NSBezierPath.LineCapStyle)] {
                let path = NSBezierPath()
                path.lineWidth = 3
                path.lineCapStyle = cap
                path.appendArc(withCenter: NSPoint(x: x + 8, y: Self.height / 2), radius: 6.5, startAngle: 90, endAngle: 90 - 359.9 * share, clockwise: true)
                colour.setStroke()
                path.stroke()
            }
        }
    }

    private func level(_ metric: Metric, _ halfPoints: Int) -> Piece {
        boxed(5) { corner in fill(NSRect(x: corner.x, y: corner.y, width: 5, height: CGFloat(halfPoints) / 2), accent(metric), radius: 1.5) }
    }

    /// Upload above download, right-aligned in a fixed width so the item doesn't jump.
    private func speeds(up: String, down: String) -> Piece {
        let wide = width("88.8 MB/s", speedFont) + 12
        return Piece(width: wide) { x in
            for (value, name, colour, middle) in [(up, "arrow.up", ink, 16.2), (down, "arrow.down", accent(.network), 5.8)] as [(String, String, NSColor, CGFloat)] {
                let style = NSImage.SymbolConfiguration(pointSize: 7, weight: .bold).applying(.init(paletteColors: [colour]))
                if let arrow = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(style) {
                    arrow.draw(in: NSRect(x: x, y: middle - arrow.size.height / 2, width: arrow.size.width, height: arrow.size.height))
                }
                text(value, speedFont, x: x + wide - width(value, speedFont), middle: middle)
            }
        }
    }

    /// Follows the macOS 27 battery, drawn by eye with no Apple artwork.
    /// Like Apple's, the bolt stays while plugged in, even once the battery is full.
    /// The low look is a guess, with the number in plain ink because a cut-out was hard to read.
    private func battery(percent: Int, pluggedIn: Bool, number showsNumber: Bool, look: MenuBarContent.BatteryLook) -> Piece {
        let bodyWidth: CGFloat = 23, bodyHeight: CGFloat = 12
        return Piece(width: bodyWidth + 2.8) { x in
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            let body = NSRect(x: x, y: (Self.height - bodyHeight) / 2, width: bodyWidth, height: bodyHeight)
            let colour = switch look { case .normal: ink; case .low: NSColor.systemRed; case .lowPowerMode: Self.lowPowerYellow }
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            let shape = NSBezierPath(roundedRect: body, xRadius: 3.8, yRadius: 3.8)
            colour.withAlphaComponent(look == .lowPowerMode ? 0.6 : 0.42).setFill()
            shape.fill()
            context.saveGState()
            shape.addClip()
            context.setBlendMode(.copy)
            colour.setFill()
            context.fill(NSRect(x: x, y: body.minY, width: bodyWidth * CGFloat(percent) / 100, height: bodyHeight))
            context.restoreGState()

            // The number and bolt are cut out of the body, but on yellow they are black, which is easier to read.
            if look == .normal { context.setBlendMode(.destinationOut) }
            // "100" and the bolt only fit with the digits close together, as Apple draws them.
            let isTight = showsNumber && percent == 100 && pluggedIn
            let font = NSFont.systemFont(ofSize: isTight ? 9.2 : percent < 100 ? 10.4 : 9, weight: isTight ? NSFont.Weight(0.12) : .semibold)
            let style: [NSAttributedString.Key: Any] = [.font: font, .kern: isTight ? -0.55 : 0, .foregroundColor: look == .low ? ink : .black]
            let number = showsNumber ? "\(percent)" : "", numberWidth = (number as NSString).size(withAttributes: style).width
            let boltScale: CGFloat = isTight ? 0.82 : 1
            let left = x + (bodyWidth - numberWidth - (pluggedIn ? 4.3 * boltScale : 0)) / 2 - (isTight ? 0.3 : 0)
            (number as NSString).draw(
                at: NSPoint(x: left, y: (isTight ? 10.9 : 10.1) - font.capHeight / 2 + font.descender),
                withAttributes: style)
            if pluggedIn { bolt(x: left + numberWidth + (isTight ? 0.8 : 0.1), scale: boltScale) }
            context.endTransparencyLayer()

            let cap = NSBezierPath()
            cap.appendArc(withCenter: NSPoint(x: x + bodyWidth + 0.5, y: Self.height / 2), radius: 2.3, startAngle: -70, endAngle: 70)
            cap.close()
            ink.withAlphaComponent(0.5).setFill()
            cap.fill()
        }
    }

    private func bolt(x: CGFloat, scale: CGFloat) {
        let points: [(CGFloat, CGFloat)] = [(3.55, 7.7), (0, 3.4), (2.1, 3.4), (1.2, 0), (4.5, 4.6), (2.5, 4.6)]
        let path = NSBezierPath()
        for (index, point) in points.enumerated() {
            let place = NSPoint(x: x + point.0 * scale, y: Self.height / 2 + (point.1 - 3.85) * scale)
            if index == 0 { path.move(to: place) } else { path.line(to: place) }
        }
        path.close()
        path.lineWidth = 0.5
        path.lineJoinStyle = .round
        NSColor.black.set()
        path.fill()
        path.stroke()
    }

    // MARK: Drawing helpers

    private func accent(_ metric: Metric) -> NSColor { content.isOneColour ? ink : palette.colour(metric, dark: dark) }

    private func fill(_ rect: NSRect, _ colour: NSColor, radius: CGFloat) {
        colour.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }

    private func width(_ text: String, _ font: NSFont) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }

    private func text(_ text: String, _ font: NSFont, colour: NSColor? = nil, x: CGFloat, middle: CGFloat) {
        (text as NSString).draw(
            at: NSPoint(x: x, y: middle - font.capHeight / 2 + font.descender),
            withAttributes: [.font: font, .foregroundColor: colour ?? ink])
    }
}
