import AppKit
import Sparkle

/// Finds and installs new versions with Sparkle, which shows its own windows.
@MainActor @Observable
final class Updater: NSObject {
    /// A new version that an automatic check found. It waits in the menu, so no window appears while someone is working.
    private(set) var waitingVersion: String?
    var checksAutomatically = false {
        didSet { if checksAutomatically != oldValue { controller.updater.automaticallyChecksForUpdates = checksAutomatically } }
    }
    @ObservationIgnored private lazy var controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)

    /// Debug builds have nothing to update to.
    static let isAvailable: Bool = {
        #if DEBUG
        false
        #else
        true
        #endif
    }()

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    func start() {
        guard Self.isAvailable else { return }
        controller.startUpdater()
        checksAutomatically = controller.updater.automaticallyChecksForUpdates
    }

    /// Saves the answer from the welcome card, even if it is the default, so Sparkle doesn't ask again.
    func choose(automatic: Bool) {
        guard Self.isAvailable else { return }
        controller.updater.automaticallyChecksForUpdates = automatic
        checksAutomatically = automatic
    }

    func check() { controller.checkForUpdates(nil) }
}

extension Updater: @MainActor SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Sparkle asks for this only after automatic checks. It shows the window itself just after launch, or when the Mac has been idle.
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool { immediateFocus }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !handleShowingUpdate { waitingVersion = update.displayVersionString }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) { waitingVersion = nil }
    func standardUserDriverWillFinishUpdateSession() { waitingVersion = nil }
}
