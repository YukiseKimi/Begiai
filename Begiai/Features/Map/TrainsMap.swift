import BegiaiKit
import MapKit
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// Persistent map caches kept above the Duo size-class branch so folding/unfolding preserves
/// stripes, label measurements, visible stations, and camera state.
@Observable
final class MapCanvasState {
    var cameraHeading = 0.0
    var cameraDistance = 400_000.0
    /// The ground distance one point of the screen covers at its centre, in steps of a quarter
    /// of a doubling, so the stripes are worked out again only when the zoom has moved a step.
    var metresPerPoint = 1_000.0
    var mapSize = CGSize(width: 400, height: 800)
    fileprivate var stripes: [TrackStripe] = []
    /// The safe area past the map's trailing side, such as the status bar down the right of the
    /// open iPhone Duo. The buttons keep clear of it already, so it is not in their column inset.
    var safeTrailing: CGFloat = 0
    /// The size of each train's label, by its destination: where a label goes, and its
    /// annotation's anchor, are worked out from it.
    var labelSizes: [String: CGSize] = [:]
    /// The side each label had on the last frame. Not observed: the map writes it as it draws.
    @ObservationIgnored var labelMemory = LabelMemory()
    fileprivate var visibleStations: [VisibleStation] = []

    func recordLabelSize(_ size: CGSize, for destination: String) {
        if labelSizes[destination] != size { labelSizes[destination] = size }
    }
}

private struct VisibleStation: Identifiable, Equatable {
    let index: Int
    let station: Station

    var id: Int { index }
}

private struct StationRegionKey: Equatable {
    let revision: Int
    let cityZoom: Bool
    let selection: PageSelection?
    let centerLat: Double
    let centerLon: Double
    let spanLat: Double
    let spanLon: Double

    init(revision: Int, cityZoom: Bool, selection: PageSelection?, region: MKCoordinateRegion?) {
        self.revision = revision
        self.cityZoom = cityZoom
        self.selection = selection
        let active = region ?? .lithuania
        centerLat = active.center.latitude
        centerLon = active.center.longitude
        spanLat = active.span.latitudeDelta
        spanLon = active.span.longitudeDelta
    }
}

/// The map with its tracks, stations and trains. Static track/station layers live here while
/// 30 FPS train markers live in `TrainsLayer`, so moving trains do not re-diff polylines or stations.
struct TrainsMap: View {
    let store: TimetableStore
    let trains: TrainsModel
    let canvas: MapCanvasState
    @Binding var position: MapCameraPosition
    @Binding var selection: PageSelection?
    /// The train the map keeps in its middle, nil while the map is free. Only the chosen train
    /// can be followed: choosing another, or none, lets it go.
    @Binding var following: TrainState.ID?
    /// The train the map follows at the zoom it has, not in close.
    var keepsZoomFor: TrainState.ID?
    @Binding var panelHeight: PanelHeight
    @Binding var locationNote: LocationNote?
    /// What the map keeps clear for the panel, from the screen's edges: the bottom for the
    /// panel on an iPhone, the trailing side for the column on a wide screen. The camera, Follow
    /// and Locate keep the chosen train in the rest.
    let insets: EdgeInsets
    @Namespace private var mapScope
    @Environment(\.linePalette) private var palette
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        let cityZoom = trains.cityZoom
        // At country zoom a train standing at a station draws its ring, and a tap on that ring
        // opens the station, so the station's own marker goes. Under the train its tap area
        // would be the ring alone, too small for a finger or VoiceOver, and a larger one would
        // take the taps around the train: MapKit gives a touch to the annotation whose frame
        // holds it.
        let underTrains = cityZoom ? Set<Int>() : trains.standingStations
        let open = MapOpener(selection: $selection, panelHeight: $panelHeight)
        MapReader { proxy in
            Map(position: $position, scope: mapScope) {
                UserAnnotation()
                ForEach(canvas.stripes) { stripe in
                    MapPolyline(coordinates: stripe.coordinates)
                        .stroke(stripe.color, style: stripe.style)
                }
                ForEach(canvas.visibleStations.filter { !underTrains.contains($0.index) }) { item in
                    Annotation("", coordinate: item.station.coordinate.location, anchor: .center) {
                        StationMarker(
                            name: item.station.name, station: item.index, chosen: selection == .station(item.index),
                            compact: !cityZoom, open: open)
                    }
                    .annotationTitles(.hidden)
                }
                TrainsLayer(
                    store: store, trains: trains, canvas: canvas, selection: $selection, proxy: proxy, open: open)
            }
            // A tap on the map away from the markers is a tap outside the panel: it closes the
            // train or station open there, or else lowers the panel to show the map.
            .gesture(
                MapTap {
                    guard selection != nil else { return false }
                    selection = nil
                    return true
                } unlessDoubleTap: {
                    if panelHeight != .peek { panelHeight = .peek }
                }
            )
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .mapControls {
                MapScaleView()
            }
            .accessibilityIdentifier(A11yID.Map.page)
            .onMapCameraChange { context in
                trains.look(at: context.region, distance: context.camera.distance)
                canvas.cameraHeading = context.camera.heading
                canvas.cameraDistance = context.camera.distance
            }
            .onMapCameraChange(frequency: .continuous) { _ in measureScale(with: proxy) }
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: { size in
                if canvas.mapSize != size { canvas.mapSize = size }
                measureScale(with: proxy)
            }
        }
        .followedCamera(
            trains: trains, revision: store.revision, following: following, keepsZoomFor: keepsZoomFor,
            canvas: canvas, position: $position
        )
        .onChange(of: canvas.metresPerPoint) { buildStripes() }
        .onChange(of: differentiateWithoutColor) { buildStripes() }
        .onChange(of: store.revision, initial: true) { buildStripes() }
        .onChange(
            of: StationRegionKey(revision: store.revision, cityZoom: cityZoom, selection: selection, region: trains.region),
            initial: true
        ) {
            updateVisibleStations()
        }
        .onChange(of: selection, initial: true) { _, selection in
            guard case .train(let id) = selection else { return trains.choose(nil) }
            trains.choose(id)
        }
        .onChange(of: selection) { _, selection in
            if let following, selection != .train(following) { self.following = nil }
        }
        .onChange(of: position.positionedByUser) { _, byUser in
            if byUser { following = nil }
        }
        .safeAreaPadding(insets)
        .ignoresSafeArea()
        .overlay(alignment: .topTrailing) {
            VStack(spacing: 10) {
                LocateButton(
                    position: $position, locationNote: $locationNote, panelHeight: $panelHeight, following: $following)
                AboutButton(timetable: store.timetable)
                MapCompass(scope: mapScope)
            }
            .padding()
            // Beside the column, never under it. The inset counts from the screen's edge, and the
            // buttons stand inside the safe area, so the safe area is taken off it.
            .padding(.trailing, max(0, insets.trailing - canvas.safeTrailing))
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.safeAreaInsets.trailing
        } action: {
            if canvas.safeTrailing != $0 { canvas.safeTrailing = $0 }
        }
        .mapScope(mapScope)
    }

    /// Measures the ground under 100 points across the centre of the screen, so a rotated or
    /// tilted map gives the scale where the rider looks, not that of the box around the view.
    private func measureScale(with proxy: MapProxy) {
        let centre = CGPoint(x: canvas.mapSize.width / 2, y: canvas.mapSize.height / 2)
        guard let left = proxy.convert(CGPoint(x: centre.x - 50, y: centre.y), from: .local),
            let right = proxy.convert(CGPoint(x: centre.x + 50, y: centre.y), from: .local)
        else { return }
        let metres =
            CLLocation(latitude: left.latitude, longitude: left.longitude)
            .distance(from: CLLocation(latitude: right.latitude, longitude: right.longitude)) / 100
        guard metres > 0 else { return }
        let step = pow(2, (log2(metres) * 4).rounded() / 4)
        if step != canvas.metresPerPoint { canvas.metresPerPoint = step }
    }

    /// Works out the stripes for the tracks at the map's scale. A track with one line is a solid
    /// line on the rail; on a shared track each line is a stripe of its own beside the others.
    private func buildStripes() {
        let scale = canvas.metresPerPoint
        let useDashes = differentiateWithoutColor
        // The store gives a new timetable its line colours, and the palette with them, so the
        // stripes take their colours here, each time the revision moves.
        canvas.stripes = store.tracks.flatMap { track in
            guard track.lines.count > 1 else {
                let line = track.lines.first ?? 0
                return [
                    TrackStripe(
                        id: .init(track: track.id, line: line), color: palette.color(forLine: line),
                        coordinates: track.coordinates, width: 3, dash: [])
                ]
            }
            return zip(track.lines, track.stripeOffsets).map { line, offsetPoints in
                TrackStripe(
                    id: .init(track: track.id, line: line), color: palette.color(forLine: line),
                    coordinates: track.offsetCoordinates(by: offsetPoints * scale),
                    // A little wider than the spacing, so no map shows through between stripes.
                    width: TrackStripes.width + 0.4,
                    dash: useDashes ? TrackStripe.dashPattern(forSlot: palette.slot(of: line)) : [])
            }
        }
    }

    /// At city zoom, the stations in sight and a margin around them; else the big stations.
    /// Cached on `canvas` so `TrainsLayer` reuses the exact list without scanning stations per frame.
    private func updateVisibleStations() {
        guard let timetable = store.timetable else {
            canvas.visibleStations = []
            return
        }
        let region = trains.region ?? .lithuania
        let cityZoom = trains.cityZoom
        canvas.visibleStations = timetable.stations.indices.compactMap { station in
            let include: Bool =
                if selection == .station(station) {
                    true
                } else if cityZoom {
                    region.holds(timetable.stations[station].coordinate)
                } else {
                    store.bigStations.contains(station)
                }
            return include ? VisibleStation(index: station, station: timetable.stations[station]) : nil
        }
    }
}

/// Keeps the camera centered on the followed train without making `TrainsMap.body` subscribe to
/// 30 FPS `chosen` updates.
private struct FollowedCameraTracker: ViewModifier {
    let trains: TrainsModel
    let revision: Int
    let following: TrainState.ID?
    let keepsZoomFor: TrainState.ID?
    let canvas: MapCanvasState
    @Binding var position: MapCameraPosition

    func body(content: Content) -> some View {
        let chosen = trains.chosen(for: revision)
        let followed = chosen.flatMap { $0.id == following ? $0 : nil }
        content
            .onChange(of: followed?.coordinate, initial: true) { _, coordinate in
                guard let coordinate else { return }
                position = .camera(
                    MapCamera(
                        centerCoordinate: coordinate.location,
                        distance: following == keepsZoomFor ? canvas.cameraDistance : min(canvas.cameraDistance, 25_000),
                        heading: canvas.cameraHeading))
            }
    }
}

extension View {
    fileprivate func followedCamera(
        trains: TrainsModel, revision: Int, following: TrainState.ID?, keepsZoomFor: TrainState.ID?,
        canvas: MapCanvasState, position: Binding<MapCameraPosition>
    ) -> some View {
        modifier(
            FollowedCameraTracker(
                trains: trains, revision: revision, following: following, keepsZoomFor: keepsZoomFor,
                canvas: canvas, position: position))
    }
}

/// The 30 FPS map content layer: train markers, placed destination labels, and the standing-station
/// chip. Isolated so static track polylines and station markers are not re-evaluated every frame.
private struct TrainsLayer: MapContent {
    let store: TimetableStore
    let trains: TrainsModel
    let canvas: MapCanvasState
    @Binding var selection: PageSelection?
    let proxy: MapProxy
    let open: MapOpener
    @Environment(\.linePalette) private var palette
    @Environment(\.markerStyle) private var markerStyle

    var body: some MapContent {
        let cityZoom = trains.cityZoom
        let moving = trains.moving(for: store.revision)
        let chosen = trains.chosen(for: store.revision)
        let markers = moving.map(marker(of:))
        let placedLabels = cityZoom ? makePlacedLabels(of: markers, chosen: chosen?.id) : []

        ForEach(placedLabels) { item in
            Annotation("", coordinate: item.coordinate.location, anchor: item.anchor) {
                MapTrainLabel(
                    destination: item.destination, heading: item.heading, train: item.id, open: open,
                    shown: item.shown, canvas: canvas)
            }
            .annotationTitles(.hidden)
        }
        ForEach(markers) { marker in
            Annotation("", coordinate: marker.coordinate.location, anchor: .center) {
                MapTrain(look: marker.look, compact: !cityZoom, open: open)
            }
            .annotationTitles(.hidden)
        }
        // MapKit draws trains over station rings whatever the order, so a standing
        // train covers its ring: once the rider picks the train, a button over it
        // opens the station.
        if let chosen, let standing = store.engine?.standingStation(of: chosen),
            let info = store.timetable?.stations[standing]
        {
            Annotation("", coordinate: info.coordinate.location, anchor: .bottom) {
                StationChip(name: info.name, station: standing, selection: $selection)
                    .padding(.bottom, 22 * markerStyle.scale)
            }
            .annotationTitles(.hidden)
        }
    }

    private func makePlacedLabels(of markers: [TrainMarker], chosen: TrainState.ID?) -> [PlacedTrainLabel] {
        let sides = labelSides(of: markers, chosen: chosen)
        return markers.compactMap { marker in
            guard let destination = marker.look.destination else { return nil }
            let size = canvas.labelSizes[destination]
            guard let side = size == nil ? .right : sides[marker.id] else { return nil }
            let anchor = LabelPlacer.anchor(of: size ?? .zero, on: side, gaps: TrainLabel.gaps(scale: labelScale))
            return PlacedTrainLabel(
                id: marker.id, coordinate: marker.coordinate, destination: destination,
                heading: marker.look.heading, anchor: UnitPoint(x: anchor.x, y: anchor.y), shown: size != nil)
        }
    }

    private func labelSides(of markers: [TrainMarker], chosen: TrainState.ID?) -> [TrainState.ID: LabelPlacer.Side] {
        let scale = labelScale
        // On some frames, while the camera follows a train, the map can't convert a coordinate
        // to a point at all. Placing no labels then would take each label off for one frame and
        // bring it back on the next, and MapKit, fading the old one out, would show two.
        guard let first = markers.first, let firstRaw = proxy.convert(first.coordinate.location, to: .local) else {
            return canvas.labelMemory.sides
        }
        let sight = CGRect(origin: .zero, size: canvas.mapSize).insetBy(dx: -100, dy: -100)
        let point = { (coordinate: Coordinate) in
            proxy.convert(coordinate.location, to: .local).flatMap { sight.contains($0) ? $0 : nil }
        }
        let square = { (centre: CGPoint, side: CGFloat) in
            CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side)
        }
        var markerPoints: [CGPoint?] = []
        markerPoints.reserveCapacity(markers.count)
        var chosenIndex: Int?
        var obstacles: [CGRect] = []
        obstacles.reserveCapacity(markers.count + canvas.visibleStations.count + 1)
        // The chosen train is drawn 1.3 times as large.
        for (index, marker) in markers.enumerated() {
            let centre = index == 0 ? (sight.contains(firstRaw) ? firstRaw : nil) : point(marker.coordinate)
            markerPoints.append(centre)
            let isChosen = marker.id == chosen
            if isChosen { chosenIndex = index }
            if let centre {
                obstacles.append(square(centre, TrainCapsule.size * scale * (isChosen ? 1.3 : 1)))
            }
        }
        let chosenStandingStation = chosenIndex.flatMap { markers[$0].look.standingAt }
        var standingStationCentre: CGPoint?
        var standingStationChecked = false
        for item in canvas.visibleStations {
            let centre = point(item.station.coordinate)
            if item.index == chosenStandingStation {
                standingStationCentre = centre
                standingStationChecked = true
            }
            if let centre {
                obstacles.append(square(centre, StationMarker.cityTapSize))
            }
        }
        // The “Vievis ›” chip over a chosen train that stands at a station: its annotation hangs
        // above the station, about 120 points wide.
        if let station = chosenStandingStation {
            let centre =
                standingStationChecked
                ? standingStationCentre
                : (store.timetable?.stations[station].coordinate).flatMap(point)
            if let centre {
                let height = 44 + 22 * markerStyle.scale
                obstacles.append(CGRect(x: centre.x - 60, y: centre.y - height, width: 120, height: height))
            }
        }
        var ids: [TrainState.ID] = []
        var labels: [LabelPlacer.Label] = []
        ids.reserveCapacity(markers.count)
        labels.reserveCapacity(markers.count)
        let appendLabel = { (index: Int) in
            let marker = markers[index]
            guard let centre = markerPoints[index], let destination = marker.look.destination,
                let size = canvas.labelSizes[destination]
            else { return }
            ids.append(marker.id)
            labels.append(LabelPlacer.Label(centre: centre, size: size, preferred: canvas.labelMemory.sides[marker.id]))
        }
        if let chosenIndex {
            appendLabel(chosenIndex)
        }
        for index in markers.indices where index != chosenIndex {
            appendLabel(index)
        }
        let sides = LabelPlacer.place(labels, gaps: TrainLabel.gaps(scale: scale), obstacles: obstacles)
        let placed = Dictionary(uniqueKeysWithValues: zip(ids, sides).compactMap { id, side in side.map { (id, $0) } })
        canvas.labelMemory.sides = placed
        return placed
    }

    private var labelScale: CGFloat {
        TrainCapsule.scale(markerStyle, compact: false)
    }

    private func marker(of train: TrainState) -> TrainMarker {
        let trip = store.timetable?.trips[train.trip]
        let destination = trip?.stops.last.flatMap { stop in
            store.timetable?.stations.indices.contains(stop.station) == true
                ? store.timetable?.stations[stop.station].name : nil
        }
        let standing = store.engine?.standingStation(of: train)
        let standingName = standing.flatMap { index in
            store.timetable?.stations.indices.contains(index) == true ? store.timetable?.stations[index].name : nil
        }
        return TrainMarker(
            coordinate: train.coordinate,
            look: TrainLook(
                id: train.id, color: palette.color(forLine: trip?.line ?? 0), heading: train.heading - canvas.cameraHeading,
                destination: destination,
                // One rule, the engine's, for the ring drawn and the ring tapped: a train boarding at
                // its first station stands there as much as one halfway along its trip.
                standingAt: standing, standingName: standingName,
                stationChosen: standing.map { selection == .station($0) } ?? false, chosen: selection == .train(train.id)))
    }
}

private struct PlacedTrainLabel: Identifiable {
    let id: TrainState.ID
    let coordinate: Coordinate
    let destination: String
    let heading: Double
    let anchor: UnitPoint
    let shown: Bool
}

/// Opens a train's or a station's page from the map, and raises a Small panel to half height
/// so the page shows. A value and not a closure, so a marker that takes it compares as unchanged
/// from frame to frame.
struct MapOpener {
    @Binding var selection: PageSelection?
    @Binding var panelHeight: PanelHeight

    func callAsFunction(_ page: PageSelection) {
        selection = page
        if panelHeight == .peek { panelHeight = .half }
    }
}

/// A train on the map: where it is, and how its marker looks.
private struct TrainMarker: Identifiable {
    let coordinate: Coordinate
    let look: TrainLook

    var id: TrainState.ID { look.id }
}

/// How a train's marker looks, apart from where it is, so the marker's body runs again only
/// when it changes, not each frame as the train moves on.
private struct TrainLook: Equatable {
    let id: TrainState.ID
    let color: Color
    /// The way the train runs, on the screen: its heading less the map's.
    let heading: Double
    let destination: String?
    /// The station the train stands at, if it stands at one.
    let standingAt: Int?
    let standingName: String?
    /// The rider chose the station the train stands at.
    let stationChosen: Bool
    let chosen: Bool
}

/// A train's marker. MapKit gives a touch on a train to the train, whatever its shape, so the
/// train decides: a tap on the station ring at its centre opens the station, the rest the train.
private struct MapTrain: View {
    let look: TrainLook
    /// At country zoom: a smaller marker, with no label.
    let compact: Bool
    let open: MapOpener
    @Environment(\.markerStyle) private var markerStyle

    var body: some View {
        TrainCapsule(
            color: look.color, heading: look.heading, destination: look.destination, atStation: look.standingAt != nil,
            stationName: look.standingName, stationChosen: look.stationChosen, chosen: look.chosen, compact: compact
        )
        .onTapGesture(coordinateSpace: .local) { point in
            // The same scale as the marker is drawn at, smaller at country zoom.
            let scale = TrainCapsule.scale(markerStyle, compact: compact)
            let size = TrainCapsule.size * scale
            let away = hypot(point.x - size / 2, point.y - size / 2)
            if let station = look.standingAt, away <= TrainCapsule.ringTapRadius * scale {
                open(.station(station))
            } else {
                open(.train(look.id))
            }
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(.train(look.id)) }
        .accessibilityActions {
            if let station = look.standingAt, let name = look.standingName {
                Button(name) { open(.station(station)) }
            }
        }
    }
}

/// The side each train's label had on the last frame, kept from frame to frame.
final class LabelMemory {
    var sides: [TrainState.ID: LabelPlacer.Side] = [:]
}

/// A train's label on the map, in an annotation of its own. It reports its size, from which
/// its annotation is anchored, and shows once that is known, so it never shows out of place.
private struct MapTrainLabel: View {
    let destination: String
    let heading: Double
    let train: TrainState.ID
    /// A tap on the label opens its train, as a tap on the marker does.
    let open: MapOpener
    let shown: Bool
    let canvas: MapCanvasState

    var body: some View {
        TrainLabel(destination: destination, heading: heading)
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: {
                canvas.recordLabelSize($0, for: destination)
            }
            .opacity(shown ? 1 : 0)
            .onTapGesture { open(.train(train)) }
            // The train's marker already says where it goes.
            .accessibilityHidden(true)
    }
}

/// “Vievis ›” over a chosen train that stands at a station: one tap opens the station's board.
private struct StationChip: View {
    let name: String
    let station: Int
    @Binding var selection: PageSelection?

    var body: some View {
        Button {
            selection = .station(station)
        } label: {
            Label {
                Text(verbatim: name)
            } icon: {
                Image(systemName: "chevron.forward")
                    .font(.caption.bold())
            }
            .labelStyle(IconAfterTitle())
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: .capsule)
            .overlay {
                Capsule().stroke(.primary.opacity(0.25), lineWidth: 1)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(.boardStationHint))
        .accessibilityIdentifier(A11yID.Map.stationChip)
    }
}

/// The title, then the icon close after it: “Vievis ›”.
private struct IconAfterTitle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.title
            configuration.icon
        }
    }
}

/// One line's colour on one piece of rail, already moved to its place in the band.
private struct TrackStripe: Identifiable, Equatable {
    struct ID: Hashable {
        let track: Int
        let line: Int
    }

    let id: ID
    let color: Color
    let coordinates: [CLLocationCoordinate2D]
    let width: CGFloat
    let dash: [CGFloat]

    var style: StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .butt, lineJoin: .round, dash: dash) }

    static func == (lhs: TrackStripe, rhs: TrackStripe) -> Bool {
        lhs.id == rhs.id && lhs.color == rhs.color && lhs.width == rhs.width && lhs.dash == rhs.dash
            && lhs.coordinates.count == rhs.coordinates.count
            && zip(lhs.coordinates, rhs.coordinates).allSatisfy {
                $0.latitude == $1.latitude && $0.longitude == $1.longitude
            }
    }

    /// Distinct dash patterns used on shared corridors when Differentiate Without Color is on.
    static func dashPattern(forSlot slot: Int) -> [CGFloat] {
        switch slot % 4 {
        case 0: []
        case 1: [10, 4]
        case 2: [4, 4]
        default: [12, 4, 3, 4]
        }
    }
}

/// A tap on the map itself, not on a marker. SwiftUI's `onTapGesture` on a `Map` waits about a
/// third of a second to tell a tap from MapKit's double-tap zoom; this tap acts as the finger
/// lifts, through `now`. When `now` has nothing to do, `unlessDoubleTap` acts once that wait is
/// over, unless a second tap came: what it changes would stop the zoom. The second tap of a
/// double-tap zooms, and does not count again.
private struct MapTap: UIGestureRecognizerRepresentable {
    /// Acts at once, and says whether it did anything.
    let now: () -> Bool
    let unlessDoubleTap: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> StillTapRecognizer {
        let tap = StillTapRecognizer()
        tap.delegate = context.coordinator
        tap.cancelsTouchesInView = false
        return tap
    }

    func handleUIGestureRecognizerAction(_ recognizer: StillTapRecognizer, context: Context) {
        guard recognizer.state == .ended, !now() else { return }
        context.coordinator.afterTheDoubleTapWait(unlessDoubleTap)
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// The longest gap between the two taps of a double-tap.
        static let doubleTapWait = Duration.milliseconds(350)
        private var waiting: Task<Void, Never>?

        func afterTheDoubleTapWait(_ action: @escaping () -> Void) {
            waiting?.cancel()
            waiting = Task {
                try? await Task.sleep(for: Self.doubleTapWait)
                if !Task.isCancelled { action() }
            }
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // The second tap of a double-tap zooms: what waits for it does not happen.
            guard touch.tapCount == 1 else {
                waiting?.cancel()
                return false
            }
            // A train or a station takes its own taps.
            return !sequence(first: touch.view, next: { $0?.superview }).contains { $0 is MKAnnotationView }
        }

        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}

/// A tap that fails once the finger moves 10 points, where MapKit starts to pan the map. Less
/// is a hand that shakes on a moving train. A plain tap recognizer lets the finger go much
/// further, so a short drag would both move the map and close the panel.
private final class StillTapRecognizer: UITapGestureRecognizer {
    private var start: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        start = touches.first?.location(in: nil)
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let start, let point = touches.first?.location(in: nil) else { return }
        if hypot(point.x - start.x, point.y - start.y) >= 10 { state = .failed }
    }

    override func reset() {
        super.reset()
        start = nil
    }
}
