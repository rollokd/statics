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
    let sampling = SamplingController()
    private let dropdown = DropdownState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = AppMenu()
        menuBarItem = MenuBarItem(menu: menu, live: sampling.live)

        let content = NSHostingController(rootView: DropdownView(menu: menu, live: sampling.live, state: dropdown).padding(Layout.shadowMargin))
        content.sizingOptions = []
        content.safeAreaRegions = []
        let margin = Layout.shadowMargin * 2
        presenter = PanelPresenter(item: menuBarItem.statusItem, panel: DropdownPanel(content: content)) { space in
            let size = content.sizeThatFits(in: CGSize(width: space.width + margin, height: space.height + margin))
            return CGSize(width: size.width - margin, height: size.height - margin)
        }
        presenter.onVisibilityChange = { [dropdown] in dropdown.isOpen = $0 }
        menuBarItem.onClick = { [weak self] in self?.presenter.toggle() }
        menuBarItem.willOpenMenu = { [weak self] in self?.presenter.close() }
        menu.willOpenWindow = { [weak self] in self?.presenter.close() }
        if !isRunningTests { sampling.start() }
        #if DEBUG
        DebugTools.run(with: self)
        #endif
    }

    private var isRunningTests: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    /// Opening statics again from Finder or Spotlight, in case macOS has hidden the menu bar item.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        presenter.open()
        return false
    }
}
