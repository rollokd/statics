import CoreGraphics
import Testing
@testable import statics

struct PlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)
    func column(_ placement: Placement) -> CGRect {
        let glass = placement.window.insetBy(dx: Layout.shadowMargin, dy: Layout.shadowMargin)
        return CGRect(x: placement.cardIsOnLeft ? glass.maxX - Layout.columnGlassWidth : glass.minX, y: glass.minY, width: Layout.columnGlassWidth, height: glass.height)
    }

    @Test func centresTheColumnUnderTheItem() {
        let placement = Placement(item: CGRect(x: 1000, y: 944, width: 220, height: 24), visibleFrame: screen)
        #expect(column(placement).midX == 1110)
        #expect(column(placement).maxY == 944 - Layout.menuBarGap)
        #expect(placement.cardIsOnLeft)
    }

    @Test func staysOnScreenAtTheRightEdge() {
        let placement = Placement(item: CGRect(x: 1480, y: 944, width: 30, height: 24), visibleFrame: screen)
        #expect(column(placement).maxX == 1512 - Layout.screenMargin)
    }

    @Test func opensCardsOnTheRightWhenTheLeftHasNoRoom() {
        let placement = Placement(item: CGRect(x: 200, y: 944, width: 30, height: 24), visibleFrame: screen)
        #expect(!placement.cardIsOnLeft)
        #expect(column(placement).minX >= Layout.screenMargin)
    }

    @Test func worksOnASecondScreenToTheLeft() {
        let placement = Placement(item: CGRect(x: -300, y: 1100, width: 220, height: 24), visibleFrame: CGRect(x: -1920, y: 20, width: 1920, height: 1080))
        #expect(column(placement).midX == -190)
        #expect(placement.cardIsOnLeft)
    }
}
