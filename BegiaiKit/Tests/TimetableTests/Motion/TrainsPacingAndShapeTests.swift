import CoreGraphics
import Foundation
import Testing

@testable import BegiaiKit
@testable import BegiaiKitTestSupport

@Suite("Trains pacing and geometry", .sealed, .timeLimit(.minutes(1)))
struct TrainsPacingAndShapeTests {
    @Test(arguments: [
        (0.0, 55.0, TrainsPacing.frames[0]),
        (0.02, 55.0, TrainsPacing.frames[0]),
        (0.2, 55.0, TrainsPacing.frames[3]),
        (5.0, 55.0, TrainsPacing.frames[5]),
        (0.5, 89.9, TrainsPacing.frames[0]),
    ])
    func framePacingSelectsExpectedBucket(delta: Double, latitude: Double, expected: Duration) {
        #expect(TrainsPacing.frame(longitudeDelta: delta, centerLatitude: latitude) == expected)
    }

    @Test func cityZoomAndRegionHoldsBoundaries() {
        #expect(TrainsPacing.isCityZoom(distance: 79_999))
        #expect(!TrainsPacing.isCityZoom(distance: 80_000))
        let inside = Coordinate(latitude: 54.7, longitude: 25.3)
        let outside = Coordinate(latitude: 56.0, longitude: 25.3)
        #expect(
            TrainsPacing.regionHolds(
                centerLatitude: 54.7, centerLongitude: 25.3, latitudeDelta: 0.5, longitudeDelta: 0.5, coordinate: inside))
        #expect(
            !TrainsPacing.regionHolds(
                centerLatitude: 54.7, centerLongitude: 25.3, latitudeDelta: 0.5, longitudeDelta: 0.5, coordinate: outside))
    }

    @Test func shapePointHandlesDegenerateClampingAndDuplicatePoints() throws {
        #expect(Shape(points: []).point(atMetres: 0) == nil)
        #expect(Shape(points: [ShapePoint(coordinate: Coordinate(latitude: 55, longitude: 25), metres: 0)]).point(atMetres: 0) == nil)

        let a = Coordinate(latitude: 55.0, longitude: 25.0)
        let b = Coordinate(latitude: 55.0, longitude: 25.1)
        let shape = Shape(points: [
            ShapePoint(coordinate: a, metres: 0),
            ShapePoint(coordinate: a, metres: 0),
            ShapePoint(coordinate: b, metres: 6_380),
        ])
        let clampedLow = try #require(shape.point(atMetres: -100))
        #expect(clampedLow.coordinate == a)
        #expect(abs(clampedLow.heading - 90) < 1)

        let clampedHigh = try #require(shape.point(atMetres: 10_000))
        #expect(clampedHigh.coordinate == b)
        #expect(abs(clampedHigh.heading - 90) < 1)
    }

    @Test func speedProfileHandlesEdgeInputsAndReportsSpeed() {
        #expect(SpeedProfile.distance(length: 0, duration: 100, elapsed: 50) == (0, 0))
        #expect(SpeedProfile.distance(length: 1000, duration: 0, elapsed: 10) == (1000, 0))
        #expect(SpeedProfile.distance(length: 1000, duration: 100, elapsed: -5) == (0, 0))
        #expect(SpeedProfile.distance(length: 1000, duration: 100, elapsed: 120) == (1000, 0))
        let mid = SpeedProfile.distance(length: 10_000, duration: 600, elapsed: 300)
        #expect(mid.metres > 4_800 && mid.metres < 5_100)
        #expect(mid.speed > 16)
        // Triangular fallback when discriminant < 0 is symmetric at the midpoint.
        let triangle = SpeedProfile.distance(length: 100_000, duration: 100, elapsed: 50)
        #expect(abs(triangle.metres - 50_000) < 1)
        #expect(triangle.speed > 0)
    }

    @Test func labelPlacerAnchorAndBlockedPreferredFallback() {
        let gaps = LabelPlacer.Gaps(horizontal: 20, vertical: 15)
        let zeroAnchor = LabelPlacer.anchor(of: .zero, on: .right, gaps: gaps)
        #expect(zeroAnchor.x == -20 && zeroAnchor.y == 0.5)
        #expect(LabelPlacer.anchor(of: CGSize(width: 40, height: 10), on: .left, gaps: gaps) == CGPoint(x: 1.5, y: 0.5))
        #expect(LabelPlacer.anchor(of: CGSize(width: 40, height: 10), on: .below, gaps: gaps) == CGPoint(x: 0.5, y: -1.5))
        #expect(LabelPlacer.anchor(of: CGSize(width: 40, height: 10), on: .above, gaps: gaps) == CGPoint(x: 0.5, y: 2.5))

        // Preferred side (.right) is blocked by an obstacle, so placer falls back to .left.
        let obstacle = CGRect(x: 115, y: 90, width: 80, height: 30)
        let placed = LabelPlacer.place(
            [LabelPlacer.Label(centre: CGPoint(x: 100, y: 100), size: CGSize(width: 50, height: 16), preferred: .right)],
            gaps: gaps, obstacles: [obstacle])
        #expect(placed == [.left])
    }

    @Test func batchedTrackStripesOffsetsMatchSingleOffsetsAndHandleHairpin() {
        let path = [
            Coordinate(latitude: 54.7, longitude: 25.0),
            Coordinate(latitude: 54.7, longitude: 25.1),
            Coordinate(latitude: 54.7, longitude: 25.0),
        ]
        let distances = [-10.0, 0.0, 10.0]
        let batched = path.offsets(by: distances)
        for (index, metres) in distances.enumerated() {
            #expect(batched[index] == path.offset(by: metres))
        }
    }

    @Test func staleTripIDDoesNotCrashMotionEngine() {
        let engine = MotionEngine(timetable: FourStations.timetable)
        let stale = TrainState.ID(trip: 999, day: ServiceDate(year: 2026, month: 11, day: 17))
        #expect(engine.train(stale, at: SealedWorld.day) == nil)
    }
}
