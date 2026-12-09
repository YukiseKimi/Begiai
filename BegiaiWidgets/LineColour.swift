import BegiaiKit
import SwiftUI
import UIKit

// Shared by the app and the widget extension, so a line and its times look the same in both.

extension Color {
    /// A line's colour from the palette: its light colour, or its dark colour in Dark Mode.
    /// Nonisolated: SwiftUI resolves the colour off the main thread, so a main-actor provider
    /// (the default isolation of both targets) traps there.
    nonisolated init(lineSlot slot: Int) {
        let count = LinePaletteRGB.light.count
        let index = ((slot % count) + count) % count
        let light = LinePaletteRGB.light[index]
        let dark = LinePaletteRGB.dark[index]
        self.init(
            UIColor { traits in
                let rgb = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
            })
    }
}

extension Date {
    private static let vilniusTimeStyle = Date.FormatStyle(date: .omitted, time: .shortened, timeZone: Vilnius.timeZone)

    /// The time in Vilnius, as the timetable gives it, wherever the iPhone is.
    var vilniusTime: String {
        formatted(Self.vilniusTimeStyle)
    }
}
