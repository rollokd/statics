import CoreGraphics
import Testing
@testable import statics

struct CardFocusTests {
    let sections: [Metric] = [.cpu, .gpu, .memory, .network]

    /// The pointer is over the CPU section, with its card open on the left.
    func open() -> CardFocus {
        var focus = CardFocus()
        focus.pointerMoved(to: CGPoint(x: 600, y: 50), over: .section(.cpu), at: 0)
        return focus
    }

    @Test func opensAtOnce() { #expect(open().shown == .cpu) }

    @Test func switchesAtOnceWhenMovingDown() {
        var focus = open()
        focus.pointerMoved(to: CGPoint(x: 598, y: 200), over: .section(.gpu), at: 0.1)
        #expect(focus.shown == .gpu)
    }

    @Test func canCrossOtherSectionsOnTheWayToTheCard() {
        var focus = open()
        focus.pointerMoved(to: CGPoint(x: 540, y: 90), over: .section(.gpu), at: 0.1)
        #expect(focus.shown == .cpu)
        // Still moving after the delay would have ended, so it keeps waiting.
        focus.pointerMoved(to: CGPoint(x: 480, y: 130), over: .section(.gpu), at: 0.2)
        focus.timePassed(to: 0.25)
        #expect(focus.shown == .cpu)
        focus.pointerMoved(to: CGPoint(x: 380, y: 180), over: .card, at: 0.3)
        #expect(focus.deadline == nil)
        #expect(focus.shown == .cpu)
    }

    @Test func opensASectionThePointerStopsOn() {
        var focus = open()
        focus.pointerMoved(to: CGPoint(x: 540, y: 90), over: .section(.gpu), at: 0.1)
        focus.timePassed(to: 0.1 + CardFocus.crossingDelay)
        #expect(focus.shown == .gpu)
    }

    @Test func movingTowardsTheCardWorksOnTheRightToo() {
        var focus = CardFocus()
        focus.cardIsOnLeft = false
        focus.pointerMoved(to: CGPoint(x: 100, y: 50), over: .section(.cpu), at: 0)
        focus.pointerMoved(to: CGPoint(x: 160, y: 90), over: .section(.gpu), at: 0.1)
        #expect(focus.shown == .cpu)
    }

    @Test func closesSoonAfterThePointerLeaves() {
        var focus = open()
        focus.pointerMoved(to: CGPoint(x: 900, y: 50), over: .outside, at: 1)
        focus.pointerMoved(to: CGPoint(x: 920, y: 50), over: .outside, at: 1.2) // doesn't start the wait again
        focus.timePassed(to: 1.2)
        #expect(focus.shown == .cpu)
        focus.timePassed(to: 1 + CardFocus.closingDelay)
        #expect(focus.shown == nil)
    }

    @Test func comingBackInTimeKeepsTheCard() {
        var focus = open()
        focus.pointerMoved(to: CGPoint(x: 900, y: 50), over: .outside, at: 1)
        focus.pointerMoved(to: CGPoint(x: 600, y: 50), over: .section(.cpu), at: 1.1)
        #expect(focus.deadline == nil)
    }

    @Test func clickingKeepsTheCardOpen() {
        var focus = open()
        focus.clicked(.cpu)
        focus.pointerMoved(to: CGPoint(x: 600, y: 300), over: .section(.memory), at: 1)
        focus.pointerMoved(to: CGPoint(x: 900, y: 300), over: .outside, at: 2)
        #expect(focus.shown == .cpu && focus.deadline == nil)
        focus.clicked(.memory)
        #expect(focus.shown == .memory && focus.isPinned)
        focus.clicked(.memory)
        #expect(!focus.isPinned)
    }

    @Test func arrowsMoveBetweenSections() {
        var focus = CardFocus()
        _ = focus.keyPressed(.down, sections: sections)
        #expect(focus.selected == .cpu && focus.shown == .cpu)
        _ = focus.keyPressed(.down, sections: sections)
        #expect(focus.shown == .gpu)
        for _ in 0..<9 { _ = focus.keyPressed(.down, sections: sections) }
        #expect(focus.shown == .network)
    }

    @Test func keysWorkInsideTheCard() {
        var focus = open()
        #expect(focus.keyPressed(.left, sections: sections) == .ignored)
        #expect(focus.keyPressed(.right, sections: sections) == .done)
        #expect(focus.zone == .graph)
        #expect(focus.keyPressed(.left, sections: sections) == .moveBar(-1))
        _ = focus.keyPressed(.tab, sections: sections)
        #expect(focus.keyPressed(.right, sections: sections) == .moveRange(1))
        _ = focus.keyPressed(.tab, sections: sections)
        #expect(focus.zone == .graph)
    }

    @Test func escapeClosesTheCardThenTheDropdown() {
        var focus = open()
        #expect(focus.keyPressed(.escape, sections: sections) == .done)
        #expect(focus.shown == nil)
        #expect(focus.keyPressed(.escape, sections: sections) == .closeDropdown)
    }

    @Test func aCardWithoutAGraphKeepsTheKeysInTheColumn() {
        var focus = CardFocus()
        _ = focus.keyPressed(.down, sections: [.battery, .sensors])
        _ = focus.keyPressed(.down, sections: [.battery, .sensors])
        #expect(focus.shown == .sensors)
        #expect(focus.keyPressed(.right, sections: [.battery, .sensors]) == .done)
        #expect(focus.zone == .column)
    }

    @Test func tabReachesThePowerModesOnlyOnTheBatteryCard() {
        var focus = CardFocus()
        focus.cardHasPowerModes = true
        _ = focus.keyPressed(.down, sections: [.battery])
        _ = focus.keyPressed(.right, sections: [.battery])
        #expect(focus.zone == .graph)
        _ = focus.keyPressed(.tab, sections: [.battery])
        _ = focus.keyPressed(.tab, sections: [.battery])
        #expect(focus.zone == .powerModes)
        #expect(focus.keyPressed(.right, sections: [.battery]) == .movePowerMode(1))
        _ = focus.keyPressed(.tab, sections: [.battery])
        #expect(focus.zone == .graph)

        var cpu = CardFocus()
        cpu.cardHasPowerModes = true
        _ = cpu.keyPressed(.down, sections: [.cpu])
        _ = cpu.keyPressed(.right, sections: [.cpu])
        _ = cpu.keyPressed(.tab, sections: [.cpu])
        _ = cpu.keyPressed(.tab, sections: [.cpu])
        #expect(cpu.zone == .graph)
    }
}
