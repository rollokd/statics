import Testing
@testable import statics

@MainActor struct AppMenuTests {
    @Test func offersSettingsAboutAndQuit() {
        let items = AppMenu(updater: Updater()).make().items.filter { !$0.isSeparatorItem }
        #expect(items.map(\.title) == ["Settings…", "About Statics", "Quit Statics"])
        #expect(items.map(\.isEnabled) == [true, true, true])
    }
}
