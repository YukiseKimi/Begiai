import Foundation

/// Pure selection-to-line focus rules for dimming unrelated tracks and trains on the map.
public enum MapFocus {
    /// Returns the focused line set for a selected trip index, or empty when the index is stale.
    public static func activeLines(forTrainTrip tripIndex: Int, in timetable: Timetable) -> Set<Int> {
        guard timetable.trips.indices.contains(tripIndex) else { return [] }
        return [timetable.trips[tripIndex].line]
    }

    /// Returns the focused line set for a selected line index, or empty when out of bounds.
    public static func activeLines(forLine lineIndex: Int, in timetable: Timetable) -> Set<Int> {
        guard timetable.lines.indices.contains(lineIndex) else { return [] }
        return [lineIndex]
    }

    /// Returns every line that calls at `stationIndex`, or empty when the index is out of bounds.
    public static func activeLines(forStation stationIndex: Int, in timetable: Timetable) -> Set<Int> {
        guard timetable.stations.indices.contains(stationIndex) else { return [] }
        var lines = Set<Int>()
        for trip in timetable.trips where trip.stops.contains(where: { $0.station == stationIndex }) {
            lines.insert(trip.line)
        }
        return lines
    }

    /// True when a track corridor carrying `lines` stays at full contrast under `activeLines`.
    public static func isTrackHighlighted(lines: [Int], activeLines: Set<Int>?) -> Bool {
        guard let activeLines else { return true }
        return !activeLines.isDisjoint(with: lines)
    }

    /// True when a single line stays at full contrast under `activeLines`.
    public static func isLineHighlighted(_ line: Int, activeLines: Set<Int>?) -> Bool {
        guard let activeLines else { return true }
        return activeLines.contains(line)
    }
}

/// A geographic bounding box in degrees, kept MapKit-free inside `BegiaiKit`.
public struct CoordinateBox: Equatable, Sendable {
    public let center: Coordinate
    public let latitudeDelta: Double
    public let longitudeDelta: Double

    public init(center: Coordinate, latitudeDelta: Double, longitudeDelta: Double) {
        self.center = center
        self.latitudeDelta = latitudeDelta
        self.longitudeDelta = longitudeDelta
    }
}

/// Pure map framing rules for selected line corridors and searched/starred stations.
public enum MapBounds {
    /// Maximum camera distance when focusing a station from search, stars, or line stops.
    public static let stationCameraDistance = 25_000.0
    /// Margin factor around a line's raw geographic span so endpoints stay clear of edges.
    public static let linePaddingFactor = 1.35
    /// Minimum latitude delta in degrees so short lines (such as Vilnius – Airport) do not over-zoom.
    public static let minimumLatitudeDelta = 0.08
    /// Minimum longitude delta in degrees matching ~9 km across Lithuania's latitude (~55° N).
    public static let minimumLongitudeDelta = 0.14

    /// Computes a padded bounding box covering every shape point and stop of `line`,
    /// or `nil` when `line` is out of bounds or has no coordinates.
    public static func box(forLine line: Int, in timetable: Timetable) -> CoordinateBox? {
        guard timetable.lines.indices.contains(line) else { return nil }
        var minLat = Double.greatestFiniteMagnitude
        var maxLat = -Double.greatestFiniteMagnitude
        var minLon = Double.greatestFiniteMagnitude
        var maxLon = -Double.greatestFiniteMagnitude
        var found = false

        func include(_ coordinate: Coordinate) {
            minLat = min(minLat, coordinate.latitude)
            maxLat = max(maxLat, coordinate.latitude)
            minLon = min(minLon, coordinate.longitude)
            maxLon = max(maxLon, coordinate.longitude)
            found = true
        }

        var visitedShapes = Set<Int>()
        for trip in timetable.trips where trip.line == line {
            if timetable.shapes.indices.contains(trip.shape), visitedShapes.insert(trip.shape).inserted {
                for point in timetable.shapes[trip.shape].points {
                    include(point.coordinate)
                }
            }
            for stop in trip.stops where timetable.stations.indices.contains(stop.station) {
                include(timetable.stations[stop.station].coordinate)
            }
        }
        for end in timetable.lines[line].ends where timetable.stations.indices.contains(end) {
            include(timetable.stations[end].coordinate)
        }

        guard found else { return nil }
        let center = Coordinate(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let latitudeDelta = max((maxLat - minLat) * linePaddingFactor, minimumLatitudeDelta)
        let longitudeDelta = max((maxLon - minLon) * linePaddingFactor, minimumLongitudeDelta)
        return CoordinateBox(center: center, latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
    }
}

/// Pure 2D/3D map camera pitch rules shared between the map controls and camera tracker.
public enum MapPerspective {
    /// Default tilted camera angle when 3D mode is turned on, in degrees.
    public static let tiltedPitch = 50.0
    /// Flat top-down camera angle, in degrees.
    public static let flatPitch = 0.0
    /// Pitch above which the map is treated as tilted (including manual two-finger tilt).
    public static let thresholdPitch = 5.0
    /// Maximum camera distance used when entering 3D from far out, so MapKit does not clamp
    /// the pitch completely flat at full-country altitude.
    public static let maxTiltedDistance = 95_000.0

    public static func is3D(pitch: Double) -> Bool {
        pitch > thresholdPitch
    }

    public static func toggledPitch(from currentPitch: Double) -> Double {
        is3D(pitch: currentPitch) ? flatPitch : tiltedPitch
    }

    public static func targetDistance(whenEntering3D currentDistance: Double) -> Double {
        min(currentDistance, maxTiltedDistance)
    }
}

/// The rider's chosen appearance override for the map and its HUD.
public enum MapAppearance: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    public static let storageKey = "display.mapAppearance"

    public var id: Self { self }

    /// Resolves a persisted raw value to a valid appearance, falling back to `.system`.
    public static func resolved(from rawValue: String?) -> MapAppearance {
        rawValue.flatMap(MapAppearance.init(rawValue:)) ?? .system
    }
}
