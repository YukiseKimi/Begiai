import BegiaiKit
import SwiftData
import SwiftUI

/// A station's board, in a sheet over the Line Diagram, or in its column on a wide screen. A
/// train opens on the Map tab instead.
struct DiagramSheet: View {
    let engine: MotionEngine
    let station: Int
    var onSelectLine: ((Int) -> Void)?
    @Environment(\.timeSource) private var time
    @Query private var stars: [Star]

    var body: some View {
        let name = engine.stationNames[station]
        VStack(alignment: .leading, spacing: 12) {
            StationHeader(name: name, starred: stars.names(.station).contains(name), exit: .close)
            TimelineView(.periodic(from: Self.tickStart, by: 1)) { context in
                StationBoard(
                    engine: engine, station: station, now: time.now, tick: context.date, onSelectLine: onSelectLine)
            }
        }
        .padding(.top)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// Fixed schedule anchor so redraws never restart the timeline or trigger a feedback loop.
    private static let tickStart = Date(timeIntervalSinceReferenceDate: 0)
}
