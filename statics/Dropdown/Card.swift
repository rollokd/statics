import SwiftUI

/// The large card beside the column, with one metric's history and details.
struct Card: View {
    let model: DropdownModel
    let metric: Metric

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Headline(model: model, metric: metric)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Spoken.summary(metric, model))
                    .accessibilityAddTraits(.isStaticText)
                Spacer()
                Text(metric.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            }
            if metric.hasHistory {
                CardGraph(model: model, metric: metric)
                Divider().opacity(0.5)
                HStack(alignment: .top, spacing: 20) {
                    VStack(spacing: 7) { CardDetails(model: model, metric: metric) }.frame(maxWidth: .infinity)
                    AppRows(model: model, metric: metric).frame(maxWidth: .infinity)
                }
                if metric == .battery, model.powerModeSource != nil {
                    Divider().opacity(0.5)
                    PowerModeRow(model: model)
                }
            } else {
                Divider().opacity(0.5)
                SensorRows(sensors: model.details.sensors, unit: model.preferences.temperatureUnit)
            }
        }
        .padding(Layout.cardPadding)
        .frame(width: Layout.cardWidth)
        .fixedSize(horizontal: false, vertical: true)
        .sectionFill()
        .glassPanel()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { model.cardSize = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(metric.name) details")
    }
}

private struct Headline: View {
    let model: DropdownModel
    let metric: Metric

    var body: some View {
        let sample = model.sample, details = model.details
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            switch metric {
            case .cpu:
                BigNumber(quantity: .init(value: sample.cpu.map { Format.number(model.preferences.cpuScale.shown(ofChip: $0.total)) } ?? "–", unit: "%"), size: 44)
                if details.abilities.cpuClock { BigNumber(quantity: details.cpuClock.map(Format.clockSpeed) ?? .missing("GHz"), size: 26) }
            case .gpu:
                BigNumber(quantity: .init(value: sample.gpu.map { Format.number($0.usage) } ?? "–", unit: "%"), size: 44)
                if details.abilities.gpuSpeeds { BigNumber(quantity: .init(value: details.gpuWatts.map(Format.watts) ?? "–", unit: "W"), size: 26) }
            case .memory:
                BigNumber(quantity: .init(value: sample.memory.map { Format.memory($0.used) } ?? "–", unit: "GB"), size: 44)
                if let pressure = sample.memory?.pressure { BigNumber(quantity: .init(value: Format.number(pressure), unit: "% pressure"), size: 26) }
            case .network:
                speed(sample.network?.speed?.down, "↓", 34)
                speed(sample.network?.speed?.up, "↑", 24)
            case .storage:
                let free = sample.volumes.first.map { Format.space($0.free) } ?? .missing()
                BigNumber(quantity: .init(value: free.value, unit: free.unit + " free"), size: 44)
            case .battery:
                BigNumber(quantity: .init(value: sample.battery.map { Format.number($0.charge) } ?? "–", unit: "%"), size: 44)
                if let battery = sample.battery { batteryState(battery) }
            case .sensors:
                let sensors = details.sensors
                BigNumber(quantity: .init(value: sensors?.temperature(.cpu).map { Format.temperature($0, model.preferences.temperatureUnit) } ?? "–", unit: "CPU"), size: 44)
                if let sensors, let fan = sensors.fastestFan {
                    BigNumber(quantity: fan < 1 ? .init(value: "Off", unit: sensors.fans.count > 1 ? "fans" : "fan") : .init(value: Format.fan(fan).replacingOccurrences(of: " rpm", with: ""), unit: "rpm"), size: 26)
                } else if let watts = sensors?.macWatts {
                    BigNumber(quantity: .init(value: Format.watts(watts), unit: "W"), size: 26)
                }
            }
        }
        // All cards have the same first line height, so switching between them doesn't make the graph jump.
        .frame(height: 53)
    }

    private func speed(_ bytes: Double?, _ arrow: String, _ size: CGFloat) -> some View {
        let speed = bytes.map(Format.speed) ?? .missing()
        return BigNumber(quantity: .init(value: speed.value, unit: speed.unit + " " + arrow), size: size)
    }

    @ViewBuilder private func batteryState(_ battery: BatteryReading) -> some View {
        if let minutes = battery.minutesLeft {
            BigNumber(quantity: .init(value: Format.time(minutes: minutes), unit: battery.state == .charging ? "until full" : "left"), size: 26)
        } else {
            BigNumber(quantity: .init(value: "", unit: Format.batteryState(battery)), size: 26)
        }
    }
}

/// The details on the left of the card. A reading this Mac can't provide is left out, and a gap shows a dash.
private struct CardDetails: View {
    let model: DropdownModel
    let metric: Metric
    @Environment(\.palette) private var palette

    var body: some View {
        let sample = model.sample, details = model.details, unit = model.preferences.temperatureUnit
        switch metric {
        case .cpu:
            if let cpu = sample.cpu {
                CoreRings(cpu: cpu, size: 13)
                ForEach(cpu.tiers.indices, id: \.self) { tier in
                    KeyRow(colour: palette.color(cpu.tiers[tier].role), name: cpu.tiers[tier].name + (cpu.tiers.count > 1 ? " cores" : ""), value: Format.percent(tierUse(cpu, tier)))
                }
            }
            if details.abilities.cpuTemperature { FactRow(name: "Temperature", value: details.cpuTemperature.map { Format.temperature($0, unit) }) }
            if sample.battery == nil { uptime }
        case .gpu:
            if details.abilities.gpuTemperature {
                FactRow(name: "Temperature", value: details.gpuTemperature.map { Format.temperature($0, unit) }, help: "The GPU stops reporting its temperature while it is idle.")
            }
            if details.abilities.gpuSpeeds { FactRow(name: "Clock", value: details.gpuClock.map { String(format: "%.2f GHz", $0) }) }
            if let memory = sample.gpu?.memory { FactRow(name: "Memory", value: Format.appMemory(Double(memory))) }
        case .memory:
            Meter(parts: sample.memory.map { $0.shares(palette) } ?? [], height: 10)
            MemoryRows(memory: sample.memory, unit: " GB")
            FactRow(name: "Cached files", value: sample.memory.map { Format.memory($0.cached) + " GB" })
            if let swap = sample.memory?.swap { FactRow(name: "Swap used", value: swap == 0 ? "0 GB" : Format.appMemory(Double(swap))) }
        case .network:
            if let signal = details.link?.signal { FactRow(name: "Wi-Fi signal", value: signal.rawValue) }
            FactRow(name: "Link speed", value: details.link?.speed.map(Format.linkSpeed))
            FactRow(name: "Local IP", value: details.link?.address)
            let today = model.totals.flatMap { Calendar.current.isDateInToday($0.day) ? $0 : nil }
            FactRow(name: "Received today", value: today.map { Format.space(Int64($0.received)).text }, help: "Counted while Statics is running.")
            FactRow(name: "Sent today", value: today.map { Format.space(Int64($0.sent)).text }, help: "Counted while Statics is running.")
        case .storage:
            if let drive = sample.volumes.first {
                Meter(parts: [(drive.usedShare, palette.color(.storage))], height: 10)
                FactRow(name: "Used", value: "\(Format.space(drive.used).value) of \(Format.space(drive.total).text)")
                FactRow(name: "Purgeable", value: Format.space(drive.purgeable).text, help: "Space that macOS clears when it is needed. It counts as free.")
            }
            FactRow(name: "Drive health", value: model.facts.driveHealth.map(Format.percent) ?? "Not available", help: "The drive's own estimate of how much of its rated life is left.")
            ForEach(sample.volumes.dropFirst().prefix(3), id: \.name) { drive in
                Divider().opacity(0.5)
                FactRow(name: drive.name, value: Format.space(drive.free).text + " free")
                Meter(parts: [(drive.usedShare, palette.color(.storage))], height: 6)
            }
        case .battery:
            let onBattery = sample.battery?.state == .onBattery
            FactRow(name: onBattery ? "Off charger for" : "Plugged in for", value: model.powerChange.flatMap { $0.onBattery == onBattery ? Format.duration(Date.now.timeIntervalSince($0.date)) : nil })
            uptime
            FactRow(name: "Health", value: model.facts.batteryHealth.map(Format.percent))
            FactRow(name: "Cycles", value: model.facts.batteryCycles.map(String.init))
            FactRow(name: "Temperature", value: details.batteryTemperature.map { Format.temperature($0, unit) })
        case .sensors: EmptyView()
        }
    }

    /// A tier's average, or its cores added up for 100% per core.
    private func tierUse(_ cpu: CPUReading, _ tier: Int) -> Double {
        let average = cpu.average(tier: tier)
        return model.preferences.cpuScale == .perCore ? average * Double(cpu.cores.filter { $0.tier == tier }.count) : average
    }

    private var uptime: some View {
        FactRow(name: "Mac uptime", value: model.bootDate.map { Format.duration(Date.now.timeIntervalSince($0)) }, help: "Time since the last restart.")
    }
}

extension CPUReading {
    /// The average of all cores of one kind.
    func average(tier: Int) -> Double {
        let usage = cores.filter { $0.tier == tier }.map(\.usage)
        return usage.isEmpty ? 0 : usage.reduce(0, +) / Double(usage.count)
    }
}

/// Temperatures on the left, fans and power on the right.
private struct SensorRows: View {
    let sensors: SensorReading?
    let unit: TemperatureUnit

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 7) {
                heading("Temperatures")
                ForEach(sensors?.temperatures ?? [], id: \.group) { reading in
                    FactRow(name: reading.group.rawValue, value: Format.temperature(reading.celsius, unit), help: reading.group.help)
                }
                if sensors?.temperatures.isEmpty ?? true { FactRow(name: "CPU", value: nil) }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 7) {
                if let fans = sensors?.fans, !fans.isEmpty {
                    heading(fans.count > 1 ? "Fans" : "Fan")
                    ForEach(fans.indices, id: \.self) { index in
                        let fan = fans[index]
                        FactRow(name: fans.count > 1 ? "Fan \(index + 1)" : "Speed", value: Format.fan(fan.rpm), help: range(fan))
                    }
                }
                heading("Power")
                FactRow(name: "Mac", value: sensors?.macWatts.map { Format.watts($0) + " W" }, help: "What the whole Mac is drawing.")
                if let charger = sensors?.chargerWatts, charger >= 0.5 { FactRow(name: "Charger", value: Format.watts(charger) + " W", help: "What the charger is supplying.") }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        // Keeps the card from shrinking while the first reading arrives.
        .frame(minHeight: 140, alignment: .top)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).frame(height: 14).accessibilityAddTraits(.isHeader)
    }

    private func range(_ fan: SensorReading.Fan) -> String {
        guard let low = fan.minimum, let high = fan.maximum else { return "" }
        return "Runs from \(Format.fan(low)) to \(Format.fan(high)) when on. It switches off when the Mac is cool."
    }
}

extension SensorReading.Group {
    var help: String {
        switch self {
        case .cpu: "The average of the CPU's sensors."
        case .gpu: "The average of the GPU's sensors. They stop reporting while it is idle."
        case .ssd: "The built-in drive."
        case .battery: "The average of the battery's sensors."
        case .wifi: "The Wi-Fi chip."
        }
    }
}

/// The five busiest apps, updated only while this card is open.
private struct AppRows: View {
    let model: DropdownModel
    let metric: Metric

    var body: some View {
        // macOS only lets Statics see the user's own apps for these two.
        let title = metric == .storage || metric == .battery ? "Your apps" : "Top apps"
        let apps = model.apps(for: metric)
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).frame(height: 14).accessibilityAddTraits(.isHeader)
            ForEach(apps ?? []) { app in
                let label = AppLabels.label(for: app)
                HStack(spacing: 7) {
                    Image(nsImage: label.icon).resizable().frame(width: 16, height: 16)
                    Text(label.name)
                    Spacer(minLength: 4)
                    Text(Format.appUse(app.value, metric, cpuScale: model.preferences.cpuScale)).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                }
                .font(.system(size: 12))
                .lineLimit(1)
                .frame(height: 16)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(label.name), \(Format.appUse(app.value, metric, cpuScale: model.preferences.cpuScale))")
                .accessibilityAddTraits(.isStaticText)
            }
            if apps?.isEmpty == true { Text("Nothing right now").font(.system(size: 12)).foregroundStyle(.secondary) }
        }
        // Room for five, so the card keeps its size while the list fills in.
        .frame(maxWidth: .infinity, minHeight: 14 + 5 * 21, alignment: .topLeading)
    }
}

/// Names and icons for app lists, looked up once for each app.
@MainActor
private enum AppLabels {
    private static var known: [String: (name: String, icon: NSImage)] = [:]
    private static let plain = NSWorkspace.shared.icon(for: .unixExecutable)

    static func label(for app: AppUse) -> (name: String, icon: NSImage) {
        if let label = known[app.id] { return label }
        var label = (name: app.name, icon: plain)
        if let path = app.path {
            let name = FileManager.default.displayName(atPath: path)
            label = (name.hasSuffix(".app") ? String(name.dropLast(4)) : name, NSWorkspace.shared.icon(forFile: path))
        }
        known[app.id] = label
        return label
    }
}

/// Switches the power mode for whatever the Mac is running on now.
private struct PowerModeRow: View {
    let model: DropdownModel

    var body: some View {
        if let source = model.powerModeSource {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Power mode").font(.system(size: 11)).foregroundStyle(.secondary)
                    Text(status).font(.system(size: 10)).foregroundStyle(.tertiary)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Segments(values: source.choices, chosen: model.powerModeSwitching ?? source.mode, name: \.name, spokenName: \.spokenName) { model.setPowerMode($0) }
                    .frame(width: 190)
                    .opacity(model.powerModeSwitching == nil ? 1 : 0.6)
                    .overlay(FocusOutline(isShown: model.focus.zone == .powerModes, radius: 13).padding(-2))
                    .help("macOS keeps one power mode for battery and one for the charger. This changes the one in use.")
            }
        }
    }

    private var status: String {
        switch model.powerModeProblem {
        case .cancelled: "Not changed"
        case .failed: "Couldn't change it"
        case nil: model.powerModeSwitching != nil ? "Changing…" : model.isOnBattery ? "On battery" : "On charger"
        }
    }
}
