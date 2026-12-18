import Foundation
import Synchronization

/// What the engine needs to know about one service day, worked out once for that day.
struct ServiceDay: Sendable {
    let date: ServiceDate
    let midnight: Date
    let nextMidnight: Date
    let zero: Date
    /// When the next service day's timetable starts: before `nextMidnight` on the night the
    /// clocks go forward, when noon less 12 hours is 23:00.
    let nextZero: Date
    let trips: [Int]
    let tripSet: Set<Int>
    let tripsPerLine: [Int]
}

/// Keeps the most recently used service days and the active day window, so steady-state frames
/// avoid repeated Foundation `Calendar` calls and trip filtering.
final class DayCache: Sendable {
    private struct ActiveWindow: Sendable {
        let midnight: Date
        let nextMidnight: Date
        let yesterday: ServiceDay
        let today: ServiceDay
    }

    private struct Storage: Sendable {
        var days: [ServiceDay] = []
        var window: ActiveWindow?
    }

    private static let kept = 7
    private let storage = Mutex<Storage>(Storage())

    func day(_ date: ServiceDate, in timetable: Timetable) -> ServiceDay {
        let cached: ServiceDay? = storage.withLock { state in
            guard let index = state.days.firstIndex(where: { $0.date == date }) else { return nil }
            let hit = state.days.remove(at: index)
            state.days.append(hit)
            return hit
        }
        if let cached { return cached }
        let trips = timetable.trips(on: date)
        var perLine = Array(repeating: 0, count: timetable.lines.count)
        for trip in trips where perLine.indices.contains(timetable.trips[trip].line) {
            perLine[timetable.trips[trip].line] += 1
        }
        let midnight = date.midnight
        let next = date.adding(days: 1)
        let nextMidnight = next.midnight
        let built = ServiceDay(
            date: date, midnight: midnight, nextMidnight: nextMidnight, zero: date.timetableZero,
            nextZero: next.timetableZero, trips: trips,
            tripSet: Set(trips), tripsPerLine: perLine)
        return storage.withLock { state in
            if let index = state.days.firstIndex(where: { $0.date == date }) {
                let hit = state.days.remove(at: index)
                state.days.append(hit)
                return hit
            }
            state.days.append(built)
            if state.days.count > Self.kept { state.days.removeFirst() }
            return built
        }
    }

    func todayAndYesterday(at date: Date, in timetable: Timetable) -> (yesterday: ServiceDay, today: ServiceDay) {
        if let hit = storage.withLock({ state -> (ServiceDay, ServiceDay)? in
            guard let window = state.window, date >= window.midnight, date < window.nextMidnight else { return nil }
            return (window.yesterday, window.today)
        }) {
            return hit
        }
        let todayDate = ServiceDate(date)
        let today = day(todayDate, in: timetable)
        let yesterday = day(todayDate.adding(days: -1), in: timetable)
        let window = ActiveWindow(midnight: today.midnight, nextMidnight: today.nextMidnight, yesterday: yesterday, today: today)
        storage.withLock { state in
            state.window = window
        }
        return (yesterday, today)
    }

    func today(at date: Date, in timetable: Timetable) -> ServiceDay {
        todayAndYesterday(at: date, in: timetable).today
    }
}
