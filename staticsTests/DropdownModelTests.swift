import Foundation
import Testing
@testable import statics

@MainActor
struct DropdownModelTests {
    @Test func neverShowsOneCardsAppsOnAnother() {
        let model = DropdownModel(preferences: Preferences(store: UserDefaults(suiteName: "statics-tests-unused")!))
        let app = AppUse(id: "a", name: "A", path: nil, value: 3_500_000_000)
        model.clicked(.memory)
        model.show([app], for: .memory)
        #expect(model.apps(for: .memory) == [app])
        #expect(model.apps(for: .gpu) == nil)

        model.clicked(.gpu)
        model.show([app], for: .memory) // a late answer for the card that was just left
        #expect(model.apps(for: .gpu) == nil)
    }

    @Test func goingBackToACardShowsItsLastListForAMinute() {
        let model = DropdownModel(preferences: Preferences(store: UserDefaults(suiteName: "statics-tests-unused")!))
        let app = AppUse(id: "a", name: "A", path: nil, value: 0.5)
        model.clicked(.gpu)
        model.show([app], for: .gpu)
        model.clicked(.memory)
        model.clicked(.gpu)
        #expect(model.apps(for: .gpu) == [app])
        model.forgetOldApps(at: .now + .seconds(59))
        #expect(model.apps(for: .gpu) == [app])
        model.forgetOldApps(at: .now + .seconds(61))
        #expect(model.apps(for: .gpu) == nil)
    }
}
