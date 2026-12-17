import Foundation
import Testing
@testable import statics

struct HistoryTests {
    /// 2026-12-16 00:00 UTC, the start of a minute.
    let start = Date(timeIntervalSince1970: 1_797_379_200)
    var minute: Int { History.minute(of: start) }
    func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    @Test func averagesByTimeAndKeepsThePeak() throws {
        var history = History()
        history.add([.gpu: 0.1], from: at(0), to: at(30))
        history.add([.gpu: 0.9], from: at(30), to: at(40))
        let summary = try #require(history.summary(.gpu, minutes: minute..<minute + 1))
        #expect(abs(summary.average - 0.3) < 0.0001)
        #expect(abs(summary.peak - 0.9) < 0.0001)
    }

    @Test func sharesAReadingBetweenMinutes() throws {
        var history = History()
        history.add([.memory: 0.5], from: at(50), to: at(110))
        #expect(history.summary(.memory, minutes: minute..<minute + 1) != nil)
        #expect(history.summary(.memory, minutes: minute + 1..<minute + 2) != nil)
        #expect(history.summary(.memory, minutes: minute + 2..<minute + 3) == nil)
    }

    @Test func leavesGapsForSleepAndMissingReadings() {
        var history = History()
        history.add([.gpu: 0.5], from: at(0), to: at(3600))
        #expect(history.summary(.gpu, minutes: minute..<minute + 60) == nil)
        history.add([.cpuUser: 0.5], from: at(0), to: at(2))
        #expect(history.summary(.gpu, minutes: minute..<minute + 1) == nil)
        #expect(history.summary(.cpuUser, minutes: minute..<minute + 1) != nil)
    }

    @Test func fillsInTheChargeFromThePowerLog() throws {
        var history = History()
        history.add([.charge: 0.2], from: at(600), to: at(660)) // recorded, so it stays
        func entry(_ minutes: Double, _ charge: Double, battery: Bool = true) -> PowerHistory.Entry { .init(date: at(minutes * 60), onBattery: battery, charge: charge) }
        func charge(_ offset: Int) -> Double? { history.summary(.charge, minutes: minute + offset..<minute + offset + 1)?.average }
        let before = history.firstMinute
        history.fillCharge([
            entry(0, 1), entry(60, 0.5), // a short gap
            entry(400, 0.3), // too long to guess
            entry(410, 0.3, battery: false), // the charger was plugged in somewhere in here
            entry(800, 0.3, battery: false), // long, but nothing changed
        ], now: at(900 * 60))
        #expect(abs(try #require(charge(30)) - 0.75) < 0.001)
        #expect(abs(try #require(charge(10)) - 0.2) < 0.001)
        #expect(charge(200) == nil)
        #expect(charge(405) == nil)
        #expect(abs(try #require(charge(600)) - 0.3) < 0.001)
        #expect(history.summary(.cpuTotal, minutes: minute..<minute + 900) == nil)
        #expect(history.firstMinute == before)
    }

    @Test func forgetsAfterADay() {
        var history = History()
        history.add([.gpu: 0.5], from: at(0), to: at(60))
        history.add([.gpu: 0.7], from: at(86_400), to: at(86_460))
        #expect(history.summary(.gpu, minutes: minute..<minute + 1) == nil)
        #expect(history.summary(.gpu, minutes: minute + 1440..<minute + 1441) != nil)
    }

    @Test func survivesSaving() throws {
        let folder = URL.temporaryDirectory.appending(path: "statics-tests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        var history = History()
        history.add([.gpu: 0.5, .charge: 1], from: at(0), to: at(60))
        let file = HistoryFile(folder: folder), totals = DayTotals(day: start, received: 5, sent: 6)
        file.save(history, totals)
        let loaded = file.load()
        #expect(loaded.history == history)
        #expect(loaded.totals == totals)
    }

    @Test func startsAgainFromADamagedFile() {
        #expect(History(Data("nonsense".utf8)) == nil)
        #expect(History(History().encoded().dropLast()) == nil)
    }

    @Test(arguments: zip(HistoryRange.allCases, [60, 72, 72, 72])) func barCounts(range: HistoryRange, count: Int) {
        #expect(range.barCount == count)
        let graph = HistoryGraph(History(), metric: .cpu, minutes: range.minutes, minutesPerBar: range.minutesPerBar, now: minute)
        #expect(graph.bars.count == count)
        #expect(graph.bars.allSatisfy { $0 == nil })
    }

    @Test func groupsMinutesIntoBars() throws {
        var history = History()
        // Two of the last bar's five minutes, so only those count.
        history.add([.download: 100, .upload: 10], from: at(0), to: at(60))
        history.add([.download: 300, .upload: 30], from: at(60), to: at(120))
        let graph = HistoryGraph(history, metric: .network, minutes: 360, minutesPerBar: 5, now: minute + 1)
        let bar = try #require(graph.bars.last ?? nil)
        #expect(abs(bar.first - 200) < 0.01 && abs(bar.second - 20) < 0.01)
        #expect(bar.firstPeak == 300 && bar.secondPeak == 30)
        #expect(graph.minutes(ofBar: 71) == minute..<minute + 5)
        #expect(graph.bars[70] == nil)
    }

    @Test func dayTotalsStartAgainAtMidnight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        var totals = DayTotals(day: start)
        totals.add(.init(down: 10, up: 1), seconds: 2, at: at(100), calendar: calendar)
        #expect(totals == DayTotals(day: start, received: 20, sent: 2))
        totals.add(.init(down: 10, up: 1), seconds: 2, at: at(86_401), calendar: calendar)
        #expect(totals == DayTotals(day: at(86_400), received: 20, sent: 2))
    }
}
