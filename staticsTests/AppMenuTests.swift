import Testing
@testable import statics

@MainActor struct AppMenuTests {
    @Test func offersSettingsAboutAndQuit() {
        let items = AppMenu().make().items.filter { !$0.isSeparatorItem }
        #expect(items.map(\.title) == ["Settings…", "About statics", "Quit statics"])
        #expect(items.map(\.isEnabled) == [false, true, true])
    }
}
