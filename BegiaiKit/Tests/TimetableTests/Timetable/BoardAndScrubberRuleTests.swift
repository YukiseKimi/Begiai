import BegiaiKit
import BegiaiKitTestSupport
import Foundation
import Testing

/// Rules for station departure boards and the 24-hour preview scrubber, checked over seeded
/// timetables and Vilnius civil days including spring-forward (23 h), fall-back (25 h), and
/// overnight past-midnight trips.
@Suite("Board and scrubber rules", .sealed, .timeLimit(.minutes(1)))
struct BoardAndScrubberRuleTests {
    @Test(arguments: GeneratedBoardCase.all)
    func departureBoardOrdersUpcomingTrainsAndFlagsTomorrow(_ boardCase: GeneratedBoardCase) {
        let engine = MotionEngine(timetable: boardCase.timetable)
        let moments = boardCase.queryMoments()
        let limits = [1, 3, 8, 20]

        for now in moments {
            let today = ServiceDate(now)
            let nextMidnight = today.adding(days: 1).midnight
            let expected = Self.expectedDepartures(
                from: boardCase.station, in: boardCase.timetable, engine: engine, at: now, today: today
            )
            let fullBoard = engine.departures(from: boardCase.station, at: now, limit: Int.max)

            #expect(
                fullBoard.count == expected.count,
                "\(boardCase): at \(now) expected \(expected.count) total departures, got \(fullBoard.count)"
            )
            #expect(
                Set(fullBoard.map(\.id)) == Set(expected.map(\.id)),
                "\(boardCase): at \(now) full board IDs disagreed with timetable oracle"
            )
            #expect(
                fullBoard.map(\.time) == expected.map(\.time),
                "\(boardCase): at \(now) full board departure times disagreed with timetable oracle"
            )

            for limit in limits {
                let board = engine.departures(from: boardCase.station, at: now, limit: limit)
                let expectedPrefix = Array(fullBoard.prefix(limit))
                #expect(
                    board == expectedPrefix,
                    "\(boardCase): at \(now) with limit \(limit) board disagreed with fullBoard.prefix(\(limit))"
                )

                var previousTime: Date?
                for (index, departure) in board.enumerated() {
                    let deltaSeconds = departure.time.timeIntervalSince(now)
                    let minutesUntil = Int((deltaSeconds / 60).rounded(.up))
                    #expect(
                        departure.time >= now,
                        "\(boardCase): row \(index) departed before query \(now): \(departure.time)"
                    )
                    #expect(
                        minutesUntil >= 0,
                        "\(boardCase): row \(index) had negative minutes \(minutesUntil) at \(now)"
                    )
                    if let previousTime {
                        #expect(
                            departure.time >= previousTime,
                            "\(boardCase): row \(index) time \(departure.time) precedes previous \(previousTime)"
                        )
                    }
                    let expectedTomorrow = departure.time >= nextMidnight
                    #expect(
                        departure.tomorrow == expectedTomorrow,
                        "\(boardCase): row \(index) at \(departure.time) had tomorrow=\(departure.tomorrow), expected \(expectedTomorrow) (nextMidnight=\(nextMidnight))"
                    )
                    previousTime = departure.time
                }
            }
        }
    }

    private static func expectedDepartures(
        from station: Int,
        in timetable: Timetable,
        engine: MotionEngine,
        at now: Date,
        today: ServiceDate
    ) -> [(id: Departure.ID, time: Date)] {
        var rows: [(id: Departure.ID, time: Date)] = []
        for day in [today.adding(days: -1), today, today.adding(days: 1)] {
            let zero = day.timetableZero
            for tripIndex in timetable.trips(on: day) {
                let stops = timetable.trips[tripIndex].stops
                let departures = engine.schedule(of: tripIndex).departures
                for stopIndex in 0..<(stops.count - 1) where stops[stopIndex].station == station {
                    let time = zero.addingTimeInterval(departures[stopIndex])
                    if time >= now {
                        rows.append((Departure.ID(trip: tripIndex, day: day, stop: stopIndex), time))
                    }
                }
            }
        }
        rows.sort { $0.time < $1.time }
        return rows
    }

    @Test(arguments: GeneratedCivilDay.all)
    func scrubberFractionAndDateClampAndRoundTripAcrossDST(_ civilDay: GeneratedCivilDay) {
        let day = civilDay.day
        let start = day.midnight
        let end = day.adding(days: 1).midnight
        let lastMinute = end.addingTimeInterval(-60)

        for fraction in civilDay.fractions() {
            let date = PreviewTimeRules.date(forFraction: fraction, on: day)
            #expect(
                date >= start && date <= lastMinute,
                "\(civilDay): fraction \(fraction) produced \(date) outside [\(start), \(lastMinute)]"
            )
            let offsetSeconds = Int(date.timeIntervalSince(start).rounded())
            #expect(
                offsetSeconds % 60 == 0,
                "\(civilDay): fraction \(fraction) produced non-whole-minute offset \(offsetSeconds)s"
            )
        }

        // Check out-of-range and in-range dates always produce finite fractions in 0...1.
        for date in civilDay.probeDates() {
            let fraction = PreviewTimeRules.fraction(of: date, on: day)
            #expect(
                fraction.isFinite && fraction >= 0 && fraction <= 1,
                "\(civilDay): fraction(of: \(date)) was \(fraction), expected finite value in 0...1"
            )
        }

        // Whole-minute dates across the civil day round-trip cleanly through fraction -> date.
        let totalMinutes = Int(end.timeIntervalSince(start) / 60)
        for minute in civilDay.wholeMinutes(totalMinutes: totalMinutes) {
            let target = start.addingTimeInterval(Double(minute * 60))
            let fraction = PreviewTimeRules.fraction(of: target, on: day)
            #expect(
                fraction.isFinite && fraction >= 0 && fraction <= 1,
                "\(civilDay): minute \(minute) gave fraction \(fraction)"
            )
            let roundTripped = PreviewTimeRules.date(forFraction: fraction, on: day)
            #expect(
                roundTripped == target,
                "\(civilDay): minute \(minute) round-tripped to \(roundTripped) instead of \(target)"
            )
        }
    }

    @Test(arguments: GeneratedCivilDay.all)
    func scrubberStepClampsToCivilDayBounds(_ civilDay: GeneratedCivilDay) {
        let day = civilDay.day
        let start = day.midnight
        let lastMinute = day.adding(days: 1).midnight.addingTimeInterval(-60)

        for (anchor, delta) in civilDay.stepPairs() {
            let result = PreviewTimeRules.stepped(from: anchor, minutes: delta, on: day)
            #expect(
                result >= start && result <= lastMinute,
                "\(civilDay): stepped(from: \(anchor), minutes: \(delta)) produced \(result) outside [\(start), \(lastMinute)]"
            )
        }
    }

    @Test(arguments: GeneratedCivilDay.all)
    func scrubberPlaybackAlwaysWrapsStrictlyInsideCivilDay(_ civilDay: GeneratedCivilDay) {
        let day = civilDay.day
        let start = day.midnight
        let nextMidnight = day.adding(days: 1).midnight

        for (anchor, elapsed) in civilDay.advancePairs() {
            let result = PreviewTimeRules.advanced(from: anchor, elapsedRealSeconds: elapsed, on: day)
            #expect(
                result >= start && result < nextMidnight,
                "\(civilDay): advanced(from: \(anchor), elapsed: \(elapsed)) produced \(result) outside [\(start), \(nextMidnight))"
            )
        }
    }
}

/// A seeded timetable and station query case for departure-board invariants.
struct GeneratedBoardCase: Sendable, CustomTestStringConvertible {
    static let seed: UInt64 = 0xB0AD_2026
    static let count = 120

    static let interestingDays = [
        ServiceDate(year: 2026, month: 3, day: 28), ServiceDate(year: 2026, month: 3, day: 29),
        ServiceDate(year: 2026, month: 10, day: 24), ServiceDate(year: 2026, month: 10, day: 25),
        ServiceDate(year: 2027, month: 3, day: 27), ServiceDate(year: 2027, month: 3, day: 28),
        ServiceDate(year: 2027, month: 10, day: 30), ServiceDate(year: 2027, month: 10, day: 31),
        ServiceDate(year: 2026, month: 11, day: 17), ServiceDate(year: 2026, month: 6, day: 15),
    ]

    static let all: [GeneratedBoardCase] = {
        var random = SplitMix64(seed: seed)
        return (0..<count).map { GeneratedBoardCase(number: $0, random: &random) }
    }()

    let number: Int
    let day: ServiceDate
    let station: Int
    let timetable: Timetable
}

extension GeneratedBoardCase {
    init(number: Int, random: inout SplitMix64) {
        self.number = number
        if Int.random(in: 0..<4, using: &random) == 0 {
            day = ServiceDate(year: 2026, month: 1, day: 1).adding(days: Int.random(in: 0..<729, using: &random))
        } else {
            day = Self.interestingDays.randomElement(using: &random)!
        }

        let stationCount = Int.random(in: 3...5, using: &random)
        let stationMetres = (0..<stationCount).map { Double($0) * 15_000 }
        let stations = stationMetres.enumerated().map { index, metres in
            Station(name: "S\(index)", coordinate: Coordinate(latitude: 55, longitude: 24 + metres / 64_000))
        }
        let shape = Shape(
            points: [0, max(stationMetres.last!, 1)].map {
                ShapePoint(coordinate: Coordinate(latitude: 55, longitude: 24 + $0 / 64_000), metres: $0)
            }
        )
        let line = Line(name: "S0 – S\(stationCount - 1)", ends: [0, stationCount - 1], international: false)
        let services = [
            Service(weekdays: "1111111", start: 20_250_101, end: 20_281_231, added: [], removed: []),
            Service(weekdays: "1111100", start: 20_250_101, end: 20_281_231, added: [], removed: []),
            Service(weekdays: "0000011", start: 20_250_101, end: 20_281_231, added: [], removed: []),
        ]

        let tripCount = Int.random(in: 3...10, using: &random)
        var trips: [Trip] = []
        for tripIndex in 0..<tripCount {
            var time =
                switch Int.random(in: 0..<4, using: &random) {
                case 0: Int.random(in: 0..<(5 * 3600), using: &random)
                case 1: Int.random(in: (21 * 3600)..<(25 * 3600), using: &random)
                case 2: Int.random(in: (23 * 3600)..<(27 * 3600), using: &random)
                default: Int.random(in: 0..<(24 * 3600), using: &random)
                }
            time -= time % 60
            var stops: [TripStop] = []
            for stopIndex in 0..<stationCount {
                if stopIndex > 0 {
                    time += Int.random(in: 5...50, using: &random) * 60
                }
                let arrival = time
                if stopIndex > 0 && stopIndex < stationCount - 1 && Bool.random(using: &random) {
                    time += Int.random(in: 1...5, using: &random) * 60
                }
                stops.append(TripStop(station: stopIndex, arrival: arrival, departure: time, metres: stationMetres[stopIndex]))
            }
            let serviceIndex = tripIndex == 0 ? 0 : Int.random(in: 0..<services.count, using: &random)
            trips.append(
                Trip(
                    id: "t\(tripIndex)", code: "\(tripIndex + 1)", line: 0, shape: 0,
                    service: serviceIndex, stops: stops
                )
            )
        }

        // Query any non-terminal station (and occasionally the last station to check empty boards).
        station = Int.random(in: 0..<stationCount, using: &random)
        timetable = Timetable(
            feedDate: day.number, stations: stations, lines: [line], shapes: [shape],
            trips: trips, services: services
        )
    }

    func queryMoments() -> [Date] {
        var random = SplitMix64(seed: Self.seed &+ UInt64(number))
        let start = day.midnight
        let nextMidnight = day.adding(days: 1).midnight
        let daySeconds = nextMidnight.timeIntervalSince(start)
        var moments: [Date] = [
            start,
            start.addingTimeInterval(30 * 60),
            start.addingTimeInterval(3 * 3600),
            nextMidnight.addingTimeInterval(-60),
            nextMidnight.addingTimeInterval(-1),
            nextMidnight,
        ]
        for _ in 0..<8 {
            moments.append(start.addingTimeInterval(Double.random(in: 0..<daySeconds, using: &random)))
        }
        return moments
    }

    var testDescription: String {
        "board case \(number) on \(day), station S\(station), \(timetable.trips.count) trips"
    }
}

/// A seeded Vilnius civil day for PreviewTimeRules scrubber invariants.
struct GeneratedCivilDay: Sendable, CustomTestStringConvertible {
    static let seed: UInt64 = 0x5C8B_2026

    static let dstDays = [
        ServiceDate(year: 2026, month: 3, day: 28),
        ServiceDate(year: 2026, month: 3, day: 29),  // 23h spring-forward
        ServiceDate(year: 2026, month: 10, day: 24),
        ServiceDate(year: 2026, month: 10, day: 25),  // 25h fall-back
        ServiceDate(year: 2027, month: 3, day: 27),
        ServiceDate(year: 2027, month: 3, day: 28),  // 23h spring-forward
        ServiceDate(year: 2027, month: 10, day: 30),
        ServiceDate(year: 2027, month: 10, day: 31),  // 25h fall-back
    ]

    static let all: [GeneratedCivilDay] = {
        var random = SplitMix64(seed: seed)
        var days = dstDays
        for _ in 0..<24 {
            days.append(ServiceDate(year: 2026, month: 1, day: 1).adding(days: Int.random(in: 0..<729, using: &random)))
        }
        return days.enumerated().map { GeneratedCivilDay(number: $0.offset, day: $0.element) }
    }()

    let number: Int
    let day: ServiceDate

    func fractions() -> [Double] {
        var random = SplitMix64(seed: Self.seed &+ UInt64(number) &* 31)
        var values: [Double] = [
            -.infinity, -10.0, -1.0, -0.0001, 0.0, 0.5, 1.0, 1.0001, 2.0, 10.0, .infinity, .nan,
        ]
        for _ in 0..<40 {
            values.append(Double.random(in: -2.0...3.0, using: &random))
        }
        return values
    }

    func probeDates() -> [Date] {
        var random = SplitMix64(seed: Self.seed &+ UInt64(number) &* 37)
        let start = day.midnight
        let duration = day.adding(days: 1).midnight.timeIntervalSince(start)
        var dates: [Date] = [
            start.addingTimeInterval(-7200),
            start.addingTimeInterval(-1),
            start,
            start.addingTimeInterval(duration - 60),
            start.addingTimeInterval(duration),
            start.addingTimeInterval(duration + 7200),
        ]
        for _ in 0..<30 {
            dates.append(start.addingTimeInterval(Double.random(in: -3600...(duration + 3600), using: &random)))
        }
        return dates
    }

    func wholeMinutes(totalMinutes: Int) -> [Int] {
        var random = SplitMix64(seed: Self.seed &+ UInt64(number) &* 41)
        var minutes = Set([0, 1, 59, 60, 179, 180, 181, 239, 240, totalMinutes / 2, totalMinutes - 2, totalMinutes - 1])
        for _ in 0..<40 {
            minutes.insert(Int.random(in: 0..<totalMinutes, using: &random))
        }
        return minutes.filter { $0 >= 0 && $0 < totalMinutes }.sorted()
    }

    func stepPairs() -> [(Date, Int)] {
        var random = SplitMix64(seed: Self.seed &+ UInt64(number) &* 43)
        let start = day.midnight
        let duration = day.adding(days: 1).midnight.timeIntervalSince(start)
        let edgeSteps = [-100_000, -1500, -60, -15, 0, 15, 60, 1500, 100_000]
        var pairs: [(Date, Int)] = []
        for step in edgeSteps {
            pairs.append((start, step))
            pairs.append((start.addingTimeInterval(duration - 60), step))
        }
        for _ in 0..<40 {
            let anchor = start.addingTimeInterval(Double.random(in: -1800...(duration + 1800), using: &random))
            let step = Int.random(in: -3000...3000, using: &random)
            pairs.append((anchor, step))
        }
        return pairs
    }

    func advancePairs() -> [(Date, Double)] {
        var random = SplitMix64(seed: Self.seed &+ UInt64(number) &* 47)
        let start = day.midnight
        let duration = day.adding(days: 1).midnight.timeIntervalSince(start)
        let edgeElapsed: [Double] = [
            -.infinity, -100_000, -3600, -1, -0.001, 0, 0.001, 1, 60, 2880, 86_400, 1_000_000, .infinity, .nan,
        ]
        var pairs: [(Date, Double)] = []
        for elapsed in edgeElapsed {
            pairs.append((start, elapsed))
            pairs.append((start.addingTimeInterval(duration - 1), elapsed))
        }
        for _ in 0..<40 {
            let anchor = start.addingTimeInterval(Double.random(in: 0..<duration, using: &random))
            let elapsed = Double.random(in: -200_000...200_000, using: &random)
            pairs.append((anchor, elapsed))
        }
        return pairs
    }

    var testDescription: String {
        let hours = Int((day.adding(days: 1).midnight.timeIntervalSince(day.midnight) / 3600).rounded())
        return "civil day \(number) (\(day), \(hours)h)"
    }
}
