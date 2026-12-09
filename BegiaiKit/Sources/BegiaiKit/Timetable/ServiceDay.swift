import Foundation

public struct ServiceDate: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date) {
        let parts = Vilnius.calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    public var number: Int { year * 10_000 + month * 100 + day }

    public var midnight: Date {
        Vilnius.calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    public var timetableZero: Date {
        Vilnius.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
            .addingTimeInterval(-12 * 3600)
    }

    public var weekdayIndex: Int {
        (Vilnius.calendar.component(.weekday, from: midnight) + 5) % 7
    }

    public func adding(days: Int) -> ServiceDate {
        ServiceDate(Vilnius.calendar.date(byAdding: .day, value: days, to: midnight)!)
    }

    public static func < (a: ServiceDate, b: ServiceDate) -> Bool { a.number < b.number }

    public var description: String { String(number) }
}

/// A trip of a service day, and how far into that day the moment is.
struct RunningTrip: Equatable, Sendable {
    let trip: Int
    let day: ServiceDate
    let seconds: Double
}

extension Service {
    public func runs(on day: ServiceDate) -> Bool {
        runs(on: day.number, weekdayIndex: day.weekdayIndex)
    }

    func runs(on number: Int, weekdayIndex: Int) -> Bool {
        if removed.contains(number) { return false }
        if added.contains(number) { return true }
        guard start <= number, number <= end else { return false }
        let utf8 = weekdays.utf8
        guard weekdayIndex >= 0, weekdayIndex < utf8.count else { return false }
        return utf8[utf8.index(utf8.startIndex, offsetBy: weekdayIndex)] == UInt8(ascii: "1")
    }
}

private struct DuplicateKey: Hashable {
    let code: String
    let station: Int
    let departure: Int
}

extension Timetable {
    public func trips(on day: ServiceDate) -> [Int] {
        let number = day.number
        let weekday = day.weekdayIndex
        let activeServices = services.map { $0.runs(on: number, weekdayIndex: weekday) }
        var seen: Set<DuplicateKey> = []
        return trips.indices.filter { index in
            let trip = trips[index]
            guard trip.stops.count >= 2, activeServices.indices.contains(trip.service), activeServices[trip.service]
            else { return false }
            return seen.insert(DuplicateKey(code: trip.code, station: trip.stops[0].station, departure: trip.stops[0].departure)).inserted
        }
    }

    func runningTrips(at date: Date, until end: (Int) -> Double, days: (ServiceDate) -> ServiceDay) -> [RunningTrip] {
        let today = ServiceDate(date)
        return runningTrips(at: date, yesterday: days(today.adding(days: -1)), today: days(today), until: end)
    }

    func runningTrips(at date: Date, yesterday: ServiceDay, today: ServiceDay, until end: (Int) -> Double) -> [RunningTrip] {
        var result: [RunningTrip] = []
        for day in [yesterday, today] {
            let seconds = date.timeIntervalSince(day.zero)
            for index in day.trips {
                let stops = trips[index].stops
                if seconds >= Double(stops[0].departure),
                    seconds < max(Double(stops[stops.count - 1].arrival), end(index))
                {
                    result.append(RunningTrip(trip: index, day: day.date, seconds: seconds))
                }
            }
        }
        return result
    }
}
