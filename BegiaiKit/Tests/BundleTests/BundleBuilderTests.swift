import BegiaiKit
import BegiaiKitTestSupport
import BundleBuilder
import Foundation
import Testing

@Suite("Bundle builder", .sealed, .timeLimit(.minutes(1)))
struct BundleBuilderTests {
    @Test func aQuotedTripIDStillGetsItsStopTimes() throws {
        let feed = try SmallFeed(trips: [
            .init(id: "\"90_quoted\"", stops: [("A", "08:00:00"), ("C", "08:10:00")])
        ]).write()
        let (timetable, _) = try BundleBuilder().build(feed: feed, feedDate: 20_261_117)
        #expect(timetable.trips.map(\.id) == ["90_quoted"])
    }

    @Test func eachStationSitsAtItsDistanceAlongTheTrack() throws {
        let feed = try SmallFeed(trips: [
            .init(id: "90_long", stops: [("A", "08:00:00"), ("B", "08:05:00"), ("C", "08:10:00")])
        ]).write()
        let (timetable, report) = try BundleBuilder().build(feed: feed, feedDate: 20_261_117)
        let metres = timetable.trips[0].stops.map(\.metres)
        #expect(metres[0] == 0)
        #expect(abs(metres[1] - timetable.shapes[0].length / 2) < 5)
        #expect(abs(metres[2] - timetable.shapes[0].length) < 5)
        #expect(report.worstOffTrack < 5)
    }

    @Test func aRareShortTurnJoinsTheLineThatRunsThroughBothItsEnds() throws {
        let feed = try SmallFeed(trips: [
            .init(id: "90_long", stops: [("A", "08:00:00"), ("B", "08:05:00"), ("C", "08:10:00")]),
            .init(id: "90_short", stops: [("A", "09:00:00"), ("B", "09:05:00")]),
        ]).write()
        let (timetable, _) = try BundleBuilder().build(feed: feed, feedDate: 20_261_117)
        #expect(timetable.lines.map(\.name) == ["Alpha – Charlie"])
        #expect(Set(timetable.trips.map(\.line)) == [0])
    }

    @Test func aFrequentShortServiceKeepsItsOwnLine() throws {
        let shuttles = (0..<3).map { hour in
            SmallFeed.Trip(id: "90_shuttle\(hour)", stops: [("A", "1\(hour):00:00"), ("B", "1\(hour):05:00")])
        }
        let feed = try SmallFeed(
            trips: [
                .init(id: "90_long", stops: [("A", "08:00:00"), ("B", "08:05:00"), ("C", "08:10:00")])
            ] + shuttles
        ).write()
        let (timetable, _) = try BundleBuilder().build(feed: feed, feedDate: 20_261_117)
        #expect(Set(timetable.lines.map(\.name)) == ["Alpha – Charlie", "Alpha – Bravo"])
    }

    @Test func twoRoutesBetweenTheSameEndsAreTwoLinesNamedApart() throws {
        // Alpha to Charlie straight, and round through Delta, 22 km to the north: as Vilnius to
        // Riga through Šiauliai, and through Daugavpils.
        let feed = try SmallFeed(
            trips: [
                .init(id: "90_straight", stops: [("A", "08:00:00"), ("B", "08:05:00"), ("E", "08:07:00"), ("C", "08:10:00")]),
                .init(id: "90_round", stops: [("A", "09:00:00"), ("D", "09:20:00"), ("C", "09:40:00")], shape: "sh2"),
            ],
            stops: ["D,Delta,55.2,24.05", "E,Echo,55.0,24.075"],
            shapes: SmallFeed.track("sh2", through: [(55.0, 24.0), (55.2, 24.05), (55.0, 24.1)])
        ).write()
        let (timetable, _) = try BundleBuilder().build(feed: feed, feedDate: 20_261_117)
        let lineOf = Dictionary(uniqueKeysWithValues: timetable.trips.map { ($0.id, timetable.lines[$0.line].name) })
        #expect(lineOf == ["90_straight": "Alpha – Charlie", "90_round": "Alpha – Delta – Charlie"])
    }

    @Test func aRoundRouteWithNoStationOfItsOwnStillGetsANameOfItsOwn() throws {
        // The round trip stops nowhere between the ends, so its hops are as short as the straight
        // line's, and it comes first in the feed; the straight line still keeps the plain name.
        let feed = try SmallFeed(
            trips: [
                .init(id: "90_round", stops: [("A", "09:00:00"), ("C", "09:40:00")], shape: "sh2"),
                .init(id: "90_straight", stops: [("A", "08:00:00"), ("B", "08:05:00"), ("C", "08:10:00")]),
            ],
            shapes: SmallFeed.track("sh2", through: [(55.0, 24.0), (55.2, 24.05), (55.0, 24.1)])
        ).write()
        let (timetable, _) = try BundleBuilder().build(feed: feed, feedDate: 20_261_117)
        let lineOf = Dictionary(uniqueKeysWithValues: timetable.trips.map { ($0.id, timetable.lines[$0.line].name) })
        #expect(lineOf == ["90_straight": "Alpha – Charlie", "90_round": "Alpha – Charlie (2)"])
    }

    @Test func anExpressThatSkipsStopsStaysOnTheLineOfItsTrack() throws {
        let feed = try SmallFeed(
            trips: [
                .init(id: "90_stopping", stops: [("A", "08:00:00"), ("B", "08:05:00"), ("C", "08:10:00")]),
                .init(id: "90_express", stops: [("A", "09:00:00"), ("C", "09:08:00")], shape: "sh2"),
            ],
            shapes: SmallFeed.track("sh2", through: [(55.0, 24.0), (55.0, 24.1)])
        ).write()
        let (timetable, _) = try BundleBuilder().build(feed: feed, feedDate: 20_261_117)
        #expect(timetable.lines.map(\.name) == ["Alpha – Charlie"])
        #expect(Set(timetable.trips.map(\.line)) == [0])
    }

    @Test(arguments: [
        ("Rīgas Centrālā stacija", 56.9464, 24.1229, true),
        ("Daugavpils", 55.8750, 26.5277, true),
        ("Turmantas", 55.6995, 26.4654, false),
    ])
    func aLineIsInternationalWhenOneOfItsStationsIsAbroad(name: String, latitude: Double, longitude: Double, abroad: Bool) throws {
        let feed = try SmallFeed(
            trips: [.init(id: "90_out", stops: [("A", "08:00:00"), ("X", "12:00:00")])],
            stops: ["X,\(name),\(latitude),\(longitude)"]
        ).write()
        let (timetable, _) = try BundleBuilder().build(feed: feed, feedDate: 20_261_117)
        #expect(timetable.lines.map(\.international) == [abroad])
    }

    @Test func aTripThatRunsAgainstItsShapeStillBuilds() throws {
        let feed = try SmallFeed(trips: [
            .init(id: "90_back", stops: [("C", "08:00:00"), ("A", "08:10:00")])
        ]).write()
        let (timetable, report) = try BundleBuilder().build(feed: feed, feedDate: 20_261_117)
        #expect(timetable.trips.count == 1)
        let stops = timetable.trips[0].stops
        #expect(stops.count == 2 && stops[0].metres <= stops[1].metres)
        #expect(report.worstOffTrack.isFinite && report.worstOffTrack > 0)
    }

    @Test(arguments: ["-1:00:00", "08:-5:00", "08:00:-1"])
    func negativeStopTimesAreRejected(badTime: String) throws {
        let feed = try SmallFeed(trips: [
            .init(id: "90_neg", stops: [("A", badTime), ("C", "08:10:00")])
        ]).write()
        let error = #expect(throws: BundleError.self) { try BundleBuilder().build(feed: feed, feedDate: 20_261_117) }
        guard case .badTime(let actual) = error else {
            Issue.record("expected badTime, got \(String(describing: error))")
            return
        }
        #expect(actual == badTime)
    }

    @Test func aFeedWithNoUsableTripsFailsInsteadOfWritingAnEmptyTimetable() throws {
        let feed = try SmallFeed(trips: [
            .init(id: "90_alone", stops: [("A", "08:00:00")])
        ]).write()
        let error = #expect(throws: BundleError.self) { try BundleBuilder().build(feed: feed, feedDate: 20_261_117) }
        guard case .noTrips = error else {
            Issue.record("the build failed with \(error.map(String.init(describing:)) ?? "no error"), not noTrips")
            return
        }
    }

    @Test func aStopWithNoTimesIsLeftOutInsteadOfFailingTheBundle() throws {
        let feed = try SmallFeed(trips: [
            .init(id: "90_pass", stops: [("A", "08:00:00"), ("B", ""), ("C", "08:10:00")])
        ]).write()
        let (timetable, _) = try BundleBuilder().build(feed: feed, feedDate: 20_261_117)
        #expect(timetable.trips[0].stops.count == 2)
    }

    @Test func aFeedWithNoCalendarFails() throws {
        let feed = try SmallFeed(trips: [
            .init(id: "90_long", stops: [("A", "08:00:00"), ("C", "08:10:00")])
        ]).write()
        try FileManager.default.removeItem(at: feed.appending(path: "calendar.txt"))
        try FileManager.default.removeItem(at: feed.appending(path: "calendar_dates.txt"))
        let error = #expect(throws: BundleError.self) { try BundleBuilder().build(feed: feed, feedDate: 20_261_117) }
        guard case .noCalendar = error else {
            Issue.record("the build failed with \(error.map(String.init(describing:)) ?? "no error"), not noCalendar")
            return
        }
    }

    @Test func aSectionFasterThan160KilometresAnHourIsFlagged() throws {
        let feed = try SmallFeed(trips: [
            .init(id: "90_fast", stops: [("A", "08:00:00"), ("C", "08:01:00")])
        ]).write()
        let (_, report) = try BundleBuilder().build(feed: feed, feedDate: 20_261_117)
        #expect(report.fastSections.count == 1)
    }
}

struct SmallFeed {
    struct Trip {
        let id: String
        let stops: [(String, String)]
        var shape = "sh1"
    }

    let trips: [Trip]
    /// More rows of stops.txt and shapes.txt, beside Alpha, Bravo, Charlie and the shape sh1 through them.
    var stops: [String] = []
    var shapes: [String] = []

    /// The rows of shapes.txt for a shape through `points`, each a latitude and a longitude, in
    /// ten steps from each point to the next.
    static func track(_ id: String, through points: [(Double, Double)]) -> [String] {
        var steps: [(Double, Double)] = []
        for (a, b) in zip(points, points.dropFirst()) {
            for step in 0..<10 {
                let t = Double(step) / 10
                steps.append((a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t))
            }
        }
        steps += points.suffix(1)
        return steps.enumerated().map { index, point in
            "\(id),\(index),\(String(format: "%.4f", point.0)),\(String(format: "%.4f", point.1))"
        }
    }

    func write() throws -> URL {
        let folder = try #require(TestWorld.current).folder
            .appending(path: "feed-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files: [String: [String]] = [
            "routes.txt": ["agency_id,route_id,route_short_name,route_type", "90,90_r,833,2", "7,7_bus,M1,3"],
            "trips.txt": ["route_id,service_id,trip_id,shape_id"]
                + trips.map { "90_r,s1,\($0.id),\($0.shape)" } + ["7_bus,s1,7_t,sh1"],
            "stop_times.txt": ["trip_id,stop_id,arrival_time,departure_time,stop_sequence"]
                + trips.flatMap { trip in
                    trip.stops.enumerated().map { "\(trip.id),\($1.0),\($1.1),\($1.1),\($0 + 1)" }
                } + ["7_t,A,08:00:00,08:00:00,1"],
            "stops.txt": [
                "stop_id,stop_name,stop_lat,stop_lon",
                "A,Alpha,55.0,24.00", "B,Bravo,55.0,24.05", "C,Charlie,55.0,24.10",
            ] + stops,
            "shapes.txt": ["shape_id,shape_pt_sequence,shape_pt_lat,shape_pt_lon"]
                + (0...20).map { "sh1,\($0),55.0,\(String(format: "%.3f", 24.0 + Double($0) * 0.005))" } + shapes,
            "calendar.txt": [
                "service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date",
                "s1,1,1,1,1,1,0,0,20261101,20270630",
            ],
            "calendar_dates.txt": ["service_id,date,exception_type"],
        ]
        for (name, lines) in files {
            try (lines.joined(separator: "\r\n") + "\r\n").write(to: folder.appending(path: name), atomically: true, encoding: .utf8)
        }
        return folder
    }
}
