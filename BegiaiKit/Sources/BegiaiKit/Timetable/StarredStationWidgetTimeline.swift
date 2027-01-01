import Foundation

/// One upcoming departure rendered by the starred-station Home Screen widget.
public struct StationWidgetDeparture: Identifiable, Equatable, Hashable, Sendable {
    public let id: Departure.ID
    public let time: Date
    public let destination: String
    public let line: Int
    public let colourSlot: Int
    public let startsHere: Bool
    public let tomorrow: Bool

    public init(
        id: Departure.ID,
        time: Date,
        destination: String,
        line: Int,
        colourSlot: Int,
        startsHere: Bool,
        tomorrow: Bool
    ) {
        self.id = id
        self.time = time
        self.destination = destination
        self.line = line
        self.colourSlot = colourSlot
        self.startsHere = startsHere
        self.tomorrow = tomorrow
    }
}

/// The state of the starred-station Home Screen widget at one instant.
public struct StationWidgetSnapshot: Equatable, Sendable {
    /// The displayed station name, or nil when no configured or starred station could be resolved.
    public let stationName: String?
    public let departures: [StationWidgetDeparture]

    public static let empty = StationWidgetSnapshot(stationName: nil, departures: [])

    public init(stationName: String?, departures: [StationWidgetDeparture]) {
        self.stationName = stationName
        self.departures = departures
    }

    public var linkURL: URL? {
        stationName.map(StationLink.url(for:))
    }
}

/// One entry in a WidgetKit timeline for the starred-station widget.
public struct StationWidgetTimelineEntry: Equatable, Sendable {
    public let date: Date
    public let snapshot: StationWidgetSnapshot

    public init(date: Date, snapshot: StationWidgetSnapshot) {
        self.date = date
        self.snapshot = snapshot
    }
}

/// When WidgetKit should refresh the starred-station timeline next.
public enum StationWidgetReloadPolicy: Equatable, Sendable {
    /// No configured or starred station could be resolved; wait for the main app to trigger a reload.
    case never
    /// Refresh at a specific date (used when no future departures exist before the next Vilnius midnight).
    case after(Date)
    /// Refresh once WidgetKit reaches the end of the scheduled timeline entries.
    case atEnd
}

/// Builds offline WidgetKit timelines for a starred or configured station straight from the
/// timetable, advancing entries at departure boundaries, Vilnius midnight, and hourly cadence
/// so WidgetKit updates right when a train leaves without burning refresh budget.
public enum StarredStationWidgetTimeline: Sendable {
    /// Picks the configured station if it exists in the timetable; otherwise falls back to the
    /// first starred station in `starredStations` that exists in the timetable; else nil.
    public static func resolvedStation(
        configured stationName: String?,
        starredStations: [String],
        in engine: MotionEngine
    ) -> (index: Int, name: String)? {
        if let stationName, let index = engine.stationIndexByName[stationName] {
            return (index, stationName)
        }
        for name in starredStations {
            if let index = engine.stationIndexByName[name] {
                return (index, name)
            }
        }
        return nil
    }

    /// Computes a single snapshot for the widget at `date`.
    public static func snapshot(
        for stationName: String?,
        starredStations: [String],
        engine: MotionEngine,
        lineColours: [Int]? = nil,
        at date: Date,
        limit: Int = 5
    ) -> StationWidgetSnapshot {
        guard limit > 0,
            let resolved = resolvedStation(configured: stationName, starredStations: starredStations, in: engine)
        else { return .empty }
        let colours = lineColours ?? engine.timetable.lineColours()
        return buildSnapshot(
            stationIndex: resolved.index, stationName: resolved.name, engine: engine, colours: colours, at: date, limit: limit)
    }

    /// Builds timeline entries starting at `now` and advancing at each departure boundary (plus
    /// Vilnius midnight and hourly / 60-minute-window cadence) up to `maxEntries`.
    public static func entries(
        for stationName: String?,
        starredStations: [String],
        engine: MotionEngine,
        lineColours: [Int]? = nil,
        from now: Date,
        limit: Int = 5,
        maxEntries: Int = 16
    ) -> [StationWidgetTimelineEntry] {
        guard maxEntries > 0, limit > 0 else { return [] }
        guard let resolved = resolvedStation(configured: stationName, starredStations: starredStations, in: engine) else {
            return [StationWidgetTimelineEntry(date: now, snapshot: .empty)]
        }
        let colours = lineColours ?? engine.timetable.lineColours()
        var timeline: [StationWidgetTimelineEntry] = []
        timeline.reserveCapacity(maxEntries)
        var cursor = now

        while timeline.count < maxEntries {
            let current = buildSnapshot(
                stationIndex: resolved.index, stationName: resolved.name, engine: engine, colours: colours, at: cursor,
                limit: limit)
            timeline.append(StationWidgetTimelineEntry(date: cursor, snapshot: current))
            guard timeline.count < maxEntries else { break }

            let nextMidnight = ServiceDate(cursor).adding(days: 1).midnight
            if let first = current.departures.first {
                var candidates: [Date] = [
                    first.time.addingTimeInterval(1),
                    cursor.addingTimeInterval(3600),
                ]
                if nextMidnight > cursor {
                    candidates.append(nextMidnight)
                }
                if first.time.timeIntervalSince(cursor) > 3600 {
                    candidates.append(first.time.addingTimeInterval(-3600))
                }
                guard let nextDate = candidates.filter({ $0 > cursor }).min() else { break }
                cursor = nextDate
            } else if nextMidnight > cursor {
                let afterMidnight = buildSnapshot(
                    stationIndex: resolved.index, stationName: resolved.name, engine: engine, colours: colours,
                    at: nextMidnight, limit: limit)
                if afterMidnight.departures.isEmpty {
                    break
                }
                cursor = nextMidnight
            } else {
                break
            }
        }
        return timeline
    }

    /// Chooses when WidgetKit should next refresh the widget for a generated timeline at `now`.
    public static func reloadPolicy(
        for entries: [StationWidgetTimelineEntry],
        at now: Date
    ) -> StationWidgetReloadPolicy {
        if entries.first?.snapshot.stationName == nil {
            // The main app calls `WidgetSync.reloadStationWidgets()` when a station is starred.
            return .never
        }
        if entries.last.map({ $0.date <= now }) ?? true {
            let nextMidnight = ServiceDate(now).adding(days: 1).midnight
            return .after(max(nextMidnight, now.addingTimeInterval(3600)))
        }
        return .atEnd
    }

    private static func buildSnapshot(
        stationIndex: Int,
        stationName: String,
        engine: MotionEngine,
        colours: [Int],
        at date: Date,
        limit: Int
    ) -> StationWidgetSnapshot {
        let paletteCount = max(1, LinePaletteRGB.light.count)
        let departures = engine.departures(from: stationIndex, at: date, limit: limit).map { departure in
            let rawSlot = colours.indices.contains(departure.line) ? colours[departure.line] : departure.line
            let slot = ((rawSlot % paletteCount) + paletteCount) % paletteCount
            return StationWidgetDeparture(
                id: departure.id,
                time: departure.time,
                destination: departure.destination,
                line: departure.line,
                colourSlot: slot,
                startsHere: departure.startsHere,
                tomorrow: departure.tomorrow
            )
        }
        return StationWidgetSnapshot(stationName: stationName, departures: departures)
    }
}
