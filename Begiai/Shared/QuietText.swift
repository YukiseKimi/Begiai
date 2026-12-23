import SwiftUI

extension ShapeStyle where Self == Color {
    /// Secondary text on the panel. Through the glass the system's secondary style takes on the
    /// map's colour and falls to 3:1 contrast or less; this grey stays at 5:1 or more on the
    /// panel and on its fields, in light and dark. Darker still with Increase Contrast.
    static var quietText: Color { .quiet }
}

extension Color {
    fileprivate static let quiet = Color(
        uiColor: UIColor { traits in
            UIColor.label.resolvedColor(with: traits)
                .withAlphaComponent(traits.accessibilityContrast == .high ? 0.8 : 0.6)
        })
}
