import Foundation

/// Rail that several lines share is drawn as one stripe per line, side by side, each
/// `width` points wide, so the band grows with the number of lines.
public enum TrackStripes {
    /// The width of one line's stripe, in points.
    public static let width = 2.0

    /// Where the centre of each of `count` stripes sits, in points left of the track's centre,
    /// in line order: right to left of the way the track's points run.
    public static func offsets(count: Int) -> [Double] {
        (0..<count).map { (Double($0) - Double(count - 1) / 2) * width }
    }

    /// The offsets of `count` stripes on `path`, set so that line order runs from south to
    /// north (or west to east on rail that runs north and south), whichever way the path's
    /// points were stored. Then two pieces of rail that meet keep their colours on one side.
    public static func offsets(count: Int, along path: [Coordinate]) -> [Double] {
        let offsets = offsets(count: count)
        guard let first = path.first, let last = path.last else { return offsets }
        let east = (last.longitude - first.longitude) * cos(first.latitude * .pi / 180)
        let north = last.latitude - first.latitude
        // Going east, left is north; going north, left is west. Flip to keep south-to-north.
        let heading = abs(east) >= abs(north) ? east : -north
        return heading >= 0 ? offsets : offsets.map { -$0 }
    }
}

/// Per-vertex degree shift per metre of lateral offset along a track's miter vector.
public struct TrackOffsetVector: Sendable, Equatable {
    public let latPerMetre: Double
    public let lonPerMetre: Double

    public init(latPerMetre: Double, lonPerMetre: Double) {
        self.latPerMetre = latPerMetre
        self.lonPerMetre = lonPerMetre
    }
}

/// Precomputed per-vertex unit offset vectors for a track path, so scaling to any map zoom
/// level requires only multiplication and addition with no trigonometry or square roots.
public struct TrackOffsetGeometry: Sendable, Equatable {
    public let path: [Coordinate]
    public let vectors: [TrackOffsetVector]

    public init(path: [Coordinate]) {
        self.path = path
        self.vectors = path.unitOffsetVectors()
    }

    /// Shifts every vertex by `metres` along its precomputed miter vector.
    public func offset(by metres: Double) -> [Coordinate] {
        guard path.count > 1, metres != 0 else { return path }
        return path.indices.map { index in
            let point = path[index]
            let step = vectors[index]
            return Coordinate(
                latitude: point.latitude + step.latPerMetre * metres,
                longitude: point.longitude + step.lonPerMetre * metres)
        }
    }

    /// Computes multiple parallel offset paths by scaling the precomputed unit vectors.
    public func offsets(by metresList: [Double]) -> [[Coordinate]] {
        guard path.count > 1 else { return metresList.map { _ in path } }
        return metresList.map { offset(by: $0) }
    }
}

extension Array where Element == Coordinate {
    /// The line `metres` to the left of this one, or to the right when negative, as seen going
    /// from the first point to the last. Each point moves along the bisector of its two legs,
    /// so both legs' stripes keep their distance; at a hairpin the move is capped at twice it.
    public func offset(by metres: Double) -> [Coordinate] {
        guard count > 1, metres != 0 else { return self }
        return offsets(by: [metres])[0]
    }

    /// Computes multiple parallel offset paths in one pass, reusing per-vertex miter vectors and
    /// cosines across every stripe on a shared track.
    public func offsets(by metresList: [Double]) -> [[Coordinate]] {
        TrackOffsetGeometry(path: self).offsets(by: metresList)
    }

    /// Precomputes the per-vertex degree shift per metre of lateral offset along the path's
    /// miter vectors. Returns an empty array for paths with fewer than two points.
    public func unitOffsetVectors() -> [TrackOffsetVector] {
        guard count > 1 else { return [] }
        let metresPerDegreeNorth = 111_320.0
        let cosines = map { cos($0.latitude * .pi / 180) }
        let legCount = count - 1
        var legs: [(east: Double, north: Double)?] = []
        legs.reserveCapacity(legCount)
        for index in 0..<legCount {
            let a = self[index]
            let b = self[index + 1]
            let east = (b.longitude - a.longitude) * metresPerDegreeNorth * cosines[index]
            let north = (b.latitude - a.latitude) * metresPerDegreeNorth
            let length = (east * east + north * north).squareRoot()
            legs.append(length > 0.01 ? (-north / length, east / length) : nil)
        }
        // A point between two legs, or at an end, takes the nearest real leg on each side.
        var before = [(east: Double, north: Double)?](repeating: nil, count: legCount)
        var lastValid: (east: Double, north: Double)?
        for index in 0..<legCount {
            if let leg = legs[index] { lastValid = leg }
            before[index] = lastValid
        }
        var after = [(east: Double, north: Double)?](repeating: nil, count: legCount)
        var nextValid: (east: Double, north: Double)?
        for index in (0..<legCount).reversed() {
            if let leg = legs[index] { nextValid = leg }
            after[index] = nextValid
        }
        return indices.map { index in
            let incoming = index > 0 ? before[index - 1] ?? after[index - 1] : nil
            let outgoing = index < legCount ? after[index] ?? before[index] : nil
            guard let first = incoming ?? outgoing, let second = outgoing ?? incoming else {
                return TrackOffsetVector(latPerMetre: 0, lonPerMetre: 0)
            }
            var east = first.east + second.east
            var north = first.north + second.north
            let length = (east * east + north * north).squareRoot()
            let miter: Double
            if length > 0.01 {
                east /= length
                north /= length
                miter = Swift.min(1 / Swift.max(east * first.east + north * first.north, 0.5), 2)
            } else {
                // The rail doubles back: move the point on past the tip, as far as the cap allows.
                (east, north) = (first.north, -first.east)
                miter = 2
            }
            return TrackOffsetVector(
                latPerMetre: north * miter / metresPerDegreeNorth,
                lonPerMetre: east * miter / (metresPerDegreeNorth * cosines[index]))
        }
    }
}
