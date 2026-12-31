import BegiaiKit
import SwiftData
import SwiftUI
import os

@main
struct BegiaiApp: App {
    private let launch = HermeticLaunch.read()
    private let stars: ModelContainer
    @State private var store: TimetableStore
    @State private var follower = TrainFollower()
    @State private var runtime = AppRuntime()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        stars = launch.starContainer()
        _store = State(initialValue: TimetableStore(feed: launch.feed))
    }

    var body: some Scene {
        WindowGroup {
            RootView(store: store, mayWelcome: launch.mayWelcome)
                .environment(\.timeSource, launch.time)
                .environment(\.widgetSyncEnabled, !launch.isSealed)
                .environment(follower)
                .defaultAppStorage(launch.settings)
                .task {
                    guard !launch.isSealed, runtime.claimWidgetSync() else { return }
                    WidgetSync.syncStarredStations(from: stars.mainContext)
                }
                .task {
                    guard runtime.claimTransactionListener() else { return }
                    await TipJar.finishUnfinished()
                }
                .task {
                    guard runtime.claimInitialReview() else { return }
                    follower.review(reset: launch.endsActivities)
                }
                // While the app is on screen, the followed train's activity moves on stop by stop.
                .task(id: FollowRun(active: scenePhase == .active, train: follower.followed)) {
                    guard scenePhase == .active, runtime.claimFollowLoop() else { return }
                    defer { runtime.releaseFollowLoop() }
                    await follower.keepCurrent()
                }
                .task {
                    let bundled = launch.timetable ?? Bundle.main.bundleURL.appending(path: "timetable.json")
                    let candidates = await launch.feed?.candidates(bundled: bundled) ?? [bundled]
                    await store.load(from: candidates)
                    await refreshFeed()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { follower.review() }
                }
                // A return to the app asks for a newer timetable; leaving the app again cancels
                // the ask, and the next return asks again. At launch the store is still loading,
                // so this returns at once and the launch task asks once it has loaded.
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    await refreshFeed()
                }
        }
        .modelContainer(stars)
    }

    /// Saves a newer timetable if the feed has one, at most one time each day. The store adopts
    /// it only when no train or station is open, so no train jumps while you look at it.
    private func refreshFeed() async {
        guard let feed = launch.feed, let loaded = store.timetable?.feedDate else { return }
        let outcome = await feed.refresh(now: .now, loaded: loaded)
        let log = Logger.begiai("timetable")
        if case .failed = outcome {
            log.error("The timetable feed: \(String(describing: outcome), privacy: .public)")
        } else {
            log.info("The timetable feed: \(String(describing: outcome), privacy: .public)")
            if case .saved = outcome, !launch.isSealed {
                WidgetSync.reloadStationWidgets()
            }
        }
    }
}

/// Ensures process-global background tasks run once even if multiple scenes open (e.g. Split View
/// on iPhone Duo's inner display).
private final class AppRuntime {
    private var startedWidgetSync = false
    private var startedTransactions = false
    private var startedReview = false
    private var runningFollowLoop = false

    func claimWidgetSync() -> Bool {
        guard !startedWidgetSync else { return false }
        startedWidgetSync = true
        return true
    }

    func claimTransactionListener() -> Bool {
        guard !startedTransactions else { return false }
        startedTransactions = true
        return true
    }

    func claimInitialReview() -> Bool {
        guard !startedReview else { return false }
        startedReview = true
        return true
    }

    func claimFollowLoop() -> Bool {
        guard !runningFollowLoop else { return false }
        runningFollowLoop = true
        return true
    }

    func releaseFollowLoop() {
        runningFollowLoop = false
    }
}

private struct FollowRun: Equatable {
    let active: Bool
    let train: FollowedTrain?
}

extension EnvironmentValues {
    @Entry var timeSource: any TimeSource = SystemTime()
}
