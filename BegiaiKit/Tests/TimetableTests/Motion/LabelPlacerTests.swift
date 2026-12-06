import BegiaiKit
import CoreGraphics
import Testing

@Suite("Train labels on the map", .timeLimit(.minutes(1)))
struct LabelPlacerTests {
    let gaps = LabelPlacer.Gaps(horizontal: 22, vertical: 18)
    let size = CGSize(width: 60, height: 16)
    let centre = CGPoint(x: 100, y: 100)

    @Test func aLabelWithRoomGoesOnTheRight() {
        #expect(LabelPlacer.place([.init(centre: centre, size: size)], gaps: gaps, obstacles: []) == [.right])
    }

    @Test(arguments: [
        ([LabelPlacer.Side.right], LabelPlacer.Side.left),
        ([.right, .left], .below),
        ([.right, .left, .below], .above),
    ])
    func aLabelTakesTheFirstFreeSide(blocked: [LabelPlacer.Side], expected: LabelPlacer.Side) {
        let obstacles = blocked.map { LabelPlacer.frame(of: size, on: $0, of: centre, gaps: gaps) }
        #expect(LabelPlacer.place([.init(centre: centre, size: size)], gaps: gaps, obstacles: obstacles) == [expected])
    }

    @Test func aLabelWithNoFreeSideHides() {
        let obstacles = LabelPlacer.Side.allCases.map { LabelPlacer.frame(of: size, on: $0, of: centre, gaps: gaps) }
        #expect(LabelPlacer.place([.init(centre: centre, size: size)], gaps: gaps, obstacles: obstacles) == [nil])
    }

    @Test func aLabelKeepsItsLastSideWhileItIsFree() {
        let label = LabelPlacer.Label(centre: centre, size: size, preferred: .below)
        #expect(LabelPlacer.place([label], gaps: gaps, obstacles: []) == [.below])
    }

    @Test func twoLabelsNeverCoverEachOther() {
        // The second train sits just below the first, so their labels on the right would overlap.
        let below = CGPoint(x: centre.x, y: centre.y + 8)
        let placed = LabelPlacer.place(
            [.init(centre: centre, size: size), .init(centre: below, size: size)], gaps: gaps, obstacles: [])
        #expect(placed == [.right, .left])
    }
}
