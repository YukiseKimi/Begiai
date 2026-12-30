import BegiaiKit
import SwiftUI

/// Compact map HUD button that opens a floating popover with quick display controls.
struct MapDisplayOptionsButton: View {
    /// False when grouped inside a shared Liquid Glass pill to avoid nested glass effects.
    var standalone = true
    @State private var showsOptions = false

    var body: some View {
        let button = Button {
            showsOptions.toggle()
        } label: {
            MapCircleLabel(systemName: "slider.horizontal.3")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(.mapDisplayOptions))
        .accessibilityShowsLargeContentViewer {
            Label {
                Text(.mapDisplayOptions)
            } icon: {
                Image(systemName: "slider.horizontal.3")
            }
        }
        .accessibilityIdentifier(A11yID.Map.displayOptions)
        .popover(isPresented: $showsOptions) {
            MapDisplayPopover()
        }

        if standalone {
            button.glassEffect(in: .circle)
        } else {
            button
        }
    }
}

/// Floating display options popover synchronized with About's `DisplaySettings` via `@AppStorage`.
struct MapDisplayPopover: View {
    @AppStorage(MapAppearance.storageKey) private var appearance = MapAppearance.system
    @AppStorage(MarkerStyle.largerKey) private var larger = false
    @AppStorage(MarkerStyle.highContrastKey) private var highContrast = false
    @Environment(\.colorSchemeContrast) private var systemContrast

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(.displayAppearance)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.quietText)
                MapAppearancePicker(appearance: $appearance)
            }

            Divider()

            Toggle(isOn: $larger) {
                Text(.displayLarger)
            }
            .accessibilityIdentifier(A11yID.About.largerMarkers)

            Toggle(isOn: $highContrast) {
                Text(.displayHighContrast)
            }
            .accessibilityIdentifier(A11yID.About.highContrast)

            if systemContrast == .increased {
                Text(.displayFollowsSystem)
                    .font(.footnote)
                    .foregroundStyle(.quietText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding()
        .frame(minWidth: 240, idealWidth: 264, maxWidth: 320)
        .fixedSize(horizontal: false, vertical: true)
        .preferredColorScheme(appearance.colorScheme)
        .presentationCompactAdaptation(.popover)
    }
}

#Preview {
    MapDisplayPopover()
}
