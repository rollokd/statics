import Foundation
import Testing
@testable import statics

struct OtherProcessesTests {
    private func asked(_ plan: OtherProcesses.Plan) -> [pid_t] { plan.ask.map(\.pid).sorted() }

    @Test func asksOnlyWhereTheCoalitionIsNotEnough() {
        var reader = OtherProcesses()
        // 10 is alone. 11 and 12 share. 13 shares with one of ours. launchd shares with the kernel. 14 has no coalition.
        let others: [OtherProcesses.Process] = [
            .init(pid: 10, coalition: 100), .init(pid: 11, coalition: 101), .init(pid: 12, coalition: 101),
            .init(pid: 13, coalition: 102), .init(pid: 1, coalition: 1), .init(pid: 14, coalition: nil),
        ]
        var used: [UInt64: Double] = [100: 5, 101: 6, 102: 7, 1: 8]
        let first = reader.plan(others, own: [102, 103]) { used[$0] }
        #expect(asked(first) == [1, 11, 12, 13, 14])
        #expect(first.totals.values.map(\.pid) == [10])
        let totals = reader.finish(first, ps: [1: 1, 11: 2, 12: 3, 13: 4]) // 14 has ended
        #expect(totals.values.filter { $0.pid != 0 }.map(\.value).sorted() == [1, 2, 3, 4, 5])
        #expect(totals.values.first { $0.pid == 0 }?.value == 7) // the kernel, without launchd

        // Only the kernel's coalition has done anything since.
        used[1] = 9
        let second = reader.plan(Array(others.dropLast()), own: [102, 103]) { used[$0] }
        #expect(asked(second) == [1])
        #expect(second.totals[11]?.value == 2)
    }

    @Test func aTotalNeverChangesItsMeaning() {
        var reader = OtherProcesses()
        let daemon = OtherProcesses.Process(pid: 10, coalition: 100), helper = OtherProcesses.Process(pid: 11, coalition: 100)
        let alone = reader.plan([daemon], own: []) { _ in 50 }
        let together = reader.plan([daemon, helper], own: []) { _ in 60 }
        let totals = reader.finish(together, ps: [10: 5, 11: 1])
        #expect(Set(alone.totals.keys).isDisjoint(with: totals.keys))
        // Its helper ends, but it stays with ps.
        let after = reader.plan([daemon], own: []) { _ in 70 }
        #expect(asked(after) == [10])
    }

    @Test func leavesTheKernelOutWhenLaunchdIsUnknown() {
        var reader = OtherProcesses()
        let plan = reader.plan([.init(pid: 1, coalition: 1)], own: []) { _ in 8 }
        #expect(reader.finish(plan, ps: [:]).isEmpty)
    }

    @Test func worksWithoutTheCounters() {
        var reader = OtherProcesses()
        let plan = reader.plan([.init(pid: 10, coalition: 100)], own: []) { _ in nil }
        #expect(asked(plan) == [10])
        #expect(reader.finish(plan, ps: [10: 5])[10]?.value == 5)
    }

    /// Checks the private counter against the public one for this process.
    @Test func coalitionTimeCoversOurOwn() throws {
        let coalition = try #require(Coalition.of(getpid())), before = try #require(Coalition.seconds(coalition))
        let start = clock()
        while clock() - start < CLOCKS_PER_SEC / 10 {}
        let used = try #require(Coalition.seconds(coalition)) - before
        #expect(used > 0.08 && used < 10)
    }
}
