import SwiftUI

struct StationMarker: View {
    let name: String
    let station: Int
    let chosen: Bool
    var compact = false
    let open: MapOpener

    var body: some View {
        Button {
            open(.station(station))
        } label: {
            Circle()
                .fill(.background)
                .stroke(.primary, lineWidth: chosen ? 3 : 2)
                .frame(width: chosen ? 14 : 10, height: chosen ? 14 : 10)
                // The ring looks the same at each zoom; at country zoom its tap area is the
                // full 44 points. While a train stands there the map leaves the marker out.
                .frame(width: tapSize, height: tapSize)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityHint(Text(.boardStationHint))
        .accessibilityIdentifier(A11yID.Map.station)
    }

    /// A station's tap area at city zoom, where train labels keep clear of it.
    static let cityTapSize: CGFloat = 30

    private var tapSize: CGFloat {
        compact ? 44 : Self.cityTapSize
    }
}
