import SwiftUI

@MainActor @Observable
final class DropdownState {
    var isOpen = false
}

/// The column of six metrics on one sheet of glass, with the gear below them.
struct DropdownView: View {
    let menu: AppMenu
    let live: LiveReadings
    let state: DropdownState

    var body: some View {
        VStack(spacing: Layout.gap) {
            ViewThatFits(in: .vertical) {
                sections
                ScrollView(showsIndicators: false) { sections }
                    .clipShape(RoundedRectangle(cornerRadius: Layout.sectionRadius, style: .continuous))
            }
            HStack {
                Spacer()
                GearButton(menu: menu).frame(width: 24, height: 20)
            }
        }
        .frame(width: Layout.columnWidth)
        .glassPanel()
    }

    private var sections: some View {
        VStack(spacing: Layout.gap) {
            ForEach(Metric.allCases.filter { $0 != .battery || live.battery != nil }) { MetricSection(metric: $0, live: live, state: state) }
        }
    }
}

/// One metric. GPU and storage show a dash until step 3 of the build order.
private struct MetricSection: View {
    let metric: Metric
    let live: LiveReadings
    let state: DropdownState

    var body: some View {
        // Reads nothing while closed, so new readings don't cost any drawing.
        let value = state.isOpen ? value : nil
        HStack(spacing: 5) {
            Image(systemName: metric.symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 14, height: 14)
            Text(metric.name).font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 4)
            Text(value ?? "–").font(.system(size: 11, weight: .medium)).monospacedDigit()
        }
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(Layout.sectionPadding)
        .sectionFill()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(metric.name), \(value ?? "no reading")")
    }

    private var value: String? {
        switch metric {
        case .cpu: live.cpu.map { Format.percent($0.total) }
        case .memory: live.memory.map { "\(Format.memory($0.used)) of \(Format.wholeMemory($0.total))" }
        case .network: live.network.map { network in
            network.speed.map { "↓ \(Format.speed($0.down))   ↑ \(Format.speed($0.up))" } ?? network.connection.name
        }
        case .battery: live.battery.map(Format.battery)
        case .gpu, .storage: nil
        }
    }
}

/// Opens the same menu as a right-click on the menu bar item.
private struct GearButton: NSViewRepresentable {
    let menu: AppMenu

    func makeNSView(context: Context) -> NSButton {
        let image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Menu")!
        let button = NSButton(image: image, target: context.coordinator, action: #selector(Coordinator.open))
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.setAccessibilityLabel("Settings, About and Quit")
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(menu: menu) }

    @MainActor final class Coordinator: NSObject {
        let menu: AppMenu
        init(menu: AppMenu) { self.menu = menu }
        @objc func open(_ button: NSButton) { menu.popUp(below: button) }
    }
}
