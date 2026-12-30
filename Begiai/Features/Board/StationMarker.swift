import BegiaiKit
import SwiftUI
import UIKit

struct StationMarker: View {
    let name: String
    let station: Int
    let chosen: Bool
    var interchange = false
    var compact = false
    let open: MapOpener

    var body: some View {
        Button {
            open(.station(station))
        } label: {
            StationDot(chosen: chosen, interchange: interchange)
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

private struct StationDot: View {
    let chosen: Bool
    let interchange: Bool

    var body: some View {
        let diameter = StationMapRules.dotRadius(interchange: interchange, chosen: chosen) * 2
        if interchange {
            Circle()
                .fill(.background)
                .stroke(.primary, lineWidth: chosen ? 2.5 : 2)
                .frame(width: diameter, height: diameter)
                .background {
                    Circle()
                        .stroke(.background, lineWidth: 2)
                        .frame(width: diameter + 2, height: diameter + 2)
                }
                .overlay {
                    Circle()
                        .fill(.background)
                        .stroke(.primary, lineWidth: chosen ? 2 : 1.5)
                        .frame(width: chosen ? 8 : 7, height: chosen ? 8 : 7)
                }
        } else {
            Circle()
                .fill(.background)
                .stroke(.primary, lineWidth: chosen ? 3 : 2)
                .frame(width: diameter, height: diameter)
        }
    }
}

/// Crisp cartographic station name placed beneath its marker dot with a Light/Dark adaptive halo.
/// Hidden from VoiceOver because `StationMarker` already speaks the station name.
struct StationMapLabel: View {
    let name: String
    var prominent = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.markerStyle) private var markerStyle

    private static let horizontalPadding: CGFloat = 3
    private static let verticalPadding: CGFloat = 2
    /// Cartographic map labels cap Dynamic Type so hub names stay legible without covering tracks at AX sizes.
    private static let maximumTypeSize: DynamicTypeSize = .xxLarge

    var body: some View {
        let halo = haloColor
        let labelFont: Font = .caption2.weight(prominent ? .bold : .semibold)
        Text(verbatim: name)
            .font(labelFont)
            .foregroundStyle(.primary)
            .lineLimit(1)
            .fixedSize()
            .background {
                ZStack {
                    Text(verbatim: name).offset(x: -1, y: 0)
                    Text(verbatim: name).offset(x: 1, y: 0)
                    Text(verbatim: name).offset(x: 0, y: -1)
                    Text(verbatim: name).offset(x: 0, y: 1)
                }
                .font(labelFont)
                .foregroundStyle(halo)
                .lineLimit(1)
                .fixedSize()
                .shadow(color: halo, radius: 1.2)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, Self.horizontalPadding)
            .padding(.vertical, Self.verticalPadding)
            .dynamicTypeSize(...Self.maximumTypeSize)
            .accessibilityHidden(true)
    }

    private var haloColor: Color {
        if colorScheme == .dark {
            return Color.black.opacity(markerStyle.highContrast ? 1 : 0.92)
        }
        return Color.white.opacity(markerStyle.highContrast ? 1 : 0.96)
    }

    /// Measured screen size of this label at the current Dynamic Type size, used for collision
    /// filtering and `LabelPlacer` obstacles before annotations are laid out.
    static func measuredSize(
        for name: String,
        prominent: Bool,
        dynamicTypeSize: DynamicTypeSize
    ) -> CGSize {
        let clamped = min(dynamicTypeSize, maximumTypeSize)
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(clamped))
        let base = UIFont.preferredFont(forTextStyle: .caption2, compatibleWith: traits)
        let font = UIFont.systemFont(ofSize: base.pointSize, weight: prominent ? .bold : .semibold)
        let raw = (name as NSString).size(withAttributes: [.font: font])
        return CGSize(
            width: ceil(raw.width) + horizontalPadding * 2,
            height: ceil(raw.height) + verticalPadding * 2
        )
    }
}

#Preview {
    VStack(spacing: 16) {
        StationMapLabel(name: "Vilnius", prominent: true)
        StationMapLabel(name: "Lentvaris", prominent: true)
        StationMapLabel(name: "Paneriai", prominent: false)
    }
    .padding()
}
