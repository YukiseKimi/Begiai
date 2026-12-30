import Foundation

/// Rail that several lines share is drawn as one stripe per line, side by side, each
/// `width` points wide, so the band grows with the number of lines.
public enum TrackStripes {
    /// The width of one line's stripe on a shared track, in points.
    public static let width = 2.0
    /// The width of a single-line track stroke, in points.
    public static let singleWidth = 3.0
    /// Drawn stripe width on a shared track: a little wider than `width` so no map shows through
    /// between adjacent stripes.
    public static let sharedStripeWidth = width + 0.4

    /// Width of the dark casing drawn beneath a track corridor of `lineCount` lines.
    /// Frames the entire single or parallel band with a crisp border on each outer edge.
    public static func casingWidth(lineCount: Int, highContrast: Bool = false) -> Double {
        guard lineCount > 0 else { return 0 }
        let border = highContrast ? 1.5 : 1.0
        let bandWidth = lineCount == 1 ? singleWidth : Double(lineCount) * width + (sharedStripeWidth - width)
        return bandWidth + 2 * border
    }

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
        guard count > 1 else { return metresList.map { _ in self } }
        let vectors = unitOffsetVectors()
        return metresList.map { metres in
            guard metres != 0 else { return self }
            return indices.map { index in
                let point = self[index]
                let step = vectors[index]
                return Coordinate(
                    latitude: point.latitude + step.latPerMetre * metres,
                    longitude: point.longitude + step.lonPerMetre * metres)
            }
        }
    }

    private func unitOffsetVectors() -> [(latPerMetre: Double, lonPerMetre: Double)] {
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
            guard let first = incoming ?? outgoing, let second = outgoing ?? incoming else { return (0, 0) }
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
            return (
                latPerMetre: north * miter / metresPerDegreeNorth,
                lonPerMetre: east * miter / (metresPerDegreeNorth * cosines[index])
            )
        }
    }
}
