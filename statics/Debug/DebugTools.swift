#if DEBUG
import AppKit
import ScreenCaptureKit
import SwiftUI

/// Debug builds only. `statics -check <folder>` opens and closes the dropdown in several ways, prints what
/// happened (real clicks can't be simulated: macOS handles them outside the app), saves pictures of the dropdown over a moving background, and quits. It only captures our own windows.
@MainActor
enum DebugTools {
    static func run(with app: AppDelegate) {
        guard let folder = UserDefaults.standard.string(forKey: "check") else { return }
        Task {
            await check(app, folder: URL(filePath: folder))
            NSApp.terminate(nil)
        }
    }

    private static func check(_ app: AppDelegate, folder: URL) async {
        await wait(1)
        let presenter = app.presenter!, item = app.menuBarItem.statusItem
        func report(_ what: String, open expected: Bool) {
            var session = "no session"
            if #available(macOS 27, *), item.expandedInterfaceSession != nil { session = "session" }
            print(presenter.isOpen == expected ? "PASS" : "FAIL", what, "(\(presenter.isOpen ? "open" : "closed"), \(session))")
        }
        print("item frame", item.button?.window?.frame ?? .zero, "visible", item.isVisible)

        presenter.open(); await wait(0.5); report("opens without a click", open: true)
        let panel = NSApp.windows.first { $0 is DropdownPanel }!
        print(panel.isKeyWindow ? "PASS" : "FAIL", "dropdown has the keyboard; statics is active:", NSApp.isActive)
        panel.sendEvent(key(53, "\u{1b}", in: panel)); await wait(0.3); report("Escape closes", open: false)

        presenter.open(); await wait(0.5)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        await wait(0.3); report("display change closes", open: false)

        let backdrop = movingBackdrop(); backdrop.orderFront(nil)
        presenter.open(); await wait(0.6)
        for (name, look) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            NSApp.appearance = NSAppearance(named: look); await wait(0.5)
            place(backdrop, under: panel, step: 0); await wait(0.3)
            await capture(panel, backdrop, to: folder.appending(path: "\(name)-1.png"))
            place(backdrop, under: panel, step: 1); await wait(0.3)
            await capture(panel, backdrop, to: folder.appending(path: "\(name)-2.png"))
        }
        print("glass frame", panel.frame.insetBy(dx: Layout.shadowMargin, dy: Layout.shadowMargin), "screen", panel.screen?.visibleFrame ?? .zero)
    }

    private static func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private static func key(_ code: UInt16, _ characters: String, in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                         windowNumber: window.windowNumber, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    private static func movingBackdrop() -> NSWindow {
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let colours: [Color] = [.red, .yellow, .green, .cyan, .blue, .purple, .white]
        window.contentView = NSHostingView(rootView: HStack(spacing: 0) { ForEach(0..<14) { colours[$0 % 7] } })
        window.level = .floating
        window.isReleasedWhenClosed = false
        return window
    }

    private static func place(_ backdrop: NSWindow, under panel: NSWindow, step: CGFloat) {
        backdrop.setFrame(panel.frame.insetBy(dx: -60, dy: 0).offsetBy(dx: step * 50, dy: 0), display: true)
    }

    private static func capture(_ panel: NSWindow, _ backdrop: NSWindow, to url: URL) async {
        do {
            let content = try await SCShareableContent.currentProcess
            let windows = content.windows.filter { [panel.windowNumber, backdrop.windowNumber].contains(Int($0.windowID)) }
            guard let window = windows.first(where: { Int($0.windowID) == panel.windowNumber }),
                  let display = content.displays.first(where: { $0.frame.intersects(window.frame) }) else { return print("FAIL nothing to capture") }
            let configuration = SCStreamConfiguration()
            configuration.sourceRect = window.frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
            configuration.width = Int(window.frame.width * 2)
            configuration.height = Int(window.frame.height * 2)
            configuration.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(display: display, including: windows), configuration: configuration)
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
            print("saved", url.lastPathComponent)
        } catch { print("FAIL capture", error) }
    }
}
#endif
