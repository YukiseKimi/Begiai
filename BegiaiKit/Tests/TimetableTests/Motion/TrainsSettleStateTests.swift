import BegiaiKitTestSupport
import Foundation
import Testing

@testable import BegiaiKit

@Suite("Trains settle state", .sealed, .timeLimit(.minutes(1)))
struct TrainsSettleStateTests {
    private let engine = MotionEngine(timetable: FourStations.timetable)
    private let zero = FourStations.day.timetableZero

    private func time(_ hours: Int, _ minutes: Int, _ seconds: Double = 0) -> Date {
        zero.addingTimeInterval(Double(hours * 3600 + minutes * 60) + seconds)
    }

    @Test func revisionIsolationGuardsMovingSettledAndChosen() throws {
        var state = TrainsSettleState()
        let stoppingID = TrainState.ID(trip: 0, day: FourStations.day)
        state.choose(stoppingID)

        #expect(state.revision == nil)
        #expect(state.now == nil)
        #expect(state.moving(for: 1).isEmpty)
        #expect(state.settled(for: 1).isEmpty)
        #expect(state.chosen(for: 1) == nil)

        let t0 = time(8, 5)
        let firstSettled = state.update(engine: engine, revision: 1, at: t0, realElapsedSinceLastSettle: nil)
        #expect(firstSettled)
        #expect(state.revision == 1)
        #expect(state.now == t0)
        #expect(state.moving(for: 1).count == 2)
        #expect(state.settled(for: 1).count == 2)
        #expect(try #require(state.chosen(for: 1)).id == stoppingID)

        // Mismatched revision never leaks stale trains or chosen selection.
        #expect(state.moving(for: 2).isEmpty)
        #expect(state.settled(for: 2).isEmpty)
        #expect(state.chosen(for: 2) == nil)

        // Switching to a new revision settles immediately even below both real and sim thresholds.
        let t1 = time(8, 5, 0.1)
        let switchedSettled = state.update(engine: engine, revision: 2, at: t1, realElapsedSinceLastSettle: .milliseconds(10))
        #expect(switchedSettled)
        #expect(state.revision == 2)
        #expect(state.now == t1)
        #expect(state.moving(for: 1).isEmpty)
        #expect(state.settled(for: 1).isEmpty)
        #expect(state.chosen(for: 1) == nil)
        #expect(state.moving(for: 2).count == 2)
        #expect(state.settled(for: 2).count == 2)
        #expect(try #require(state.chosen(for: 2)).id == stoppingID)
    }

    @Test func firstSettleAndDualHysteresisThresholds() throws {
        var state = TrainsSettleState()
        let t0 = time(8, 5, 0)
        let didFirstSettle = state.update(engine: engine, revision: 1, at: t0, realElapsedSinceLastSettle: nil)
        #expect(didFirstSettle)
        let initialSettled = state.settled(for: 1)
        let initialMetres = try #require(initialSettled.first { $0.trip == 0 }).metres

        // Real elapsed >= 250 ms, but simulated delta < 0.9 s -> moving advances, settled holds.
        let tShortSim = time(8, 5, 0.89)
        let settledShortSim = state.update(engine: engine, revision: 1, at: tShortSim, realElapsedSinceLastSettle: .milliseconds(500))
        #expect(!settledShortSim)
        #expect(state.now == t0)
        #expect(state.settled(for: 1) == initialSettled)
        let movedMetres = try #require(state.moving(for: 1).first { $0.trip == 0 }).metres
        #expect(movedMetres > initialMetres)

        // Simulated delta >= 0.9 s, but real elapsed < 250 ms -> moving advances, settled still holds.
        let tLargeSim = time(8, 5, 5.0)
        let settledShortReal = state.update(engine: engine, revision: 1, at: tLargeSim, realElapsedSinceLastSettle: .milliseconds(249))
        #expect(!settledShortReal)
        #expect(state.now == t0)
        #expect(state.settled(for: 1) == initialSettled)

        // Both thresholds satisfied (>= 250 ms real and >= 0.9 s sim) -> settles.
        let tMet = time(8, 5, 0.91)
        let settledMet = state.update(engine: engine, revision: 1, at: tMet, realElapsedSinceLastSettle: .milliseconds(250))
        #expect(settledMet)
        #expect(state.now == tMet)
        #expect(state.settled(for: 1) == state.moving(for: 1))

        // Backward simulated jump of >= 0.9 s with >= 250 ms real elapsed also settles.
        let tBackward = time(8, 4, 59.0)
        let settledBackward = state.update(engine: engine, revision: 1, at: tBackward, realElapsedSinceLastSettle: .milliseconds(250))
        #expect(settledBackward)
        #expect(state.now == tBackward)
    }

    @Test func fastPlaybackCapsSettledUpdatesAtFourHzWhileLiveSettlesNearOneHz() {
        // 30x playback at 30 FPS over 1.0 real second (30 simulated seconds):
        // real step = 33.33 ms, sim step = 1.0 s -> settles only once real elapsed reaches >= 250 ms.
        var fastState = TrainsSettleState()
        let frameReal = Duration.nanoseconds(33_333_333)
        var fastSettleCount = 0
        var lastSettleFrame: Int?
        for frame in 0..<30 {
            let simDate = time(8, 5, Double(frame))
            let realElapsed = lastSettleFrame.map { frameReal * (frame - $0) }
            if fastState.update(engine: engine, revision: 1, at: simDate, realElapsedSinceLastSettle: realElapsed) {
                fastSettleCount += 1
                lastSettleFrame = frame
            }
        }
        // Frame 0 (initial), 8 (266 ms), 16 (533 ms), 24 (800 ms) -> 4 settles in 1 s (<= 4 Hz).
        #expect(fastSettleCount == 4)

        // Live 1x playback at 30 FPS over 2.0 real seconds (2.0 simulated seconds):
        // real step = 33.33 ms, sim step = 1/30 s -> settles roughly every 0.9 s, never at 4 Hz.
        var liveState = TrainsSettleState()
        var liveSettleFrames: [Int] = []
        var lastLiveFrame: Int?
        for frame in 0..<60 {
            let simDate = time(8, 5, Double(frame) / 30.0)
            let realElapsed = lastLiveFrame.map { frameReal * (frame - $0) }
            if liveState.update(engine: engine, revision: 1, at: simDate, realElapsedSinceLastSettle: realElapsed) {
                liveSettleFrames.append(frame)
                lastLiveFrame = frame
            }
        }
        #expect(liveSettleFrames.count == 3)
        #expect(liveSettleFrames[0] == 0)
        #expect(liveSettleFrames[1] >= 27 && liveSettleFrames[1] <= 28)
        #expect(liveSettleFrames[2] >= 54 && liveSettleFrames[2] <= 56)
    }

    @Test func snapSettlesImmediatelyRegardlessOfThresholds() throws {
        var state = TrainsSettleState()
        let stoppingID = TrainState.ID(trip: 0, day: FourStations.day)
        state.choose(stoppingID)
        state.look(centerLatitude: 55.0, centerLongitude: 24.4, latitudeDelta: 0.2, longitudeDelta: 0.2, distance: 40_000)

        let t0 = time(8, 5, 0)
        let didSettle = state.update(engine: engine, revision: 1, at: t0, realElapsedSinceLastSettle: nil)
        #expect(didSettle)

        // Scrubbing by 0.2 s (below 0.9 s threshold) still settles everything immediately via snap.
        let tSnap = time(8, 5, 0.2)
        state.snap(engine: engine, revision: 1, at: tSnap)
        #expect(state.now == tSnap)
        #expect(state.settled(for: 1) == state.moving(for: 1))
        #expect(try #require(state.chosen(for: 1)).metres > (engine.trains(at: t0).first { $0.trip == 0 }?.metres ?? .infinity))

        // Snapping directly to a dwell window updates standingStations and trainInSight immediately.
        let tDwell = time(8, 10, 30)
        state.snap(engine: engine, revision: 1, at: tDwell)
        #expect(state.now == tDwell)
        #expect(state.standingStations == [1])
        #expect(state.trainInSight)
    }

    @Test func chooseTracksSelectedTrainAcrossFramesAndClearsOnArrival() throws {
        var state = TrainsSettleState()
        let stoppingID = TrainState.ID(trip: 0, day: FourStations.day)
        let shortID = TrainState.ID(trip: 2, day: FourStations.day)

        let initialSettled = state.update(engine: engine, revision: 1, at: time(8, 5, 0), realElapsedSinceLastSettle: nil)
        #expect(initialSettled)
        #expect(state.chosen(for: 1) == nil)

        // Choosing immediately resolves from current moving trains.
        state.choose(shortID)
        let initialShort = try #require(state.chosen(for: 1))
        #expect(initialShort.id == shortID)

        // Non-settling frame still advances chosen along with moving.
        let midSettled = state.update(engine: engine, revision: 1, at: time(8, 5, 0.5), realElapsedSinceLastSettle: .milliseconds(500))
        #expect(!midSettled)
        let movedShort = try #require(state.chosen(for: 1))
        #expect(movedShort.metres > initialShort.metres)
        #expect(state.settled(for: 1).first { $0.id == shortID }?.metres == initialShort.metres)

        // Switching selection and clearing selection both take effect immediately.
        state.choose(stoppingID)
        #expect(try #require(state.chosen(for: 1)).id == stoppingID)
        state.choose(nil)
        #expect(state.chosen(for: 1) == nil)

        // Once the short trip arrives (08:10), selecting it yields nil.
        state.choose(shortID)
        state.snap(engine: engine, revision: 1, at: time(8, 11, 0))
        #expect(state.chosen(for: 1) == nil)
    }

    @Test func standingStationsAndLineDigestReflectActiveLineAssignments() {
        var state = TrainsSettleState()

        // 08:05: trip 0 (line 0) and trip 2 (line 1) both running -> no standing stations.
        state.snap(engine: engine, revision: 1, at: time(8, 5, 0))
        #expect(state.standingStations.isEmpty)
        let twoLineDigest = state.settledLineDigest
        #expect(twoLineDigest == TrainsSettleState.lineDigest(for: state.settled(for: 1), in: engine.timetable))

        // 08:10:30: trip 0 (line 0) stands at station 1 (A); trip 2 (line 1) has arrived.
        state.snap(engine: engine, revision: 1, at: time(8, 10, 30))
        #expect(state.standingStations == [1])
        let oneLineDigest = state.settledLineDigest
        #expect(oneLineDigest != twoLineDigest)
        #expect(oneLineDigest == TrainsSettleState.lineDigest(for: state.settled(for: 1), in: engine.timetable))

        // 08:15: trip 0 (line 0) is running again -> standingStations clears, but active line
        // assignments are unchanged so settledLineDigest stays identical.
        state.snap(engine: engine, revision: 1, at: time(8, 15, 0))
        #expect(state.standingStations.isEmpty)
        #expect(state.settledLineDigest == oneLineDigest)

        // Out-of-bounds trip indices in lineDigest are ignored safely without crashing.
        let outOfBoundsTrain = TrainState(
            trip: 999, day: FourStations.day, phase: .running, metres: 0,
            coordinate: Coordinate(latitude: 55, longitude: 24), heading: 90, speed: 10, lastStop: 0, nextStop: 1)
        let digestWithBogus = TrainsSettleState.lineDigest(
            for: state.settled(for: 1) + [outOfBoundsTrain], in: engine.timetable)
        #expect(digestWithBogus != oneLineDigest)
    }

    @Test func lookUpdatesZoomFrameAndTrainInSightBeforeAndAfterSettle() throws {
        var state = TrainsSettleState()

        // Settled trains with no viewport yet -> trainInSight remains false.
        state.snap(engine: engine, revision: 1, at: time(9, 5, 0))
        let express = try #require(state.settled(for: 1).first)
        #expect(!state.trainInSight)

        // Looking far away from the train keeps trainInSight false and updates cityZoom/frame.
        state.look(centerLatitude: 55.0, centerLongitude: 20.0, latitudeDelta: 0.2, longitudeDelta: 0.2, distance: 120_000)
        #expect(!state.cityZoom)
        #expect(state.frame == TrainsPacing.frame(longitudeDelta: 0.2, centerLatitude: 55.0))
        #expect(!state.trainInSight)

        // Looking onto the train's coordinate flips trainInSight immediately without another settle.
        state.look(
            centerLatitude: express.coordinate.latitude, centerLongitude: express.coordinate.longitude,
            latitudeDelta: 0.1, longitudeDelta: 0.1, distance: 30_000)
        #expect(state.cityZoom)
        #expect(state.frame == TrainsPacing.frame(longitudeDelta: 0.1, centerLatitude: express.coordinate.latitude))
        #expect(state.trainInSight)

        // Settling to a night time with no trains flips trainInSight back to false.
        state.snap(engine: engine, revision: 1, at: time(7, 0, 0))
        #expect(state.settled(for: 1).isEmpty)
        #expect(!state.trainInSight)
    }
}
