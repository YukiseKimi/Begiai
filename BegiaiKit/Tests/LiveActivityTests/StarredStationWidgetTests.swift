import BegiaiKit
import BegiaiKitTestSupport
import Foundation
import Testing

@Suite("Starred station widget", .sealed, .timeLimit(.minutes(1)))
struct StarredStationWidgetTests {
    // MARK: - SharedWidgetStore

    @Test func starredStationsRoundTripPreservesOrderAndDeduplicates() throws {
        let folder = try #require(TestWorld.current?.folder)
        let written = ["Vilnius", "Kaunas", "Kaišiadorys", "Kaunas", "   ", ""]
        try SharedWidgetStore.writeStarredStations(written, in: folder)
        #expect(SharedWidgetStore.readStarredStations(in: folder) == ["Vilnius", "Kaunas", "Kaišiadorys"])

        // Overwriting atomically replaces the previous list.
        try SharedWidgetStore.writeStarredStations(["Klaipėda"], in: folder)
        #expect(SharedWidgetStore.readStarredStations(in: folder) == ["Klaipėda"])
    }

    @Test func missingCorruptOrNilFolderReadsAsEmptyStarredList() throws {
        let folder = try #require(TestWorld.current?.folder)
        #expect(SharedWidgetStore.readStarredStations(in: nil) == [])
        #expect(SharedWidgetStore.readStarredStations(in: folder) == [])

        try Data("not json".utf8).write(to: folder.appending(path: SharedWidgetStore.starredStationsFilename))
        #expect(SharedWidgetStore.readStarredStations(in: folder) == [])

        // Writing with nil folder is a safe no-op.
        try SharedWidgetStore.writeStarredStations(["Kaunas"], in: nil)
    }

    @Test func newestTimetablePrefersNewerSharedFeedAndFallsBackToBundled() async throws {
        let folder = try #require(TestWorld.current?.folder)
        let bundled = folder.appending(path: "bundled-timetable.json")
        let feedFolder = folder.appending(path: "Timetable", directoryHint: .isDirectory)
        let savedFolder = feedFolder.appending(path: "format-\(Timetable.format)", directoryHint: .isDirectory)
        let savedFile = savedFolder.appending(path: "timetable.json")

        let olderTimetable = Self.makeTimetable(feedDate: 20_261_117)
        let newerTimetable = Self.makeTimetable(feedDate: 20_261_120)
        try JSONEncoder().encode(olderTimetable).write(to: bundled)

        // No shared folder or empty shared folder -> bundled.
        #expect(await SharedWidgetStore.newestTimetableURL(sharedTimetableFolder: nil, bundled: bundled) == bundled)
        #expect(await SharedWidgetStore.newestTimetableURL(sharedTimetableFolder: feedFolder, bundled: bundled) == bundled)

        // Saved copy with equal feedDate -> bundled only.
        try FileManager.default.createDirectory(at: savedFolder, withIntermediateDirectories: true)
        try JSONEncoder().encode(olderTimetable).write(to: savedFile)
        #expect(await SharedWidgetStore.timetableCandidates(sharedTimetableFolder: feedFolder, bundled: bundled) == [bundled])

        // Saved copy with newer feedDate -> saved first, bundled fallback second.
        try JSONEncoder().encode(newerTimetable).write(to: savedFile)
        let candidates = await SharedWidgetStore.timetableCandidates(sharedTimetableFolder: feedFolder, bundled: bundled)
        #expect(candidates == [savedFile, bundled])
        #expect(await SharedWidgetStore.newestTimetableURL(sharedTimetableFolder: feedFolder, bundled: bundled) == savedFile)
    }

    // MARK: - StationLink

    @Test(arguments: [
        "Kaunas",
        "Kaišiadorys",
        "Rīgas Centrālā stacija",
        "Elektrinių traukinių depas-1",
        "A & B = C/D",
    ])
    func stationLinkRoundTripsStationNames(name: String) {
        let link = StationLink(name: name)
        #expect(link.url.scheme == "begiai")
        #expect(link.url.host() == "station")
        #expect(StationLink(url: link.url) == link)
        #expect(StationLink(url: StationLink.url(for: name)) == link)
    }

    @Test(arguments: [
        "https://station?name=Kaunas",
        "begiai://train?name=Kaunas",
        "begiai://station",
        "begiai://station?name=",
        "begiai://station?name=%20%20",
        "begiai://station?station=Kaunas",
    ])
    func malformedStationLinksReadAsNil(text: String) throws {
        let url = try #require(URL(string: text))
        #expect(StationLink(url: url) == nil)
    }

    @Test func engineResolvesStationIndexFromLink() {
        let engine = MotionEngine(timetable: Self.makeTimetable(feedDate: 20_261_117))
        #expect(engine.stationIndex(for: StationLink(name: "Vilnius")) == 0)
        #expect(engine.stationIndex(for: StationLink(name: "Kaišiadorys")) == 1)
        #expect(engine.stationIndex(for: StationLink(name: "Unknown")) == nil)
    }

    // MARK: - StarredStationWidgetTimeline

    @Test func configuredStationOverridesStarredFallbackAndUnknownFallsBack() {
        let engine = MotionEngine(timetable: Self.makeTimetable(feedDate: 20_261_117))
        let now = Self.vilnius(2026, 11, 17, 7, 50)

        // Configured station wins even when starredStations lists another station first.
        let configured = StarredStationWidgetTimeline.entries(
            for: "Kaišiadorys",
            starredStations: ["Vilnius"],
            engine: engine,
            from: now,
            limit: 5,
            maxEntries: 4
        )
        #expect(configured.first?.snapshot.stationName == "Kaišiadorys")
        #expect(configured.first?.snapshot.linkURL == StationLink.url(for: "Kaišiadorys"))
        // Intermediate stop: trains do not start at Kaišiadorys.
        #expect(configured.first?.snapshot.departures.first?.startsHere == false)

        // Nil configured station picks the first valid starred station.
        let automatic = StarredStationWidgetTimeline.entries(
            for: nil,
            starredStations: ["Missing", "Vilnius", "Kaišiadorys"],
            engine: engine,
            from: now,
            limit: 5,
            maxEntries: 4
        )
        #expect(automatic.first?.snapshot.stationName == "Vilnius")
        #expect(automatic.first?.snapshot.departures.first?.startsHere == true)

        // Unknown configured station falls back to the first valid starred station.
        let fallback = StarredStationWidgetTimeline.entries(
            for: "RemovedStation",
            starredStations: ["Kaišiadorys"],
            engine: engine,
            from: now,
            limit: 5,
            maxEntries: 4
        )
        #expect(fallback.first?.snapshot.stationName == "Kaišiadorys")
    }

    @Test func emptyOrUnresolvableStationsProduceEmptyPromptEntry() {
        let engine = MotionEngine(timetable: Self.makeTimetable(feedDate: 20_261_117))
        let now = Self.vilnius(2026, 11, 17, 8, 0)

        let none = StarredStationWidgetTimeline.entries(for: nil, starredStations: [], engine: engine, from: now)
        #expect(none.count == 1)
        #expect(none[0].date == now)
        #expect(none[0].snapshot == .empty)
        #expect(none[0].snapshot.linkURL == nil)

        let unknown = StarredStationWidgetTimeline.entries(for: "Nowhere", starredStations: ["AlsoNowhere"], engine: engine, from: now)
        #expect(unknown.count == 1)
        #expect(unknown[0].snapshot == .empty)
    }

    @Test func entriesAdvanceAcrossMultipleDepartureBoundariesWithLineColours() throws {
        let timetable = Self.makeTimetable(feedDate: 20_261_117)
        let engine = MotionEngine(timetable: timetable)
        let expectedColours = timetable.lineColours()
        let now = Self.vilnius(2026, 11, 17, 7, 50)

        // Vilnius has departures at 08:00 (line 0 -> Kaunas), 08:20 (line 1 -> Trakai), 08:45 (line 0 -> Kaunas).
        let entries = StarredStationWidgetTimeline.entries(
            for: "Vilnius",
            starredStations: [],
            engine: engine,
            lineColours: expectedColours,
            from: now,
            limit: 3,
            maxEntries: 6
        )

        #expect(entries.count >= 4)
        #expect(entries[0].date == now)
        #expect(
            entries[0].snapshot.departures.map(\.time) == [
                Self.vilnius(2026, 11, 17, 8, 0),
                Self.vilnius(2026, 11, 17, 8, 20),
                Self.vilnius(2026, 11, 17, 8, 45),
            ])
        #expect(entries[0].snapshot.departures.map(\.destination) == ["Kaunas", "Trakai", "Kaunas"])
        #expect(entries[0].snapshot.departures[0].colourSlot == expectedColours[0])
        #expect(entries[0].snapshot.departures[1].colourSlot == expectedColours[1])
        #expect(entries[0].snapshot.departures[0].colourSlot != entries[0].snapshot.departures[1].colourSlot)

        // Entry 1 fires 1 second after 08:00 departure and drops it.
        #expect(entries[1].date == Self.vilnius(2026, 11, 17, 8, 0).addingTimeInterval(1))
        #expect(entries[1].snapshot.departures.first?.time == Self.vilnius(2026, 11, 17, 8, 20))

        // Entry 2 fires 1 second after 08:20 departure and drops it.
        #expect(entries[2].date == Self.vilnius(2026, 11, 17, 8, 20).addingTimeInterval(1))
        #expect(entries[2].snapshot.departures.first?.time == Self.vilnius(2026, 11, 17, 8, 45))
    }

    @Test func reloadPolicyCoversEmptyIdleAndActiveTimelines() {
        let engine = MotionEngine(timetable: Self.makeTimetable(feedDate: 20_261_117))

        // Unresolvable / unstarred station -> .never (main app reloads on star change).
        let morning = Self.vilnius(2026, 11, 17, 7, 50)
        let emptyEntries = StarredStationWidgetTimeline.entries(for: nil, starredStations: [], engine: engine, from: morning)
        #expect(StarredStationWidgetTimeline.reloadPolicy(for: emptyEntries, at: morning) == .never)

        // Active station with upcoming departures -> .atEnd.
        let activeEntries = StarredStationWidgetTimeline.entries(
            for: "Vilnius", starredStations: [], engine: engine, from: morning
        )
        #expect(StarredStationWidgetTimeline.reloadPolicy(for: activeEntries, at: morning) == .atEnd)

        // Terminal station with no departures earlier in the day -> .after(nextMidnight).
        let midday = Self.vilnius(2026, 11, 17, 12, 0)
        let middayIdle = StarredStationWidgetTimeline.entries(for: "Kaunas", starredStations: [], engine: engine, from: midday)
        #expect(middayIdle.count == 1)
        #expect(
            StarredStationWidgetTimeline.reloadPolicy(for: middayIdle, at: midday)
                == .after(Self.vilnius(2026, 11, 18, 0, 0))
        )

        // Terminal station late at night (within 1h of midnight) -> .after(now + 3600).
        let lateNight = Self.vilnius(2026, 11, 17, 23, 30)
        let lateIdle = StarredStationWidgetTimeline.entries(for: "Kaunas", starredStations: [], engine: engine, from: lateNight)
        #expect(lateIdle.count == 1)
        #expect(
            StarredStationWidgetTimeline.reloadPolicy(for: lateIdle, at: lateNight)
                == .after(lateNight.addingTimeInterval(3600))
        )
    }

    @Test func overnightRolloverFlipsTomorrowFlagAtVilniusMidnight() throws {
        let engine = MotionEngine(timetable: Self.makeTimetable(feedDate: 20_261_117))
        let lateEvening = Self.vilnius(2026, 11, 17, 23, 30)
        let midnight = Self.vilnius(2026, 11, 18, 0, 0)

        let entries = StarredStationWidgetTimeline.entries(
            for: "Vilnius",
            starredStations: [],
            engine: engine,
            from: lateEvening,
            limit: 3,
            maxEntries: 12
        )

        // At 23:30, the next departure is 08:00 tomorrow.
        let firstBeforeMidnight = try #require(entries.first?.snapshot.departures.first)
        #expect(firstBeforeMidnight.time == Self.vilnius(2026, 11, 18, 8, 0))
        #expect(firstBeforeMidnight.tomorrow == true)

        // An entry is scheduled right at Vilnius midnight, flipping tomorrow -> false.
        let midnightEntry = try #require(entries.first(where: { $0.date == midnight }))
        let firstAtMidnight = try #require(midnightEntry.snapshot.departures.first)
        #expect(firstAtMidnight.time == Self.vilnius(2026, 11, 18, 8, 0))
        #expect(firstAtMidnight.tomorrow == false)

        // Entry also steps into the 60-minute countdown window (07:00) before the 08:00 departure.
        let hourBeforeEntry = entries.first(where: { $0.date == Self.vilnius(2026, 11, 18, 7, 0) })
        #expect(hourBeforeEntry != nil)
    }

    @Test(arguments: [
        (2026, 3, 28, 22, 30),  // night before spring-forward DST in Vilnius
        (2026, 3, 29, 2, 30),  // spring-forward DST morning before jump
        (2026, 3, 29, 4, 15),  // spring-forward DST morning after jump
        (2026, 10, 24, 23, 15),  // night before fall-back DST in Vilnius
        (2026, 10, 25, 3, 30),  // fall-back DST morning
        (2026, 11, 17, 7, 59),  // right before a departure
        (2026, 11, 17, 8, 0),  // exactly on a departure
        (2026, 11, 17, 12, 0),  // midday gap before next day's morning trains
    ])
    func timelineInvariantsAlwaysHold(year: Int, month: Int, day: Int, hour: Int, minute: Int) {
        let engine = MotionEngine(timetable: Self.makeTimetable(feedDate: 20_261_117))
        let now = Self.vilnius(year, month, day, hour, minute)
        let entries = StarredStationWidgetTimeline.entries(
            for: "Vilnius",
            starredStations: [],
            engine: engine,
            from: now,
            limit: 5,
            maxEntries: 16
        )

        #expect(!entries.isEmpty)
        #expect(entries.count <= 16)
        #expect(entries[0].date == now)
        for index in entries.indices {
            if index > 0 {
                #expect(entries[index].date > entries[index - 1].date)
            }
            let entry = entries[index]
            let entryDay = ServiceDate(entry.date)
            #expect(entry.snapshot.departures.count <= 5)
            for departure in entry.snapshot.departures {
                #expect(departure.time >= entry.date)
                #expect(departure.tomorrow == (ServiceDate(departure.time) > entryDay))
            }
        }
    }

    // MARK: - Helpers

    private static func vilnius(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        Vilnius.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// Two lines sharing track from Vilnius to Kaišiadorys (so they get distinct line colour slots),
    /// with three morning departures from Vilnius at 08:00, 08:20, 08:45 every day in 2026–2027.
    private static func makeTimetable(feedDate: Int) -> Timetable {
        let vilnius = Coordinate(latitude: 54.670, longitude: 25.284)
        let kaisiadorys = Coordinate(latitude: 54.858, longitude: 24.462)
        let kaunas = Coordinate(latitude: 54.886, longitude: 23.932)
        let trakai = Coordinate(latitude: 54.637, longitude: 24.934)

        let shape0 = Shape(points: [
            ShapePoint(coordinate: vilnius, metres: 0),
            ShapePoint(coordinate: kaisiadorys, metres: 60_000),
            ShapePoint(coordinate: kaunas, metres: 104_000),
        ])
        let shape1 = Shape(points: [
            ShapePoint(coordinate: vilnius, metres: 0),
            ShapePoint(coordinate: kaisiadorys, metres: 60_000),
            ShapePoint(coordinate: trakai, metres: 85_000),
        ])

        let service = Service(weekdays: "1111111", start: 20_260_101, end: 20_271_231, added: [], removed: [])
        return Timetable(
            feedDate: feedDate,
            stations: [
                Station(name: "Vilnius", coordinate: vilnius),
                Station(name: "Kaišiadorys", coordinate: kaisiadorys),
                Station(name: "Kaunas", coordinate: kaunas),
                Station(name: "Trakai", coordinate: trakai),
            ],
            lines: [
                Line(name: "Vilnius – Kaunas", ends: [0, 2], international: false),
                Line(name: "Vilnius – Trakai", ends: [0, 3], international: false),
            ],
            shapes: [shape0, shape1],
            trips: [
                Trip(
                    id: "vk-0800", code: "101", line: 0, shape: 0, service: 0,
                    stops: [
                        TripStop(station: 0, arrival: 8 * 3600, departure: 8 * 3600, metres: 0),
                        TripStop(station: 1, arrival: 8 * 3600 + 40 * 60, departure: 8 * 3600 + 42 * 60, metres: 60_000),
                        TripStop(station: 2, arrival: 9 * 3600 + 20 * 60, departure: 9 * 3600 + 20 * 60, metres: 104_000),
                    ]),
                Trip(
                    id: "vt-0820", code: "201", line: 1, shape: 1, service: 0,
                    stops: [
                        TripStop(station: 0, arrival: 8 * 3600 + 20 * 60, departure: 8 * 3600 + 20 * 60, metres: 0),
                        TripStop(station: 1, arrival: 8 * 3600 + 55 * 60, departure: 8 * 3600 + 57 * 60, metres: 60_000),
                        TripStop(station: 3, arrival: 9 * 3600 + 15 * 60, departure: 9 * 3600 + 15 * 60, metres: 85_000),
                    ]),
                Trip(
                    id: "vk-0845", code: "103", line: 0, shape: 0, service: 0,
                    stops: [
                        TripStop(station: 0, arrival: 8 * 3600 + 45 * 60, departure: 8 * 3600 + 45 * 60, metres: 0),
                        TripStop(station: 1, arrival: 9 * 3600 + 25 * 60, departure: 9 * 3600 + 27 * 60, metres: 60_000),
                        TripStop(station: 2, arrival: 10 * 3600 + 5 * 60, departure: 10 * 3600 + 5 * 60, metres: 104_000),
                    ]),
            ],
            services: [service]
        )
    }
}
