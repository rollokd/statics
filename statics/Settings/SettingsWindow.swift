import AppKit
import SwiftUI

/// One window with three tabs. Changes apply straight away.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let preferences: Preferences
    private let item: MenuBarItem
    private let updater: Updater
    private(set) var window: NSWindow?

    init(preferences: Preferences, item: MenuBarItem, updater: Updater) {
        self.preferences = preferences
        self.item = item
        self.updater = updater
    }

    func show() {
        if window == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            tabs.addTabViewItem(tab("General", "gearshape", GeneralSettings(preferences: preferences, updater: updater)))
            tabs.addTabViewItem(tab("Menu Bar", "menubar.rectangle", MenuBarSettings(preferences: preferences, item: item)))
            tabs.addTabViewItem(tab("Dropdown", "rectangle.grid.1x2", DropdownSettings(preferences: preferences)))
            let window = NSWindow(contentViewController: tabs)
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.toolbarStyle = .preference
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        window?.bringToFront()
    }

    /// Shows one tab, for checks.
    func select(_ index: Int) { (window?.contentViewController as? NSTabViewController)?.selectedTabViewItemIndex = index }

    /// Lets go of the window, so its live preview stops drawing.
    func windowWillClose(_ notification: Notification) { window = nil }

    private func tab(_ name: String, _ symbol: String, _ view: some View) -> NSTabViewItem {
        let content = NSHostingController(rootView: view.frame(width: 520))
        content.sizingOptions = .preferredContentSize
        content.title = name
        let item = NSTabViewItem(viewController: content)
        item.label = name
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }
}

extension NSWindow {
    /// macOS may refuse to make a menu bar app the active one. Then an ordinary window would open behind the app in use.
    func bringToFront() {
        collectionBehavior.insert(.moveToActiveSpace)
        NSApp.activate()
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}

private struct GeneralSettings: View {
    @Bindable var preferences: Preferences
    @Bindable var updater: Updater
    @State private var opensAtLogin = LoginItem.isOn
    @State private var loginFailed = false
    @State private var hasPowerModeRule = PowerModeSwitch.hasRule

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, wanted in
                        loginFailed = !LoginItem.set(wanted)
                        if loginFailed { opensAtLogin = LoginItem.isOn }
                    }
                if loginFailed { Text("macOS didn't allow this. Try System Settings, General, Login Items.").font(.callout).foregroundStyle(.secondary) }
            }
            Section {
                Picker("Update every", selection: $preferences.interval) {
                    ForEach(Preferences.intervals, id: \.self) { Text($0 == 1 ? "1 second" : "\($0) seconds").tag($0) }
                }
            } footer: {
                Text("Faster updates use more power. In Low Power Mode, Statics updates every 5 seconds or slower.").foregroundStyle(.secondary)
            }
            Section {
                Picker("Colours", selection: $preferences.colours) { ForEach(ColourSet.allCases, id: \.self) { Text($0.name).tag($0) } }
                    .pickerStyle(.segmented)
                Picker("Temperature", selection: $preferences.temperatureUnit) { ForEach(TemperatureUnit.allCases, id: \.self) { Text($0.name).tag($0) } }
            }
            Section {
                Picker("CPU use", selection: $preferences.cpuScale) { ForEach(CPUScale.allCases, id: \.self) { Text($0.name).tag($0) } }
                    .pickerStyle(.segmented)
            } footer: {
                Text(preferences.cpuScale == .wholeChip
                     ? "All \(CPUScale.cores) cores busy shows as 100%."
                     : "Each busy core adds 100%, so all \(CPUScale.cores) cores busy shows as \(CPUScale.cores * 100)%, as in Activity Monitor.")
                    .foregroundStyle(.secondary)
            }
            if hasPowerModeRule {
                Section {
                    LabeledContent("Power mode switching") {
                        Button("Remove") {
                            Task {
                                try? await PowerModeSwitch.removeRule()
                                hasPowerModeRule = PowerModeSwitch.hasRule
                            }
                        }
                    }
                } footer: {
                    Text("Statics can switch Low Power and High Power without asking for your password. Remove this to be asked again.").foregroundStyle(.secondary)
                }
            }
            if Updater.isAvailable {
                Section {
                    Toggle("Check for updates automatically", isOn: $updater.checksAutomatically)
                    LabeledContent("Version \(Updater.version)") { Button("Check Now") { updater.check() } }
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            opensAtLogin = LoginItem.isOn
            hasPowerModeRule = PowerModeSwitch.hasRule
        }
    }
}

private struct MenuBarSettings: View {
    @Bindable var preferences: Preferences
    let item: MenuBarItem

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 0) {
                preview(dark: true, [.indigo, .purple])
                preview(dark: false, [.mint.opacity(0.6), .yellow.opacity(0.5)])
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Preview of the menu bar item")
            Text("Drag to reorder. Currently \(Int(item.width)) points wide.").font(.callout).foregroundStyle(.secondary)
            List {
                ForEach($preferences.menuBar) { $choice in
                    HStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).accessibilityHidden(true)
                        Toggle(isOn: $choice.isOn) { Label(choice.metric.name, systemImage: choice.metric.symbol) }.toggleStyle(.checkbox)
                        Spacer()
                        Picker("\(choice.metric.name) style", selection: $choice.style) {
                            ForEach(choice.metric.menuBarStyles, id: \.self) { Text($0.name) }
                        }
                        .labelsHidden()
                        .frame(width: 170, alignment: .trailing)
                        .disabled(!choice.isOn)
                        Group {
                            if choice.hasLabel {
                                Picker("\(choice.metric.name) label", selection: $choice.labels) {
                                    ForEach(MenuBarLabels.allCases, id: \.self) { Text($0.name).tag($0) }
                                }
                                .labelsHidden()
                            } else {
                                Toggle("Time", isOn: $choice.showsTime)
                                    .toggleStyle(.checkbox)
                                    .help("The time until full while charging, or until empty on battery.")
                            }
                        }
                        .frame(width: 80, alignment: .leading)
                        .disabled(!choice.isOn)
                    }
                    .padding(.vertical, 3)
                }
                .onMove { preferences.menuBar.move(fromOffsets: $0, toOffset: $1) }
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            Grid(alignment: .leading, verticalSpacing: 9) {
                GridRow {
                    Text("Colour")
                    Picker("Colour", selection: $preferences.menuBarOneColour) {
                        Text("One colour").tag(true)
                        Text("Colour").tag(false)
                    }
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .padding(20)
    }

    private func preview(dark: Bool, _ background: [Color]) -> some View {
        Image(nsImage: MenuBarImage(item.content, dark: dark).image())
            .renderingMode(.original)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(LinearGradient(colors: background, startPoint: .leading, endPoint: .trailing))
            .clipped()
    }
}

private struct DropdownSettings: View {
    @Bindable var preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose what the dropdown shows. Drag to reorder.").font(.callout).foregroundStyle(.secondary)
            List {
                ForEach($preferences.dropdown) { $choice in
                    HStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).accessibilityHidden(true)
                        Toggle(isOn: $choice.isOn) { Label(choice.metric.name, systemImage: choice.metric.symbol) }.toggleStyle(.checkbox)
                        Spacer()
                    }
                    .padding(.vertical, 3)
                }
                .onMove { preferences.dropdown.move(fromOffsets: $0, toOffset: $1) }
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding(20)
    }
}
