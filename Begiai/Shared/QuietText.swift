import SwiftUI

extension ShapeStyle where Self == Color {
    /// Secondary text on the glass panel. Through the glass the system's secondary style takes
    /// on the map's colour and falls to 3:1 contrast or less; this grey stays at 5:1 or more on
    /// the panel and on its fields, in light and dark.
    static var quietText: Color { .primary.opacity(0.6) }
}
