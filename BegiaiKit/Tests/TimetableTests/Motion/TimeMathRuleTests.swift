import BegiaiKit
import BegiaiKitTestSupport
import Foundation
import Testing

/// Rules of the time math that hold for every trip at every moment, checked over trips and
/// times generated from a fixed seed: many run at night on the days the clocks change in
/// Vilnius, and many run over midnight. A failure names its case; the same case comes back on
/// each run.
@Suite("Time math rules", .sealed, .timeLimit(.minutes(1)))
struct TimeMathRuleTests {
    @Test(arguments: GeneratedTrip.all)
    func aTrainNeverGoesBackAlongItsRoute(_ trip: GeneratedTrip) {
        let engine = MotionEngine(timetable: trip.timetable)
        var last: (seconds: Double, metres: Double, lastStop: Int)?
        for seconds in trip.moments() {
            guard let train = trip.train(engine, at: seconds) else { continue }
            if let last {
                #expect(
                    train.metres >= last.metres,
                    "\(trip): at \(seconds) s expected at least \(last.metres) m (as at \(last.seconds) s), got \(train.metres) m")
                #expect(
                    train.lastStop >= last.lastStop,
                    "\(trip): at \(seconds) s expected last stop at least \(last.lastStop), got \(train.lastStop)")
            }
            last = (seconds, train.metres, train.lastStop)
        }
        #expect(last != nil, "\(trip): expected the train at some moment, got it at none")
    }

    @Test(arguments: GeneratedTrip.all)
    func aRunningTrainIsBetweenTheStationItLeftAndTheNext(_ trip: GeneratedTrip) {
        let engine = MotionEngine(timetable: trip.timetable)
        let stops = trip.stops
        for seconds in trip.moments() {
            guard let train = trip.train(engine, at: seconds), train.phase == .running else { continue }
            let (from, to) = (stops[train.lastStop].metres, stops[train.nextStop].metres)
            #expect(
                train.nextStop == train.lastStop + 1,
                "\(trip): at \(seconds) s expected next stop \(train.lastStop + 1), got \(train.nextStop)")
            #expect(
                train.metres >= from && train.metres <= to,
                "\(trip): at \(seconds) s expected between \(from) m and \(to) m, got \(train.metres) m")
        }
    }

    @Test(arguments: GeneratedTrip.all)
    func aTrainLeavesNoEarlierThanItArrivesAndArrivesNoEarlierThanItLeft(_ trip: GeneratedTrip) throws {
        let engine = MotionEngine(timetable: trip.timetable)
        let (arrivals, departures) = engine.schedule(of: 0)
        for k in arrivals.indices {
            #expect(
                departures[k] >= arrivals[k],
                "\(trip): stop \(k) expected to leave at \(arrivals[k]) s or later, leaves at \(departures[k]) s")
            if k > 0 {
                #expect(
                    arrivals[k] >= departures[k - 1],
                    "\(trip): stop \(k) expected to be reached at \(departures[k - 1]) s or later, reached at \(arrivals[k]) s")
            }
        }
        // The same on the clock: the page of the train gives these times as dates.
        let train = try #require(trip.train(engine, at: departures[0]), "\(trip): expected the train at its departure, got none")
        let stops = engine.timeline(of: train).stops
        for (k, stop) in stops.enumerated() {
            #expect(
                stop.departure >= stop.arrival,
                "\(trip): stop \(k) expected to leave at \(stop.arrival) or later, leaves at \(stop.departure)")
            if k > 0 {
                #expect(
                    stop.arrival >= stops[k - 1].departure,
                    "\(trip): stop \(k) expected to be reached at \(stops[k - 1].departure) or later, reached at \(stop.arrival)")
            }
        }
    }

    @Test(arguments: GeneratedTrip.all)
    func theMapShowsATrainWhereItsPageDoes(_ trip: GeneratedTrip) {
        let engine = MotionEngine(timetable: trip.timetable)
        for seconds in trip.moments() {
            let page = trip.train(engine, at: seconds)
            let map = engine.trains(at: trip.date(seconds)).first { $0.day == trip.day }
            switch page?.phase {
            case .running, .atStation:
                #expect(
                    map?.metres == page?.metres,
                    "\(trip): at \(seconds) s expected the map at \(page!.metres) m, got \(String(describing: map?.metres))")
            case .boarding, .arrived, nil:
                #expect(map == nil, "\(trip): at \(seconds) s expected no train on the map, got one at \(map!.metres) m")
            }
        }
    }
}

/// One trip of a timetable on one service day, made from a seed.
struct GeneratedTrip: Sendable, CustomTestStringConvertible {
    static let seed: UInt64 = 0x5EED_2026
    static let count = 300

    /// The days the clocks change in Vilnius, the days before them, and some ordinary days.
    static let clockChangeDays = [
        ServiceDate(year: 2026, month: 3, day: 28), ServiceDate(year: 2026, month: 3, day: 29),
        ServiceDate(year: 2026, month: 10, day: 24), ServiceDate(year: 2026, month: 10, day: 25),
        ServiceDate(year: 2027, month: 3, day: 27), ServiceDate(year: 2027, month: 3, day: 28),
        ServiceDate(year: 2027, month: 10, day: 30), ServiceDate(year: 2027, month: 10, day: 31),
    ]

    static let all: [GeneratedTrip] = {
        var random = SplitMix64(seed: seed)
        return (0..<count).map { GeneratedTrip(number: $0, random: &random) }
    }()

    let number: Int
    let day: ServiceDate
    let stops: [TripStop]

    init(number: Int, random: inout SplitMix64) {
        self.number = number
        if Int.random(in: 0..<4, using: &random) == 0 {
            day = ServiceDate(year: 2026, month: 1, day: 1).adding(days: Int.random(in: 0..<729, using: &random))
        } else {
            day = Self.clockChangeDays.randomElement(using: &random)!
        }
        // Most trips start at night or late in the evening, so they run over the clock change
        // or over midnight.
        var time =
            switch Int.random(in: 0..<3, using: &random) {
            case 0: Int.random(in: 0..<(6 * 3600), using: &random)
            case 1: Int.random(in: (21 * 3600)..<(24 * 3600), using: &random)
            default: Int.random(in: 0..<(24 * 3600), using: &random)
            }
        if Bool.random(using: &random) { time -= time % 60 }
        var metres = 0.0
        var stops: [TripStop] = []
        for k in 0..<Int.random(in: 2...8, using: &random) {
            if k > 0 {
                // Sometimes no time at all between two stations, and sometimes no way.
                time += Int.random(in: 0..<10, using: &random) == 0 ? 0 : Int.random(in: 1...90, using: &random) * 60
                metres += Int.random(in: 0..<20, using: &random) == 0 ? 0 : Double(Int.random(in: 300...80_000, using: &random))
            }
            let arrival = time
            if k > 0, Bool.random(using: &random) { time += Int.random(in: 0...6, using: &random) * 60 }
            stops.append(TripStop(station: k, arrival: arrival, departure: time, metres: metres))
        }
        self.stops = stops
    }

    var timetable: Timetable {
        let length = max(stops.last!.metres, 1)
        let points = [0, length].map {
            ShapePoint(coordinate: Coordinate(latitude: 55, longitude: 24 + $0 / 64_000), metres: $0)
        }
        let at = { (metres: Double) in Coordinate(latitude: 55, longitude: 24 + metres / 64_000) }
        return Timetable(
            feedDate: day.number,
            stations: stops.map { Station(name: "S\($0.station)", coordinate: at($0.metres)) },
            lines: [Line(name: "S0 – S\(stops.count - 1)", ends: [0, stops.count - 1], international: false)],
            shapes: [Shape(points: points)],
            trips: [Trip(id: "t", code: "1", line: 0, shape: 0, service: 0, stops: stops)],
            services: [Service(weekdays: "1111111", start: 20_250_101, end: 20_281_231, added: [], removed: [])])
    }

    /// The moment `seconds` into the trip's service day.
    func date(_ seconds: Double) -> Date { day.timetableZero.addingTimeInterval(seconds) }

    /// The train `seconds` into its service day, found as its page finds it.
    func train(_ engine: MotionEngine, at seconds: Double) -> TrainState? {
        engine.train(for: TrainLink(trip: "t", day: day), at: date(seconds))
    }

    /// Moments in order from before the train leaves to after it arrives: each time of the
    /// timetable, a second either side of it, and steps of up to three minutes in between.
    func moments() -> [Double] {
        var random = SplitMix64(seed: Self.seed &+ UInt64(number))
        let times = stops.flatMap { [Double($0.arrival), Double($0.departure)] }
        var moments = Set(times.flatMap { [$0 - 1, $0, $0 + 1] })
        var moment = times.first! - 120
        while moment < times.last! + 120 {
            moments.insert(moment)
            moment += Double.random(in: 0.5...180, using: &random)
        }
        return moments.sorted()
    }

    var testDescription: String {
        let start = stops[0].departure
        return "trip \(number) on \(day), leaves \(start / 3600):\(String(format: "%02d", start / 60 % 60)), \(stops.count) stops"
    }
}

/// A random number generator with a seed, so that each run makes the same cases.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
