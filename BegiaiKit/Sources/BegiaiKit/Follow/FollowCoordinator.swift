import Foundation
import Observation
import os

/// A running Live Activity snapshot owned by the system, represented as Sendable value data.
public struct RunningLiveActivity: Equatable, Sendable {
    public let id: String
    public let train: FollowedTrain
    public let status: FollowedTrain.Status

    public init(id: String, train: FollowedTrain, status: FollowedTrain.Status) {
        self.id = id
        self.train = train
        self.status = status
    }
}

/// System Live Activity bridge so `FollowCoordinator` can be tested headlessly without ActivityKit.
public protocol LiveActivityClient: Sendable {
    var areActivitiesEnabled: Bool { get }
    func running() -> [RunningLiveActivity]
    func start(_ train: FollowedTrain, at now: Date) throws
    func update(_ activity: RunningLiveActivity, at now: Date) async
    func end(_ activity: RunningLiveActivity, at now: Date?) async
}

/// Serialized coordinator for the followed train and its Live Activity on the Lock Screen and
/// Dynamic Island.
@MainActor
@Observable
public final class FollowCoordinator {
    /// The followed train; nil when the rider follows none.
    public private(set) var followed: FollowedTrain?
    /// True while a Live Activity shows the followed train: false when Live Activities are
    /// off for the app, or the system refused one.
    public private(set) var onLockScreen = false
    /// True after a Follow attempt could not show a Live Activity (disabled in Settings or refused).
    public private(set) var lockScreenUnavailable = false

    @ObservationIgnored private let client: any LiveActivityClient
    @ObservationIgnored private let clock: @Sendable () -> Date
    /// Serialized ActivityKit work so rapid Follow / Unfollow / Follow calls reach the system in order.
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private let log = Logger.begiai("follow")

    public init(client: any LiveActivityClient, clock: @escaping @Sendable () -> Date = { .now }) {
        self.client = client
        self.clock = clock
    }

    public func isFollowing(trip: String, day: ServiceDate) -> Bool {
        followed?.isTrain(trip: trip, day: day) ?? false
    }

    public func follow(_ train: FollowedTrain) {
        followed = train
        lockScreenUnavailable = false
        enqueue { coordinator in
            await coordinator.endAll()
            guard coordinator.followed == train else { return }
            let started = coordinator.start(train)
            coordinator.onLockScreen = started
            coordinator.lockScreenUnavailable = !started
        }
    }

    public func unfollow() {
        followed = nil
        lockScreenUnavailable = false
        enqueue { coordinator in
            await coordinator.endAll()
            if coordinator.followed == nil {
                coordinator.onLockScreen = false
            }
        }
    }

    /// Reconciles running Live Activities on launch or foreground return.
    public func review(reset: Bool = false) {
        enqueue { coordinator in
            if reset {
                coordinator.followed = nil
                coordinator.onLockScreen = false
                coordinator.lockScreenUnavailable = false
                await coordinator.endAll()
                return
            }
            let activities = coordinator.client.running()
            let now = coordinator.clock()
            let review = FollowReview(activities: activities.map(\.train), at: now)
            for index in review.ended {
                await coordinator.client.end(activities[index], at: now)
            }
            if coordinator.followed == nil, let kept = review.followed {
                coordinator.followed = kept
                coordinator.lockScreenUnavailable = false
            } else if coordinator.followed != nil, coordinator.onLockScreen, review.followed == nil {
                // The rider dismissed the Live Activity from the Lock Screen before arrival.
                coordinator.followed = nil
                coordinator.onLockScreen = false
                coordinator.lockScreenUnavailable = false
            }
            await coordinator.update(at: now)
        }
    }

    /// While the app is on screen: updates the activity at each arrival and departure, and
    /// ends it at the last stop. Returns when no train is followed any more.
    public func keepCurrent() async {
        while !Task.isCancelled, let train = followed {
            let now = clock()
            let change = train.nextChange(after: now)
            if let change {
                let wait = max(1, change.timeIntervalSince(now) + 1)
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
            }
            enqueue { coordinator in await coordinator.update(at: coordinator.clock()) }
            await work?.value
            if change == nil { return }
        }
    }

    /// Awaits all currently queued ActivityKit operations; useful in tests and clean teardown.
    public func waitForIdle() async {
        while let current = work {
            await current.value
            if work == current { break }
        }
    }

    private func enqueue(_ step: @escaping @MainActor (FollowCoordinator) async -> Void) {
        let previous = work
        work = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            await step(self)
        }
    }

    private func start(_ train: FollowedTrain) -> Bool {
        guard client.areActivitiesEnabled else {
            log.info("Live Activities are off: the train is followed in the app only")
            return false
        }
        do {
            try client.start(train, at: clock())
            return true
        } catch {
            log.error("The Live Activity did not start: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    private func update(at now: Date) async {
        for activity in client.running() {
            if activity.train.hasArrived(at: now) {
                await client.end(activity, at: now)
            } else if activity.status != activity.train.status(at: now) {
                await client.update(activity, at: now)
            }
        }
        if let train = followed, train.hasArrived(at: now) {
            followed = nil
            lockScreenUnavailable = false
        }
        onLockScreen = client.running().contains { activity in followed.map(activity.train.isSameTrain) == true }
    }

    private func endAll() async {
        for activity in client.running() {
            await client.end(activity, at: nil)
        }
    }
}
