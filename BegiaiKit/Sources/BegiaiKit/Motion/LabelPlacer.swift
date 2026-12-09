import CoreGraphics

/// Where each train's label goes on the map: on the first side of its marker that covers no
/// train, no station and no label placed before it. A label with no such side does not show,
/// since MapKit gives a touch to each annotation whose frame holds it.
public enum LabelPlacer {
    public enum Side: CaseIterable, Sendable {
        case right, left, below, above
    }

    /// How far a label keeps from its marker's centre: sideways for the right and the left,
    /// up and down for below and above.
    public struct Gaps: Sendable {
        public let horizontal: CGFloat
        public let vertical: CGFloat

        public init(horizontal: CGFloat, vertical: CGFloat) {
            self.horizontal = horizontal
            self.vertical = vertical
        }
    }

    public struct Label: Sendable {
        /// The centre of the train's marker, on the screen.
        public let centre: CGPoint
        public let size: CGSize
        /// The side the label had last time: it keeps it while it is free, so a label does not
        /// jump from side to side as the trains move.
        public let preferred: Side?

        public init(centre: CGPoint, size: CGSize, preferred: Side? = nil) {
            self.centre = centre
            self.size = size
            self.preferred = preferred
        }
    }

    /// The side of each label, in order: a label earlier in the list gets the first pick.
    public static func place(_ labels: [Label], gaps: Gaps, obstacles: [CGRect]) -> [Side?] {
        var taken = obstacles
        taken.reserveCapacity(obstacles.count + labels.count)
        return labels.map { label in
            if let preferred = label.preferred {
                let candidate = frame(of: label.size, on: preferred, of: label.centre, gaps: gaps)
                if !taken.contains(where: { $0.intersects(candidate) }) {
                    taken.append(candidate)
                    return preferred
                }
            }
            for side in Side.allCases where side != label.preferred {
                let candidate = frame(of: label.size, on: side, of: label.centre, gaps: gaps)
                if !taken.contains(where: { $0.intersects(candidate) }) {
                    taken.append(candidate)
                    return side
                }
            }
            return nil
        }
    }

    /// The label's frame on `side` of a marker centred on `centre`.
    public static func frame(of size: CGSize, on side: Side, of centre: CGPoint, gaps: Gaps) -> CGRect {
        let origin =
            switch side {
            case .right: CGPoint(x: centre.x + gaps.horizontal, y: centre.y - size.height / 2)
            case .left: CGPoint(x: centre.x - gaps.horizontal - size.width, y: centre.y - size.height / 2)
            case .below: CGPoint(x: centre.x - size.width / 2, y: centre.y + gaps.vertical)
            case .above: CGPoint(x: centre.x - size.width / 2, y: centre.y - gaps.vertical - size.height)
            }
        return CGRect(origin: origin, size: size)
    }

    /// The annotation's anchor that puts a label of `size` on `side` of the marker's centre: a
    /// point outside the label, at the marker's centre.
    public static func anchor(of size: CGSize, on side: Side, gaps: Gaps) -> CGPoint {
        let width = max(size.width, 1)
        let height = max(size.height, 1)
        return switch side {
        case .right: CGPoint(x: -gaps.horizontal / width, y: 0.5)
        case .left: CGPoint(x: 1 + gaps.horizontal / width, y: 0.5)
        case .below: CGPoint(x: 0.5, y: -gaps.vertical / height)
        case .above: CGPoint(x: 0.5, y: 1 + gaps.vertical / height)
        }
    }
}
