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
    /// Active train counts at the midpoint of each bucket across `day` (including overnight trips
    /// that started on the previous service day).
    public func histogram(on day: ServiceDate, bucketMinutes: Int = 30) -> TimetableHistogram {
        let step = max(1, bucketMinutes)
        let bucketCount = max(1, (24 * 60) / step)
        let bucketSeconds = Double(step * 60)
        let todayDay = self.day(day)
        let yesterdayDay = self.day(day.adding(days: -1))
        var serviceDays = [yesterdayDay, todayDay]
        let endOfDay = todayDay.zero.addingTimeInterval(Double(bucketCount) * bucketSeconds)
        if endOfDay > todayDay.nextZero {
            serviceDays.append(self.day(day.adding(days: 1)))
        }

        var counts = Array(repeating: 0, count: bucketCount)
        for serviceDay in serviceDays {
            let offset = todayDay.zero.timeIntervalSince(serviceDay.zero)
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

    private static let daySeconds = 24.0 * 3600.0
    private static let maxOffsetSeconds = 24.0 * 3600.0 - 60.0
    private static let maxMinutes = Double(24 * 60 - 1)

    /// Maps a unit-interval scrubber position (`0...1`) to a whole-minute `Date` in `[00:00, 23:59]` of `day`.
    public static func date(forFraction fraction: Double, on day: ServiceDate) -> Date {
        guard !fraction.isNaN else { return day.timetableZero }
        let clamped = min(max(fraction, 0), 1)
        let minute = (clamped * maxMinutes).rounded()
        return day.timetableZero.addingTimeInterval(minute * 60)
    }

    /// Maps `date` to its unit-interval position (`0...1`) across `[00:00, 23:59]` of `day`.
    public static func fraction(of date: Date, on day: ServiceDate) -> Double {
        let elapsed = date.timeIntervalSince(day.timetableZero)
        guard elapsed.isFinite else { return 0 }
        return min(max(elapsed / maxOffsetSeconds, 0), 1)
    }

    /// Steps `date` by `minutes` and clamps the result to `[00:00, 23:59]` of `day`.
    public static func stepped(from date: Date, minutes: Int, on day: ServiceDate) -> Date {
        let zero = day.timetableZero
        let elapsed = date.timeIntervalSince(zero) + Double(minutes * 60)
        guard elapsed.isFinite else { return zero }
        let clamped = min(max(elapsed, 0), maxOffsetSeconds)
        return zero.addingTimeInterval(clamped)
    }

    /// Advances `anchor` by `elapsedRealSeconds * speed` and wraps modulo 24 hours within `day`.
    public static func advanced(
        from anchor: Date,
        elapsedRealSeconds: Double,
        speed: Double = playbackSpeed,
        on day: ServiceDate
    ) -> Date {
        let zero = day.timetableZero
        let rawOffset = anchor.timeIntervalSince(zero) + elapsedRealSeconds * speed
        guard rawOffset.isFinite else { return zero }
        let remainder = rawOffset.truncatingRemainder(dividingBy: daySeconds)
        let wrapped = remainder < 0 ? remainder + daySeconds : remainder
        let offset = wrapped >= daySeconds ? 0 : wrapped
        return zero.addingTimeInterval(offset)
    }
}
