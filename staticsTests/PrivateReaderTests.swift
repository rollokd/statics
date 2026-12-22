import Foundation
import Testing
@testable import statics

struct SpeedTests {
    @Test func averagesClockSpeedOverActiveTime() throws {
        let states: [IOReport.State] = [.init(idle: true, time: 50), .init(idle: false, time: 25), .init(idle: false, time: 25)]
        let result = IOReport.average(states, speeds: [1, 3])
        #expect(result.share == 0.5)
        #expect(result.clock == 2)
    }

    @Test func showsNothingWhenTheTableDoesNotFit() {
        let states: [IOReport.State] = [.init(idle: false, time: 1), .init(idle: false, time: 5)]
        #expect(IOReport.average(states, speeds: [1]).clock == nil)
        // Extra states that were never used are fine.
        #expect(IOReport.average([.init(idle: false, time: 1), .init(idle: false, time: 0)], speeds: [1]).clock == 1)
    }

    @Test func readsTablesInEitherUnit() {
        func table(_ speeds: [UInt32]) -> [Double] { IOReport.table(speeds.reduce(into: Data()) { data, speed in withUnsafeBytes(of: (speed, UInt32(700))) { data.append(contentsOf: $0) } }) }
        #expect(table([0, 600_000_000, 3_500_000_000]) == [0.6, 3.5])
        #expect(table([1_020_000, 4_500_000]) == [1.02, 4.5])
    }
}

struct SMCTests {
    @Test func ignoresSleepingSensors() {
        #expect(SMC.average([5, 40, 50, 200]) == 45)
        #expect(SMC.average([0, 8.4]) == nil)
    }
}

struct ToolOutputTests {
    @Test func readsProcessorTimeOfOtherUsers() {
        let text = "  626    88  65:00.50\n 1234   501   0:10.00\n  868     0 1-02:03:04\n"
        #expect(ToolOutput.cpuSeconds(ps: text, notOwnedBy: 501) == [626: 3900.5, 868: 93784])
    }

    @Test func readsMemoryFromTop() {
        #expect(ToolOutput.memory(top: "PID   MEM\n626 567M+\n1 12K\n9 2G\nProcesses: 900 total") == [626: 567 << 20, 1: 12 << 10, 9: 2 << 30])
    }

    @Test func readsNetworkUse() {
        #expect(ToolOutput.networkBytes(nettop: ",bytes_in,bytes_out,\napsd.597,100,20,\nGoogle Chrome H.12,1,2,\nbroken") == [597: 120, 12: 3])
    }

    @Test func readsTheClientOfTheGPU() {
        #expect(GPUClients.pid(creator: "pid 626, WindowServer") == 626)
        #expect(GPUClients.pid(creator: "WindowServer") == nil)
    }

    @Test func findsTheLastChargerChange() throws {
        let records = [
            (1_797_411_600, "Entering Sleep state due to 'Idle Sleep': Using AC (Charge:100%) 20 secs"),
            (1_797_412_241, "Summary- [System: PrevIdle PrevDisp kDisp] Using Batt(Charge: 99)"),
            (1_797_415_200, "Wake from Normal Sleep [CDNVA] : due to UserActivity Using BATT (Charge:90%)"),
            (1_797_415_201, "Wake from Normal Sleep, something else"),
        ].map { (date: Date(timeIntervalSince1970: Double($0.0)), message: $0.1) }
        let entries = records.compactMap(PowerHistory.entry)
        #expect(entries.map(\.charge) == [1, 0.99, 0.9])
        let change = try #require(PowerHistory.lastChange(in: entries))
        #expect(change.onBattery)
        #expect(change.date == Date(timeIntervalSince1970: 1_797_412_241))
    }

    @Test func readsBatteryHealth() {
        #expect(BatteryDetailsReader.health(fromReport: "\"sppower_battery_health_maximum_capacity\" : \"83%\"") == 0.83)
        #expect(BatteryDetailsReader.health(fromReport: "{}") == nil)
    }
}

struct AppListTests {
    @Test func groupsHelpersUnderTheirApp() {
        let path = "/Applications/Browser.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"
        #expect(ProcessNames.app(path: path) == .init(id: "/Applications/Browser.app", name: "Browser", path: "/Applications/Browser.app"))
        #expect(ProcessNames.app(path: "/usr/sbin/bluetoothd") == .init(id: "bluetoothd", name: "bluetoothd", path: nil))
        #expect(ProcessNames.app(path: "/Users/me/.local/share/tool/versions/2.1.0")?.name == "tool")
    }

    @Test func addsUpAppsAndKeepsFive() {
        func app(_ name: String) -> ProcessNames.App { .init(id: name, name: name, path: nil) }
        let list = AppLists.busiest([(app("a"), 1), (app("b"), 5), (app("a"), 6), (app("c"), 1), (app("d"), 2), (app("e"), 3), (app("f"), 4)])
        #expect(list.map(\.id) == ["a", "b", "f", "e", "d"])
        #expect(list.first?.value == 7)
    }

    @Test func ignoresProcessesThatJustStarted() {
        let old = AppLists.Count(time: 0, totals: [1: (10, 4)])
        let new = AppLists.Count(time: 2, totals: [1: (10, 8), 2: (11, 100)])
        #expect(AppLists.rates(from: old, to: new) == [10: 2])
    }
}

struct StorageTests {
    typealias Count = StorageSpeedReader.Count

    @Test func addsUpDrivesButNotNewOnes() {
        let speed = StorageSpeedReader.speed(from: [1: Count(read: 0, written: 10)], to: [1: Count(read: 20, written: 30), 2: Count(read: 999, written: 999)], seconds: 2)
        #expect(speed == StorageSpeed(read: 10, write: 10))
    }

    @Test func findsTheContainerOfAVolume() {
        #expect(VolumeReader.container(of: "/dev/disk3s1s1") == "/dev/disk3")
        #expect(VolumeReader.container(of: "/dev/disk12s2") == "/dev/disk12")
    }
}

struct PowerModeTests {
    @Test func readsTheModeFromPowerSettings() {
        #expect(PowerModeSwitch.mode(["LowPowerMode": 0, "HighPowerMode": 0]) == .automatic)
        #expect(PowerModeSwitch.mode(["LowPowerMode": 1, "HighPowerMode": 0]) == .low)
        #expect(PowerModeSwitch.mode(["LowPowerMode": 0, "HighPowerMode": 1]) == .high)
        #expect(PowerModeSwitch.mode([:]) == .automatic)
        // macOS 27 keeps the whole mode in LowPowerMode.
        #expect(PowerModeSwitch.mode(["LowPowerMode": 2, "HighPowerMode": 0]) == .high)
    }

    @Test func switchesOnlyTheSourceInUse() {
        #expect(PowerModeSwitch.command(.low, onBattery: true) == ["/usr/bin/pmset", "-b", "powermode", "1"])
        #expect(PowerModeSwitch.command(.high, onBattery: false) == ["/usr/bin/pmset", "-c", "powermode", "2"])
    }

    @Test func theRuleAllowsOnlyTheSwitchingCommands() {
        let rule = PowerModeSwitch.rule(userID: 501)
        let line = rule.split(separator: "\n").first { $0.hasPrefix("#501 ") }
        #expect(line?.hasPrefix("#501 ALL=(root) NOPASSWD: /usr/bin/pmset -b powermode 0, ") == true)
        #expect(line?.components(separatedBy: ", ").count == 6)
        #expect(!rule.contains("'"))
    }

    @Test func readsThisMac() {
        // Every Mac has power settings. Whether it offers a choice depends on the model.
        if let modes = PowerModeSwitch.read() {
            #expect([modes.battery, modes.charger].compactMap { $0 }.allSatisfy { $0.choices.contains(.automatic) && $0.choices.contains($0.mode) })
        }
    }
}
