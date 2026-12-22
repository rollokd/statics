import SwiftUI

/// The column of metrics on one sheet of glass, with the gear below them.
struct Column: View {
    let model: DropdownModel
    let menu: AppMenu

    var body: some View {
        VStack(spacing: Layout.gap) {
            ViewThatFits(in: .vertical) {
                sections
                ScrollViewReader { scroll in
                    ScrollView(showsIndicators: false) { sections }
                        .clipShape(RoundedRectangle(cornerRadius: Layout.sectionRadius, style: .continuous))
                        .onChange(of: model.focus.selected) { _, selected in if let selected { scroll.scrollTo(selected) } }
                }
            }
            HStack {
                Spacer()
                GearButton(menu: menu, hasUpdate: menu.updater.waitingVersion != nil)
                    .frame(width: 44, height: 34)
                    // Easier to hit than it looks, without taking more room.
                    .padding(.horizontal, -10).padding(.vertical, -7)
            }
        }
        .frame(width: Layout.columnWidth)
        .glassPanel()
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.columnFrame = $0 }
    }

    private var sections: some View {
        VStack(spacing: Layout.gap) {
            if !model.preferences.hasSeenWelcome { WelcomeSection(preferences: model.preferences, updater: menu.updater) }
            ForEach(model.sections) { metric in
                Section(model: model, metric: metric).id(metric)
            }
        }
    }
}

/// One metric: a header, then its readings. Hovering or clicking it opens its card.
private struct Section: View {
    let model: DropdownModel
    let metric: Metric
    @Environment(\.isStrong) private var isStrong

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Layout.sectionRadius, style: .continuous)
        VStack(spacing: 8) {
            SectionHeader(model: model, metric: metric)
            switch metric {
            case .cpu: CPUSection(model: model)
            case .gpu: GPUSection(model: model)
            case .memory: MemorySection(model: model)
            case .network: NetworkSection(model: model)
            case .storage: StorageSection(model: model)
            case .battery: BatterySection(model: model)
            case .sensors: SensorsSection(model: model)
            }
        }
        .padding(Layout.sectionPadding)
        .sectionFill()
        .overlay(shape.fill(Color.primary.opacity(model.card == metric ? 0.07 : 0)).allowsHitTesting(false))
        .overlay {
            if model.focus.selected == metric, model.focus.zone == .column {
                shape.strokeBorder(Color.accentColor, lineWidth: isStrong ? 3.5 : 2.5).allowsHitTesting(false)
            }
        }
        .contentShape(shape)
        .onTapGesture { model.clicked(metric) }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.sectionFrames[metric] = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metric.name)
        .accessibilityValue(Spoken.summary(metric, model))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Shows details")
        .accessibilityAction { model.clicked(metric) }
    }
}

private struct SectionHeader: View {
    let model: DropdownModel
    let metric: Metric

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: metric.symbol).font(.system(size: 10, weight: .semibold)).frame(width: 14, height: 14)
            Text(metric.name).font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 4)
            Text(trailing).font(.system(size: 11, weight: .medium)).monospacedDigit()
        }
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private var trailing: String {
        let sample = model.sample
        switch metric {
        case .cpu:
            let usage = sample.cpu.map { Format.percent(model.preferences.cpuScale.shown(ofChip: $0.total)) } ?? "–"
            return model.details.cpuClock.map { usage + "  ·  " + Format.clockSpeed($0).text } ?? usage
        case .gpu: return ""
        case .memory: return sample.memory.map { "\(Format.memory($0.used)) of \(Format.wholeMemory($0.total))" } ?? "–"
        case .network: return sample.network?.connection.name ?? "–"
        case .storage: return sample.volumes.first.map { Format.space($0.free).text + " free" } ?? "–"
        case .battery: return sample.battery.map(Format.batteryState) ?? "–"
        case .sensors: return model.details.sensors?.macWatts.map { "Mac " + Format.watts($0) + " W" } ?? ""
        }
    }
}

private struct CPUSection: View {
    let model: DropdownModel
    @Environment(\.palette) private var palette

    var body: some View {
        let cpu = model.sample.cpu, scale = model.preferences.cpuScale
        LiveGraph(model: model, metric: .cpu).frame(height: 64)
        HStack(spacing: 14) {
            KeyRow(colour: palette.color(.cpu), name: "User", value: cpu.map { Format.percent(scale.shown(ofChip: $0.user)) } ?? "–")
            KeyRow(colour: palette.color(.cpu, .second), name: "System", value: cpu.map { Format.percent(scale.shown(ofChip: $0.system)) } ?? "–")
        }
        if let cpu { CoreRings(cpu: cpu, size: 17) }
    }
}

private struct GPUSection: View {
    let model: DropdownModel

    var body: some View {
        let details = model.details, usage = model.sample.gpu?.usage, unit = model.preferences.temperatureUnit
        HStack {
            gauge(usage, usage.map(Format.percent), "USE")
            if details.abilities.gpuSpeeds || !model.hasDetails {
                Spacer()
                gauge(details.gpuWatts.map { $0 / Self.fullWatts }, details.gpuWatts.map(Format.watts), "WATTS")
            }
            if details.abilities.gpuTemperature || !model.hasDetails {
                Spacer()
                gauge(details.gpuTemperature.map { ($0 - 20) / 80 }, details.gpuTemperature.map { Format.temperature($0, unit) }, "TEMP")
            }
            if details.abilities.gpuSpeeds || !model.hasDetails {
                Spacer()
                gauge(details.gpuClock.map { $0 / Self.fullClock }, details.gpuClock.map { String(format: "%.2f", $0) }, "GHZ")
            }
        }
    }

    /// What fills the rings. Larger chips can go past these, and the ring simply stays full.
    private static let fullWatts = 40.0
    private static let fullClock = 1.6

    private func gauge(_ share: Double?, _ value: String?, _ name: String) -> some View { Gauge(share: share, value: value, name: name, metric: .gpu) }
}

/// A small ring with a value and a name inside.
private struct Gauge: View {
    let share: Double?
    let value: String?
    let name: String
    let metric: Metric
    @Environment(\.palette) private var palette

    var body: some View {
        Ring(parts: share.map { [(min(1, max(0, $0)), palette.color(metric))] } ?? [], width: 5)
            .overlay {
                VStack(spacing: 0) {
                    Text(value ?? "–").font(.system(size: 12.5, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text(name).font(.system(size: 7.5, weight: .semibold)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 54, height: 54)
    }
}

/// Temperatures, fans and the Mac's power, as rings like the GPU's.
private struct SensorsSection: View {
    let model: DropdownModel

    var body: some View {
        let sensors = model.details.sensors, unit = model.preferences.temperatureUnit
        HStack {
            ForEach(Array(gauges(sensors, unit).enumerated()), id: \.offset) { index, gauge in
                if index > 0 { Spacer() }
                Gauge(share: gauge.share, value: gauge.value, name: gauge.name, metric: .sensors)
            }
        }
    }

    /// CPU and GPU temperature, each fan, then power, up to four. Dashes until the first reading.
    private func gauges(_ sensors: SensorReading?, _ unit: TemperatureUnit) -> [(share: Double?, value: String?, name: String)] {
        guard let sensors else { return [(nil, nil, "CPU"), (nil, nil, "GPU"), (nil, nil, "FAN"), (nil, nil, "WATTS")] }
        var gauges: [(share: Double?, value: String?, name: String)] = []
        for group in [SensorReading.Group.cpu, .gpu] where sensors.temperatures.contains(where: { $0.group == group }) || group == .cpu {
            let celsius = sensors.temperature(group)
            gauges.append((celsius.map { ($0 - 20) / 80 }, celsius.map { Format.temperature($0, unit) }, group.rawValue))
        }
        for (index, fan) in sensors.fans.enumerated() {
            let share = fan.maximum.map { fan.rpm / $0 }
            gauges.append((share, fan.rpm < 1 ? "Off" : String(format: "%.1fk", fan.rpm / 1000), sensors.fans.count > 1 ? "FAN \(index + 1)" : "FAN"))
        }
        if let watts = sensors.macWatts { gauges.append((watts / Self.fullWatts, Format.watts(watts), "WATTS")) }
        return Array(gauges.prefix(4))
    }

    /// What fills the power ring. Larger chips can go past it.
    private static let fullWatts = 60.0
}

private struct MemorySection: View {
    let model: DropdownModel
    @Environment(\.palette) private var palette

    var body: some View {
        let memory = model.sample.memory
        HStack(spacing: 14) {
            Ring(parts: memory.map { $0.shares(palette) } ?? [], width: 8)
                .overlay { BigNumber(quantity: memory.map { .init(value: Format.number($0.usedShare), unit: "%") } ?? .missing(), size: 19) }
                .frame(width: 78, height: 78)
            VStack(spacing: 5) { MemoryRows(memory: memory, unit: "") }
        }
    }
}

extension MemoryReading {
    func shares(_ palette: Palette) -> [(share: Double, colour: Color)] {
        [(app, Palette.Series.first), (wired, .second), (compressed, .third)].map { (Double($0) / Double(total), palette.color(.memory, $1)) }
    }
}

/// App, wired, compressed and available, which together make up all memory.
struct MemoryRows: View {
    let memory: MemoryReading?
    let unit: String
    @Environment(\.palette) private var palette

    var body: some View {
        row("App", palette.color(.memory), memory?.app)
        row("Wired", palette.color(.memory, .second), memory?.wired)
        row("Compressed", palette.color(.memory, .third), memory?.compressed)
        row("Available", palette.track, memory?.available)
    }

    private func row(_ name: String, _ colour: Color, _ bytes: UInt64?) -> some View {
        KeyRow(colour: colour, name: name, value: bytes.map { Format.memory($0) + unit } ?? "–")
    }
}

private struct NetworkSection: View {
    let model: DropdownModel

    var body: some View {
        let speed = model.sample.network?.speed
        SpeedPair(metric: .network, first: ("Download", speed?.down), second: ("Upload", speed?.up))
        LiveGraph(model: model, metric: .network).frame(height: 46)
    }
}

private struct StorageSection: View {
    let model: DropdownModel
    @Environment(\.palette) private var palette

    var body: some View {
        Meter(parts: model.sample.volumes.first.map { [($0.usedShare, palette.color(.storage))] } ?? [])
        SpeedPair(metric: .storage, first: ("Read", model.sample.storage?.read), second: ("Write", model.sample.storage?.write))
        LiveGraph(model: model, metric: .storage).frame(height: 46)
    }
}

private struct SpeedPair: View {
    let metric: Metric
    let first: (name: String, speed: Double?)
    let second: (name: String, speed: Double?)
    @Environment(\.palette) private var palette

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                BigNumber(quantity: first.speed.map(Format.speed) ?? .missing(), size: 20)
                KeyRow(colour: palette.color(metric), name: first.name)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                BigNumber(quantity: second.speed.map(Format.speed) ?? .missing(), size: 20)
                KeyRow(colour: palette.color(metric, .second), name: second.name)
            }
        }
    }
}

private struct BatterySection: View {
    let model: DropdownModel
    @Environment(\.palette) private var palette

    var body: some View {
        let battery = model.sample.battery
        HStack(spacing: 14) {
            Ring(parts: battery.map { [($0.charge, palette.color(.battery))] } ?? [], width: 6)
                .overlay { BigNumber(quantity: battery.map { .init(value: Format.number($0.charge), unit: $0.charge < 0.995 ? "%" : "") } ?? .missing(), size: 15) }
                .frame(width: 56, height: 56)
            ChargeGraph(model: model).frame(height: 46)
        }
    }
}

/// The battery's last 24 hours, in 30-minute bars.
private struct ChargeGraph: View {
    let model: DropdownModel
    @Environment(\.palette) private var palette

    var body: some View {
        let graph = HistoryGraph(model.history, metric: .battery, minutes: History.minutes, minutesPerBar: 30, now: model.historyMinute)
        BarGraph(bars: graph.bars, style: .single, first: palette.color(.battery), showsCharging: true)
    }
}

/// The last 44 updates, newest on the right. For display only: graphs in cards respond to the pointer, these don't.
private struct LiveGraph: View {
    let model: DropdownModel
    let metric: Metric
    @Environment(\.palette) private var palette

    var body: some View {
        let recent = model.recent[metric] ?? []
        BarGraph(
            bars: Array(repeating: nil, count: max(0, LiveReadings.count - recent.count)) + recent, style: metric.graphStyle,
            first: palette.color(metric), second: palette.color(metric, .second))
    }
}

extension Metric {
    var graphStyle: BarGraph.Style {
        switch self {
        case .cpu: .stacked
        case .network, .storage: .mirrored
        case .gpu, .memory, .battery, .sensors: .single
        }
    }
}

/// Opens the same menu as a right-click on the menu bar item.
private struct GearButton: NSViewRepresentable {
    let menu: AppMenu
    let hasUpdate: Bool

    func makeNSView(context: Context) -> NSButton {
        let image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Menu")!
        let button = NSButton(image: image, target: context.coordinator, action: #selector(Coordinator.open))
        button.isBordered = false
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        button.contentTintColor = hasUpdate ? .controlAccentColor : .secondaryLabelColor
        button.setAccessibilityLabel(hasUpdate ? "Update available. Settings, About and Quit" : "Settings, About and Quit")
    }
    func makeCoordinator() -> Coordinator { Coordinator(menu: menu) }

    @MainActor final class Coordinator: NSObject {
        let menu: AppMenu
        init(menu: AppMenu) { self.menu = menu }
        @objc func open(_ button: NSButton) { menu.popUp(below: button) }
    }
}
