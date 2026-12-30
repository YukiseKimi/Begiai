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

    /// The frame intervals the map can use, shortest first.
    private static let frames = TrainsPacing.frames

    // Read through `moving(for:)` and `settled(for:)`, so no view pairs these trains with a
    // timetable they did not come from.
    private var moving: [TrainState] = []
    private var settled: [TrainState] = []
    /// The train whose page is open, in `moving`: found once each frame, so the map's camera
    /// keys on its place without a search of the trains.
    private var chosen: TrainState?
    private var chosenID: TrainState.ID?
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
        cityZoom = TrainsPacing.isCityZoom(distance: distance)
        self.region = region
        frame = TrainsPacing.frame(longitudeDelta: region.span.longitudeDelta, centerLatitude: region.center.latitude)
        lookForTrains()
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
        chosenID = id
        findChosen()
    }

    private func findChosen() {
        chosen = chosenID.flatMap { id in moving.first { $0.id == id } }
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
            if update(engine: engine, revision: revision, at: time.now, tick: tick, lastSettled: lastSettled) {
                lastSettled = tick
            }
            guard let interval = pace.interval else { return }
            next = max(next.advanced(by: interval), clock.now)
            try? await clock.sleep(until: next)
        } while !Task.isCancelled
    }

    /// Updates moving markers, settled trains, clock, standing stations, and sight immediately
    /// without restarting the async update loop, keeping interactive scrubber drags smooth.
    func snap(engine: MotionEngine, revision: Int, at date: Date) {
        moving = engine.trains(at: date)
        findChosen()
        settle(engine: engine, revision: revision, at: date)
    }

    @discardableResult
    private func update(
        engine: MotionEngine,
        revision: Int,
        at date: Date,
        tick: ContinuousClock.Instant,
        lastSettled: ContinuousClock.Instant?
    ) -> Bool {
        moving = engine.trains(at: date)
        findChosen()
        // A fresh run or new timetable settles at once; fast playback caps settled updates at 4 Hz
        // while live 1× keeps settling every ~0.9 simulated seconds.
        let isFirst = lastSettled == nil
        let realElapsed = lastSettled.map { tick - $0 >= .milliseconds(250) } ?? true
        let simElapsed = now.map { abs(date.timeIntervalSince($0)) >= 0.9 } ?? true
        if isFirst || revision != self.revision || (realElapsed && simElapsed) {
            settle(engine: engine, revision: revision, at: date)
            return true
        }
        return false
    }

    private func settle(engine: MotionEngine, revision: Int, at date: Date) {
        self.revision = revision
        settled = moving
        now = date
        var hasher = Hasher()
        for train in moving where engine.timetable.trips.indices.contains(train.trip) {
            hasher.combine(engine.timetable.trips[train.trip].line)
        }
        hasher.combine(moving.count)
        let digest = hasher.finalize()
        if digest != settledLineDigest { settledLineDigest = digest }
        let latestStanding = Set(moving.compactMap { engine.standingStation(of: $0) })
        if latestStanding != standingStations { standingStations = latestStanding }
        lookForTrains()
    }

    private func lookForTrains() {
        trainInSight = region.map { region in settled.contains { region.holds($0.coordinate) } } ?? false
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
