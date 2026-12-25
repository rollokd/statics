#if DEBUG
import AppKit
import ScreenCaptureKit
import SwiftUI

/// Debug builds only. `Statics -check <folder>` opens and closes the dropdown in several ways, prints what
/// happened (real clicks can't be simulated: macOS handles them outside the app), saves pictures of the dropdown over a moving background, and quits. It only captures our own windows.
@MainActor
enum DebugTools {
    static func run(with app: AppDelegate) -> Bool {
        if let file = UserDefaults.standard.string(forKey: "styles") {
            styles(file)
            Task { NSApp.terminate(nil) }
            return true
        }
        // `-switching <folder>` moves between cards and saves what each shows before its own app list arrives.
        if let folder = UserDefaults.standard.string(forKey: "switching") {
            Task {
                await switching(app, folder: URL(filePath: folder))
                NSApp.terminate(nil)
            }
            return true
        }
        // `-sweep <seconds>` measures each pace of moving between cards for that long.
        // `-card <metric>` picks the card to hold still on, and `-lists NO` leaves the app lists out.
        if let seconds = UserDefaults.standard.string(forKey: "sweep").flatMap(Double.init) {
            Task {
                await sweep(app, for: seconds)
                NSApp.terminate(nil)
            }
            return true
        }
        // `-others <seconds>` compares our figures for other users' processes with a full `ps`.
        if let seconds = UserDefaults.standard.string(forKey: "others").flatMap(Double.init) {
            Task {
                app.sampling.setInterval(600) // so the usual updates don't count
                await wait(3)
                await others(for: seconds)
                NSApp.terminate(nil)
            }
            return true
        }
        // `-asleep <seconds>` tells the app that the display is asleep for that long, without locking the Mac.
        if let seconds = UserDefaults.standard.string(forKey: "asleep").flatMap(Double.init) {
            Task {
                let center = NSWorkspace.shared.notificationCenter, started = app.menuBarItem.drawCount
                setvbuf(stdout, nil, _IOLBF, 0)
                await wait(5)
                center.post(name: NSWorkspace.screensDidSleepNotification, object: NSWorkspace.shared)
                await wait(1)
                let asleep = app.menuBarItem.drawCount
                await wait(seconds)
                print("redraws in 5 s awake:", asleep - started, "while asleep:", app.menuBarItem.drawCount - asleep)
                let before = app.menuBarItem.drawCount
                center.post(name: NSWorkspace.screensDidWakeNotification, object: NSWorkspace.shared)
                await wait(6)
                print("after waking:", app.menuBarItem.drawCount - before)
                NSApp.terminate(nil)
            }
            return true
        }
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
        print(panel.isKeyWindow ? "PASS" : "FAIL", "dropdown has the keyboard; Statics is active:", NSApp.isActive)
        panel.sendEvent(key(53, "\u{1b}", in: panel)); await wait(0.3); report("Escape closes", open: false)

        presenter.open(); await wait(0.5)
        await checkKeysAndPointer(app, panel)
        if presenter.isOpen { presenter.close(); await wait(0.3) }

        presenter.open(); await wait(0.5)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        await wait(0.3); report("display change closes", open: false)

        // macOS usually refuses to make Statics active here, as it sometimes does after a real click.
        app.settings.show(); await wait(0.6)
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let front = windows.first { $0[kCGWindowLayer as String] as? Int == 0 }?[kCGWindowNumber as String] as? Int
        expect("settings open in front of other apps", front == app.settings.window?.windowNumber)
        app.settings.window?.close()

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

    /// `Statics -cards <folder>` opens each card with real readings and saves a picture. `-light YES` uses light mode, and `-stay <seconds>` waits longer on each.
    private static func cards(_ app: AppDelegate, folder: URL) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        await wait(UserDefaults.standard.double(forKey: "warmup") + 1)
        NSApp.appearance = NSAppearance(named: UserDefaults.standard.bool(forKey: "light") ? .aqua : .darkAqua)
        app.presenter.open()
        let panel = NSApp.windows.first { $0 is DropdownPanel }!
        let backdrop = gradientBackdrop(under: panel)
        await wait(1)
        await capture(panel, backdrop, to: folder.appending(path: "column.png"))
        for metric in app.dropdown.sections {
            app.dropdown.clicked(metric)
            await wait(max(3.5, UserDefaults.standard.double(forKey: "stay")))
            print(metric.rawValue, app.dropdown.apps(for: metric).map { $0.map { "\($0.name) \(Format.appUse($0.value, metric))" }.joined(separator: ", ") } ?? "no list")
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
    }

    private static func switching(_ app: AppDelegate, folder: URL) async {
        await wait(1)
        app.presenter.open()
        await wait(0.5)
        let model = app.dropdown!, panel = NSApp.windows.first { $0 is DropdownPanel }!
        func point(_ metric: Metric) { model.pointerMoved(to: CGPoint(x: model.sectionFrames[metric]!.midX, y: model.sectionFrames[metric]!.midY)) }
        panel.ignoresMouseEvents = true // so the real pointer can't interfere
        let backdrop = gradientBackdrop(under: panel)
        var sizes: [Metric: CGSize] = [:]
        for step in 0..<30 {
            guard app.presenter.isOpen else { return print("FAIL closed by a click elsewhere") }
            let metric = model.sections[[2, 3, 1, 4, 0, 5][step % 6] % model.sections.count], early = step % 12 < 6
            point(metric)
            await wait(early ? 0.05 : 1.2)
            await capture(panel, backdrop, to: folder.appending(path: String(format: "%02d-\(metric.rawValue).png", step)))
            if model.card != metric { print("FAIL", step, "shows", model.card?.rawValue ?? "nothing", "not", metric.rawValue) }
            if early { sizes[metric] = model.cardSize } else if sizes[metric] != model.cardSize { print("FAIL", metric.rawValue, "changed size from", sizes[metric]!, "to", model.cardSize) }
            print("frame", String(format: "%02d", step), metric.rawValue, Int(model.cardFrame.minX * 2), Int(model.cardFrame.minY * 2))
        }
    }

    /// Prints the processor time used by Statics, by the Apple tools it runs and by WindowServer, as shares of one core.
    private static func sweep(_ app: AppDelegate, for seconds: Double) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        if UserDefaults.standard.object(forKey: "lists") != nil, !UserDefaults.standard.bool(forKey: "lists") { app.dropdown.onCardChange = { _ in } }
        func used(_ who: Int32) -> Double {
            var usage = rusage()
            getrusage(who, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        func windowServer() async -> (cpu: Double, gpu: Double) {
            let pid = await Shell.run("/usr/bin/pgrep", ["-x", "WindowServer"]).flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
            let cpu = await Shell.run("/bin/ps", ["-o", "pid=,uid=,time=", "-p", "\(pid)"]).map { ToolOutput.cpuSeconds(ps: $0, notOwnedBy: getuid()) }?[pid] ?? 0
            return (cpu, GPUClients.all().values.filter { $0.pid == pid }.reduce(0) { $0 + $1.seconds })
        }
        let model = app.dropdown!
        await wait(2)
        // One visit to each card first, so what is only read once doesn't count.
        app.presenter.open()
        await wait(0.5)
        for metric in model.sections { model.clicked(metric); await wait(1.5) }
        app.presenter.close()
        await wait(8)
        for (name, pause) in [("closed", 0), ("column only", 0), ("one card", 0), ("1 switch a second", 1), ("4 switches a second", 0.25), ("8 switches a second", 0.125)] {
            if name == "column only" {
                app.presenter.open()
                NSApp.windows.first { $0 is DropdownPanel }!.ignoresMouseEvents = true // so the real pointer can't interfere
            }
            if name == "one card" { 
                let metric = UserDefaults.standard.string(forKey: "card").flatMap(Metric.init) ?? .gpu
                model.clicked(metric); model.clicked(metric)
            }
            await wait(3)
            let server = await windowServer(), own = used(RUSAGE_SELF), tools = used(RUSAGE_CHILDREN), start = ContinuousClock.now
            var step = 0, filled = 0
            while ContinuousClock.now - start < .seconds(seconds) {
                guard name == "closed" || app.presenter.isOpen else { return print("FAIL closed by a click elsewhere") }
                if pause > 0 {
                    step += 1
                    let frame = model.sectionFrames[model.sections[step % model.sections.count]]!
                    model.pointerMoved(to: CGPoint(x: frame.midX, y: frame.midY))
                }
                await wait(pause > 0 ? pause : 0.5)
                if pause > 0, let card = model.card, model.apps(for: card) != nil { filled += 1 }
            }
            let time = (ContinuousClock.now - start) / .seconds(1), ownAfter = used(RUSAGE_SELF), toolsAfter = used(RUSAGE_CHILDREN), serverAfter = await windowServer()
            func share(_ value: Double) -> String { String(format: "%5.1f%%", 100 * value / time) }
            print(name.padding(toLength: 20, withPad: " ", startingAt: 0), "Statics", share(ownAfter - own), " tools", share(toolsAfter - tools), " WindowServer", share(serverAfter.cpu - server.cpu), " its GPU", share(serverAfter.gpu - server.gpu), step > 0 ? " lists shown before moving on: \(filled) of \(step)" : "")
        }
    }

    private static func others(for seconds: Double) async {
        let lists = AppLists { _, _ in }
        /// Both Statics and the tools it runs.
        func spent() -> Double {
            [RUSAGE_SELF, RUSAGE_CHILDREN].reduce(0) { total, who in
                var usage = rusage()
                getrusage(who, &usage)
                return total + Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
            }
        }
        func ps() async -> [pid_t: Double] {
            await Shell.run("/bin/ps", ["-axo", "pid=,uid=,time="]).map { ToolOutput.cpuSeconds(ps: $0, notOwnedBy: getuid()) } ?? [:]
        }
        _ = await lists.processorTime()
        var (old, oldPS) = (AppLists.Count(time: 0, totals: await lists.processorTime()), await ps()), used = 0.0, asked = 0.0
        var ours: [pid_t: Double] = [:], theirs: [pid_t: Double] = [:]
        for _ in 0..<max(1, Int(seconds / 2)) {
            await wait(2)
            var start = spent()
            let new = AppLists.Count(time: 1, totals: await lists.processorTime())
            used += spent() - start
            start = spent()
            let newPS = await ps()
            _ = ProcessUsage.all()
            asked += spent() - start
            for (pid, value) in AppLists.rates(from: old, to: new) { ours[pid, default: 0] += value }
            for (pid, value) in newPS { theirs[pid, default: 0] += value - (oldPS[pid] ?? value) }
            (old, oldPS) = (AppLists.Count(time: 0, totals: new.totals), newPS)
        }
        let updates = Double(max(1, Int(seconds / 2)))
        print(String(format: "%.1f ms an update, against %.1f ms with a full ps", 1000 * used / updates, 1000 * asked / updates))
        print(String(format: "kernel_task: %.2f s", ours[0] ?? 0))
        for (pid, value) in theirs.sorted(by: { max($0.value, ours[$0.key] ?? 0) > max($1.value, ours[$1.key] ?? 0) }).prefix(20) {
            print(abs(value - (ours[pid] ?? 0)) <= max(0.1, value * 0.1) ? "PASS" : "FAIL", pid, String(format: "ours %.2f s, ps %.2f s", ours[pid] ?? 0, value))
        }
    }

    /// `Statics -dump <seconds>` prints readings as they arrive, to compare with Apple's tools, and how often the menu bar item was redrawn.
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

    private static func expect(_ what: String, _ passed: Bool, _ details: Any = "") { print(passed ? "PASS" : "FAIL", what, details) }

    /// Sends made-up key and pointer events straight to the dropdown's window.
    private static func checkKeysAndPointer(_ app: AppDelegate, _ panel: NSWindow) async {
        let model = app.dropdown!
        func press(_ character: Int, _ code: UInt16) async {
            panel.sendEvent(key(code, String(UnicodeScalar(character)!), in: panel))
            await wait(0.3)
        }
        await press(NSDownArrowFunctionKey, 125); expect("down opens the first card", model.card == model.sections.first)
        await press(NSDownArrowFunctionKey, 125); expect("down moves on", model.card == model.sections[1])
        await press(NSRightArrowFunctionKey, 124); expect("right goes into the card", model.focus.zone == .graph && model.bar != nil)
        let bar = model.bar!
        await press(NSLeftArrowFunctionKey, 123); expect("left steps back a bar", model.bar == bar - 1)
        await press(9, 48); expect("tab goes to the ranges", model.focus.zone == .ranges && model.bar == nil)
        let range = model.preferences.range
        await press(NSRightArrowFunctionKey, 124); expect("right picks a longer range", model.preferences.range != range)
        model.preferences.range = range
        await press(27, 53); expect("Escape closes the card first", model.card == nil && app.presenter.isOpen)

        // The same points a mouse would pass through, with y going down.
        func section(_ metric: Metric) -> CGPoint { CGPoint(x: model.sectionFrames[metric]!.midX, y: model.sectionFrames[metric]!.midY) }
        model.pointerMoved(to: section(.cpu)); expect("pointing at a section opens its card at once", model.card == .cpu)
        await wait(0.4)
        expect("the card's place is known", model.cardFrame.width == Layout.cardGlassWidth && model.cardFrame.maxX == model.columnFrame.minX - Layout.gap, model.cardFrame)
        model.pointerMoved(to: section(.memory)); expect("moving down switches at once", model.card == .memory)
        await wait(0.4)
        model.pointerMoved(to: CGPoint(x: model.cardFrame.midX, y: model.cardFrame.midY)); await wait(0.5)
        expect("the card stays open under the pointer", model.card == .memory)
        model.pointerMoved(to: CGPoint(x: 5, y: model.columnFrame.maxY + 60)); await wait(0.4)
        expect("leaving closes the card", model.card == nil)

        if UserDefaults.standard.bool(forKey: "pointer") { await checkRealPointer(app, panel) }

        print("VoiceOver would read:")
        await describeDropdown()
        model.clicked(.network); await wait(1)
        print("and with the network card open:")
        await describeDropdown()
        await press(27, 53)
    }

    /// With `-pointer YES`, puts the Mac's real pointer on the dropdown and then back. Only for when nobody is using the Mac.
    /// A pointer moved by code sends "entered" and "exited" but never "moved", so this jumps in from outside each time.
    private static func checkRealPointer(_ app: AppDelegate, _ panel: NSWindow) async {
        let model = app.dropdown!, before = CGEvent(source: nil)?.location ?? .zero
        func jump(to point: CGPoint) async {
            CGWarpMouseCursorPosition(CGPoint(x: 5, y: 600))
            await wait(0.1)
            CGWarpMouseCursorPosition(CGPoint(x: panel.frame.minX + point.x, y: NSScreen.screens[0].frame.maxY - panel.frame.maxY + point.y))
            await wait(0.4)
        }
        for metric in model.sections {
            let frame = model.sectionFrames[metric]!
            await jump(to: CGPoint(x: frame.midX, y: frame.midY)); expect("real pointer opens the \(metric.name) card", model.card == metric)
        }
        await jump(to: CGPoint(x: model.cardFrame.midX, y: model.cardFrame.minY + 130))
        expect("real pointer works the card's graph", model.card == model.sections.last && model.bar != nil, "bar \(model.bar ?? -1)")
        CGWarpMouseCursorPosition(CGPoint(x: 5, y: 600)); await wait(0.5)
        expect("real pointer leaving closes the card", model.card == nil)
        CGWarpMouseCursorPosition(before)
        await wait(0.2)
    }

    /// Reads the dropdown the way VoiceOver does. Asked from another thread, because the main one has to answer.
    private static func describeDropdown() async {
        let lines = await Task.detached { () -> [String] in
            var lines: [String] = []
            func get(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
                var value: CFTypeRef?
                let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
                if error == .apiDisabled || error == .cannotComplete { lines.append("no answer for \(name): \(error.rawValue)") }
                return value
            }
            func walk(_ element: AXUIElement, _ depth: Int) {
                let words = [kAXRoleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXValueDescriptionAttribute, kAXHelpAttribute].compactMap { get(element, $0).map { "\($0)" } }.filter { !$0.isEmpty }
                if words.count > 1 { lines.append(String(repeating: "  ", count: depth) + words.joined(separator: " | ")) }
                if depth < 12 { (get(element, kAXChildrenAttribute) as? [AXUIElement])?.forEach { walk($0, depth + 1) } }
            }
            let app = AXUIElementCreateApplication(getpid())
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            (get(app, kAXWindowsAttribute) as? [AXUIElement])?.forEach { walk($0, 0) }
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
            return lines
        }.value
        print(lines.isEmpty ? "nothing" : lines.joined(separator: "\n"))
    }

    /// `Statics -styles <file>` draws every menu bar style with sample readings, on dark and light.
    static func styles(_ file: String) {
        var sample = Sample()
        let tiers = [CoreTier(name: "Efficiency", role: .efficiency), CoreTier(name: "Performance", role: .performance)]
        sample.cpu = CPUReading(user: 0.4, system: 0.1, cores: (0..<12).map { .init(tier: $0 < 4 ? 0 : 1, usage: Double(($0 * 37) % 100) / 100) }, tiers: tiers)
        sample.gpu = GPUReading(usage: 0.31, memory: nil)
        sample.memory = MemoryReading(app: 14, wired: 3, compressed: 3, total: 32)
        sample.network = NetworkReading(connection: .wifi, speed: .init(down: 24_900_000, up: 4_000_000))
        sample.volumes = [Volume(name: "Disk", total: 994_000_000_000, free: 378_000_000_000, purgeable: 0)]
        let recent = Dictionary(uniqueKeysWithValues: Metric.allCases.map { metric in
            (metric, (0..<44).map { index -> GraphBar? in
                let value = Double((index * 29) % 80) / 100
                return metric == .network ? GraphBar(first: value * 2e7, second: value * 8e6) : GraphBar(first: value, second: 0.1)
            })
        })
        var sensors = SensorReading()
        sensors.temperatures = [.init(group: .cpu, celsius: 52.4)]
        sensors.fans = [.init(rpm: 2410, minimum: 1350, maximum: 5349)]
        var rows: [MenuBarContent] = []
        func add(_ choices: [MenuBarChoice], labels: MenuBarLabels = .text, colours: ColourSet = .spectrum, oneColour: Bool = false, charge: Double = 0.75, _ state: BatteryReading.State = .onBattery, lowPower: Bool = false, minutes: Int? = 100) {
            sample.battery = BatteryReading(charge: charge, state: state, minutesLeft: minutes)
            rows.append(MenuBarContent(sample: sample, recent: recent, watts: 18.7, sensors: sensors, isLowPowerMode: lowPower, choices: choices.map { var choice = $0; choice.labels = labels; return choice }, colours: colours, isOneColour: oneColour))
        }
        func all(_ index: Int) -> [MenuBarChoice] { MenuBarChoice.standard.map { .init(metric: $0.metric, isOn: true, style: $0.metric.menuBarStyles[min(index, $0.metric.menuBarStyles.count - 1)]) } }
        add(MenuBarChoice.standard)
        for index in 0..<3 { add(all(index)) }
        add(all(0), labels: .icons); add(all(1), labels: .none, colours: .duo); add(all(0), colours: .mono); add(all(0), oneColour: true)
        for (charge, state) in [(1, .full), (0.43, .charging), (0.2, .onBattery), (0.07, .onBattery), (1, .charging)] as [(Double, BatteryReading.State)] {
            add([.init(metric: .battery, isOn: true, style: .batteryWithNumber), .init(metric: .battery, isOn: true, style: .batteryOnly),
                 .init(metric: .battery, isOn: true, style: .batteryWithNumber, showsTime: true)], charge: charge, state)
        }
        for (charge, state) in [(1, .full), (0.43, .onBattery), (0.1, .onBattery)] as [(Double, BatteryReading.State)] {
            add([.init(metric: .battery, isOn: true, style: .batteryWithNumber), .init(metric: .battery, isOn: true, style: .batteryOnly)], charge: charge, state, lowPower: true)
        }
        add([.init(metric: .battery, isOn: true, style: .batteryWithNumber, showsTime: true)], minutes: nil)
        add([])
        let view = Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(rows.indices, id: \.self) { row in
                GridRow {
                    ForEach([true, false], id: \.self) { dark in
                        Image(nsImage: MenuBarImage(rows[row], dark: dark).image()).renderingMode(.original).padding(6)
                            .frame(width: 480, alignment: .leading).background(Color(white: dark ? 0.2 : 0.85))
                    }
                }
            }
        }
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return print("FAIL nothing drawn") }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(filePath: file))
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

    private static func gradientBackdrop(under panel: NSWindow) -> NSWindow {
        let backdrop = NSPanel(contentRect: panel.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        backdrop.contentView = NSHostingView(rootView: LinearGradient(colors: [.indigo, .purple, .orange], startPoint: .top, endPoint: .bottom))
        backdrop.level = .floating
        backdrop.isReleasedWhenClosed = false
        backdrop.orderFront(nil)
        return backdrop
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
