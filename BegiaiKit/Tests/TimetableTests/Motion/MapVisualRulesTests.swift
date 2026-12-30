import BegiaiKit
import BegiaiKitTestSupport
import Foundation
import Testing

@Suite("Map visual rules", .sealed, .timeLimit(.minutes(1)))
struct MapVisualRulesTests {
    private static func twoLineTimetable() -> Timetable {
        let stations = [
            Station(name: "Vilnius", coordinate: Coordinate(latitude: 54.67, longitude: 25.28)),
            Station(name: "Lentvaris", coordinate: Coordinate(latitude: 54.64, longitude: 25.05)),
            Station(name: "Kaunas", coordinate: Coordinate(latitude: 54.89, longitude: 23.93)),
            Station(name: "Trakai", coordinate: Coordinate(latitude: 54.63, longitude: 24.94)),
        ]
        let lines = [
            Line(name: "Vilnius – Kaunas", ends: [0, 2], international: false),
            Line(name: "Vilnius – Trakai", ends: [0, 3], international: false),
        ]
        let shape = Shape(points: [
            ShapePoint(coordinate: stations[0].coordinate, metres: 0),
            ShapePoint(coordinate: stations[2].coordinate, metres: 100_000),
        ])
        let service = Service(weekdays: "1111111", start: 20_260_101, end: 20_261_231, added: [], removed: [])
        let trips = [
            Trip(
                id: "t0", code: "101", line: 0, shape: 0, service: 0,
                stops: [
                    TripStop(station: 0, arrival: 28_800, departure: 28_800, metres: 0),
                    TripStop(station: 1, arrival: 29_700, departure: 29_760, metres: 18_000),
                    TripStop(station: 2, arrival: 32_400, departure: 32_400, metres: 100_000),
                ]),
            Trip(
                id: "t1", code: "201", line: 1, shape: 0, service: 0,
                stops: [
                    TripStop(station: 0, arrival: 30_000, departure: 30_000, metres: 0),
                    TripStop(station: 1, arrival: 30_900, departure: 30_960, metres: 18_000),
                    TripStop(station: 3, arrival: 31_800, departure: 31_800, metres: 27_000),
                ]),
        ]
        return Timetable(
            feedDate: 20_261_119, stations: stations, lines: lines, shapes: [shape], trips: trips, services: [service])
    }

    @Test func casingWidthFramesSingleAndSharedCorridorsAndExpandsForHighContrast() {
        #expect(TrackStripes.casingWidth(lineCount: 0) == 0)
        #expect(TrackStripes.casingWidth(lineCount: 1) == 5.0)
        #expect(TrackStripes.casingWidth(lineCount: 1, highContrast: true) == 6.0)

        // Shared corridors must strictly frame the outermost stripe edges with equal border on both sides.
        for count in [2, 3, 5] {
            let offsets = TrackStripes.offsets(count: count)
            let span = (offsets.last! - offsets.first!) + TrackStripes.sharedStripeWidth
            #expect(abs(TrackStripes.casingWidth(lineCount: count) - (span + 2.0)) < 1e-9)
            #expect(abs(TrackStripes.casingWidth(lineCount: count, highContrast: true) - (span + 3.0)) < 1e-9)
        }
    }

    @Test func focusResolvesTrainLineAndInterchangeStationLines() {
        let timetable = Self.twoLineTimetable()

        #expect(MapFocus.activeLines(forTrainTrip: 0, in: timetable) == [0])
        #expect(MapFocus.activeLines(forTrainTrip: 1, in: timetable) == [1])
        #expect(MapFocus.activeLines(forTrainTrip: 99, in: timetable).isEmpty)

        // Lentvaris (station 1) is an interchange served by both lines; Kaunas (2) only by line 0.
        #expect(MapFocus.activeLines(forStation: 1, in: timetable) == [0, 1])
        #expect(MapFocus.activeLines(forStation: 2, in: timetable) == [0])
        #expect(MapFocus.activeLines(forStation: 3, in: timetable) == [1])
        #expect(MapFocus.activeLines(forStation: 99, in: timetable).isEmpty)

        #expect(MapFocus.isTrackHighlighted(lines: [0, 1], activeLines: nil))
        #expect(MapFocus.isTrackHighlighted(lines: [0, 1], activeLines: [1]))
        #expect(!MapFocus.isTrackHighlighted(lines: [0], activeLines: [1]))
        #expect(MapFocus.isLineHighlighted(0, activeLines: nil))
        #expect(MapFocus.isLineHighlighted(1, activeLines: [1]))
        #expect(!MapFocus.isLineHighlighted(0, activeLines: [1]))
    }

    @Test func perspectiveTogglesPitchAndCapsEntryDistance() {
        #expect(!MapPerspective.is3D(pitch: 0))
        #expect(!MapPerspective.is3D(pitch: 5))
        #expect(MapPerspective.is3D(pitch: 5.1))
        #expect(MapPerspective.toggledPitch(from: 0) == MapPerspective.tiltedPitch)
        #expect(MapPerspective.toggledPitch(from: 45) == MapPerspective.flatPitch)
        #expect(MapPerspective.targetDistance(whenEntering3D: 400_000) == MapPerspective.maxTiltedDistance)
        #expect(MapPerspective.targetDistance(whenEntering3D: 18_000) == 18_000)
    }

    @Test func mapAppearancePersistsStableKeysAndFallsBackToSystem() {
        #expect(MapAppearance.storageKey == "display.mapAppearance")
        #expect(MapAppearance.allCases == [.system, .light, .dark])
        #expect(MapAppearance.resolved(from: "system") == .system)
        #expect(MapAppearance.resolved(from: "light") == .light)
        #expect(MapAppearance.resolved(from: "dark") == .dark)
        #expect(MapAppearance.resolved(from: nil) == .system)
        #expect(MapAppearance.resolved(from: "sepia") == .system)
    }

    @Test func vilniusClockFormats24HourAcrossWinterSummerAndDST() throws {
        // Winter (EET, UTC+2): 15:55 UTC -> 17:55 Vilnius (the sealed daytime clock).
        #expect(Vilnius.clockText(for: SealedWorld.day) == "17:55")

        // Summer (EEST, UTC+3): 15:55 UTC -> 18:55 Vilnius.
        let summer = try #require(
            Calendar(identifier: .gregorian).date(
                from: DateComponents(timeZone: .gmt, year: 2026, month: 7, day: 15, hour: 15, minute: 55)))
        #expect(Vilnius.clockText(for: summer) == "18:55")

        // Midnight in Vilnius (22:00 UTC in winter -> 00:00 EET).
        let midnight = try #require(
            Calendar(identifier: .gregorian).date(
                from: DateComponents(timeZone: .gmt, year: 2026, month: 11, day: 17, hour: 22, minute: 0)))
        #expect(Vilnius.clockText(for: midnight) == "00:00")

        // Spring-forward DST (2026-03-29): 00:59 UTC is 02:59 EET, 01:00 UTC jumps to 04:00 EEST.
        let beforeSpring = try #require(
            Calendar(identifier: .gregorian).date(
                from: DateComponents(timeZone: .gmt, year: 2026, month: 3, day: 29, hour: 0, minute: 59)))
        let afterSpring = try #require(
            Calendar(identifier: .gregorian).date(
                from: DateComponents(timeZone: .gmt, year: 2026, month: 3, day: 29, hour: 1, minute: 0)))
        #expect(Vilnius.clockText(for: beforeSpring) == "02:59")
        #expect(Vilnius.clockText(for: afterSpring) == "04:00")

        // Fall-back DST (2026-10-25): 00:59 UTC is 03:59 EEST, 01:00 UTC falls back to 03:00 EET.
        let beforeFall = try #require(
            Calendar(identifier: .gregorian).date(
                from: DateComponents(timeZone: .gmt, year: 2026, month: 10, day: 25, hour: 0, minute: 59)))
        let afterFall = try #require(
            Calendar(identifier: .gregorian).date(
                from: DateComponents(timeZone: .gmt, year: 2026, month: 10, day: 25, hour: 1, minute: 0)))
        #expect(Vilnius.clockText(for: beforeFall) == "03:59")
        #expect(Vilnius.clockText(for: afterFall) == "03:00")
    }

    @Test(arguments: Array(stride(from: 0, to: 24 * 60, by: 37)))
    func vilniusClockAlwaysMatchesCalendarHourAndMinute(minuteOfDay: Int) throws {
        // Test across both winter and summer dates at every sampled offset.
        for month in [1, 7] {
            let base = try #require(
                Calendar(identifier: .gregorian).date(
                    from: DateComponents(timeZone: .gmt, year: 2026, month: month, day: 15, hour: 0, minute: 0)))
            let instant = base.addingTimeInterval(TimeInterval(minuteOfDay * 60))
            let text = Vilnius.clockText(for: instant)
            let parts = Vilnius.calendar.dateComponents([.hour, .minute], from: instant)
            let hour = try #require(parts.hour)
            let minute = try #require(parts.minute)
            let expected = "\(hour < 10 ? "0" : "")\(hour):\(minute < 10 ? "0" : "")\(minute)"
            #expect(text == expected, "Expected \(expected) for \(instant), got \(text)")
            #expect(text.count == 5)
        }
    }
}
