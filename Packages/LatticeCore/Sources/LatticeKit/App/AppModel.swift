import Combine
import LatticeCore
import SwiftUI

/// App-wide state owned once by the platform `App` and shared by every scene —
/// the three game sessions, the sync controller, and board feedback. A single
/// owner lets the macOS Settings sheet reach the same `sync`/`feedback` the
/// game uses, and gives `selection` a home the app's View-menu commands drive.
@MainActor
public final class AppModel: ObservableObject {
    /// Main-window tabs. Settings is a tab on iOS; on macOS it's a modal sheet,
    /// so it's absent from this set there.
    public enum Tab: Hashable {
        case free
        case daily
        case versus
        case history
        #if !os(macOS)
        case settings
        #endif
    }

    public let store: LatticeStore
    public let freeSession: GameSession
    public let dailySession: GameSession
    public let versusSession: GameSession
    public let sync: SyncController
    // Internal: Feedback isn't public, and only in-package views (SettingsScene,
    // RootView's environmentObject) read it.
    let feedback: Feedback

    @Published public var selection: Tab = .free
    /// macOS: whether the Settings sheet is shown (opened by the app's ⌘,
    /// command). iOS has Settings as a tab instead, so this is unused there.
    @Published public var isShowingSettings = false
    /// The About sheet (macOS app menu; the last Settings row on iOS).
    @Published public var isShowingAbout = false
    /// The how-to-play reference (macOS Help menu; a Settings row on iOS).
    @Published public var isShowingHowTo = false

    // Menu-command intents, routed to the active GameView (which observes and
    // acts). Counters, not Bools, so a repeated press fires each time. This is
    // how the app menu (LatticeCommands) drives the same actions as the chrome.
    @Published public var newGameRequested = 0
    @Published public var restartRequested = 0
    @Published public var undoRequested = 0
    @Published public var fitRequested = 0
    @Published public var nearbyRequested = 0
    @Published public var shareChallengeRequested = 0  // opens the code/QR popover
    @Published public var saveImageRequested = 0  // game-over PNG export

    // Availability for the menu (published so it enables/disables live).
    /// The active game is a seeded challenge (has a code to share).
    @Published public var canShareChallenge = false
    /// The active game is over (Save Image applies).
    @Published public var isGameOver = false

    /// Defaults to the demo-aware store: isolated under `-demo-clean` so a
    /// screenshot run can't touch real player data (see DemoMode).
    public init(store: LatticeStore = DemoMode.store()) {
        self.store = store
        let defaults = DemoMode.defaults
        // Seed BEFORE the sessions read the store, or they load empty state and
        // the screenshots show a fresh install.
        if DemoMode.isSeeded { DemoSeed.apply(store: store, defaults: defaults) }
        freeSession = GameSession(mode: .free, store: store)
        dailySession = GameSession(mode: .daily, store: store)
        versusSession = GameSession(mode: .passAndPlay, store: store)
        sync = SyncController(store: store, cloud: Self.makeCloud(), defaults: defaults)
        feedback = Feedback(defaults: defaults)

        // Route finished-game persistence into sync (no-op when sync is off).
        freeSession.onSyncedChange = { [weak sync] in sync?.localDidChange() }
        dailySession.onSyncedChange = { [weak sync] in sync?.localDidChange() }

        if DemoMode.isClean { stageDemo() }
    }

    /// A screenshot's starting state, from the demo launch arguments.
    private func stageDemo() {
        switch DemoMode.tab {
        case "daily": selection = .daily
        case "versus": selection = .versus
        case "history": selection = .history
        #if !os(macOS)
        case "settings": selection = .settings
        #endif
        default: break
        }
        let board: GameSession? =
            switch selection {
            case .free: freeSession
            case .daily: dailySession
            case .versus: versusSession
            default: nil
            }
        if DemoMode.stagesPendingDot, let board, let point = DemoMode.showcasePoint(in: board) {
            board.place(point)
        }
        stageScreen()
    }

    /// A screen opened over the staged tab.
    private func stageScreen() {
        switch DemoMode.screen {
        // The board observes the request only once it is on screen.
        case "new-game":
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.newGameRequested += 1 }
        case "replay": selection = .history
        default: break
        }
    }

    /// A cloud pull changed local bests/daily — refresh the live sessions.
    public func reloadSyncedState() {
        freeSession.reloadSyncedState()
        dailySession.reloadSyncedState()
    }

    /// The date may have changed while the app ran — move the daily on.
    public func rollOverDay() {
        dailySession.rollOverDay()
    }

    /// Erase all progress: bests, replays, the daily log and streak, and any
    /// game in progress. Settings (sound, haptics, sync opt-in) survive — they're
    /// preferences, not progress.
    ///
    /// Order matters: the cloud blob goes FIRST. Clearing locally while the blob
    /// still holds the old bests would have the next merge take max-of-bests and
    /// bring everything straight back.
    public func resetAllProgress() {
        sync.wipeCloud()
        store.wipeAllProgress()
        freeSession.resetAfterWipe()
        dailySession.resetAfterWipe()
        versusSession.resetAfterWipe()
    }

    /// The full data export — every finished game with its moves, bests, the
    /// daily log and anything in progress. See `DataExport`.
    public func exportData() -> Data? {
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String).map {
            "\($0) (\(info?["CFBundleVersion"] as? String ?? "?"))"
        }
        return DataExport(store: store, appVersion: version).encoded()
    }

    /// A challenge universal-link: start its board in Free and switch there.
    public func openChallenge(seed: UInt64) {
        freeSession.newChallenge(seed: seed)
        selection = .free
    }

    private static func makeCloud() -> CloudStore {
        // Under -demo-clean there is NO cloud at all, whatever the real setting
        // says: an unavailable store makes the coordinator inert, so seeded demo
        // data can't be pushed to the player's iCloud.
        if DemoMode.isClean { return FakeCloudStore(isAvailable: false) }
        #if os(Linux)
        return FakeCloudStore(isAvailable: false)
        #else
        return UbiquitousCloudStore()
        #endif
    }
}
