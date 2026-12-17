import Foundation
import Testing
@testable import statics

struct AwakeCheckTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func acceptsTimeSpentAwake() {
        var check = AwakeCheck(date: start, uptime: 100)
        let awake1 = check.stayedAwake(date: start + 60, uptime: 160.2)
        #expect(awake1)
        let awake2 = check.stayedAwake(date: start + 62, uptime: 162.2)
        #expect(awake2)
    }

    @Test func noticesASleepOnce() {
        var check = AwakeCheck(date: start, uptime: 100)
        let awake3 = check.stayedAwake(date: start + 3600, uptime: 102)
        #expect(!awake3)
        let awake4 = check.stayedAwake(date: start + 3602, uptime: 104)
        #expect(awake4)
    }

    @Test func noticesTheClockBeingChanged() {
        var check = AwakeCheck(date: start, uptime: 100)
        let awake5 = check.stayedAwake(date: start - 3600, uptime: 102)
        #expect(!awake5)
    }
}
