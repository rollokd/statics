import SwiftUI

/// The column of six metrics on one sheet of glass, with the gear below them.
struct DropdownView: View {
    let menu: AppMenu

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
            ForEach(Metric.allCases) { MetricSection(metric: $0) }
        }
    }
}

/// Shows a dash until readings arrive in step 2 of the build order. Never shows made-up numbers.
private struct MetricSection: View {
    let metric: Metric

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: metric.symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 14, height: 14)
            Text(metric.name).font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 4)
            Text("–").font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(.secondary)
        .padding(Layout.sectionPadding)
        .sectionFill()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(metric.name), no reading")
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
