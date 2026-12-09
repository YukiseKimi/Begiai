import Foundation

/// Where each stop's dot and each run's bar sit on a journey bar `width` wide.
public struct JourneyMarks: Equatable, Sendable {
    public struct Run: Identifiable, Equatable, Sendable {
        public let id: Int
        public let interval: ClosedRange<Date>
        public let x: Double
        public let width: Double
    }

    public struct Stop: Identifiable, Equatable, Sendable {
        public let id: Int
        public let x: Double
        public let size: Double
        public let filled: Bool
        public let ringed: Bool
    }

    public let runs: [Run]
    public let stops: [Stop]

    public init(runs intervals: [ClosedRange<Date>], passed: Int, standing: Int?, width: Double, height: Double) {
        guard !intervals.isEmpty, width > 0, height > 0 else {
            runs = []
            stops = []
            return
        }
        let count = intervals.count + 1
        let dot = max(0, min(height - 2, width / Double(count * 3)))
        let gap = max(1, dot / 4)
        let span = max(0, width - dot)
        let fractions = FollowedTrain.stopFractions(of: intervals, minimumShare: (dot + 2 * gap + 2) / max(span, 1))
        guard fractions.count == count else {
            runs = []
            stops = []
            return
        }
        runs = intervals.indices.map { k in
            Run(
                id: k, interval: intervals[k], x: fractions[k] * span + dot + gap,
                width: max(0, (fractions[k + 1] - fractions[k]) * span - dot - 2 * gap))
        }
        stops = (0..<count).map { k in
            Stop(id: k, x: fractions[k] * span, size: dot, filled: k < passed || k == standing, ringed: k == standing)
        }
    }
}
