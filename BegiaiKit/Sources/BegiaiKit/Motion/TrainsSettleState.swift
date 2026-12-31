import Foundation

/// Pure value-type state machine for map train positions, separating frame-rate `moving` state
/// from rate-limited `settled` panel state.
public struct TrainsSettleState: Sendable {
    /// Minimum real-clock interval between settled updates (caps fast playback at 4 Hz).
    public static let minimumRealSettleInterval: Duration = .milliseconds(250)
    /// Minimum simulated-time delta between settled updates (live 1× settles roughly every second).
    public static let minimumSimulatedSettleInterval: TimeInterval = 0.9

    /// Geographic viewport bounds used to decide whether any settled train is in sight.
    public struct Viewport: Equatable, Sendable {
        public let centerLatitude: Double
        public let centerLongitude: Double
        public let latitudeDelta: Double
        public let longitudeDelta: Double

        public init(centerLatitude: Double, centerLongitude: Double, latitudeDelta: Double, longitudeDelta: Double) {
            self.centerLatitude = centerLatitude
            self.centerLongitude = centerLongitude
            self.latitudeDelta = latitudeDelta
            self.longitudeDelta = longitudeDelta
        }

        /// True when `coordinate` lies inside this viewport or within half a span beyond each edge.
        public func holds(_ coordinate: Coordinate) -> Bool {
            TrainsPacing.regionHolds(
                centerLatitude: centerLatitude, centerLongitude: centerLongitude,
                latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta,
                coordinate: coordinate)
        }
    }

    // Read through `moving(for:)`, `settled(for:)`, and `chosen(for:)`, so no caller pairs these
    // trains with a timetable revision they did not come from.
    private var moving: [TrainState] = []
    private var settled: [TrainState] = []
    private var chosen: TrainState?
    private var chosenID: TrainState.ID?
    /// The timetable revision that `moving` and `settled` come from.
    public private(set) var revision: Int?
    /// The simulated time of `settled`; nil until the first settle.
    public private(set) var now: Date?
    public private(set) var cityZoom = false
    public private(set) var trainInSight = false
    public private(set) var standingStations: Set<Int> = []
    /// Constant-time digest of active line assignments in `settled`, updated once per settle.
    public private(set) var settledLineDigest = 0
    public private(set) var viewport: Viewport?
    /// The longest frame interval at which a train in sight moves no more than half a point.
    public private(set) var frame: Duration = .seconds(1)

    public init() {}

    /// Constant-time digest of active line assignments in `trains`.
    public static func lineDigest(for trains: [TrainState], in timetable: Timetable) -> Int {
        var hasher = Hasher()
        for train in trains where timetable.trips.indices.contains(train.trip) {
            hasher.combine(timetable.trips[train.trip].line)
        }
        hasher.combine(trains.count)
        return hasher.finalize()
    }

    /// Updates zoom classification, viewport bounds, frame pacing, and whether a settled train is
    /// currently in sight.
    public mutating func look(
        centerLatitude: Double,
        centerLongitude: Double,
        latitudeDelta: Double,
        longitudeDelta: Double,
        distance: Double
    ) {
        cityZoom = TrainsPacing.isCityZoom(distance: distance)
        viewport = Viewport(
            centerLatitude: centerLatitude, centerLongitude: centerLongitude,
            latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
        frame = TrainsPacing.frame(longitudeDelta: longitudeDelta, centerLatitude: centerLatitude)
        lookForTrains()
    }

    /// The trains of this frame, from the timetable of `revision`: empty on revision mismatch.
    public func moving(for revision: Int) -> [TrainState] {
        self.revision == revision ? moving : []
    }

    /// The train whose page is open, in the trains of this frame, from the timetable of
    /// `revision`: nil on revision mismatch.
    public func chosen(for revision: Int) -> TrainState? {
        self.revision == revision ? chosen : nil
    }

    /// The trains of the last settle, from the timetable of `revision`: empty on revision mismatch.
    public func settled(for revision: Int) -> [TrainState] {
        self.revision == revision ? settled : []
    }

    /// Selects a train to track across frames (or clears selection when nil) and refreshes `chosen`
    /// from the latest `moving` snapshot.
    public mutating func choose(_ id: TrainState.ID?) {
        chosenID = id
        findChosen()
    }

    /// Advances frame-rate `moving` and `chosen` trains, settling panel state when this is the
    /// first tick of a run (`realElapsedSinceLastSettle == nil`), when the timetable revision
    /// changed, or when both real-clock (>= 250 ms) and simulated-clock (>= 0.9 s) thresholds have
    /// elapsed. Returns `true` when settled.
    @discardableResult
    public mutating func update(
        engine: MotionEngine,
        revision: Int,
        at date: Date,
        realElapsedSinceLastSettle: Duration?
    ) -> Bool {
        moving = engine.trains(at: date)
        findChosen()
        // A fresh run or new timetable settles at once; fast playback caps settled updates at 4 Hz
        // while live 1× keeps settling every ~0.9 simulated seconds.
        let isFirst = realElapsedSinceLastSettle == nil
        let realElapsed = realElapsedSinceLastSettle.map { $0 >= Self.minimumRealSettleInterval } ?? true
        let simElapsed = now.map { abs(date.timeIntervalSince($0)) >= Self.minimumSimulatedSettleInterval } ?? true
        if isFirst || revision != self.revision || (realElapsed && simElapsed) {
            settle(engine: engine, revision: revision, at: date)
            return true
        }
        return false
    }

    /// Updates moving markers, chosen train, and all settled fields immediately, keeping
    /// interactive scrubber drags responsive without waiting for hysteresis thresholds.
    public mutating func snap(engine: MotionEngine, revision: Int, at date: Date) {
        moving = engine.trains(at: date)
        findChosen()
        settle(engine: engine, revision: revision, at: date)
    }

    private mutating func findChosen() {
        chosen = chosenID.flatMap { id in moving.first { $0.id == id } }
    }

    private mutating func settle(engine: MotionEngine, revision: Int, at date: Date) {
        self.revision = revision
        settled = moving
        now = date
        let digest = Self.lineDigest(for: moving, in: engine.timetable)
        if digest != settledLineDigest { settledLineDigest = digest }
        let latestStanding = Set(moving.compactMap { engine.standingStation(of: $0) })
        if latestStanding != standingStations { standingStations = latestStanding }
        lookForTrains()
    }

    private mutating func lookForTrains() {
        trainInSight = viewport.map { viewport in settled.contains { viewport.holds($0.coordinate) } } ?? false
    }
}
