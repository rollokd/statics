import ServiceManagement
import SwiftUI

/// Shown at the top of the column until it is dismissed, the first time statics runs.
struct WelcomeSection: View {
    let preferences: Preferences
    let updater: Updater
    @State private var opensAtLogin = LoginItem.isOn
    @State private var checksForUpdates = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Welcome to statics").font(.system(size: 13, weight: .semibold))
            Text("Point at a section for its details. Your readings never leave this Mac.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if Updater.isAvailable {
                Toggle("Check for updates automatically", isOn: $checksForUpdates).toggleStyle(.checkbox).font(.system(size: 12))
            }
            HStack {
                Toggle("Open at login", isOn: $opensAtLogin).toggleStyle(.checkbox).font(.system(size: 12))
                    .onChange(of: opensAtLogin) { _, wanted in if !LoginItem.set(wanted) { opensAtLogin = LoginItem.isOn } }
                Spacer()
                Button("Done") {
                    updater.choose(automatic: checksForUpdates)
                    preferences.hasSeenWelcome = true
                }.controlSize(.small)
            }
        }
        .padding(Layout.sectionPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sectionFill()
    }
}

/// Whether statics opens when the user logs in. macOS keeps this setting, and people can also change it in System Settings.
@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns false if macOS refused.
    static func set(_ on: Bool) -> Bool {
        guard on != isOn else { return true }
        do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch { return false }
        return true
    }
}
