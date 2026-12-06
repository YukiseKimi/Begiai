import BegiaiKit
import SwiftData
import SwiftUI

/// A station's board, in a sheet over the Line Diagram, or in its column on a wide screen. A
/// train opens on the Map tab instead.
struct DiagramSheet: View {
    let engine: MotionEngine
    let station: Int
    @Environment(\.timeSource) private var time
    @Query private var stars: [Star]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let now = time.now
            let name = engine.stationNames[station]
            VStack(alignment: .leading, spacing: 12) {
                StationHeader(name: name, starred: stars.names(.station).contains(name), exit: .close)
                StationBoard(engine: engine, station: station, now: now)
            }
            .padding(.top)
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}
