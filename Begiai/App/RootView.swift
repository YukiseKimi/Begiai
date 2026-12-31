import BegiaiKit
import SwiftUI

struct RootView: View {
    let store: TimetableStore
    var mayWelcome = false
    @AppStorage("welcome.seen") private var welcomeSeen = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.timeSource) private var time
    @Environment(\.widgetSyncEnabled) private var widgetSyncEnabled
    @State private var tab = RootTab.map
    /// A train or station link to open, from a Live Activity or Home Screen widget, kept until the timetable is in.
    @State private var link: DeepLink?
    /// True after a link to a train that no longer runs: the map says so.
    @State private var linkedTrainGone = false
    /// The page open on each tab, held here so a newer timetable waits until none is open.
    @State private var mapSelection: PageSelection?
    /// One-shot camera focus request sent to the map when a station deep link opens.
    @State private var mapCameraFocus: CameraFocusRequest?
    /// The train the map keeps in its middle, while Follow is on and the map was not moved.
    @State private var mapFollowing: TrainState.ID?
    /// The train the map follows at the zoom it has, not in close: one opened from the Line Diagram.
    @State private var mapKeepsZoomFor: TrainState.ID?
    @State private var diagramStation: Int?
    /// Stable router injected once into the environment so `RootView` redraws never pass fresh
    /// closures down to the Line Diagram spine buttons.
    @State private var trainRouter = TrainMapRouter()
    /// Shared preview clock for the map's 24-hour timetable scrubber.
    @State private var previewClock = PreviewClock()

    var body: some View {
        TabView(selection: $tab) {
            Tab(.tabMap, systemImage: "map", value: .map) {
                MapTab(
                    store: store, selection: $mapSelection, following: $mapFollowing,
                    keepsZoomFor: mapKeepsZoomFor, externalFocus: mapCameraFocus)
            }
            Tab(.tabLineDiagram, systemImage: "point.topleft.down.to.point.bottomright.curvepath", value: .lineDiagram) {
                LineDiagramTab(store: store, selection: $diagramStation)
            }
        }
        .environment(trainRouter)
        .environment(previewClock)
        .onChange(of: store.revision, initial: true) {
            trainRouter.openTrain = { train in
                // The train opens on the map; a station open on the diagram closes.
                // Line Diagram always shows live trains, so opening one from there returns the map to live time.
                if tab != .map { previewClock.resetToLive() }
                diagramStation = nil
                let effectiveNow = previewClock.currentDate(base: time)
                let running = store.engine?.runningTrain(train, at: effectiveNow) != nil
                openOnMap(train, keepingZoom: true, follow: running && !previewClock.isPreviewing)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if linkedTrainGone {
                TrainGoneNote(shown: $linkedTrainGone)
            }
        }
        .environment(\.linePalette, LinePalette(slots: store.lineColours))
        .markerStyleFromSettings()
        .mapAppearanceFromSettings()
        // Open on the first launch; closing it marks the welcome as seen.
        .sheet(isPresented: $welcomeSeen[toShowIf: mayWelcome]) {
            WelcomeSheet()
                .interactiveDismissDisabled()
        }
        // On a return to the app, a newer saved timetable takes over, but only when no train
        // or station is open, so nothing the rider looks at jumps. The store asks again just
        // before the swap, since a page can open while it reads the saved copy. At launch the
        // timetable is still loading, and the store has nothing to swap.
        .task(id: scenePhase) {
            guard scenePhase == .active, idle else { return }
            let previousRevision = store.revision
            await store.adoptPending { idle }
            if store.revision != previousRevision, widgetSyncEnabled {
                WidgetSync.reloadStationWidgets()
            }
        }
        // The map keeps its zoom only while it follows the train opened from the diagram: once it
        // lets that train go, Follow and Show train zoom in again.
        .onChange(of: mapFollowing) { _, following in
            if following != mapKeepsZoomFor { mapKeepsZoomFor = nil }
        }
        .onOpenURL { url in
            link = DeepLink(url: url)
        }
        .onChange(of: LinkOpening(link: link, revision: store.revision), initial: true) {
            openLink()
        }
    }

    /// Opens the linked train's page or station's board on the map. For a train that has arrived,
    /// opens the map with a note that says so.
    private func openLink() {
        guard let link, let engine = store.engine else { return }
        self.link = nil
        previewClock.resetToLive()
        tab = .map
        switch link {
        case .train(let trainLink):
            if let train = engine.train(for: trainLink, at: time.now) {
                linkedTrainGone = false
                openOnMap(train.id, keepingZoom: false, follow: train.phase != .boarding)
            } else {
                mapSelection = nil
                linkedTrainGone = true
            }
        case .station(let stationLink):
            linkedTrainGone = false
            diagramStation = nil
            if let index = engine.stationIndex(for: stationLink) {
                mapFollowing = nil
                mapKeepsZoomFor = nil
                mapSelection = .station(index)
                mapCameraFocus = .next(.station(index), after: mapCameraFocus)
            }
        }
    }

    /// Opens a train's page on the Map tab. Running trains also have the map follow them:
    /// from the Line Diagram or a station board at the zoom the map has, from the Live Activity
    /// in close. Future departures open their stop list without moving the map.
    private func openOnMap(_ train: TrainState.ID, keepingZoom: Bool, follow: Bool = true) {
        tab = .map
        mapSelection = .train(train)
        mapFollowing = follow ? train : nil
        mapKeepsZoomFor = follow && keepingZoom ? train : nil
    }

    /// True when no train or station is open on either tab.
    private var idle: Bool {
        mapSelection == nil && diagramStation == nil
    }
}

private enum RootTab: Hashable {
    case map
    case lineDiagram
}

private enum DeepLink: Equatable {
    case train(TrainLink)
    case station(StationLink)

    init?(url: URL) {
        if let train = TrainLink(url: url) {
            self = .train(train)
        } else if let station = StationLink(url: url) {
            self = .station(station)
        } else {
            return nil
        }
    }
}

private struct LinkOpening: Equatable {
    let link: DeepLink?
    let revision: Int
}

#Preview {
    RootView(store: TimetableStore())
        .environment(TrainFollower())
}
