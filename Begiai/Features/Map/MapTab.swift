import BegiaiKit
import MapKit
import SwiftData
import SwiftUI

struct MapTab: View {
    let store: TimetableStore
    /// The train or station open in the panel; RootView holds it, so it knows when a page is open.
    @Binding var selection: PageSelection?
    /// The train the map keeps in its middle; RootView holds it, so a tap on the Live Activity
    /// can open its train with the map on it.
    @Binding var following: TrainState.ID?
    /// The train the map follows at the zoom it has; RootView sets it for a Line Diagram train.
    var keepsZoomFor: TrainState.ID?
    /// One-shot camera focus request from RootView, such as tapping a Home Screen station widget.
    var externalFocus: CameraFocusRequest?
    @Environment(\.timeSource) private var time
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    /// Regular on a wide screen such as the open iPhone Duo, where the panel is a column beside the map.
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var trains = TrainsModel()
    /// Persists map canvas caches (stripes, label sizes, camera state) above the Duo size-class
    /// branch so folding/unfolding never rebuilds map caches from scratch.
    @State private var mapCanvas = MapCanvasState()
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var panelHeight: PanelHeight = .half
    @State private var panelTotal: CGFloat = 700
    /// Shared `.peek` height in points, scaled with Dynamic Type so `panelClearance` and `LinePanel`
    /// stay aligned at accessibility text sizes.
    @ScaledMetric(relativeTo: .body) private var peekHeight: CGFloat = 132
    /// What stands under the panel, such as the tab bar: the map runs under it, so the map keeps
    /// it clear too, and MapKit's Legal link shows above the panel.
    @State private var panelBase: CGFloat = 0
    /// The train page's facts scroll with its stops, as at the accessibility text sizes they fill
    /// the panel. Chosen as a page opens: the facts do not move back while it is read.
    @State private var factsScroll = false
    @State private var filter: LineFilter = .all
    @State private var position: MapCameraPosition = .region(.lithuania)
    /// Stable router owned once by `MapTab` so panel lists and rows open pages and request camera
    /// framing without subscribing intermediate lists or rows to selection, height, or camera changes.
    @State private var panelRouter = MapPanelRouter()
    @State private var query = StationQuery()
    /// The search field's focus. The tab holds it and the field reads it, so the field has the
    /// keyboard only while the panel is at full height.
    @FocusState private var searchFocused: Bool
    @State private var locationNote: LocationNote?
    @Query private var stars: [Star]
    @Environment(\.linePalette) private var palette
    @Environment(TrainFollower.self) private var follower
    @Environment(PreviewClock.self) private var previewClock

    var body: some View {
        let chosen = chosenTrain
        let timeline = chosenTimeline(for: chosen)
        let settled = trains.settled(for: store.revision)
        // Lock Screen Live Activities follow real time, so hide Follow while scrubbing a preview time.
        let followControl =
            previewClock.isPreviewing
            ? nil : chosen.flatMap { train in timeline.flatMap { makeFollowControl(train, timeline: $0) } }
        let color = selectedTrainColor
        Group {
            if #available(iOS 27.1, *), sizeClass == .regular {
                MapColumn { insets in
                    TrainsMap(
                        store: store, trains: trains, previewClock: previewClock, canvas: mapCanvas, position: $position,
                        panelRouter: panelRouter, selection: $selection, following: $following,
                        keepsZoomFor: keepsZoomFor, panelHeight: $panelHeight, locationNote: $locationNote, insets: insets)
                } panel: {
                    if store.state == .ready, let engine = store.engine, let now = trains.now {
                        VStack(spacing: 0) {
                            MapPanelHeader(
                                engine: engine, now: now, running: settled.count, timeline: timeline, color: color,
                                selection: $selection, followControl: followControl, factsScroll: factsScroll,
                                height: panelHeight, filter: $filter, query: query, searchFocused: $searchFocused, stars: stars)
                            MapPanelContent(
                                engine: engine, diagrams: store.diagrams, now: now, settled: settled,
                                settledLineDigest: trains.settledLineDigest, timeline: timeline, color: color,
                                followed: followControl?.state.isFollowed == true, factsScroll: factsScroll, selection: $selection,
                                filter: filter, query: query, locationNote: $locationNote, stars: stars)
                        }
                    }
                }
            } else {
                ZStack(alignment: .bottom) {
                    let panelClearance = store.state == .ready ? panelHeight.points(in: panelTotal, peek: peekHeight) : 0
                    TrainsMap(
                        store: store, trains: trains, previewClock: previewClock, canvas: mapCanvas, position: $position,
                        panelRouter: panelRouter, selection: $selection, following: $following,
                        keepsZoomFor: keepsZoomFor, panelHeight: $panelHeight, locationNote: $locationNote,
                        panelClearance: panelClearance,
                        insets: EdgeInsets(
                            top: 0, leading: 0, bottom: panelClearance > 0 ? panelClearance + panelBase : 0,
                            trailing: 0)
                    )
                    // The map runs under the safe area, so the panel's height counts from above it.
                    .onGeometryChange(for: CGFloat.self) {
                        $0.safeAreaInsets.bottom
                    } action: {
                        if panelBase != $0 { panelBase = $0 }
                    }
                    if store.state == .ready, let engine = store.engine, let now = trains.now {
                        GeometryReader { proxy in
                            // The panel's heights are shares of this height, which its drag needs
                            // as a number, so a reader gives it rather than a layout.
                            LinePanel(height: $panelHeight, total: proxy.size.height, peekHeight: peekHeight) {
                                MapPanelHeader(
                                    engine: engine, now: now, running: settled.count, timeline: timeline, color: color,
                                    selection: $selection, followControl: followControl, factsScroll: factsScroll,
                                    height: panelHeight, filter: $filter, query: query, searchFocused: $searchFocused, stars: stars)
                            } content: {
                                MapPanelContent(
                                    engine: engine, diagrams: store.diagrams, now: now, settled: settled,
                                    settledLineDigest: trains.settledLineDigest, timeline: timeline, color: color,
                                    followed: followControl?.state.isFollowed == true, factsScroll: factsScroll, selection: $selection,
                                    filter: filter, query: query,
                                    locationNote: $locationNote, stars: stars)
                            }
                            .frame(maxHeight: .infinity, alignment: .bottom)
                        }
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: {
                            panelTotal = $0
                        }
                    }
                }
            }
        }
        .environment(\.mapPanelRouter, panelRouter)
        .onAppear {
            panelRouter.onSelect = { page, lowerPanel in
                selection = page
                if lowerPanel { panelHeight = .half }
            }
        }
        .onChange(of: externalFocus, initial: true) { _, request in
            if let request {
                if panelHeight == .peek { panelHeight = .half }
                panelRouter.focus(request.target)
            }
        }
        .task(
            id: TrainsRun(
                revision: store.revision,
                pace: pace,
                runKind: previewClock.runKind,
                playbackBegan: previewClock.playbackBegan
            )
        ) {
            guard let engine = store.engine else { return }
            await trains.run(
                engine: engine,
                revision: store.revision,
                time: previewClock.activeTimeSource(wrapping: time),
                pace: pace
            )
        }
        .onChange(of: previewClock.previewDate) { _, date in
            guard previewClock.runKind == .paused, let date, let engine = store.engine else { return }
            trains.snap(engine: engine, revision: store.revision, at: date)
        }
        .onChange(of: previewClock.isExpanded) { _, expanded in
            if expanded, panelHeight == .full { panelHeight = .half }
        }
        .onChange(of: previewClock.isPreviewing) { _, previewing in
            // Follow controls are hidden during preview mode, so release any active camera follow lock.
            if previewing { following = nil }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange) {
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        }
        .onChange(of: typeSize.isAccessibilitySize, initial: true) { _, large in
            if large || selection == nil { factsScroll = large }
        }
        .onChange(of: selection) { _, selection in
            factsScroll = typeSize.isAccessibilitySize
            // At the accessibility text sizes a page's fixed top is taller than a half panel.
            if selection != nil, typeSize.isAccessibilitySize { panelHeight = .full }
        }
        // The keyboard shows only with the panel at full height. A half panel shows two results above
        // it, and over the map iOS 27.3 loses taps on the right of those rows. So the field raises
        // the panel, and a lower panel, from a drag or a tap on the map, puts the keyboard away.
        .onChange(of: searchFocused) { _, focused in
            if focused { panelHeight = .full }
        }
        .onChange(of: panelHeight) { _, height in
            if height != .full { searchFocused = false }
            if height == .full, previewClock.isExpanded { previewClock.isExpanded = false }
        }
        .onChange(of: scenePhase) { _, phase in
            // Access is granted in Settings, so the note goes when the rider comes back with it.
            if phase == .active, locationNote != nil { locationNote = LocationNote.current }
        }
        .overlay {
            TimetableUnavailable(state: store.state)
        }
    }

    /// The chosen train while it is running on the map, worked out from its ID, so that a train
    /// that started less than a second ago has its page at once. Nil for a future departure that
    /// has not left yet, or once it arrives.
    private var chosenTrain: TrainState? {
        guard case .train(let id) = selection, let engine = store.engine, let now = trains.now else { return nil }
        return engine.runningTrain(id, at: now)
    }

    /// The chosen train's stops: live while running, or its scheduled timeline before departure.
    private func chosenTimeline(for train: TrainState?) -> TrainTimeline? {
        guard let engine = store.engine else { return nil }
        if let train { return engine.timeline(of: train) }
        guard case .train(let id) = selection, let now = trains.now else { return nil }
        return engine.timeline(for: id, at: now)
    }

    private var pace: TrainsModel.Pace {
        if scenePhase != .active { return .still }
        if previewClock.isPlaying {
            return (reduceMotion || lowPower) ? .every(.seconds(1)) : .every(.milliseconds(50))
        }
        if time.isPinned || previewClock.runKind == .paused { return .still }
        if reduceMotion || lowPower || !trains.trainInSight { return .every(.seconds(1)) }
        return .every(trains.frame)
    }

    /// Follow on the train's page: the map keeps the train in the middle, and its Live Activity
    /// starts, or takes the place of the one before. Follow off ends both. A drag on the map
    /// stops only the map, so the Lock Screen keeps the train, and the button then brings the
    /// map back to it.
    private func makeFollowControl(_ train: TrainState, timeline: TrainTimeline) -> FollowControl? {
        guard let timetable = store.timetable, timetable.trips.indices.contains(train.trip) else { return nil }
        let trip = timetable.trips[train.trip]
        let isFollowed = follower.isFollowing(trip: trip.id, day: train.day)
        return FollowControl(
            state: FollowState(followed: isFollowed, mapFollows: following == train.id),
            train: train, timeline: timeline, tripID: trip.id, lineName: timetable.lines[trip.line].name,
            colour: palette.slot(of: trip.line), follower: follower, time: time, following: $following)
    }

    private var selectedTrainColor: Color {
        guard case .train(let id) = selection,
            let trips = store.timetable?.trips,
            trips.indices.contains(id.trip)
        else { return palette.color(forLine: 0) }
        return palette.color(forLine: trips[id.trip].line)
    }
}

/// One-shot map camera focus request triggered by panel actions (line selection, station search,
/// starred stations, and line detail stops), never by direct map marker taps.
struct CameraFocusRequest: Equatable {
    enum Target: Equatable {
        case line(Int)
        case station(Int)
    }

    let target: Target
    /// Monotonic counter so re-selecting the same target still frames the camera again.
    let sequence: Int

    static func next(_ target: Target, after previous: Self?) -> Self {
        Self(target: target, sequence: (previous?.sequence ?? 0) + 1)
    }
}

/// Routes panel row actions to `MapTab`'s selection, panel height, and one-shot camera framing.
/// Owned once by `MapTab` and injected via environment so lists and rows never re-evaluate on
/// selection, height, or camera focus changes.
@Observable
final class MapPanelRouter {
    private(set) var cameraFocus: CameraFocusRequest?
    @ObservationIgnored var onSelect: ((PageSelection, Bool) -> Void)?

    func openLine(_ line: Int, lowerPanel: Bool = false) {
        onSelect?(.line(line), lowerPanel)
        cameraFocus = .next(.line(line), after: cameraFocus)
    }

    func openStation(_ station: Int, lowerPanel: Bool = false) {
        onSelect?(.station(station), lowerPanel)
        cameraFocus = .next(.station(station), after: cameraFocus)
    }

    func openTrain(_ train: TrainState.ID) {
        onSelect?(.train(train), false)
    }

    func focus(_ target: CameraFocusRequest.Target) {
        cameraFocus = .next(target, after: cameraFocus)
    }
}

extension EnvironmentValues {
    @Entry var mapPanelRouter: MapPanelRouter?
}

extension Coordinate {
    var location: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

extension MKCoordinateRegion {
    static let lithuania = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 55.25, longitude: 23.9),
        span: MKCoordinateSpan(latitudeDelta: 3.0, longitudeDelta: 6.4))

    init(_ box: CoordinateBox) {
        self.init(
            center: box.center.location,
            span: MKCoordinateSpan(latitudeDelta: box.latitudeDelta, longitudeDelta: box.longitudeDelta))
    }
}

#Preview {
    @Previewable @State var store = TimetableStore()
    MapTab(store: store, selection: .constant(nil), following: .constant(nil))
        .environment(TrainFollower())
        .environment(PreviewClock())
        .task { await store.load(from: Bundle.main.bundleURL.appending(path: "timetable.json")) }
}

private struct TrainsRun: Equatable {
    /// The store's timetable revision: a new timetable restarts the trains on its own engine.
    let revision: Int
    let pace: TrainsModel.Pace
    let runKind: PreviewClock.RunKind
    let playbackBegan: Date?
}
