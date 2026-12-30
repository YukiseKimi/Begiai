import Foundation

/// Pure selection-to-line focus rules for dimming unrelated tracks and trains on the map.
public enum MapFocus {
    /// Returns the focused line set for a selected trip index, or empty when the index is stale.
    public static func activeLines(forTrainTrip tripIndex: Int, in timetable: Timetable) -> Set<Int> {
        guard timetable.trips.indices.contains(tripIndex) else { return [] }
        return [timetable.trips[tripIndex].line]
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
