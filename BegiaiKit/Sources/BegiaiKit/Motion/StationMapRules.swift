import CoreGraphics

/// Pure station-hub and station-label placement rules shared by the map and tested headlessly.
public enum StationMapRules {
    /// Vertical clearance in points between a station marker's dot edge and its label.
    public static let labelGap: CGFloat = 4

    /// Visual radius in points of a station marker for its interchange hub and selection state.
    public static func dotRadius(interchange: Bool, chosen: Bool) -> CGFloat {
        switch (interchange, chosen) {
        case (true, true): 11
        case (true, false): 10
        case (false, true): 9
        case (false, false): 7.5
        }
    }

    /// All station indices served by two or more distinct lines in `timetable`.
    public static func interchangeStations(in timetable: Timetable) -> Set<Int> {
        var linesByStation = Array(repeating: Set<Int>(), count: timetable.stations.count)
        for trip in timetable.trips where timetable.lines.indices.contains(trip.line) {
            for stop in trip.stops where linesByStation.indices.contains(stop.station) {
                linesByStation[stop.station].insert(trip.line)
            }
        }
        var interchanges = Set<Int>()
        for (station, lines) in linesByStation.enumerated() where lines.count >= 2 {
            interchanges.insert(station)
        }
        return interchanges
    }

    /// Derives interchange station indices directly from precomputed per-station unique line lists.
    public static func interchangeStations(fromLinesByStation linesByStation: [[Int]]) -> Set<Int> {
        var interchanges = Set<Int>()
        for (station, lines) in linesByStation.enumerated() where lines.count >= 2 {
            interchanges.insert(station)
        }
        return interchanges
    }

    /// Non-exclusive prominence traits of a station used to rank label placement.
    public struct StationTraits: OptionSet, Sendable, Hashable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static let selected = StationTraits(rawValue: 1 << 0)
        public static let bigStation = StationTraits(rawValue: 1 << 1)
        public static let interchange = StationTraits(rawValue: 1 << 2)
    }

    /// Priority score for station label placement: chosen > major hub > interchange > busier stop.
    public static func labelPriority(traits: StationTraits, tripCalls: Int) -> Int {
        let clampedCalls = max(0, min(tripCalls, 9_999))
        var score = clampedCalls
        if traits.contains(.interchange) { score += 10_000 }
        if traits.contains(.bigStation) { score += 100_000 }
        if traits.contains(.selected) { score += 1_000_000 }
        return score
    }

    /// Screen-space obstacle rectangle for a station label placed directly below its marker dot.
    public static func labelObstacle(centre: CGPoint, textSize: CGSize, dotRadius: CGFloat) -> CGRect {
        let width = max(textSize.width, 0)
        let height = max(textSize.height, 0)
        let radius = max(dotRadius, 0)
        return CGRect(
            x: centre.x - width / 2,
            y: centre.y + radius + labelGap,
            width: width,
            height: height
        )
    }

    /// MapKit annotation unit anchor placing a label of `textSize` at `labelObstacle`'s frame.
    public static func labelAnchor(textSize: CGSize, dotRadius: CGFloat) -> CGPoint {
        let height = max(textSize.height, 1)
        let radius = max(dotRadius, 0)
        return CGPoint(x: 0.5, y: -(radius + labelGap) / height)
    }

    /// Greedy priority-ordered non-overlapping label selector.
    ///
    /// Candidates with higher `priority` are placed first (ties broken deterministically by lower
    /// `index`). A candidate is kept when its screen rectangle centred on `centre` with `size`
    /// stays at least `padding` points clear of every already-selected candidate's rectangle.
    public static func selectVisibleLabelIndices(
        candidates: [(index: Int, centre: CGPoint, size: CGSize, priority: Int)],
        padding: CGFloat = 4
    ) -> Set<Int> {
        let margin = max(padding, 0)
        let ordered = candidates.sorted { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
            return lhs.index < rhs.index
        }
        var selected = Set<Int>()
        var taken: [CGRect] = []
        taken.reserveCapacity(ordered.count)
        for candidate in ordered where !selected.contains(candidate.index) {
            let width = max(candidate.size.width, 0)
            let height = max(candidate.size.height, 0)
            let rect = CGRect(
                x: candidate.centre.x - width / 2,
                y: candidate.centre.y - height / 2,
                width: width,
                height: height
            )
            guard !taken.contains(where: { $0.intersects(rect) }) else { continue }
            selected.insert(candidate.index)
            taken.append(rect.insetBy(dx: -margin, dy: -margin))
        }
        return selected
    }
}
