import BegiaiKit
import BegiaiKitTestSupport
import Foundation
import Testing

@Suite("Timetable histogram and preview time", .sealed, .timeLimit(.minutes(1)))
struct TimetableHistogramTests {
    let tuesday = ServiceDate(year: 2026, month: 11, day: 17)

    @Test func halfHourBucketsReflectActiveWindowsAndNightZeros() throws {
        let timetable = TinyTimetable.make(trips: [
            ("morning-1", "1111111", 7 * 3600, 9 * 3600),
            ("morning-2", "1111111", 8 * 3600, 9 * 3600 + 30 * 60),
            ("evening-1", "1111111", 17 * 3600, 18 * 3600 + 30 * 60),
        ])
        let histogram = MotionEngine(timetable: timetable).histogram(on: tuesday)

        #expect(histogram.day == tuesday)
        #expect(histogram.bucketMinutes == 30)
        try #require(histogram.buckets.count == 48)
        #expect(histogram.maxCount == 2)
        // Late night buckets have no running trains.
        #expect(histogram.buckets[0] == 0)
        #expect(histogram.buckets[6] == 0)
        #expect(histogram.buckets[47] == 0)
        // 07:15 -> 1 train; 08:15 & 08:45 -> 2 trains; 09:15 -> 1 train.
        #expect(histogram.buckets[14] == 1)
        #expect(histogram.buckets[16] == 2)
        #expect(histogram.buckets[17] == 2)
        #expect(histogram.buckets[18] == 1)
        // 17:15..18:15 -> 1 train; 18:45 -> 0.
        #expect(histogram.buckets[34] == 1)
        #expect(histogram.buckets[36] == 1)
        #expect(histogram.buckets[37] == 0)
    }

    @Test func overnightTripsFromYesterdayCountInEarlyMorningBuckets() throws {
        // Trip runs only on Mondays ("1000000") from 23:20 to 01:20 next morning.
        let timetable = TinyTimetable.make(trips: [
            ("overnight", "1000000", 23 * 3600 + 20 * 60, 25 * 3600 + 20 * 60)
        ])
        let engine = MotionEngine(timetable: timetable)

        // Tuesday sees Monday's overnight trip in 00:15, 00:45, 01:15 (buckets 0, 1, 2).
        let tuesdayHistogram = engine.histogram(on: tuesday)
        try #require(tuesdayHistogram.buckets.count == 48)
        #expect(tuesdayHistogram.buckets[0] == 1)
        #expect(tuesdayHistogram.buckets[1] == 1)
        #expect(tuesdayHistogram.buckets[2] == 1)
        #expect(tuesdayHistogram.buckets[3] == 0)
        #expect(tuesdayHistogram.maxCount == 1)

        // Wednesday does not see Monday's trip because Tuesday had no service.
        let wednesdayHistogram = engine.histogram(on: tuesday.adding(days: 1))
        #expect(wednesdayHistogram.maxCount == 0)
        #expect(wednesdayHistogram.buckets.allSatisfy { $0 == 0 })
    }

    @Test(arguments: [
        (ServiceDate(year: 2026, month: 11, day: 17), 48),
        // Spring forward eve (24h) and spring forward day (23h) in Vilnius.
        (ServiceDate(year: 2026, month: 3, day: 28), 48),
        (ServiceDate(year: 2026, month: 3, day: 29), 46),
        // Fall back day (25h) in Vilnius.
        (ServiceDate(year: 2026, month: 10, day: 25), 50),
    ])
    func everyBucketMatchesEngineCountAtBucketMidpointAcrossDST(day: ServiceDate, expectedBuckets: Int) throws {
        let timetable = TinyTimetable.make(trips: [
            ("early", "1111111", 20 * 60, 2 * 3600),
            ("morning", "1111111", 7 * 3600 + 45 * 60, 10 * 3600 + 10 * 60),
            ("overnight", "1111111", 23 * 3600 + 10 * 60, 24 * 3600 + 50 * 60),
        ])
        let engine = MotionEngine(timetable: timetable)
        let histogram = engine.histogram(on: day)

        try #require(histogram.buckets.count == expectedBuckets)
        for bucket in 0..<expectedBuckets {
            let midpoint = day.midnight.addingTimeInterval((Double(bucket) + 0.5) * 1800)
            let expected = engine.trains(at: midpoint).count
            #expect(
                histogram.buckets[bucket] == expected,
                "day \(day) bucket \(bucket): expected \(expected) active trains, got \(histogram.buckets[bucket])"
            )
        }
    }

    @Test(arguments: [
        ServiceDate(year: 2026, month: 11, day: 17),
        ServiceDate(year: 2026, month: 3, day: 29),
        ServiceDate(year: 2026, month: 10, day: 25),
    ])
    func previewTimeRulesSpanCivilMidnightTo2359AcrossDST(day: ServiceDate) {
        let start = day.midnight
        let end = day.adding(days: 1).midnight.addingTimeInterval(-60)

        let zero = PreviewTimeRules.date(forFraction: 0, on: day)
        let one = PreviewTimeRules.date(forFraction: 1, on: day)
        #expect(zero == start)
        #expect(one == end)
        #expect(Vilnius.clockText(for: zero) == "00:00")
        #expect(Vilnius.clockText(for: one) == "23:59")
        #expect(ServiceDate(zero) == day)
        #expect(ServiceDate(one) == day)
        #expect(PreviewTimeRules.fraction(of: start, on: day) == 0)
        #expect(PreviewTimeRules.fraction(of: end, on: day) == 1)
    }

    @Test func fallBackEarlyMorningStaysIn00HourWhenSteppingAndPlaying() {
        let fallBack = ServiceDate(year: 2026, month: 10, day: 25)
        let earlyMorning = fallBack.midnight.addingTimeInterval(30 * 60)  // 00:30+03:00

        #expect(Vilnius.clockText(for: earlyMorning) == "00:30")
        #expect(PreviewTimeRules.fraction(of: earlyMorning, on: fallBack) > 0)
        #expect(
            PreviewTimeRules.stepped(from: earlyMorning, minutes: -15, on: fallBack)
                == fallBack.midnight.addingTimeInterval(15 * 60))
        #expect(
            PreviewTimeRules.stepped(from: earlyMorning, minutes: 15, on: fallBack)
                == fallBack.midnight.addingTimeInterval(45 * 60))
        #expect(
            PreviewTimeRules.advanced(from: earlyMorning, elapsedRealSeconds: 0, on: fallBack) == earlyMorning)
        #expect(
            PreviewTimeRules.advanced(from: earlyMorning, elapsedRealSeconds: 10, on: fallBack)
                == fallBack.midnight.addingTimeInterval(35 * 60))
    }

    @Test(arguments: [0, 1, 15, 30, 480, 720, 1075, 1438, 1439])
    func fractionRoundTripsEveryWholeMinuteOfTheDay(minute: Int) {
        let target = tuesday.timetableZero.addingTimeInterval(Double(minute * 60))
        let fraction = PreviewTimeRules.fraction(of: target, on: tuesday)
        let roundTripped = PreviewTimeRules.date(forFraction: fraction, on: tuesday)

        #expect(fraction >= 0 && fraction <= 1)
        #expect(roundTripped == target, "minute \(minute): expected \(target), got \(roundTripped)")
    }

    @Test func dateForFractionClampsOutOfRangeAndNonFiniteValues() {
        let start = tuesday.timetableZero
        let end = tuesday.timetableZero.addingTimeInterval(24 * 3600 - 60)

        #expect(PreviewTimeRules.date(forFraction: -0.5, on: tuesday) == start)
        #expect(PreviewTimeRules.date(forFraction: 0, on: tuesday) == start)
        #expect(PreviewTimeRules.date(forFraction: 1, on: tuesday) == end)
        #expect(PreviewTimeRules.date(forFraction: 2.5, on: tuesday) == end)
        #expect(PreviewTimeRules.date(forFraction: .nan, on: tuesday) == start)
        #expect(PreviewTimeRules.date(forFraction: -.infinity, on: tuesday) == start)
        #expect(PreviewTimeRules.date(forFraction: .infinity, on: tuesday) == end)

        #expect(PreviewTimeRules.fraction(of: start.addingTimeInterval(-3600), on: tuesday) == 0)
        #expect(PreviewTimeRules.fraction(of: end.addingTimeInterval(3600), on: tuesday) == 1)
    }

    @Test func steppedMovesByMinutesAndClampsToDayBounds() {
        let start = tuesday.timetableZero
        let end = tuesday.timetableZero.addingTimeInterval(24 * 3600 - 60)
        let evening = start.addingTimeInterval(17 * 3600 + 55 * 60)

        #expect(
            PreviewTimeRules.stepped(from: evening, minutes: PreviewTimeRules.stepMinutes, on: tuesday)
                == start.addingTimeInterval(18 * 3600 + 10 * 60)
        )
        #expect(
            PreviewTimeRules.stepped(from: evening, minutes: -PreviewTimeRules.stepMinutes, on: tuesday)
                == start.addingTimeInterval(17 * 3600 + 40 * 60)
        )
        #expect(PreviewTimeRules.stepped(from: start.addingTimeInterval(5 * 60), minutes: -15, on: tuesday) == start)
        #expect(PreviewTimeRules.stepped(from: end.addingTimeInterval(-5 * 60), minutes: 15, on: tuesday) == end)
    }

    @Test func advancedPlaysAtThirtyXAndWrapsCleanlyPastMidnight() {
        let start = tuesday.timetableZero
        let lateEvening = start.addingTimeInterval(23 * 3600 + 50 * 60)

        // 10 real seconds at 30x = 5 timetable minutes -> 23:55.
        let fiveMinutesLater = PreviewTimeRules.advanced(from: lateEvening, elapsedRealSeconds: 10, on: tuesday)
        #expect(fiveMinutesLater == start.addingTimeInterval(23 * 3600 + 55 * 60))

        // 60 real seconds at 30x = 30 timetable minutes -> wraps from 23:50 to 00:20 of the same day.
        let wrapped = PreviewTimeRules.advanced(from: lateEvening, elapsedRealSeconds: 60, on: tuesday)
        #expect(wrapped == start.addingTimeInterval(20 * 60))
    }

    @Test(arguments: [-120.0, -0.5, 0.0, 1.0, 60.0, 2880.0, 10_000.0])
    func advancedAlwaysRemainsInsideTheServiceDay(elapsedRealSeconds: Double) {
        let start = tuesday.timetableZero
        let anchor = start.addingTimeInterval(23 * 3600 + 45 * 60)
        let result = PreviewTimeRules.advanced(from: anchor, elapsedRealSeconds: elapsedRealSeconds, on: tuesday)
        let offset = result.timeIntervalSince(start)

        #expect(offset >= 0 && offset < 24 * 3600, "elapsed \(elapsedRealSeconds)s produced out-of-day offset \(offset)")
    }
}
