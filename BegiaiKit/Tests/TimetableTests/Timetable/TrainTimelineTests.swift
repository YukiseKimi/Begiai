import BegiaiKit
import BegiaiKitTestSupport
import Foundation
import Testing

@Suite("Train timeline", .sealed, .timeLimit(.minutes(1)))
struct TrainTimelineTests {
    let engine = MotionEngine(timetable: ThreeStops.timetable)

    @Test func betweenTwoStationsTheFirstIsPassedAndTheSecondIsNext() throws {
        let train = try #require(ThreeStops.train(engine, at: 8 * 3600 + 5 * 60))
        let timeline = engine.timeline(of: train)
        #expect(timeline.stops.map(\.passed) == [true, false, false, false])
        #expect(timeline.nextStop == 1)
        #expect(timeline.progressToNext > 0 && timeline.progressToNext < 1)
    }

    @Test func atAStationTheTrainStandsThereAndTheNextComesAfter() throws {
        let train = try #require(ThreeStops.train(engine, at: 8 * 3600 + 9 * 60 + 30))
        let timeline = engine.timeline(of: train)
        #expect(timeline.stops.map(\.passed) == [true, false, false, false])
        #expect(timeline.standingAt == 1)
        #expect(timeline.nextStop == 2)
        #expect(timeline.progressToNext == 0)
    }

    @Test func eachStopNamesItsStationSoAPageCanOpenIt() throws {
        let train = try #require(ThreeStops.train(engine, at: 8 * 3600 + 9 * 60 + 30))
        let timeline = engine.timeline(of: train)
        let trip = ThreeStops.timetable.trips[0]
        #expect(timeline.stops.map(\.stationIndex) == trip.stops.map(\.station))
        let standing = try #require(timeline.standingAt)
        #expect(ThreeStops.timetable.stations[timeline.stops[standing].stationIndex].name == timeline.stops[standing].station)
    }

    @Test func theStandingStationIsTheStationOfTheStopTheTimelineStandsAt() throws {
        let standing = try #require(ThreeStops.train(engine, at: 8 * 3600 + 9 * 60 + 30))
        #expect(engine.standingStation(of: standing) == 1)
        let running = try #require(ThreeStops.train(engine, at: 8 * 3600 + 5 * 60))
        #expect(engine.standingStation(of: running) == nil)
    }

    @Test func beforeDepartureNoStopIsPassed() throws {
        let train = try #require(ThreeStops.train(engine, at: 8 * 3600 - 60))
        let timeline = engine.timeline(of: train)
        #expect(timeline.stops.map(\.passed) == [false, false, false, false])
        #expect(timeline.standingAt == 0)
    }

    @Test func aStopWithOneTimetableTimeShowsTheArrivalTheMarkerUses() throws {
        let train = try #require(ThreeStops.train(engine, at: 8 * 3600 + 5 * 60))
        let arrival = engine.timeline(of: train).stops[2].arrival
        #expect(
            Vilnius.calendar.dateComponents([.hour, .minute, .second], from: arrival) == DateComponents(hour: 8, minute: 29, second: 30))
    }

    @Test func theTimesAreTheTimetableTimesOfThatDay() throws {
        let train = try #require(ThreeStops.train(engine, at: 8 * 3600 + 5 * 60))
        let timeline = engine.timeline(of: train)
        let parts = Vilnius.calendar.dateComponents([.day, .hour, .minute], from: timeline.stops[1].departure)
        #expect(parts == DateComponents(day: 17, hour: 8, minute: 10))
        #expect((timeline.origin, timeline.destination) == ("S0", "S3"))
    }

    @Test func aFutureTripTimelineListsAllStopsWithTheFirstStopNext() throws {
        let id = TrainState.ID(trip: 0, day: ThreeStops.day)
        let early = ThreeStops.day.timetableZero.addingTimeInterval(6 * 3600)
        let timeline = try #require(engine.timeline(for: id, at: early))

        #expect((timeline.origin, timeline.destination) == ("S0", "S3"))
        #expect(timeline.stops.count == 4)
        #expect(timeline.stops.map(\.passed) == [false, false, false, false])
        #expect(timeline.standingAt == nil)
        #expect(timeline.nextStop == 0)
        #expect(timeline.progressToNext == 0)
        #expect(engine.runningTrain(id, at: early) == nil)
        let first = Vilnius.calendar.dateComponents([.day, .hour, .minute], from: timeline.firstDeparture)
        #expect(first == DateComponents(day: 17, hour: 8, minute: 0))
        let last = Vilnius.calendar.dateComponents([.day, .hour, .minute], from: timeline.stops[3].arrival)
        #expect(last == DateComponents(day: 17, hour: 8, minute: 40))
    }

    @Test func aTomorrowsFutureTripUsesTomorrowsServiceDateTimes() throws {
        let tomorrow = ThreeStops.day.adding(days: 1)
        let id = TrainState.ID(trip: 0, day: tomorrow)
        let lateToday = ThreeStops.day.timetableZero.addingTimeInterval(23 * 3600)
        let timeline = try #require(engine.timeline(for: id, at: lateToday))

        #expect(timeline.standingAt == nil)
        #expect(timeline.nextStop == 0)
        let parts = Vilnius.calendar.dateComponents([.day, .hour, .minute], from: timeline.stops[0].departure)
        #expect(parts == DateComponents(day: 18, hour: 8, minute: 0))
    }

    @Test func aRunningTripTimelineByIDMatchesTheRunningTrainsTimeline() throws {
        let id = TrainState.ID(trip: 0, day: ThreeStops.day)
        let midTrip = ThreeStops.day.timetableZero.addingTimeInterval(8 * 3600 + 5 * 60)
        let running = try #require(engine.runningTrain(id, at: midTrip))
        let byID = try #require(engine.timeline(for: id, at: midTrip))

        #expect(byID == engine.timeline(of: running))
    }

    @Test func anArrivedOrOutOfBoundsTripHasNoTimeline() {
        let arrived = ThreeStops.day.timetableZero.addingTimeInterval(9 * 3600)
        let validID = TrainState.ID(trip: 0, day: ThreeStops.day)
        #expect(engine.timeline(for: validID, at: arrived) == nil)
        #expect(engine.runningTrain(validID, at: arrived) == nil)

        let early = ThreeStops.day.timetableZero.addingTimeInterval(7 * 3600)
        #expect(engine.timeline(for: TrainState.ID(trip: -1, day: ThreeStops.day), at: early) == nil)
        #expect(engine.timeline(for: TrainState.ID(trip: 99, day: ThreeStops.day), at: early) == nil)
    }
}
