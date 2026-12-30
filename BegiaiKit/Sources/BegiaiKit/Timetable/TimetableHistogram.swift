import Foundation

public struct TimetableHistogram: Equatable, Sendable {
    public let day: ServiceDate
    public let buckets: [Int]
    public let maxCount: Int
    public let bucketMinutes: Int

    public init(day: ServiceDate, buckets: [Int], bucketMinutes: Int = 30) {
        self.day = day
        self.buckets = buckets
        self.maxCount = buckets.max() ?? 0
        self.bucketMinutes = bucketMinutes
    }
}

extension MotionEngine {
    /// Active train counts at the midpoint of each bucket across `day`'s Vilnius civil day
    /// (`[00:00, next 00:00)`), including overnight trips from the previous service day and
    /// spring-forward eve trips whose next GTFS service day starts at 23:00.
    public func histogram(on day: ServiceDate, bucketMinutes: Int = 30) -> TimetableHistogram {
        let step = max(1, bucketMinutes)
        let bucketSeconds = Double(step * 60)
        let todayDay = self.day(day)
        let daySeconds = max(bucketSeconds, todayDay.nextMidnight.timeIntervalSince(todayDay.midnight))
        let bucketCount = max(1, Int((daySeconds / bucketSeconds).rounded()))
        let yesterdayDay = self.day(day.adding(days: -1))
        var serviceDays = [yesterdayDay, todayDay]
        if todayDay.nextMidnight > todayDay.nextZero {
            serviceDays.append(self.day(day.adding(days: 1)))
        }

        var counts = Array(repeating: 0, count: bucketCount)
        for serviceDay in serviceDays {
            let offset = todayDay.midnight.timeIntervalSince(serviceDay.zero)
            for tripIndex in serviceDay.trips {
                let window = tripWindows[tripIndex]
                for bucket in 0..<bucketCount {
                    let seconds = offset + (Double(bucket) + 0.5) * bucketSeconds
                    if seconds >= window.start, seconds < window.end {
                        counts[bucket] += 1
                    }
                }
            }
        }
        return TimetableHistogram(day: day, buckets: counts, bucketMinutes: step)
    }
}

public enum PreviewTimeRules {
    public static let playbackSpeed = 30.0
    public static let stepMinutes = 15

    private static func daySpan(for day: ServiceDate) -> (start: Date, duration: TimeInterval, maxOffset: TimeInterval) {
        let start = day.midnight
        let end = day.adding(days: 1).midnight
        let duration = max(60, end.timeIntervalSince(start))
        return (start, duration, max(0, duration - 60))
    }

    /// Maps a unit-interval scrubber position (`0...1`) to a whole-minute `Date` in `[00:00, 23:59]`
    /// of `day`'s Vilnius civil day (23 h on spring-forward, 24 h normally, 25 h on fall-back).
    public static func date(forFraction fraction: Double, on day: ServiceDate) -> Date {
        let span = daySpan(for: day)
        guard !fraction.isNaN else { return span.start }
        let clamped = min(max(fraction, 0), 1)
        let minute = (clamped * (span.maxOffset / 60)).rounded()
        return span.start.addingTimeInterval(minute * 60)
    }

    /// Maps `date` to its unit-interval position (`0...1`) across `[00:00, 23:59]` of `day`.
    public static func fraction(of date: Date, on day: ServiceDate) -> Double {
        let span = daySpan(for: day)
        guard span.maxOffset > 0 else { return 0 }
        let elapsed = date.timeIntervalSince(span.start)
        guard elapsed.isFinite else { return 0 }
        return min(max(elapsed / span.maxOffset, 0), 1)
    }

    /// Steps `date` by `minutes` and clamps the result to `[00:00, 23:59]` of `day`.
    public static func stepped(from date: Date, minutes: Int, on day: ServiceDate) -> Date {
        let span = daySpan(for: day)
        let elapsed = date.timeIntervalSince(span.start) + Double(minutes * 60)
        guard elapsed.isFinite else { return span.start }
        let clamped = min(max(elapsed, 0), span.maxOffset)
        return span.start.addingTimeInterval(clamped)
    }

    /// Advances `anchor` by `elapsedRealSeconds * speed` and wraps modulo the civil day length within `day`.
    public static func advanced(
        from anchor: Date,
        elapsedRealSeconds: Double,
        speed: Double = playbackSpeed,
        on day: ServiceDate
    ) -> Date {
        let span = daySpan(for: day)
        let rawOffset = anchor.timeIntervalSince(span.start) + elapsedRealSeconds * speed
        guard rawOffset.isFinite else { return span.start }
        let remainder = rawOffset.truncatingRemainder(dividingBy: span.duration)
        let wrapped = remainder < 0 ? remainder + span.duration : remainder
        let offset = wrapped >= span.duration ? 0 : wrapped
        return span.start.addingTimeInterval(offset)
    }
}
