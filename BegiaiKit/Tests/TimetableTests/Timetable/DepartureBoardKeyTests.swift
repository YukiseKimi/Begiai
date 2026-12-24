import BegiaiKit
import Foundation
import Testing

@Suite("Departure board key", .sealed, .timeLimit(.minutes(1)))
struct DepartureBoardKeyTests {
    private func key(at seconds: Double, earliestDeparture: Date? = nil, station: Int = 1, feedDate: Int = 20_261_117)
        -> DepartureBoardKey
    {
        DepartureBoardKey(
            station: station, feedDate: feedDate, at: Date(timeIntervalSinceReferenceDate: seconds), earliestDeparture: earliestDeparture)
    }

    @Test func secondsWithinAMinuteKeepTheSameKey() {
        let earliest = Date(timeIntervalSinceReferenceDate: 300)
        #expect(key(at: 120, earliestDeparture: earliest) == key(at: 179, earliestDeparture: earliest))
    }

    @Test func aNewMinuteChangesTheKey() {
        #expect(key(at: 179) != key(at: 180))
    }

    @Test func passingTheEarliestDepartureChangesTheKey() {
        let earliest = Date(timeIntervalSinceReferenceDate: 301)
        // At the departure time itself it has not passed yet.
        #expect(key(at: 300, earliestDeparture: earliest) == key(at: 301, earliestDeparture: earliest))
        #expect(key(at: 301, earliestDeparture: earliest) != key(at: 302, earliestDeparture: earliest))
    }

    @Test func noCachedDepartureNeverCountsAsPassed() {
        #expect(key(at: 1_000_000).earliestPassed == false)
        #expect(key(at: 1_000_000) == key(at: 1_000_001))
    }

    @Test func aNewStationOrFeedChangesTheKey() {
        #expect(key(at: 120, station: 1) != key(at: 120, station: 2))
        #expect(key(at: 120, feedDate: 20_261_117) != key(at: 120, feedDate: 20_261_118))
    }
}
