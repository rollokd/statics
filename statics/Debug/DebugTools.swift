#if DEBUG
import AppKit
import ScreenCaptureKit
import SwiftUI

/// Debug builds only. `statics -check <folder>` opens and closes the dropdown in several ways, prints what
/// happened (real clicks can't be simulated: macOS handles them outside the app), saves pictures of the dropdown over a moving background, and quits. It only captures our own windows.
@MainActor
enum DebugTools {
    static func run(with app: AppDelegate) -> Bool {
        // `-hold column`, or a metric's name, opens the dropdown and leaves it open, to measure what it costs.
        if let hold = UserDefaults.standard.string(forKey: "hold") {
            Task {
                await wait(1)
                app.presenter.open()
                if let metric = Metric(rawValue: hold) { app.dropdown.clicked(metric) }
            }
            return true
        }
        if let folder = UserDefaults.standard.string(forKey: "cards") {
            Task {
                await cards(app, folder: URL(filePath: folder))
                NSApp.terminate(nil)
            }
            return true
        }
        if let seconds = UserDefaults.standard.string(forKey: "dump").flatMap(Double.init) {
            Task {
                await dump(app, for: seconds)
                NSApp.terminate(nil)
            }
            return true
        }
        guard let folder = UserDefaults.standard.string(forKey: "check") else { return false }
        Task {
            await check(app, folder: URL(filePath: folder))
            NSApp.terminate(nil)
        }
        return true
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
        print("column", app.dropdown.columnFrame, "window", panel.frame, "screen", panel.screen?.visibleFrame ?? .zero)
    }

    /// `statics -cards <folder>` opens each card with real readings and saves a picture. `-light YES` uses light mode.
    private static func cards(_ app: AppDelegate, folder: URL) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        await wait(UserDefaults.standard.double(forKey: "warmup") + 1)
        NSApp.appearance = NSAppearance(named: UserDefaults.standard.bool(forKey: "light") ? .aqua : .darkAqua)
        app.presenter.open()
        let panel = NSApp.windows.first { $0 is DropdownPanel }!
        let backdrop = NSPanel(contentRect: panel.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        backdrop.contentView = NSHostingView(rootView: LinearGradient(colors: [.indigo, .purple, .orange], startPoint: .top, endPoint: .bottom))
        backdrop.level = .floating
        backdrop.isReleasedWhenClosed = false
        backdrop.orderFront(nil)
        await wait(1)
        await capture(panel, backdrop, to: folder.appending(path: "column.png"))
        for metric in app.dropdown.sections {
            app.dropdown.clicked(metric)
            await wait(3.5)
            print(metric.rawValue, app.dropdown.apps.map { $0.map { "\($0.name) \(Format.appUse($0.value, metric))" }.joined(separator: ", ") } ?? "no list")
            await capture(panel, backdrop, to: folder.appending(path: "\(metric.rawValue).png"))
        }
        print(app.dropdown.details, app.dropdown.facts)
        app.presenter.close()
        backdrop.orderOut(nil)
        app.settings.show()
        for tab in 0..<3 {
            app.settings.select(tab)
            await wait(1)
            if let window = app.settings.window { await captureAlone(window, to: folder.appending(path: "settings-\(tab).png")) }
        }
        print("item hidden by the notch:", app.menuBarItem.hiddenWidth, "of", app.menuBarItem.width)
    }

    /// `statics -dump <seconds>` prints readings as they arrive, to compare with Apple's tools, and how often the menu bar item was redrawn.
    /// With `-bar <file>` it also saves the menu bar image over a dark and a light background.
    private static func dump(_ app: AppDelegate, for seconds: Double) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        let live = app.sampling.live, end = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < end {
            await wait(2)
            print("cpu", live.sample.cpu.map { "user \(Format.percent($0.user)) system \(Format.percent($0.system)) " + $0.cores.map { "\($0.tier):\(Int($0.usage * 100))" }.joined(separator: " ") } ?? "none")
            print("memory", live.sample.memory.map { "app \(Format.memory($0.app)) wired \(Format.memory($0.wired)) compressed \(Format.memory($0.compressed)) used \(Format.memory($0.used))" } ?? "none")
            print("gpu", live.sample.gpu.map { "\(Format.percent($0.usage)) memory \(Format.appMemory(Double($0.memory ?? 0)))" } ?? "none", "storage", live.sample.storage.map { "read \(Int($0.read)) write \(Int($0.write))" } ?? "none", live.sample.volumes.map { "\($0.name) \(Format.space($0.free).text) free, \(Format.space($0.purgeable).text) purgeable" })
            print("network", live.sample.network.map { "\($0.connection.name) down \($0.speed?.down ?? -1) up \($0.speed?.up ?? -1)" } ?? "none")
            print("battery", live.sample.battery.map(Format.batteryState) ?? "none", "| redraws", app.menuBarItem.drawCount)
        }
        guard let file = UserDefaults.standard.string(forKey: "bar") else { return }
        let content = app.menuBarItem.content, scale: CGFloat = 4
        let dark = MenuBarImage(content, dark: true).image(), light = MenuBarImage(content, dark: false).image()
        let size = NSSize(width: dark.size.width + 24, height: 68)
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = size
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        for (image, background, y) in [(dark, NSColor(white: 0.2, alpha: 1), 34), (light, NSColor(white: 0.85, alpha: 1), 0)] as [(NSImage, NSColor, CGFloat)] {
            background.setFill()
            NSRect(x: 0, y: y, width: size.width, height: 34).fill()
            image.draw(in: NSRect(x: 12, y: y + 6, width: image.size.width, height: image.size.height))
        }
        NSGraphicsContext.current?.flushGraphics()
        try? bitmap.representation(using: .png, properties: [:])!.write(to: URL(filePath: file))
        print("item", dark.size.width, "points wide")
    }

    private static func captureAlone(_ window: NSWindow, to url: URL) async {
        do {
            let content = try await SCShareableContent.currentProcess
            guard let target = content.windows.first(where: { Int($0.windowID) == window.windowNumber }) else { return print("FAIL nothing to capture") }
            let configuration = SCStreamConfiguration()
            configuration.width = Int(target.frame.width * 2)
            configuration.height = Int(target.frame.height * 2)
            let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: target), configuration: configuration)
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
        } catch { print("FAIL capture", error) }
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
