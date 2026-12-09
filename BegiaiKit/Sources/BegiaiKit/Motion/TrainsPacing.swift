import Foundation

/// Pure map-pacing and viewport-culling rules shared by `TrainsModel` and tested headlessly.
public enum TrainsPacing {
    /// The frame intervals the map can use, shortest first (30, 15, 10, 5, 2, 1 FPS).
    public static let frames: [Duration] = [30, 15, 10, 5, 2, 1].map { (perSecond: Double) in .seconds(1 / perSecond) }
    /// Camera distance below which city-level markers and labels show.
    public static let cityZoomDistance = 80_000.0

    public static func isCityZoom(distance: Double) -> Bool {
        distance < cityZoomDistance
    }

    /// A train at 160 km/h, on a map about 400 points wide, moves this many points each second.
    /// Returns the longest frame duration that keeps each step at or below half a point.
    public static func frame(longitudeDelta: Double, centerLatitude: Double) -> Duration {
        let clampedCos = max(cos(centerLatitude * .pi / 180), 0.01)
        let metresWide = max(longitudeDelta, 0) * 111_320 * clampedCos
        guard metresWide > 0 else { return frames[0] }
        let pointsPerSecond = (160 / 3.6) / (metresWide / 400)
        guard pointsPerSecond > 0 else { return frames[frames.count - 1] }
        let longest = Duration.seconds(min(0.5 / pointsPerSecond, 1))
        return frames.last { $0 <= longest } ?? frames[0]
    }

    /// True when `coordinate` lies inside the region or within half a span beyond each edge.
    public static func regionHolds(
        centerLatitude: Double, centerLongitude: Double,
        latitudeDelta: Double, longitudeDelta: Double,
        coordinate: Coordinate
    ) -> Bool {
        abs(coordinate.latitude - centerLatitude) < latitudeDelta
            && abs(coordinate.longitude - centerLongitude) < longitudeDelta
    }
}
