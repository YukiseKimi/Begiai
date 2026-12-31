import BegiaiKit
import SwiftData
import SwiftUI
import WidgetKit
import os

/// Keeps the Home Screen widget's shared App Group files and WidgetKit timelines in sync
/// with the main app's stars and downloaded timetables. Disabled during sealed launches.
enum WidgetSync {
    /// Writes the ordered list of starred station names (alphabetical, matching `StarredStation.all`)
    /// to the shared App Group container and reloads the starred-station Home Screen widget.
    static func syncStarredStations(from context: ModelContext) {
        do {
            let names = try context.starredNames(.station).sorted()
            try SharedWidgetStore.writeStarredStations(names)
            reloadStationWidgets()
        } catch {
            Logger.begiai("widgets")
                .error("Could not sync starred stations to widgets: \(String(describing: error), privacy: .public)")
        }
    }

    static func reloadStationWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: SharedWidgetStore.widgetKind)
    }
}

extension EnvironmentValues {
    /// False during sealed launches so UI journeys never touch App Group state or reload widgets.
    @Entry var widgetSyncEnabled = true
}
