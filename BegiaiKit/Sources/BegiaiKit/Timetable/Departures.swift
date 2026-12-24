import Foundation

public struct Departure: Identifiable, Equatable, Sendable {
    public struct ID: Hashable, Sendable {
        public let trip: Int
        public let day: ServiceDate
        public let stop: Int
    }

    public let id: ID
    public let time: Date
    public let destination: String
    public let startsHere: Bool
    public let tomorrow: Bool
}

/// What can make a station board worth re-querying: the station, the timetable feed, the whole
/// minute (the board shows whole minutes), or the earliest cached departure passing. Seconds
/// within a minute change none of these, so a board re-queries at most once a minute, plus once
/// when its first departure leaves.
public struct DepartureBoardKey: Equatable, Sendable {
    public let station: Int
    public let feedDate: Int
    public let minute: Int
    public let earliestPassed: Bool

    public init(station: Int, feedDate: Int, at now: Date, earliestDeparture: Date? = nil) {
        self.station = station
        self.feedDate = feedDate
        self.minute = Int(now.timeIntervalSinceReferenceDate / 60)
        self.earliestPassed = earliestDeparture.map { now > $0 } ?? false
    }
}

public struct FirstTrain: Equatable, Sendable {
    public let time: Date
    public let origin: String
    public let destination: String
}

extension MotionEngine {
    public func departures(from station: Int, at date: Date, limit: Int = 8) -> [Departure] {
        guard callsByStation.indices.contains(station), limit > 0 else { return [] }
        let (yesterday, today) = todayAndYesterday(at: date)
        let tomorrow = day(today.date.adding(days: 1))
        let tomorrowStart = today.nextMidnight
        let calls = callsByStation[station]
        if limit == 1 {
            var earliest: (time: Date, trip: Int, day: ServiceDate, stop: Int)?
            for serviceDay in [yesterday, today, tomorrow] {
                for call in calls where serviceDay.tripSet.contains(call.trip) {
                    let time = serviceDay.zero.addingTimeInterval(schedule(of: call.trip).departures[call.stop])
                    guard time >= date else { continue }
                    if earliest == nil || time < earliest!.time {
                        earliest = (time, call.trip, serviceDay.date, call.stop)
                    }
                }
            }
            guard let best = earliest else { return [] }
            let stops = timetable.trips[best.trip].stops
            return [
                Departure(
                    id: Departure.ID(trip: best.trip, day: best.day, stop: best.stop), time: best.time,
                    destination: timetable.stations[stops[stops.count - 1].station].name,
                    startsHere: best.stop == 0, tomorrow: best.time >= tomorrowStart)
            ]
        }
        var rows: [Departure] = []
        for serviceDay in [yesterday, today, tomorrow] {
            for call in calls where serviceDay.tripSet.contains(call.trip) {
                let time = serviceDay.zero.addingTimeInterval(schedule(of: call.trip).departures[call.stop])
                guard time >= date else { continue }
                let stops = timetable.trips[call.trip].stops
                rows.append(
                    Departure(
                        id: Departure.ID(trip: call.trip, day: serviceDay.date, stop: call.stop), time: time,
                        destination: timetable.stations[stops[stops.count - 1].station].name,
                        startsHere: call.stop == 0, tomorrow: time >= tomorrowStart))
            }
        }
        rows.sort { $0.time < $1.time }
        if rows.count > limit { rows.removeSubrange(limit...) }
        return rows
    }

    public func firstTrain(after date: Date) -> FirstTrain? {
        let (yesterday, today) = todayAndYesterday(at: date)
        let tomorrow = day(today.date.adding(days: 1))
        var earliest: (time: Date, trip: Int)?
        for serviceDay in [yesterday, today, tomorrow] {
            for index in serviceDay.trips {
                let time = serviceDay.zero.addingTimeInterval(schedule(of: index).departures[0])
                guard time >= date else { continue }
                if earliest == nil || time < earliest!.time {
                    earliest = (time, index)
                }
            }
        }
        guard let best = earliest else { return nil }
        let stops = timetable.trips[best.trip].stops
        return FirstTrain(
            time: best.time, origin: timetable.stations[stops[0].station].name,
            destination: timetable.stations[stops[stops.count - 1].station].name)
    }

    public func bigStations(minimumTrips: Int = 10, spacingMetres: Double = 25_000) -> Set<Int> {
        let count = callsPerStation
        var kept: [Int] = []
        for station in count.indices.sorted(by: { count[$0] > count[$1] }) where count[station] >= minimumTrips {
            let here = timetable.stations[station].coordinate
            if kept.allSatisfy({ timetable.stations[$0].coordinate.metres(to: here) > spacingMetres }) {
                kept.append(station)
            }
        }
        return Set(kept)
    }
}

extension Timetable {
    /// How many trips call at each station, by station index: how busy the station is.
    public var callsPerStation: [Int] {
        var count = Array(repeating: 0, count: stations.count)
        for trip in trips {
            for stop in trip.stops { count[stop.station] += 1 }
        }
        return count
    }
}

extension Coordinate {
    public func metres(to other: Coordinate) -> Double {
        let north = (other.latitude - latitude) * 110_540
        let east = (other.longitude - longitude) * 111_320 * cos(latitude * .pi / 180)
        return (north * north + east * east).squareRoot()
    }
}
