import BegiaiKit
import BegiaiKitTestSupport
import Foundation
import Synchronization
import Testing

@MainActor
@Suite("Follow coordinator", .sealed, .timeLimit(.minutes(1)))
struct FollowCoordinatorTests {
    @Test func followStartsLiveActivityAndUnfollowEndsItAfterActivityKitFinishes() async {
        let client = FakeLiveActivityClient(enabled: true)
        let coordinator = FollowCoordinator(client: client, clock: { Trains.at(8, 20) })

        coordinator.follow(Trains.vilniusKaunas)
        await coordinator.waitForIdle()
        #expect(coordinator.followed == Trains.vilniusKaunas)
        #expect(coordinator.onLockScreen)
        #expect(!coordinator.lockScreenUnavailable)
        #expect(client.running().count == 1)

        coordinator.unfollow()
        await coordinator.waitForIdle()
        #expect(coordinator.followed == nil)
        #expect(!coordinator.onLockScreen)
        #expect(client.running().isEmpty)
    }

    @Test func rapidFollowUnfollowFollowEndsWithLatestTrainOnly() async throws {
        let client = FakeLiveActivityClient(enabled: true)
        let second = try Trains.overMidnight()
        let coordinator = FollowCoordinator(client: client, clock: { Trains.at(8, 20) })

        coordinator.follow(Trains.vilniusKaunas)
        coordinator.unfollow()
        coordinator.follow(second)
        await coordinator.waitForIdle()

        #expect(coordinator.followed == second)
        #expect(coordinator.onLockScreen)
        #expect(client.running().map(\.train) == [second])
    }

    @Test func disabledLiveActivitiesKeepInAppFollowAndReportUnavailable() async {
        let client = FakeLiveActivityClient(enabled: false)
        let coordinator = FollowCoordinator(client: client, clock: { Trains.at(8, 20) })

        coordinator.follow(Trains.vilniusKaunas)
        await coordinator.waitForIdle()

        #expect(coordinator.followed == Trains.vilniusKaunas)
        #expect(!coordinator.onLockScreen)
        #expect(coordinator.lockScreenUnavailable)
        #expect(client.running().isEmpty)
    }

    @Test func startFailureReportsLockScreenUnavailable() async {
        let client = FakeLiveActivityClient(enabled: true, failStart: true)
        let coordinator = FollowCoordinator(client: client, clock: { Trains.at(8, 20) })

        coordinator.follow(Trains.vilniusKaunas)
        await coordinator.waitForIdle()

        #expect(coordinator.followed == Trains.vilniusKaunas)
        #expect(!coordinator.onLockScreen)
        #expect(coordinator.lockScreenUnavailable)
    }

    @Test func reviewClearsFollowedWhenLockScreenActivityWasDismissed() async {
        let client = FakeLiveActivityClient(enabled: true)
        let coordinator = FollowCoordinator(client: client, clock: { Trains.at(8, 20) })

        coordinator.follow(Trains.vilniusKaunas)
        await coordinator.waitForIdle()
        #expect(coordinator.onLockScreen)

        // Simulate user swiping away the Live Activity on the Lock Screen.
        client.clearAll()
        coordinator.review()
        await coordinator.waitForIdle()

        #expect(coordinator.followed == nil)
        #expect(!coordinator.onLockScreen)
    }

    @Test func reviewEndsArrivedActivityAndResetEndsEverything() async {
        let client = FakeLiveActivityClient(enabled: true)
        let clock = MutableClock(Trains.at(8, 20))
        let coordinator = FollowCoordinator(client: client, clock: { clock.now })

        coordinator.follow(Trains.vilniusKaunas)
        await coordinator.waitForIdle()

        clock.set(Trains.at(9, 25))
        coordinator.review()
        await coordinator.waitForIdle()
        #expect(coordinator.followed == nil)
        #expect(!coordinator.onLockScreen)
        #expect(client.running().isEmpty)

        clock.set(Trains.at(8, 20))
        coordinator.follow(Trains.vilniusKaunas)
        await coordinator.waitForIdle()
        coordinator.review(reset: true)
        await coordinator.waitForIdle()
        #expect(coordinator.followed == nil)
        #expect(client.running().isEmpty)
    }
}

@Suite("Journey marks", .sealed, .timeLimit(.minutes(1)))
struct JourneyMarksTests {
    @Test func emptyRunsOrZeroWidthProduceNoMarksWithoutCrashing() {
        #expect(JourneyMarks(runs: [], passed: 0, standing: nil, width: 200, height: 12).stops.isEmpty)
        #expect(JourneyMarks(runs: Trains.vilniusKaunas.runs, passed: 1, standing: nil, width: 0, height: 12).runs.isEmpty)
    }

    @Test func stopsAndRunsFitWithinBarWidthEvenWithManyStops() {
        let start = Trains.at(8, 0)
        let runs = (0..<29).map { k in
            start.addingTimeInterval(Double(k) * 300)...start.addingTimeInterval(Double(k + 1) * 300)
        }
        let marks = JourneyMarks(runs: runs, passed: 5, standing: 5, width: 220, height: 12)
        #expect(marks.stops.count == 30)
        #expect(marks.runs.count == 29)
        #expect(marks.stops[5].ringed && marks.stops[5].filled)
        #expect(marks.stops[6].filled == false && marks.stops[6].ringed == false)
        for stop in marks.stops {
            #expect(stop.x >= 0 && stop.x + stop.size <= 220.001)
            #expect(stop.size >= 0)
        }
        for run in marks.runs {
            #expect(run.width >= 0)
        }
    }
}

private final class MutableClock: Sendable {
    private let value: Mutex<Date>

    init(_ initial: Date) { value = Mutex(initial) }
    var now: Date { value.withLock { $0 } }
    func set(_ date: Date) { value.withLock { $0 = date } }
}

private final class FakeLiveActivityClient: LiveActivityClient, Sendable {
    private struct State: Sendable {
        var activities: [RunningLiveActivity] = []
        var nextID = 0
    }

    let areActivitiesEnabled: Bool
    private let failStart: Bool
    private let state = Mutex<State>(State())

    init(enabled: Bool, failStart: Bool = false) {
        areActivitiesEnabled = enabled
        self.failStart = failStart
    }

    func running() -> [RunningLiveActivity] {
        state.withLock { $0.activities }
    }

    func start(_ train: FollowedTrain, at now: Date) throws {
        if failStart { throw URLError(.cannotOpenFile) }
        state.withLock { s in
            s.nextID += 1
            s.activities.append(RunningLiveActivity(id: "act-\(s.nextID)", train: train, status: train.status(at: now)))
        }
    }

    func update(_ activity: RunningLiveActivity, at now: Date) async {
        state.withLock { s in
            if let index = s.activities.firstIndex(where: { $0.id == activity.id }) {
                s.activities[index] = RunningLiveActivity(id: activity.id, train: activity.train, status: activity.train.status(at: now))
            }
        }
    }

    func end(_ activity: RunningLiveActivity, at now: Date?) async {
        state.withLock { s in
            s.activities.removeAll { $0.id == activity.id }
        }
    }

    func clearAll() {
        state.withLock { $0.activities.removeAll() }
    }
}
