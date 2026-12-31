import BegiaiKit
import Foundation
import MapKit
import Observation

/// The running trains, kept at two speeds: the map markers read `moving`, which changes each
/// frame; the panel reads `settled`, which changes once a second.
@MainActor
@Observable
final class TrainsModel {
    enum Pace: Hashable {
        /// An update after each interval.
        case every(Duration)
        /// One update, then no more: a pinned clock, or the app not on screen.
        case still

        var interval: Duration? {
            switch self {
            case .every(let interval): interval
            case .still: nil
            }
        }
    }

    @ObservationIgnored private var state = TrainsSettleState()

    // Read through `moving(for:)`, `settled(for:)`, and `chosen(for:)`, so no view pairs these
    // trains with a timetable they did not come from, while keeping per-property `@Observable`
    // granularity between frame-rate and settle-rate updates.
    private var moving: [TrainState] = []
    private var settled: [TrainState] = []
    /// The train whose page is open, in `moving`: found once each frame, so the map's camera
    /// keys on its place without a search of the trains.
    private var chosen: TrainState?
    /// The store revision of the timetable that `moving` and `settled` come from: their trip
    /// numbers index that timetable and no other.
    private var revision: Int?
    /// The time of `settled`; nil until the first update.
    private(set) var now: Date?
    private(set) var cityZoom = false
    private(set) var trainInSight = false
    private(set) var standingStations: Set<Int> = []
    /// Constant-time digest of active line assignments in `settled`, updated once per settle.
    private(set) var settledLineDigest = 0
    private(set) var region: MKCoordinateRegion?
    /// The longest frame at which a train in sight moves no more than half a point each frame.
    private(set) var frame = Duration.seconds(1)

    func look(at region: MKCoordinateRegion, distance: Double) {
        state.look(
            centerLatitude: region.center.latitude, centerLongitude: region.center.longitude,
            latitudeDelta: region.span.latitudeDelta, longitudeDelta: region.span.longitudeDelta,
            distance: distance)
        self.region = region
        if cityZoom != state.cityZoom { cityZoom = state.cityZoom }
        if frame != state.frame { frame = state.frame }
        if trainInSight != state.trainInSight { trainInSight = state.trainInSight }
    }

    /// The trains of this frame, from the timetable of `revision`: none until the trains of a
    /// newly shown timetable are worked out.
    func moving(for revision: Int) -> [TrainState] {
        self.revision == revision ? moving : []
    }

    /// The train whose page is open, in the trains of this frame, from the timetable of
    /// `revision`.
    func chosen(for revision: Int) -> TrainState? {
        self.revision == revision ? chosen : nil
    }

    /// Opens the page of this train, or of none: from now on each frame finds it.
    func choose(_ id: TrainState.ID?) {
        state.choose(id)
        let updatedChosen = state.revision.flatMap { state.chosen(for: $0) }
        if chosen != updatedChosen { chosen = updatedChosen }
    }

    /// The trains of this second, from the timetable of `revision`: none until the trains of a
    /// newly shown timetable are worked out.
    func settled(for revision: Int) -> [TrainState] {
        self.revision == revision ? settled : []
    }

    func run(engine: MotionEngine, revision: Int, time: any TimeSource, pace: Pace) async {
        let clock = ContinuousClock()
        var next = clock.now
        var lastSettled: ContinuousClock.Instant?
        repeat {
            let tick = clock.now
            let elapsed = lastSettled.map { tick - $0 }
            let didSettle = state.update(
                engine: engine, revision: revision, at: time.now, realElapsedSinceLastSettle: elapsed)
            syncFrame(revision: revision, settled: didSettle)
            if didSettle { lastSettled = tick }
            guard let interval = pace.interval else { return }
            next = max(next.advanced(by: interval), clock.now)
            try? await clock.sleep(until: next)
        } while !Task.isCancelled
    }

    /// Updates moving markers, settled trains, clock, standing stations, and sight immediately
    /// without restarting the async update loop, keeping interactive scrubber drags smooth.
    func snap(engine: MotionEngine, revision: Int, at date: Date) {
        state.snap(engine: engine, revision: revision, at: date)
        syncFrame(revision: revision, settled: true)
    }

    private func syncFrame(revision: Int, settled didSettle: Bool) {
        let updatedMoving = state.moving(for: revision)
        if moving != updatedMoving { moving = updatedMoving }
        let updatedChosen = state.chosen(for: revision)
        if chosen != updatedChosen { chosen = updatedChosen }
        guard didSettle else { return }
        if self.revision != state.revision { self.revision = state.revision }
        let updatedSettled = state.settled(for: revision)
        if settled != updatedSettled { settled = updatedSettled }
        now = state.now
        if settledLineDigest != state.settledLineDigest { settledLineDigest = state.settledLineDigest }
        if standingStations != state.standingStations { standingStations = state.standingStations }
        if trainInSight != state.trainInSight { trainInSight = state.trainInSight }
    }
}

extension MKCoordinateRegion {
    /// True when the coordinate is in this region or within half a span beyond each edge.
    func holds(_ coordinate: Coordinate) -> Bool {
        TrainsPacing.regionHolds(
            centerLatitude: center.latitude, centerLongitude: center.longitude,
            latitudeDelta: span.latitudeDelta, longitudeDelta: span.longitudeDelta,
            coordinate: coordinate)
    }
}
