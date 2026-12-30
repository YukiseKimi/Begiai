import BegiaiKit
import SwiftUI

extension MapAppearance {
    /// The SwiftUI color scheme override for this appearance, or `nil` when following the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .system: .displayAppearanceAuto
        case .light: .displayAppearanceLight
        case .dark: .displayAppearanceDark
        }
    }
}

/// How the trains are drawn: larger, or with a strong outline. Each one is a toggle in Display
/// settings, and high contrast also follows the iOS setting Increase Contrast.
struct MarkerStyle: Equatable {
    var larger = false
    var highContrast = false

    var scale: CGFloat { larger ? 1.4 : 1 }

    static let largerKey = "display.largerMarkers"
    static let highContrastKey = "display.highContrast"
}

extension EnvironmentValues {
    @Entry var markerStyle = MarkerStyle()
    @Entry var mapAppearance = MapAppearance.system
}

/// Segmented `Auto / Light / Dark` picker shared between About and the quick map popover.
struct MapAppearancePicker: View {
    @Binding var appearance: MapAppearance

    var body: some View {
        Picker(selection: $appearance) {
            ForEach(MapAppearance.allCases) { option in
                Text(option.title).tag(option)
            }
        } label: {
            Text(.displayAppearance)
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .sensoryFeedback(.selection, trigger: appearance)
        .accessibilityIdentifier(A11yID.Map.appearancePicker)
    }
}

/// The Display section of About.
struct DisplaySettings: View {
    @AppStorage(MapAppearance.storageKey) private var appearance = MapAppearance.system
    @AppStorage(MarkerStyle.largerKey) private var larger = false
    @AppStorage(MarkerStyle.highContrastKey) private var highContrast = false
    @Environment(\.colorSchemeContrast) private var systemContrast

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(.displayAppearance)
                MapAppearancePicker(appearance: $appearance)
            }
            Toggle(isOn: $larger) {
                Text(.displayLarger)
            }
            .accessibilityIdentifier(A11yID.About.largerMarkers)
            Toggle(isOn: $highContrast) {
                Text(.displayHighContrast)
            }
            .accessibilityIdentifier(A11yID.About.highContrast)
        } header: {
            Text(.displayTitle)
        } footer: {
            if systemContrast == .increased {
                Text(.displayFollowsSystem)
            }
        }
    }
}

extension View {
    /// Gives the views inside the marker style that the rider set in Display settings, with Increase Contrast.
    func markerStyleFromSettings() -> some View {
        modifier(MarkerStyleReader())
    }

    /// Gives the views inside the map appearance that the rider set in Display settings.
    func mapAppearanceFromSettings() -> some View {
        modifier(MapAppearanceReader())
    }
}

/// Reads the two settings and the iOS contrast setting, and gives the map its marker style.
private struct MarkerStyleReader: ViewModifier {
    @AppStorage(MarkerStyle.largerKey) private var larger = false
    @AppStorage(MarkerStyle.highContrastKey) private var highContrast = false
    @Environment(\.colorSchemeContrast) private var systemContrast

    func body(content: Content) -> some View {
        content.environment(
            \.markerStyle, MarkerStyle(larger: larger, highContrast: highContrast || systemContrast == .increased))
    }
}

/// Reads the persisted appearance override and applies it across the app's root window hierarchy
/// (map, sheets, and panels) while publishing `mapAppearance` in the environment for popovers/sheets.
private struct MapAppearanceReader: ViewModifier {
    @AppStorage(MapAppearance.storageKey) private var appearance = MapAppearance.system

    func body(content: Content) -> some View {
        content
            .environment(\.mapAppearance, appearance)
            .preferredColorScheme(appearance.colorScheme)
    }
}
