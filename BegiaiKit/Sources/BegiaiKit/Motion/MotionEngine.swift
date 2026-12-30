import Foundation

public struct TrainState: Equatable, Sendable, Identifiable {
    public struct ID: Hashable, Sendable {
        public let trip: Int
        public let day: ServiceDate

        public init(trip: Int, day: ServiceDate) {
            self.trip = trip
            self.day = day
        }
    }

    public enum Phase: Equatable, Sendable {
        case boarding
        case atStation
        case running
        case arrived
    }

    public let trip: Int
    public let day: ServiceDate
    public let phase: Phase
    public let metres: Double
    public let coordinate: Coordinate
    public let heading: Double
    public let speed: Double
    public let lastStop: Int
    public let nextStop: Int

    public var id: ID { ID(trip: trip, day: day) }
}

public struct MotionEngine: Sendable {
    public static let minimumDwell = 30.0
    public static let borrowLimit = 120.0 / 3.6
    public static let minimumRun = 30.0

    public let timetable: Timetable
    /// The name of each station, by station index.
    public let stationNames: [String]
    /// Station names pre-folded for diacritic-insensitive search.
    public let foldedStationNames: [String]
    /// Line names pre-folded for diacritic-insensitive search.
    public let foldedLineNames: [String]
    /// Sorted unique line indices calling at each station, by station index.
    public let linesByStation: [[Int]]
    /// First station index for each station name, for O(1) lookup of starred stations.
    public let stationIndexByName: [String: Int]
    /// How many trips call at each station, by station index: the search puts busier stations
    /// first. Counted once here, not at each keystroke.
    public let callsPerStation: [Int]
    /// Non-terminal calls `(trip, stop)` indexed by station, so departure boards scan only trips
    /// calling at that station.
    let callsByStation: [[(trip: Int, stop: Int)]]
    private let schedules: [(arrivals: [Double], departures: [Double])]
    private let tripWindows: [(start: Double, end: Double)]
    private let days = DayCache()

    public init(timetable: Timetable) {
        self.timetable = timetable
        let names = timetable.stations.map(\.name)
        stationNames = names
        foldedStationNames = names.map(StationSearch.fold)
        foldedLineNames = timetable.lines.map { StationSearch.fold($0.name) }
        var byName: [String: Int] = Dictionary(minimumCapacity: names.count)
        for (index, name) in names.enumerated() where byName[name] == nil {
            byName[name] = index
        }
        stationIndexByName = byName
        callsPerStation = timetable.callsPerStation
        var byStation = Array(repeating: [(trip: Int, stop: Int)](), count: timetable.stations.count)
        var lineSetsByStation = Array(repeating: Set<Int>(), count: timetable.stations.count)
        for (tripIndex, trip) in timetable.trips.enumerated() {
            let validLine = timetable.lines.indices.contains(trip.line)
            for stopIndex in trip.stops.indices {
                let station = trip.stops[stopIndex].station
                guard byStation.indices.contains(station) else { continue }
                if stopIndex < trip.stops.count - 1 {
                    byStation[station].append((tripIndex, stopIndex))
                }
                if validLine {
                    lineSetsByStation[station].insert(trip.line)
                }
            }
        }
        callsByStation = byStation
        linesByStation = lineSetsByStation.map { $0.sorted() }
        let builtSchedules = timetable.trips.map(Self.times)
        schedules = builtSchedules
        tripWindows = zip(timetable.trips, builtSchedules).map { trip, schedule in
            guard let first = trip.stops.first, let last = trip.stops.last else { return (0, 0) }
            return (Double(first.departure), max(Double(last.arrival), schedule.arrivals.last ?? 0))
        }
    }

    public func schedule(of trip: Int) -> (arrivals: [Double], departures: [Double]) {
        schedules[trip]
    }

    public func trains(at date: Date) -> [TrainState] {
        let (yesterday, today) = days.todayAndYesterday(at: date, in: timetable)
        var serviceDays = [yesterday, today]
        if date >= today.nextZero { serviceDays.append(day(today.date.adding(days: 1))) }
        var states: [TrainState] = []
        for serviceDay in serviceDays {
            let seconds = date.timeIntervalSince(serviceDay.zero)
            for index in serviceDay.trips {
                let window = tripWindows[index]
                if seconds >= window.start, seconds < window.end,
                    let train = state(of: RunningTrip(trip: index, day: serviceDay.date, seconds: seconds))
                {
                    states.append(train)
                }
            }
        }
        return states
    }

    func day(_ date: ServiceDate) -> ServiceDay {
        days.day(date, in: timetable)
    }

    func todayAndYesterday(at date: Date) -> (yesterday: ServiceDay, today: ServiceDay) {
        days.todayAndYesterday(at: date, in: timetable)
    }

    func today(at date: Date) -> ServiceDay {
        days.today(at: date, in: timetable)
    }

    /// The train with this ID at a moment, so that a chosen train stays chosen as it moves.
    /// Nil once it arrives.
    public func train(_ id: TrainState.ID, at date: Date) -> TrainState? {
        guard timetable.trips.indices.contains(id.trip) else { return nil }
        let zero = day(id.day).zero
        let train = state(of: RunningTrip(trip: id.trip, day: id.day, seconds: date.timeIntervalSince(zero)))
        return train?.phase == .arrived ? nil : train
    }

    /// The train with this ID while it is running on the map (between first departure and final
    /// arrival). Nil before it departs and once it arrives.
    public func runningTrain(_ id: TrainState.ID, at date: Date) -> TrainState? {
        guard let train = train(id, at: date), train.phase != .boarding else { return nil }
        return train
    }

    func state(of running: RunningTrip) -> TrainState? {
        let trip = timetable.trips[running.trip]
        let stops = trip.stops
        guard stops.count >= 2 else { return nil }
        let (arrivals, departures) = schedules[running.trip]
        let now = running.seconds
        let last = stops.count - 1
        let phase: TrainState.Phase
        var metres: Double
        var speed = 0.0
        var lastStop: Int
        var nextStop: Int
        if now < departures[0] {
            (phase, metres, lastStop, nextStop) = (.boarding, stops[0].metres, 0, min(1, last))
        } else if now >= arrivals[last] {
            (phase, metres, lastStop, nextStop) = (.arrived, stops[last].metres, last, last)
        } else {
            var k = 0
            while k < last, now >= arrivals[k + 1] { k += 1 }
            if now < departures[k] {
                (phase, metres, lastStop, nextStop) = (.atStation, stops[k].metres, k, min(k + 1, last))
            } else {
                let motion = SpeedProfile.distance(
                    length: stops[k + 1].metres - stops[k].metres,
                    duration: arrivals[k + 1] - departures[k],
                    elapsed: now - departures[k])
                (phase, metres, speed, lastStop, nextStop) = (.running, stops[k].metres + motion.metres, motion.speed, k, k + 1)
            }
        }
        return timetable.shapes[trip.shape].point(atMetres: metres).map { point in
            TrainState(
                trip: running.trip, day: running.day, phase: phase, metres: metres, coordinate: point.coordinate,
                heading: point.heading, speed: speed, lastStop: lastStop, nextStop: nextStop)
        }
    }

    static func times(of trip: Trip) -> (arrivals: [Double], departures: [Double]) {
        let stops = trip.stops
        var arrivals = stops.map { Double($0.arrival) }
        var departures = stops.map { Double($0.departure) }
        for k in stops.indices.dropFirst() {
            if k < stops.count - 1, arrivals[k] >= departures[k] {
                let run = arrivals[k] - Self.minimumDwell - departures[k - 1]
                let length = stops[k].metres - stops[k - 1].metres
                if run > 0, length / run < Self.borrowLimit { arrivals[k] = departures[k] - Self.minimumDwell }
            }
            arrivals[k] = max(arrivals[k], departures[k - 1] + Self.minimumRun)
            departures[k] = max(departures[k], arrivals[k])
        }
        return (arrivals, departures)
    }
}
