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
            ZStack {
                Circle()
                    .fill(Color(.systemBackground))
                    .frame(width: diameter + 3, height: diameter + 3)
                Circle()
                    .fill(chosen ? Color.accentColor : Color(.systemBackground))
                    .strokeBorder(chosen ? Color.accentColor : Color.primary, lineWidth: chosen ? 2 : 1.5)
                    .frame(width: diameter, height: diameter)
                Image(systemName: "tram.fill")
                    .font(.system(size: chosen ? 12 : 11, weight: .semibold))
                    .foregroundStyle(chosen ? Color.white : Color.primary)
            }
            .accessibilityHidden(true)
        } else {
            ZStack {
                Circle()
                    .fill(Color(.systemBackground))
                    .frame(width: diameter + 2, height: diameter + 2)
                Image(systemName: "tram.circle.fill")
                    .font(.system(size: diameter, weight: .semibold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(
                        chosen ? Color.white : Color(.systemBackground),
                        chosen ? Color.accentColor : Color.primary
                    )
            }
            .accessibilityHidden(true)
        }
    }
}

/// Crisp cartographic station name placed beneath its marker dot with a Light/Dark adaptive halo.
/// Rendered via `Canvas` so map cartography draws in a single pass and never exposes duplicate
/// `StaticText` nodes past `StationMarker`'s VoiceOver label.
struct StationMapLabel: View {
    let name: String
    var prominent = false
    let size: CGSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.markerStyle) private var markerStyle
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let horizontalPadding: CGFloat = 4
    private static let verticalPadding: CGFloat = 3
    /// Cartographic map labels cap Dynamic Type so hub names stay legible without covering tracks at AX sizes.
    private static let maximumTypeSize: DynamicTypeSize = .xxLarge

    var body: some View {
        let halo = haloColor
        let foreground: Color = colorScheme == .dark ? .white : .black
        let font = Font(Self.uiFont(prominent: prominent, dynamicTypeSize: dynamicTypeSize))
        Canvas { context, canvasSize in
            let centre = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let haloText = context.resolve(Text(verbatim: name).font(font).foregroundStyle(halo))
            let mainText = context.resolve(Text(verbatim: name).font(font).foregroundStyle(foreground))
            context.drawLayer { layer in
                layer.addFilter(.shadow(color: halo, radius: 1.2))
                layer.draw(haloText, at: CGPoint(x: centre.x - 1, y: centre.y), anchor: .center)
                layer.draw(haloText, at: CGPoint(x: centre.x + 1, y: centre.y), anchor: .center)
                layer.draw(haloText, at: CGPoint(x: centre.x, y: centre.y - 1), anchor: .center)
                layer.draw(haloText, at: CGPoint(x: centre.x, y: centre.y + 1), anchor: .center)
            }
            context.draw(mainText, at: centre, anchor: .center)
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    private var haloColor: Color {
        if colorScheme == .dark {
            return Color.black.opacity(markerStyle.highContrast ? 1 : 0.92)
        }
        return Color.white.opacity(markerStyle.highContrast ? 1 : 0.96)
    }

    private static func uiFont(prominent: Bool, dynamicTypeSize: DynamicTypeSize) -> UIFont {
        let clamped = min(dynamicTypeSize, maximumTypeSize)
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(clamped))
        let base = UIFont.preferredFont(forTextStyle: .caption2, compatibleWith: traits)
        return UIFont.systemFont(ofSize: base.pointSize, weight: prominent ? .bold : .semibold)
    }

    /// Measured screen size of this label at the current Dynamic Type size, used for collision
    /// filtering and `LabelPlacer` obstacles before annotations are laid out.
    static func measuredSize(
        for name: String,
        prominent: Bool,
        dynamicTypeSize: DynamicTypeSize
    ) -> CGSize {
        let font = uiFont(prominent: prominent, dynamicTypeSize: dynamicTypeSize)
        let raw = (name as NSString).size(withAttributes: [.font: font])
        return CGSize(
            width: ceil(raw.width) + horizontalPadding * 2,
            height: ceil(raw.height) + verticalPadding * 2
        )
    }
}

#Preview {
    VStack(spacing: 16) {
        StationMapLabel(
            name: "Vilnius", prominent: true,
            size: StationMapLabel.measuredSize(for: "Vilnius", prominent: true, dynamicTypeSize: .large))
        StationMapLabel(
            name: "Lentvaris", prominent: true,
            size: StationMapLabel.measuredSize(for: "Lentvaris", prominent: true, dynamicTypeSize: .large))
        StationMapLabel(
            name: "Paneriai", prominent: false,
            size: StationMapLabel.measuredSize(for: "Paneriai", prominent: false, dynamicTypeSize: .large))
    }
    .padding()
}
