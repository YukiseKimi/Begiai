import ActivityKit
import BegiaiKit
import Foundation
import Observation

/// The train the rider follows, and its Live Activity on the Lock Screen and in the Dynamic
/// Island. Delegates state transitions to `BegiaiKit.FollowCoordinator` backed by ActivityKit.
@Observable
final class TrainFollower {
    private let coordinator: FollowCoordinator

    init() {
        coordinator = FollowCoordinator(client: ActivityKitClient())
    }

    var followed: FollowedTrain? { coordinator.followed }
    var onLockScreen: Bool { coordinator.onLockScreen }
    var lockScreenUnavailable: Bool { coordinator.lockScreenUnavailable }

    func isFollowing(trip: String, day: ServiceDate) -> Bool {
        coordinator.isFollowing(trip: trip, day: day)
    }

    func follow(_ train: FollowedTrain) {
        coordinator.follow(train)
    }

    func unfollow() {
        coordinator.unfollow()
    }

    func review(reset: Bool = false) {
        coordinator.review(reset: reset)
    }

    func keepCurrent() async {
        await coordinator.keepCurrent()
    }
}

/// The app's calls to ActivityKit. Its `Activity` is not Sendable, so these calls find each
/// activity again by its id off the main actor, and the coordinator holds only Sendable copies.
nonisolated private struct ActivityKitClient: LiveActivityClient {
    var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func running() -> [RunningLiveActivity] {
        Activity<FollowedTrain>.activities
            .filter { $0.activityState == .active || $0.activityState == .stale }
            .map { RunningLiveActivity(id: $0.id, train: $0.attributes, status: $0.content.state) }
    }

    func start(_ train: FollowedTrain, at now: Date) throws {
        _ = try Activity.request(
            attributes: train, content: ActivityContent(state: train.status(at: now), staleDate: train.staleDate),
            pushType: nil)
    }

    @concurrent
    func update(_ running: RunningLiveActivity, at now: Date) async {
        let content = ActivityContent(state: running.train.status(at: now), staleDate: running.train.staleDate)
        await activity(running.id)?.update(content)
    }

    @concurrent
    func end(_ running: RunningLiveActivity, at now: Date?) async {
        let dismissal = now.flatMap(running.train.dismissal)
        let content = now.map { ActivityContent(state: running.train.status(at: $0), staleDate: nil) }
        await activity(running.id)?.end(content, dismissalPolicy: dismissal.map { .after($0) } ?? .immediate)
    }

    private func activity(_ id: String) -> Activity<FollowedTrain>? {
        Activity<FollowedTrain>.activities.first { $0.id == id }
    }
}
