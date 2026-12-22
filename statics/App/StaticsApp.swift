import AppKit
import SwiftUI

@main
enum StaticsApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var menuBarItem: MenuBarItem!
    private(set) var presenter: PanelPresenter!
    private(set) var sampling: SamplingController!
    private(set) var dropdown: DropdownModel!
    private(set) var settings: SettingsWindow!
    let updater = Updater()
    let preferences = Preferences(store: AppDelegate.store)

    /// Debug runs with `-data <folder>` mustn't change the real settings. Choices given as arguments still apply.
    private static var store: UserDefaults {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "data") != nil {
            let name = "com.rollokd.statics.debug"
            UserDefaults.standard.removePersistentDomain(forName: name)
            return UserDefaults(suiteName: name)!
        }
        #endif
        return .standard
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !isRunningTests else { return }
        let menu = AppMenu(updater: updater)
        dropdown = DropdownModel(preferences: preferences)
        sampling = SamplingController(file: historyFile, dropdown: dropdown)
        menuBarItem = MenuBarItem(menu: menu, live: sampling.live, preferences: preferences)
        settings = SettingsWindow(preferences: preferences, item: menuBarItem, updater: updater)

        let content = NSHostingController(rootView: DropdownView(model: dropdown, menu: menu))
        content.sizingOptions = []
        content.safeAreaRegions = []
        let panel = DropdownPanel(model: dropdown, content: content)
        presenter = PanelPresenter(item: menuBarItem.statusItem, panel: panel)
        presenter.willOpen = { [dropdown, sampling] placement in
            dropdown!.open(cardIsOnLeft: placement.cardIsOnLeft)
            sampling!.setOpen(true)
        }
        presenter.didClose = { [dropdown, sampling] in
            dropdown!.close()
            sampling!.setOpen(false)
        }
        dropdown.onCardChange = { [sampling] in sampling!.watchApps($0) }
        dropdown.onClose = { [weak self] in self?.presenter.close() }
        menuBarItem.onClick = { [weak self] in self?.presenter.toggle() }
        menuBarItem.willOpenMenu = { [weak self] in self?.presenter.close() }
        menu.willOpenWindow = { [weak self] in self?.presenter.close() }
        menu.onSettings = { [weak self] in self?.showSettings() }
        panel.onSettings = { [weak self] in self?.showSettings() }

        sampling.start(every: preferences.interval)
        followPreferences()
        #if DEBUG
        if DebugTools.run(with: self) { return }
        #endif
        // While the welcome card is asking about updates, Sparkle mustn't ask too.
        updater.start()
        if !preferences.hasSeenWelcome { openOnFirstLaunch() }
    }

    private func showSettings() {
        presenter.close()
        settings.show()
    }

    /// The menu bar item needs a moment to reach its place.
    private func openOnFirstLaunch() {
        Task {
            try? await Task.sleep(for: .seconds(1))
            presenter.open()
        }
    }

    /// Passes on the settings that change what is read.
    private func followPreferences() {
        withObservationTracking {
            sampling.setInterval(preferences.interval)
            sampling.setNeedsWatts(preferences.menuBar.contains { $0.isOn && $0.style == .watts })
            sampling.setNeedsSensors(preferences.menuBar.contains { $0.isOn && $0.metric == .sensors })
        } onChange: { [weak self] in
            DispatchQueue.main.async { self?.followPreferences() }
        }
    }

    /// Debug runs can keep their history elsewhere with `-data <folder>`.
    private var historyFile: HistoryFile {
        #if DEBUG
        if let folder = UserDefaults.standard.string(forKey: "data") { return HistoryFile(folder: URL(filePath: folder)) }
        #endif
        return .standard
    }

    /// The tests load into the app, and mustn't open windows or record anything.
    private var isRunningTests: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    /// Opening Statics again from Finder or Spotlight, in case macOS has hidden the menu bar item.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        presenter.open()
        return false
    }

    /// Saves history before quitting.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let save = sampling?.save else { return .terminateNow }
        // The main queue may be blocked while AppKit waits for the reply, so nothing here can depend on it.
        Task.detached {
            await save()
            RunLoop.main.perform(inModes: [.common, .modalPanel]) {
                MainActor.assumeIsolated { NSApp.reply(toApplicationShouldTerminate: true) }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        return .terminateLater
    }
}
