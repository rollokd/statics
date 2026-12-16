import CoreGraphics
import Testing
@testable import statics

struct PlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1728, height: 1079) // below a 38 point menu bar
    let size = CGSize(width: 292, height: 800)

    func glass(itemX: CGFloat, screen: CGRect? = nil) -> CGRect {
        let screen = screen ?? self.screen
        let item = CGRect(x: itemX, y: screen.maxY, width: 40, height: 38)
        return Placement.windowFrame(glass: size, item: item, visibleFrame: screen)
            .insetBy(dx: Layout.shadowMargin, dy: Layout.shadowMargin)
    }

    @Test func centresUnderTheItem() {
        let frame = glass(itemX: 1000)
        #expect(frame.midX == 1020)
        #expect(frame.maxY == screen.maxY - Layout.menuBarGap)
        #expect(frame.size == size)
    }

    @Test(arguments: [-50, 0, 1700, 1728])
    func staysOnScreen(itemX: CGFloat) {
        let frame = glass(itemX: itemX)
        #expect(frame.minX >= screen.minX + Layout.screenMargin)
        #expect(frame.maxX <= screen.maxX - Layout.screenMargin)
    }

    @Test func worksOnAScreenLeftOfTheMainOne() {
        let second = CGRect(x: -1920, y: 200, width: 1920, height: 1055)
        let frame = glass(itemX: -60, screen: second)
        #expect(second.contains(frame))
    }

    @Test func tallestGlassFitsTheScreen() {
        let height = Placement.maximumHeight(visibleFrame: screen)
        let item = CGRect(x: 1000, y: screen.maxY, width: 40, height: 38)
        let frame = Placement.windowFrame(glass: CGSize(width: 292, height: height), item: item, visibleFrame: screen)
            .insetBy(dx: Layout.shadowMargin, dy: Layout.shadowMargin)
        #expect(frame.minY == screen.minY + Layout.screenMargin)
    }
}
