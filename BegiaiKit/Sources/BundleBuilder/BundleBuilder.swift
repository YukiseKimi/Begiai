import BegiaiKit
import Foundation

public struct BundleReport: Sendable, Equatable {
    public var fastSections: [String] = []
    public var worstOffTrack: Double = 0
}

public enum BundleError: Error, CustomStringConvertible {
    case noTrips(agency: String)
    case missingStation(String)
    case missingShape(String)
    case badTime(String)
    case noCalendar

    public var description: String {
        switch self {
        case .noTrips(let agency): "agency \(agency) has no rail trips in the feed"
        case .missingStation(let id): "stop_times names stop \(id), which stops.txt does not have"
        case .missingShape(let id): "trips.txt names shape \(id), which shapes.txt does not have"
        case .badTime(let text): "a stop time is not HH:MM:SS: \(text)"
        case .noCalendar: "the feed has neither calendar.txt nor calendar_dates.txt"
        }
    }
}

public struct BundleBuilder {
    public var agency = "90"
    public var simplifyTolerance = 25.0
    public var fastSectionSpeed = 160.0 / 3.6
    /// How far, in metres, a trip's track may lie from a line's track and still be on that line.
    /// Two routes between the same stations, such as Vilnius to Riga through Šiauliai and
    /// through Daugavpils, are tens of kilometres apart.
    public var sameTrack = 1_000.0
    /// Stations abroad that lie inside the box around Lithuania, so that their place alone does
    /// not show it. A station outside the box is abroad anyway. The feed may give Daugavpils its
    /// Latvian or its Lithuanian name.
    public var stationsAbroad: Set<String> = ["Daugavpils", "Daugpilis"]

    /// The box that holds Lithuania, from its southmost to its northmost point, and from its
    /// westmost to its eastmost.
    static let lithuania = (latitude: 53.89...56.46, longitude: 20.93...26.84)

    public init() {}

    public func build(feed folder: URL, feedDate: Int) throws -> (Timetable, BundleReport) {
        var report = BundleReport()
        let routes = try readRoutes(folder)
        var gtfsTrips = try readTrips(folder, routes: routes)
        guard !gtfsTrips.isEmpty else { throw BundleError.noTrips(agency: agency) }
        let stopTimes = try readStopTimes(folder, trips: Set(gtfsTrips.map(\.id)))
        gtfsTrips = gtfsTrips.filter { (stopTimes[$0.id]?.count ?? 0) >= 2 }
        guard !gtfsTrips.isEmpty else { throw BundleError.noTrips(agency: agency) }

        let stationIDs = orderedUnique(gtfsTrips.flatMap { stopTimes[$0.id]!.map(\.stop) })
        let stops = try readStops(folder, ids: Set(stationIDs))
        let stations = try stationIDs.map { id in
            guard let stop = stops[id] else { throw BundleError.missingStation(id) }
            return stop
        }
        let stationIndex = Dictionary(uniqueKeysWithValues: stationIDs.enumerated().map { ($1, $0) })

        let shapeIDs = orderedUnique(gtfsTrips.map(\.shape))
        let rawShapes = try readShapes(folder, ids: Set(shapeIDs))
        let shapeIndex = Dictionary(uniqueKeysWithValues: shapeIDs.enumerated().map { ($1, $0) })
        var fullShapes: [Track] = []
        for id in shapeIDs {
            guard let points = rawShapes[id], points.count >= 2 else { throw BundleError.missingShape(id) }
            fullShapes.append((points, Geometry.cumulativeMetres(points)))
        }
        let simplified: [Track] = fullShapes.map { shape in
            let kept = Geometry.simplify(shape.points, tolerance: simplifyTolerance)
            return (kept.map { shape.points[$0] }, kept.map { shape.metres[$0] })
        }
        let track = TrackCheck(full: fullShapes, coarse: simplified, tolerance: sameTrack)

        let serviceIDs = orderedUnique(gtfsTrips.map(\.service))
        let services = try readServices(folder, ids: serviceIDs)
        let serviceIndex = Dictionary(uniqueKeysWithValues: serviceIDs.enumerated().map { ($1, $0) })

        var lines: [Line] = []
        var lineRuns: [Run] = []
        var linesByEnds: [Set<Int>: [Int]] = [:]
        let tripCountAt = Dictionary(gtfsTrips.flatMap { stopTimes[$0.id]!.map { (stationIndex[$0.stop]!, 1) } }, uniquingKeysWith: +)

        var trips: [Trip] = []
        for gtfs in gtfsTrips {
            let times = stopTimes[gtfs.id]!
            let shape = fullShapes[shapeIndex[gtfs.shape]!]
            var metres = 0.0
            var tripStops: [TripStop] = []
            for time in times {
                let station = stationIndex[time.stop]!
                let projection = Geometry.project(stations[station].coordinate, onto: shape.points, metres: shape.metres, from: metres)
                report.worstOffTrack = max(report.worstOffTrack, projection.offTrack)
                metres = projection.metres
                tripStops.append(TripStop(station: station, arrival: time.arrival, departure: time.departure, metres: metres))
            }
            flagFastSections(tripStops, trip: gtfs, stations: stations, report: &report)

            let ends = Set([tripStops.first!.station, tripStops.last!.station])
            let run = Run(
                shape: shapeIndex[gtfs.shape]!, from: tripStops.first!.metres, to: tripStops.last!.metres,
                stops: tripStops.map { stations[$0.station].coordinate })
            let line: Int
            if let known = linesByEnds[ends, default: []].first(where: { track.same(run, lineRuns[$0]) }) {
                line = known
            } else {
                let ordered = ends.sorted { (tripCountAt[$0] ?? 0, stations[$1].name) > (tripCountAt[$1] ?? 0, stations[$0].name) }
                let names = ordered.map { stations[$0].name }
                line = lines.count
                linesByEnds[ends, default: []].append(line)
                lineRuns.append(run)
                lines.append(
                    Line(
                        name: names.joined(separator: " – "), ends: ordered,
                        international: false))
            }
            if tripStops.contains(where: { isAbroad(stations[$0.station]) }) {
                lines[line].international = true
            }
            trips.append(
                Trip(
                    id: gtfs.id, code: gtfs.code, line: line, shape: shapeIndex[gtfs.shape]!,
                    service: serviceIndex[gtfs.service]!, stops: tripStops))
        }

        (lines, trips) = mergeShortTurns(lines: lines, trips: trips, runs: lineRuns, track: track)
        nameApartTheRoutesThatShareEnds(&lines, trips: trips, stations: stations)

        let shapes = simplified.map { shape in
            Shape(points: zip(shape.points, shape.metres).map { ShapePoint(coordinate: $0, metres: $1) })
        }
        let timetable = Timetable(
            feedDate: feedDate, stations: stations, lines: lines, shapes: shapes,
            trips: trips, services: services)
        return (timetable, report)
    }

    private struct GTFSTrip {
        let id: String
        let code: String
        let service: String
        let shape: String
    }

    private struct StopTime {
        let stop: String
        let sequence: Int
        let arrival: Int
        let departure: Int
    }

    private func readRoutes(_ folder: URL) throws -> [String: String] {
        var routes: [String: String] = [:]
        try CSVFile(url: folder.appending(path: "routes.txt")).rows { row in
            if row["agency_id"] == agency, row["route_type"] == "2" { routes[row["route_id"]] = row["route_short_name"] }
        }
        return routes
    }

    private func readTrips(_ folder: URL, routes: [String: String]) throws -> [GTFSTrip] {
        var trips: [GTFSTrip] = []
        try CSVFile(url: folder.appending(path: "trips.txt")).rows { row in
            if let code = routes[row["route_id"]] {
                trips.append(GTFSTrip(id: row["trip_id"], code: code, service: row["service_id"], shape: row["shape_id"]))
            }
        }
        return trips
    }

    private func readStopTimes(_ folder: URL, trips: Set<String>) throws -> [String: [StopTime]] {
        var times: [String: [StopTime]] = [:]
        let marker = Array("\(agency)_".utf8)
        let file = try CSVFile(url: folder.appending(path: "stop_times.txt"))
        let markedIDs = trips.allSatisfy { $0.utf8.starts(with: marker) }
        try file.rows(
            where: { !markedIDs || $0.contains(marker) },
            { row in
                let trip = row["trip_id"]
                guard trips.contains(trip) else { return }
                let arrivalText = row["arrival_time"].isEmpty ? row["departure_time"] : row["arrival_time"]
                let departureText = row["departure_time"].isEmpty ? arrivalText : row["departure_time"]
                if arrivalText.isEmpty { return }
                let arrival = try seconds(arrivalText)
                let departure = try seconds(departureText)
                times[trip, default: []].append(
                    StopTime(
                        stop: row["stop_id"], sequence: Int(row["stop_sequence"]) ?? 0,
                        arrival: arrival, departure: departure))
            })
        return times.mapValues { $0.sorted { $0.sequence < $1.sequence } }
    }

    private func readStops(_ folder: URL, ids: Set<String>) throws -> [String: Station] {
        var stops: [String: Station] = [:]
        try CSVFile(url: folder.appending(path: "stops.txt")).rows { row in
            let id = row["stop_id"]
            guard ids.contains(id), let latitude = Double(row["stop_lat"]), let longitude = Double(row["stop_lon"]) else { return }
            stops[id] = Station(name: row["stop_name"], coordinate: Coordinate(latitude: latitude, longitude: longitude))
        }
        return stops
    }

    private func readShapes(_ folder: URL, ids: Set<String>) throws -> [String: [Coordinate]] {
        var points: [String: [(Int, Coordinate)]] = [:]
        let shapes = try CSVFile(url: folder.appending(path: "shapes.txt"))
        let firstColumnIsID = shapes.columns["shape_id"] == 0
        let prefixes = Set(ids.map { Data("\($0),".utf8) })
        shapes.rows(
            where: { line in
                guard firstColumnIsID else { return true }
                guard let comma = line.firstIndex(of: 0x2C) else { return false }
                let id = line[line.startIndex...comma]
                return prefixes.contains(id) || id.first == 0x22
            },
            { row in
                guard ids.contains(row["shape_id"]), let latitude = Double(row["shape_pt_lat"]), let longitude = Double(row["shape_pt_lon"])
                else { return }
                points[row["shape_id"], default: []].append(
                    (Int(row["shape_pt_sequence"]) ?? 0, Coordinate(latitude: latitude, longitude: longitude)))
            })
        return points.mapValues { $0.sorted { $0.0 < $1.0 }.map(\.1) }
    }

    private func readServices(_ folder: URL, ids: [String]) throws -> [Service] {
        let wanted = Set(ids)
        var calendar: [String: Service] = [:]
        let calendarFile = folder.appending(path: "calendar.txt")
        let datesFile = folder.appending(path: "calendar_dates.txt")
        let hasCalendar = FileManager.default.fileExists(atPath: calendarFile.path)
        let hasDates = FileManager.default.fileExists(atPath: datesFile.path)
        guard hasCalendar || hasDates else { throw BundleError.noCalendar }
        if hasCalendar {
            try CSVFile(url: calendarFile).rows { row in
                let id = row["service_id"]
                guard wanted.contains(id) else { return }
                let days = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"].map { row[$0] }.joined()
                calendar[id] = Service(
                    weekdays: days, start: Int(row["start_date"]) ?? 0, end: Int(row["end_date"]) ?? 0,
                    added: [], removed: [])
            }
        }
        if hasDates {
            try CSVFile(url: datesFile).rows { row in
                let id = row["service_id"]
                guard wanted.contains(id), let date = Int(row["date"]) else { return }
                var service = calendar[id] ?? Service(weekdays: "0000000", start: 0, end: 0, added: [], removed: [])
                if row["exception_type"] == "1" { service.added.append(date) } else { service.removed.append(date) }
                calendar[id] = service
            }
        }
        return ids.map { id in
            var service = calendar[id] ?? Service(weekdays: "0000000", start: 0, end: 0, added: [], removed: [])
            service.added.sort()
            service.removed.sort()
            return service
        }
    }

    /// A shape's points, and each point's distance along it in metres.
    private typealias Track = (points: [Coordinate], metres: [Double])

    /// The stretch of a shape that a trip runs, from its first stop to its last, and its stops.
    private struct Run {
        let shape: Int
        let from: Double
        let to: Double
        let stops: [Coordinate]
    }

    /// Tells whether trips run on the same track.
    private struct TrackCheck {
        let full: [Track]
        let coarse: [Track]
        let tolerance: Double
        /// The metres between two points checked along a stretch of track.
        let spacing = 2_000.0

        /// Whether `run` lies along the shape `other`: each of its stops, and a point every
        /// `spacing` metres along its stretch of track, is within `tolerance` of that shape. A
        /// trip that runs against its shape has its stretch at one place, so its stops count.
        func lies(_ run: Run, along other: Int) -> Bool {
            if run.shape == other { return true }
            let shape = full[run.shape]
            var points = run.stops
            var index = 1
            var position = min(run.from, run.to)
            while position <= max(run.from, run.to) {
                while index < shape.metres.count - 1, shape.metres[index] < position { index += 1 }
                let (a, b) = (shape.metres[index - 1], shape.metres[index])
                let t = b > a ? min(max((position - a) / (b - a), 0), 1) : 0
                let (p, q) = (shape.points[index - 1], shape.points[index])
                points.append(
                    Coordinate(
                        latitude: p.latitude + (q.latitude - p.latitude) * t,
                        longitude: p.longitude + (q.longitude - p.longitude) * t))
                position += spacing
            }
            let target = coarse[other]
            return points.allSatisfy {
                Geometry.project($0, onto: target.points, metres: target.metres, from: 0).offTrack <= tolerance
            }
        }

        /// Whether two runs lie along each other's shapes, so that neither leaves the other's track.
        func same(_ a: Run, _ b: Run) -> Bool { lies(a, along: b.shape) && lies(b, along: a.shape) }
    }

    private func isAbroad(_ station: Station) -> Bool {
        stationsAbroad.contains(station.name)
            || !Self.lithuania.latitude.contains(station.coordinate.latitude)
            || !Self.lithuania.longitude.contains(station.coordinate.longitude)
    }

    /// Lines that share both ends but run on different tracks would all have the same name, and
    /// the app finds a starred or chosen line by its name. The one with the shortest track between
    /// its ends keeps the name; each other one gets the station of its own that lies farthest
    /// from the stations of the others: "Vilnius – Daugavpils – Rīgas Centrālā stacija" beside
    /// "Vilnius – Rīgas Centrālā stacija". A line with no station of its own gets a number.
    private func nameApartTheRoutesThatShareEnds(_ lines: inout [Line], trips: [Trip], stations: [Station]) {
        func distance(_ a: Int, _ b: Int) -> Double {
            LocalPlane.lithuania.distance(stations[a].coordinate, stations[b].coordinate)
        }
        // A trip's length is its track, or the straight hops between its stops where its stops
        // lie against its shape; a track is never shorter than those hops.
        func length(_ trip: Trip) -> Double {
            let hops = zip(trip.stops, trip.stops.dropFirst()).reduce(0) { $0 + distance($1.0.station, $1.1.station) }
            return max(abs(trip.stops.last!.metres - trip.stops.first!.metres), hops)
        }
        let groups = Dictionary(grouping: lines.indices) { Set(lines[$0].ends) }.values.filter { $0.count > 1 }
        for group in groups {
            let ends = Set(lines[group[0]].ends)
            let served = group.map { line in Set(trips.filter { $0.line == line }.flatMap { $0.stops.map(\.station) }) }
            let way = group.map { line in
                trips.filter { $0.line == line && Set([$0.stops.first!.station, $0.stops.last!.station]) == ends }
                    .map(length).min() ?? .infinity
            }
            let shortest = group.indices.min { (way[$0], $0) < (way[$1], $1) }!
            var taken: Set<String> = [lines[group[shortest]].name]
            var number = 1
            for position in group.indices where position != shortest {
                let line = group[position]
                let others = group.indices.filter { $0 != position }.reduce(into: Set<Int>()) { $0.formUnion(served[$1]) }
                let reach = { (station: Int) in others.map { distance(station, $0) }.min() ?? 0 }
                let own = served[position].subtracting(others).map { (station: $0, reach: reach($0)) }
                var name = lines[line].name
                if let via = own.max(by: { ($0.reach, stations[$1.station].name) < ($1.reach, stations[$0.station].name) }) {
                    let ends = lines[line].ends
                    name = [ends[0], via.station, ends[ends.count - 1]].map { stations[$0].name }.joined(separator: " – ")
                }
                var unique = name
                while taken.contains(unique) {
                    number += 1
                    unique = "\(name) (\(number))"
                }
                taken.insert(unique)
                lines[line].name = unique
            }
        }
    }

    /// Moves the trips of a rare short line, whose ends both lie on a longer line's track, onto
    /// that longer line.
    private func mergeShortTurns(lines: [Line], trips: [Trip], runs lineRuns: [Run], track: TrackCheck) -> ([Line], [Trip]) {
        let paths = trips.map { Set($0.stops.map(\.station)) }
        let span = Dictionary(trips.map { ($0.line, $0.stops.count) }, uniquingKeysWith: max)
        let count = Dictionary(trips.map { ($0.line, 1) }, uniquingKeysWith: +)
        var target = Array(lines.indices)
        for (index, line) in lines.enumerated() {
            let covering = trips.indices
                .filter {
                    trips[$0].line != index && paths[$0].isSuperset(of: line.ends)
                        && track.lies(lineRuns[index], along: trips[$0].shape)
                }
                .map { trips[$0].line }
            if let longest = covering.max(by: { (span[$0] ?? 0, $1) < (span[$1] ?? 0, $0) }),
                (span[longest] ?? 0) > (span[index] ?? 0),
                (count[index] ?? 0) <= 2 * (count[longest] ?? 0)
            {
                target[index] = longest
            }
        }
        func root(_ line: Int) -> Int {
            var line = line
            var steps = 0
            while target[line] != line, steps < lines.count {
                line = target[line]
                steps += 1
            }
            return line
        }
        let kept = lines.indices.filter { root($0) == $0 }
        let newIndex = Dictionary(uniqueKeysWithValues: kept.enumerated().map { ($1, $0) })
        var merged = kept.map { lines[$0] }
        var moved = trips
        for index in moved.indices {
            let line = newIndex[root(moved[index].line)]!
            if lines[moved[index].line].international { merged[line].international = true }
            moved[index].line = line
        }
        return (merged, moved)
    }

    private func flagFastSections(_ stops: [TripStop], trip: GTFSTrip, stations: [Station], report: inout BundleReport) {
        for (a, b) in zip(stops, stops.dropFirst()) {
            let time = Double(b.arrival - a.departure)
            let distance = b.metres - a.metres
            if time > 0, distance / time > fastSectionSpeed {
                report.fastSections.append(
                    "\(trip.code) \(stations[a.station].name) → \(stations[b.station].name): "
                        + "\(Int((distance / 1000).rounded())) km in \(Int(time / 60)) min")
            }
        }
    }

    private func seconds(_ text: String) throws -> Int {
        let pieces = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        let parts = pieces.compactMap { Int($0) }
        guard pieces.count == 3, parts.count == 3,
            parts[0] >= 0, parts[1] >= 0, parts[2] >= 0, parts[1] < 60, parts[2] < 60
        else { throw BundleError.badTime(text) }
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    }

    private func orderedUnique<T: Hashable>(_ values: [T]) -> [T] {
        var seen: Set<T> = []
        return values.filter { seen.insert($0).inserted }
    }
}
