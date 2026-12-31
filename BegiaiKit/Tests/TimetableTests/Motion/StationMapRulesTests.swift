import BegiaiKit
import BegiaiKitTestSupport
import CoreGraphics
import Testing

@Suite("Station map rules", .sealed, .timeLimit(.minutes(1)))
struct StationMapRulesTests {
    private static func multiLineTimetable() -> Timetable {
        let stations = [
            Station(name: "Vilnius", coordinate: Coordinate(latitude: 54.67, longitude: 25.28)),
            Station(name: "Lentvaris", coordinate: Coordinate(latitude: 54.64, longitude: 25.05)),
            Station(name: "Kaunas", coordinate: Coordinate(latitude: 54.89, longitude: 23.93)),
            Station(name: "Trakai", coordinate: Coordinate(latitude: 54.63, longitude: 24.94)),
            Station(name: "Unused Halt", coordinate: Coordinate(latitude: 55.10, longitude: 24.50)),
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
            // Two trips on line 0 calling at Kaunas (station 2): still a single-line station.
            Trip(
                id: "t0", code: "101", line: 0, shape: 0, service: 0,
                stops: [
                    TripStop(station: 0, arrival: 28_800, departure: 28_800, metres: 0),
                    TripStop(station: 1, arrival: 29_700, departure: 29_760, metres: 18_000),
                    TripStop(station: 2, arrival: 32_400, departure: 32_400, metres: 100_000),
                ]),
            Trip(
                id: "t1", code: "103", line: 0, shape: 0, service: 0,
                stops: [
                    TripStop(station: 0, arrival: 36_000, departure: 36_000, metres: 0),
                    TripStop(station: 1, arrival: 36_900, departure: 36_960, metres: 18_000),
                    TripStop(station: 2, arrival: 39_600, departure: 39_600, metres: 100_000),
                ]),
            // Line 1 shares Vilnius (0) and Lentvaris (1), terminates at Trakai (3).
            Trip(
                id: "t2", code: "201", line: 1, shape: 0, service: 0,
                stops: [
                    TripStop(station: 0, arrival: 30_000, departure: 30_000, metres: 0),
                    TripStop(station: 1, arrival: 30_900, departure: 30_960, metres: 18_000),
                    TripStop(station: 3, arrival: 31_800, departure: 31_800, metres: 27_000),
                ]),
        ]
        return Timetable(
            feedDate: 20_261_119, stations: stations, lines: lines, shapes: [shape], trips: trips, services: [service])
    }

    @Test func interchangeStationsDetectsOnlyMultiLineStations() {
        let timetable = Self.multiLineTimetable()
        let interchanges = StationMapRules.interchangeStations(in: timetable)

        // Vilnius (0) and Lentvaris (1) are served by both line 0 and line 1.
        // Kaunas (2) has two trips on line 0 only; Trakai (3) has one line; Unused Halt (4) has none.
        #expect(interchanges == [0, 1])

        // Out-of-bounds station and line indices in malformed data are ignored safely.
        var bad = timetable
        bad.trips[2].stops.append(TripStop(station: 99, arrival: 32_000, departure: 32_000, metres: 30_000))
        bad.trips.append(
            Trip(
                id: "bad-line", code: "999", line: 99, shape: 0, service: 0,
                stops: [
                    TripStop(station: 2, arrival: 40_000, departure: 40_000, metres: 0),
                    TripStop(station: 3, arrival: 41_000, departure: 41_000, metres: 10_000),
                ]))
        #expect(StationMapRules.interchangeStations(in: bad) == [0, 1])

        // Empty timetable has no interchanges.
        let empty = Timetable(feedDate: 20_261_119, stations: [], lines: [], shapes: [], trips: [], services: [])
        #expect(StationMapRules.interchangeStations(in: empty).isEmpty)
    }

    @Test func labelObstacleAlignsBelowStationDotAndMatchesAnchor() {
        let centre = CGPoint(x: 200, y: 150)
        let textSize = CGSize(width: 72, height: 14)
        let dotRadius = StationMapRules.dotRadius(interchange: true, chosen: false)
        let obstacle = StationMapRules.labelObstacle(centre: centre, textSize: textSize, dotRadius: dotRadius)

        #expect(obstacle.midX == centre.x)
        #expect(obstacle.minY == centre.y + dotRadius + StationMapRules.labelGap)
        #expect(obstacle.size == textSize)

        // Pinning a rect of `textSize` at `centre` using `labelAnchor` must reproduce `obstacle`.
        let anchor = StationMapRules.labelAnchor(textSize: textSize, dotRadius: dotRadius)
        let anchoredRect = CGRect(
            x: centre.x - anchor.x * textSize.width,
            y: centre.y - anchor.y * textSize.height,
            width: textSize.width,
            height: textSize.height
        )
        #expect(abs(anchoredRect.minX - obstacle.minX) < 1e-6)
        #expect(abs(anchoredRect.minY - obstacle.minY) < 1e-6)
        #expect(anchoredRect.size == obstacle.size)
    }

    @Test func labelObstacleSteersTrainLabelsClearOfStationNames() {
        let stationCentre = CGPoint(x: 100, y: 100)
        let stationObstacle = StationMapRules.labelObstacle(
            centre: stationCentre,
            textSize: CGSize(width: 70, height: 14),
            dotRadius: StationMapRules.dotRadius(interchange: false, chosen: false)
        )
        // A train hovering just below-left of the station whose default `.right` label would cross the station name.
        let trainCentre = CGPoint(x: 50, y: stationObstacle.midY)
        let gaps = LabelPlacer.Gaps(horizontal: 22, vertical: 18)
        let trainLabelSize = CGSize(width: 60, height: 16)

        #expect(LabelPlacer.place([.init(centre: trainCentre, size: trainLabelSize)], gaps: gaps, obstacles: []) == [.right])
        let placed = LabelPlacer.place(
            [.init(centre: trainCentre, size: trainLabelSize)],
            gaps: gaps,
            obstacles: [stationObstacle]
        )
        #expect(placed == [.left])
    }

    @Test func selectVisibleLabelIndicesPrioritisesHigherPriorityAndRespectsPadding() {
        let size = CGSize(width: 60, height: 14)
        // Candidate 1 (hub, priority 100) overlaps candidate 2 (minor stop, priority 10) horizontally.
        // Candidate 3 (priority 5) is just clear of candidate 1 by exactly `padding` (4 pt),
        // even though it would have overlapped the rejected candidate 2.
        let candidates: [(index: Int, centre: CGPoint, size: CGSize, priority: Int)] = [
            (index: 2, centre: CGPoint(x: 130, y: 100), size: size, priority: 10),
            (index: 1, centre: CGPoint(x: 100, y: 100), size: size, priority: 100),
            (index: 3, centre: CGPoint(x: 164, y: 100), size: size, priority: 5),
            (index: 4, centre: CGPoint(x: 163, y: 100), size: size, priority: 1),
        ]

        let selected = StationMapRules.selectVisibleLabelIndices(candidates: candidates, padding: 4)
        #expect(selected == [1, 3])
        #expect(!selected.contains(2))
        #expect(!selected.contains(4))
    }

    @Test func selectVisibleLabelIndicesBreaksEqualPriorityTiesDeterministically() {
        let size = CGSize(width: 60, height: 14)
        let forward: [(index: Int, centre: CGPoint, size: CGSize, priority: Int)] = [
            (index: 5, centre: CGPoint(x: 100, y: 100), size: size, priority: 50),
            (index: 2, centre: CGPoint(x: 110, y: 100), size: size, priority: 50),
        ]
        let reversed = Array(forward.reversed())

        #expect(StationMapRules.selectVisibleLabelIndices(candidates: forward, padding: 4) == [2])
        #expect(StationMapRules.selectVisibleLabelIndices(candidates: reversed, padding: 4) == [2])
    }

    @Test func labelPriorityOrdersSelectedAboveHubAboveInterchangeAboveBusyStop() {
        let selected = StationMapRules.labelPriority(traits: [.selected], tripCalls: 1)
        let bigHub = StationMapRules.labelPriority(traits: [.bigStation], tripCalls: 10)
        let interchange = StationMapRules.labelPriority(traits: [.interchange], tripCalls: 20)
        let busyStop = StationMapRules.labelPriority(traits: [], tripCalls: 40)
        let quietStop = StationMapRules.labelPriority(traits: [], tripCalls: 4)

        #expect(selected > bigHub)
        #expect(bigHub > interchange)
        #expect(interchange > busyStop)
        #expect(busyStop > quietStop)
    }

    @Test(arguments: [0.0, 4.0, 8.0])
    func selectedLabelsNeverOverlapWithinPadding(padding: CGFloat) {
        let size = CGSize(width: 56, height: 14)
        var candidates: [(index: Int, centre: CGPoint, size: CGSize, priority: Int)] = []
        for row in 0..<5 {
            for col in 0..<5 {
                let index = row * 5 + col
                candidates.append(
                    (
                        index: index,
                        centre: CGPoint(x: CGFloat(col) * 35, y: CGFloat(row) * 12),
                        size: size,
                        priority: (index * 17) % 25
                    ))
            }
        }
        let selected = StationMapRules.selectVisibleLabelIndices(candidates: candidates, padding: padding)
        #expect(!selected.isEmpty)

        let keptRects = candidates.filter { selected.contains($0.index) }.map { item in
            CGRect(
                x: item.centre.x - item.size.width / 2,
                y: item.centre.y - item.size.height / 2,
                width: item.size.width,
                height: item.size.height
            )
        }
        for i in keptRects.indices {
            for j in keptRects.indices where j > i {
                let expanded = keptRects[i].insetBy(dx: -padding, dy: -padding)
                #expect(!expanded.intersects(keptRects[j]), "Selected labels \(i) and \(j) collided within \(padding) pt")
            }
        }
    }

    @Test func staticObstaclesBuildsTapSquaresAndLabelRectsInsideSightOnly() {
        let sight = StationMapRules.obstacleSight(for: CGSize(width: 400, height: 800))
        let inView = CGPoint(x: 120, y: 200)
        let inPadding = CGPoint(x: -50, y: 300)
        let offScreen = CGPoint(x: 550, y: 200)
        let labelSize = CGSize(width: 72, height: 14)
        let dotRadius = StationMapRules.dotRadius(interchange: true, chosen: false)

        let obstacles = StationMapRules.staticObstacles(
            stationCentres: [inView, inPadding, offScreen],
            stationTapSize: 30,
            labels: [
                .init(centre: inView, textSize: labelSize, dotRadius: dotRadius),
                .init(centre: offScreen, textSize: labelSize, dotRadius: dotRadius),
            ],
            in: sight
        )

        #expect(obstacles.count == 3)
        #expect(obstacles[0] == CGRect(x: 105, y: 185, width: 30, height: 30))
        #expect(obstacles[1] == CGRect(x: -65, y: 285, width: 30, height: 30))
        #expect(obstacles[2] == StationMapRules.labelObstacle(centre: inView, textSize: labelSize, dotRadius: dotRadius))

        // Cached static obstacles steer train labels away from the station name just like live obstacles.
        let trainCentre = CGPoint(x: 70, y: obstacles[2].midY)
        let placed = LabelPlacer.place(
            [.init(centre: trainCentre, size: CGSize(width: 60, height: 16))],
            gaps: LabelPlacer.Gaps(horizontal: 22, vertical: 18),
            obstacles: obstacles
        )
        #expect(placed == [.left])
    }

    @Test func staticObstacleCacheReusesExactMatchAndInvalidatesOnAnySnapshotChange() {
        let baseKey = StationMapRules.ObstacleCacheKey(
            centerLatitude: 54.6872,
            centerLongitude: 25.2797,
            distance: 18_000,
            heading: 12.5,
            pitch: 0,
            mapSize: CGSize(width: 400, height: 800),
            revision: 3,
            cityZoom: true,
            selectedStation: 1,
            dynamicTypeToken: 4
        )
        let cachedRects = [CGRect(x: 100, y: 200, width: 30, height: 30)]
        let cache = StationMapRules.StaticObstacleCache(key: baseKey, obstacles: cachedRects, usedLiveProjection: true)

        #expect(cache.obstacles(for: baseKey) == cachedRects)

        let mutatedKeys: [StationMapRules.ObstacleCacheKey] = [
            .init(
                centerLatitude: 54.69, centerLongitude: 25.2797, distance: 18_000, heading: 12.5, pitch: 0,
                mapSize: CGSize(width: 400, height: 800), revision: 3, cityZoom: true, selectedStation: 1,
                dynamicTypeToken: 4),
            .init(
                centerLatitude: 54.6872, centerLongitude: 25.29, distance: 18_000, heading: 12.5, pitch: 0,
                mapSize: CGSize(width: 400, height: 800), revision: 3, cityZoom: true, selectedStation: 1,
                dynamicTypeToken: 4),
            .init(
                centerLatitude: 54.6872, centerLongitude: 25.2797, distance: 19_000, heading: 12.5, pitch: 0,
                mapSize: CGSize(width: 400, height: 800), revision: 3, cityZoom: true, selectedStation: 1,
                dynamicTypeToken: 4),
            .init(
                centerLatitude: 54.6872, centerLongitude: 25.2797, distance: 18_000, heading: 12.7, pitch: 0,
                mapSize: CGSize(width: 400, height: 800), revision: 3, cityZoom: true, selectedStation: 1,
                dynamicTypeToken: 4),
            .init(
                centerLatitude: 54.6872, centerLongitude: 25.2797, distance: 18_000, heading: 12.5, pitch: 45,
                mapSize: CGSize(width: 400, height: 800), revision: 3, cityZoom: true, selectedStation: 1,
                dynamicTypeToken: 4),
            .init(
                centerLatitude: 54.6872, centerLongitude: 25.2797, distance: 18_000, heading: 12.5, pitch: 0,
                mapSize: CGSize(width: 430, height: 800), revision: 3, cityZoom: true, selectedStation: 1,
                dynamicTypeToken: 4),
            .init(
                centerLatitude: 54.6872, centerLongitude: 25.2797, distance: 18_000, heading: 12.5, pitch: 0,
                mapSize: CGSize(width: 400, height: 800), revision: 4, cityZoom: true, selectedStation: 1,
                dynamicTypeToken: 4),
            .init(
                centerLatitude: 54.6872, centerLongitude: 25.2797, distance: 18_000, heading: 12.5, pitch: 0,
                mapSize: CGSize(width: 400, height: 800), revision: 3, cityZoom: false, selectedStation: 1,
                dynamicTypeToken: 4),
            .init(
                centerLatitude: 54.6872, centerLongitude: 25.2797, distance: 18_000, heading: 12.5, pitch: 0,
                mapSize: CGSize(width: 400, height: 800), revision: 3, cityZoom: true, selectedStation: nil,
                dynamicTypeToken: 4),
            .init(
                centerLatitude: 54.6872, centerLongitude: 25.2797, distance: 18_000, heading: 12.5, pitch: 0,
                mapSize: CGSize(width: 400, height: 800), revision: 3, cityZoom: true, selectedStation: 1,
                dynamicTypeToken: 5),
        ]

        for mutated in mutatedKeys {
            #expect(cache.obstacles(for: mutated) == nil)
        }
    }

    @Test func staticObstacleCacheRejectsFirstFrameFallbackProjection() {
        let key = StationMapRules.ObstacleCacheKey(
            centerLatitude: 54.6872,
            centerLongitude: 25.2797,
            distance: 18_000,
            heading: 0,
            pitch: 0,
            mapSize: CGSize(width: 400, height: 800),
            revision: 1,
            cityZoom: true,
            selectedStation: nil,
            dynamicTypeToken: 3
        )
        let fallbackCache = StationMapRules.StaticObstacleCache(
            key: key,
            obstacles: [CGRect(x: 100, y: 200, width: 30, height: 30)],
            usedLiveProjection: false
        )

        #expect(fallbackCache.obstacles(for: key) == nil)
    }
}
