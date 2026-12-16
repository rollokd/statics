import Testing
@testable import statics

struct ReopenGuardTests {
    @Test func allowsOpeningNormally() {
        #expect(!ReopenGuard().blocksOpening(at: 10))
    }

    @Test func blocksTheClickThatClosedIt() {
        var reopen = ReopenGuard()
        reopen.itemClickClosed(at: 10)
        #expect(reopen.blocksOpening(at: 10.05))
    }

    @Test func allowsTheNextClick() {
        var reopen = ReopenGuard()
        reopen.itemClickClosed(at: 10)
        #expect(!reopen.blocksOpening(at: 10.5))
    }
}
