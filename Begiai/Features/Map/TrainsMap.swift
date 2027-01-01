import BegiaiKit
import MapKit
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// Persistent map caches kept above the Duo size-class branch so folding/unfolding preserves
/// stripes, label measurements, visible stations, and camera state.
@Observable
final class MapCanvasState {
    /// Camera coordinates, distance, and raw pitch are read imperatively inside camera handlers
    /// and `FollowedCameraTracker`, so keeping them ignored avoids re-evaluating `TrainsMap.body`
    /// on every pan/zoom float change.
    @ObservationIgnored var cameraCenter = MKCoordinateRegion.lithuania.center
    @ObservationIgnored var cameraDistance = 400_000.0
    @ObservationIgnored var cameraPitch = MapPerspective.flatPitch
    /// Exact unquantized heading from the latest camera settle, used to validate cached projections.
    @ObservationIgnored var cameraRawHeading = 0.0
    /// True once MapKit has reported at least one real settled camera (not the initial default).
    @ObservationIgnored var hasSettledCamera = false
    /// Only flips on real 2D↔3D transitions so `.mapStyle` and controls stay idle during normal pans.
    private(set) var is3D = false
    /// Quantized heading observed by train markers; only mutates when map rotation moves noticeably.
    private(set) var cameraHeading = 0.0
    /// The ground distance one point of the screen covers at its centre, in steps of half a
    /// doubling, updated when a zoom settles so gestures stay at full frame rate.
    var metresPerPoint = 1_000.0
    var mapSize = CGSize(width: 400, height: 800)
    fileprivate var casings: [TrackCasing] = []
    fileprivate var singleStripes: [TrackStripe] = []
    fileprivate var sharedStripes: [TrackStripe] = []
    /// Cached line indices focused by the current selection, updated outside `View.body`.
    fileprivate var activeLines: Set<Int>?
    /// The safe area past the map's trailing side, such as the status bar down the right of the
    /// open iPhone Duo. The buttons keep clear of it already, so it is not in their column inset.
    var safeTrailing: CGFloat = 0
    /// The size of each train's label, by its destination: where a label goes, and its
    /// annotation's anchor, are worked out from it.
    var labelSizes: [String: CGSize] = [:]
    /// The side each label had on the last frame. Not observed: the map writes it as it draws.
    @ObservationIgnored var labelMemory = LabelMemory()
    /// Static station tap targets and station label obstacles projected at the last camera settle.
    /// Not observed: read imperatively by `TrainsLayer.labelSides` at 30 FPS.
    @ObservationIgnored var stationObstacleCache: StationMapRules.StaticObstacleCache?
    fileprivate var visibleStations: [VisibleStation] = []
    fileprivate var visibleStationLabels: [VisibleStationLabel] = []

    func setPitch(_ pitch: Double) {
        cameraPitch = pitch
        is3D = MapPerspective.is3D(pitch: pitch)
    }

    func updateHeading(_ heading: Double) {
        cameraRawHeading = heading
        let delta = abs((heading - cameraHeading + 540).truncatingRemainder(dividingBy: 360) - 180)
        if delta >= 0.5 { cameraHeading = heading }
    }

    func recordLabelSize(_ size: CGSize, for destination: String) {
        if labelSizes[destination] != size { labelSizes[destination] = size }
    }

    func stationObstacleCacheKey(
        revision: Int,
        cityZoom: Bool,
        selection: PageSelection?,
        dynamicTypeSize: DynamicTypeSize
    ) -> StationMapRules.ObstacleCacheKey {
        let selectedStation: Int? =
            if case .station(let station) = selection { station } else { nil }
        return StationMapRules.ObstacleCacheKey(
            centerLatitude: cameraCenter.latitude,
            centerLongitude: cameraCenter.longitude,
            distance: cameraDistance,
            heading: cameraRawHeading,
            pitch: cameraPitch,
            mapSize: mapSize,
            revision: revision,
            cityZoom: cityZoom,
            selectedStation: selectedStation,
            dynamicTypeToken: dynamicTypeSize.cacheToken
        )
    }

    func invalidateStationObstacles() {
        stationObstacleCache = nil
    }
}

extension DynamicTypeSize {
    fileprivate var cacheToken: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}

private struct VisibleStation: Identifiable, Equatable {
    let index: Int
    let station: Station
    let interchange: Bool

    var id: Int { index }
}

private struct VisibleStationLabel: Identifiable, Equatable {
    let index: Int
    let name: String
    let coordinate: Coordinate
    let prominent: Bool
    let size: CGSize
    let dotRadius: CGFloat
    let anchor: UnitPoint

    var id: Int { index }
}

private struct StationRegionKey: Equatable {
    let revision: Int
    let cityZoom: Bool
    let selectedStation: Int?
    let centerLat: Double
    let centerLon: Double
    let spanLat: Double
    let spanLon: Double
    let heading: Double
    let is3D: Bool
    let mapSize: CGSize
    let dynamicTypeSize: DynamicTypeSize
}

extension StationRegionKey {
    init(
        revision: Int,
        cityZoom: Bool,
        selection: PageSelection?,
        region: MKCoordinateRegion?,
        heading: Double,
        is3D: Bool,
        mapSize: CGSize,
        dynamicTypeSize: DynamicTypeSize
    ) {
        let selectedStation: Int? =
            if case .station(let station) = selection { station } else { nil }
        let active = region ?? .lithuania
        self.init(
            revision: revision,
            cityZoom: cityZoom,
            selectedStation: selectedStation,
            centerLat: active.center.latitude,
            centerLon: active.center.longitude,
            spanLat: active.span.latitudeDelta,
            spanLon: active.span.longitudeDelta,
            heading: heading,
            is3D: is3D,
            mapSize: mapSize,
            dynamicTypeSize: dynamicTypeSize
        )
    }
}

/// The map with its tracks, stations and trains. Static track/station layers live here while
/// 30 FPS train markers live in `TrainsLayer`, so moving trains do not re-diff polylines or stations.
struct TrainsMap: View {
    let store: TimetableStore
    let trains: TrainsModel
    let previewClock: PreviewClock
    let canvas: MapCanvasState
    @Binding var position: MapCameraPosition
    /// Router emitting one-shot camera framing requests from panel actions; direct map taps bypass it.
    let panelRouter: MapPanelRouter
    @Binding var selection: PageSelection?
    /// The train the map keeps in its middle, nil while the map is free. Only the chosen train
    /// can be followed: choosing another, or none, lets it go.
    @Binding var following: TrainState.ID?
    /// The train the map follows at the zoom it has, not in close.
    var keepsZoomFor: TrainState.ID?
    @Binding var panelHeight: PanelHeight
    @Binding var locationNote: LocationNote?
    /// Height above the bottom safe area occupied by the bottom sheet on compact iPhone; zero beside a column.
    var panelClearance: CGFloat = 0
    /// What the map keeps clear for the panel, from the screen's edges: the bottom for the
    /// panel on an iPhone, the trailing side for the column on a wide screen. The camera, Follow
    /// and Locate keep the chosen train in the rest.
    let insets: EdgeInsets
    @Namespace private var mapScope
    @Environment(\.linePalette) private var palette
    @Environment(\.markerStyle) private var markerStyle
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let open = MapOpener(selection: $selection, panelHeight: $panelHeight)
        let casingTint = casingColor
        MapReader { proxy in
            Map(position: $position, scope: mapScope) {
                UserAnnotation()
                TracksLayer(canvas: canvas, casingTint: casingTint)
                StationsLayer(trains: trains, canvas: canvas, selection: selection, open: open)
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
                    if selection == nil, panelHeight != .peek { panelHeight = .peek }
                }
            )
            .mapStyle(
                .standard(
                    elevation: canvas.is3D ? .realistic : .flat, emphasis: .muted, pointsOfInterest: .excludingAll)
            )
            .mapControls {}
            .accessibilityIdentifier(A11yID.Map.page)
            .onMapCameraChange(frequency: .continuous) { _ in
                canvas.invalidateStationObstacles()
            }
            .onMapCameraChange { context in
                trains.look(at: context.region, distance: context.camera.distance)
                canvas.cameraCenter = context.camera.centerCoordinate
                canvas.updateHeading(context.camera.heading)
                canvas.cameraDistance = context.camera.distance
                canvas.setPitch(context.camera.pitch)
                canvas.hasSettledCamera = true
                measureScale(with: proxy)
            }
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: { size in
                if canvas.mapSize != size { canvas.mapSize = size }
                measureScale(with: proxy)
            }
            .onChange(
                of: StationRegionKey(
                    revision: store.revision,
                    cityZoom: trains.cityZoom,
                    selection: selection,
                    region: trains.region,
                    heading: canvas.cameraHeading,
                    is3D: canvas.is3D,
                    mapSize: canvas.mapSize,
                    dynamicTypeSize: dynamicTypeSize
                ),
                initial: true
            ) {
                updateVisibleStations(with: proxy)
            }
        }
        .followedCamera(
            trains: trains, revision: store.revision, following: following, keepsZoomFor: keepsZoomFor,
            canvas: canvas, position: $position
        )
        .onChange(of: store.revision, initial: true) {
            buildStaticTracks()
            buildSharedStripes()
            updateActiveLines()
        }
        .onChange(of: differentiateWithoutColor) {
            buildStaticTracks()
            buildSharedStripes()
        }
        .onChange(of: markerStyle.highContrast) { buildStaticTracks() }
        .onChange(of: canvas.metresPerPoint) { buildSharedStripes() }
        .onChange(of: selection, initial: true) { _, selection in
            updateActiveLines()
            guard case .train(let id) = selection else { return trains.choose(nil) }
            trains.choose(id)
        }
        .onChange(of: selection) { _, selection in
            if let following, selection != .train(following) { self.following = nil }
        }
        .onChange(of: panelRouter.cameraFocus, initial: true) { _, request in
            applyCameraFocus(request)
        }
        .onChange(of: position) {
            canvas.invalidateStationObstacles()
        }
        .onChange(of: position.positionedByUser) { _, byUser in
            if byUser { following = nil }
        }
        .safeAreaPadding(insets)
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 8) {
                MapStatusPill(trains: trains, revision: store.revision, previewClock: previewClock)
                MapScaleView(scope: mapScope)
                    .allowsHitTesting(false)
            }
            .padding()
        }
        .overlay(alignment: .bottom) {
            TimetableScrubberOverlay(store: store, trains: trains, previewClock: previewClock)
                .padding(.bottom, panelClearance + 8)
                .padding(.trailing, max(0, insets.trailing - canvas.safeTrailing))
        }
        .overlay(alignment: .topTrailing) {
            MapControlsStack(
                timetable: store.timetable, canvas: canvas, position: $position, locationNote: $locationNote,
                panelHeight: $panelHeight, following: $following, mapScope: mapScope
            )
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
        let step = pow(2, (log2(metres) * 2).rounded() / 2)
        if step != canvas.metresPerPoint { canvas.metresPerPoint = step }
    }

    /// Updates the cached focused line set whenever selection or timetable revision changes.
    private func updateActiveLines() {
        guard let selection, let timetable = store.timetable else {
            if canvas.activeLines != nil { canvas.activeLines = nil }
            return
        }
        let lines: Set<Int> =
            switch selection {
            case .train(let id):
                MapFocus.activeLines(forTrainTrip: id.trip, in: timetable)
            case .station(let station):
                if let engine = store.engine, engine.linesByStation.indices.contains(station) {
                    Set(engine.linesByStation[station])
                } else {
                    MapFocus.activeLines(forStation: station, in: timetable)
                }
            case .line(let line):
                MapFocus.activeLines(forLine: line, in: timetable)
            }
        let next = lines.isEmpty ? nil : lines
        if canvas.activeLines != next { canvas.activeLines = next }
    }

    /// Frames a selected line corridor or centres a station chosen from panel lists/search.
    private func applyCameraFocus(_ request: CameraFocusRequest?) {
        guard let request, let timetable = store.timetable else { return }
        switch request.target {
        case .line(let line):
            guard let box = MapBounds.box(forLine: line, in: timetable) else { return }
            following = nil
            canvas.setPitch(MapPerspective.flatPitch)
            canvas.invalidateStationObstacles()
            withAnimation(reduceMotion ? nil : .default) {
                position = .region(MKCoordinateRegion(box))
            }
        case .station(let station):
            guard timetable.stations.indices.contains(station) else { return }
            following = nil
            canvas.invalidateStationObstacles()
            let camera = MapCamera(
                centerCoordinate: timetable.stations[station].coordinate.location,
                distance: min(canvas.cameraDistance, MapBounds.stationCameraDistance),
                heading: canvas.cameraHeading,
                pitch: canvas.cameraPitch)
            withAnimation(reduceMotion ? nil : .default) {
                position = .camera(camera)
            }
        }
    }

    private var casingColor: Color {
        let strong = markerStyle.highContrast || differentiateWithoutColor
        if colorScheme == .dark {
            return Color.black.opacity(strong ? 0.92 : 0.82)
        }
        return Color(red: 0.08, green: 0.11, blue: 0.16).opacity(strong ? 0.78 : 0.58)
    }

    /// Builds zoom-independent track layers: dark corridor casings and single-line tracks.
    /// Never runs during pan or zoom gestures.
    private func buildStaticTracks() {
        let strongBorder = markerStyle.highContrast || differentiateWithoutColor
        canvas.casings = store.tracks.map { track in
            TrackCasing(
                id: track.id, lines: track.lines, coordinates: track.coordinates,
                width: TrackStripes.casingWidth(lineCount: track.lines.count, highContrast: strongBorder))
        }
        canvas.singleStripes = store.tracks.compactMap { track in
            guard track.lines.count <= 1 else { return nil }
            let line = track.lines.first ?? 0
            return TrackStripe(
                id: .init(track: track.id, line: line), color: palette.color(forLine: line),
                coordinates: track.coordinates, width: TrackStripes.singleWidth, dash: [])
        }
    }

    /// Builds side-by-side parallel stripes for shared corridors at the settled map scale.
    private func buildSharedStripes() {
        let scale = canvas.metresPerPoint
        let useDashes = differentiateWithoutColor
        canvas.sharedStripes = store.tracks.flatMap { track -> [TrackStripe] in
            guard track.lines.count > 1 else { return [] }
            let path = track.coordinates.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude) }
            let metresList = TrackStripes.offsets(count: track.lines.count, along: path).map { $0 * scale }
            let shifted = path.offsets(by: metresList)
            return zip(track.lines, shifted).map { line, coords in
                TrackStripe(
                    id: .init(track: track.id, line: line), color: palette.color(forLine: line),
                    coordinates: coords.map(\.location),
                    // A little wider than the spacing, so no map shows through between stripes.
                    width: TrackStripes.sharedStripeWidth,
                    dash: useDashes ? TrackStripe.dashPattern(forSlot: palette.slot(of: line)) : [])
            }
        }
    }

    /// At city zoom, the stations in sight and a margin around them; else the big stations.
    /// Also computes the non-overlapping station labels once per camera settle (never at 30 FPS)
    /// so `StationsLayer` and `TrainsLayer` reuse the cached lists without work in `body`.
    private func updateVisibleStations(with proxy: MapProxy) {
        guard let timetable = store.timetable else {
            if !canvas.visibleStations.isEmpty { canvas.visibleStations = [] }
            if !canvas.visibleStationLabels.isEmpty { canvas.visibleStationLabels = [] }
            canvas.invalidateStationObstacles()
            return
        }
        let region = trains.region ?? .lithuania
        let cityZoom = trains.cityZoom
        let interchanges = store.interchangeStations
        let bigStations = store.bigStations
        let selectedStation: Int? =
            if case .station(let station) = selection { station } else { nil }

        let visible: [VisibleStation] = timetable.stations.indices.compactMap { station in
            let include: Bool =
                if selectedStation == station {
                    true
                } else if cityZoom {
                    region.holds(timetable.stations[station].coordinate)
                } else {
                    bigStations.contains(station)
                }
            return include
                ? VisibleStation(
                    index: station,
                    station: timetable.stations[station],
                    interchange: interchanges.contains(station)
                )
                : nil
        }
        if canvas.visibleStations != visible { canvas.visibleStations = visible }

        let projection = projectStations(visible, in: region, with: proxy)
        let projected = projection.points
        let sight = CGRect(origin: .zero, size: canvas.mapSize).insetBy(dx: -120, dy: -120)
        let callsPerStation = store.engine?.callsPerStation

        struct PreparedLabel {
            let index: Int
            let name: String
            let coordinate: Coordinate
            let prominent: Bool
            let size: CGSize
            let dotRadius: CGFloat
            let obstacleCentre: CGPoint
            let priority: Int
        }

        var prepared: [PreparedLabel] = []
        prepared.reserveCapacity(visible.count)
        for item in visible {
            guard let centre = projected[item.index], sight.contains(centre) else { continue }
            let isSelected = selectedStation == item.index
            let isBig = bigStations.contains(item.index)
            let prominent = isSelected || isBig || item.interchange
            let size = StationMapLabel.measuredSize(
                for: item.station.name,
                prominent: prominent,
                dynamicTypeSize: dynamicTypeSize
            )
            let dotRadius = StationMapRules.dotRadius(interchange: item.interchange, chosen: isSelected)
            let obstacle = StationMapRules.labelObstacle(centre: centre, textSize: size, dotRadius: dotRadius)
            var traits: StationMapRules.StationTraits = []
            if isSelected { traits.insert(.selected) }
            if isBig { traits.insert(.bigStation) }
            if item.interchange { traits.insert(.interchange) }
            let calls = callsPerStation.flatMap { $0.indices.contains(item.index) ? $0[item.index] : nil } ?? 0
            let priority = StationMapRules.labelPriority(traits: traits, tripCalls: calls)
            prepared.append(
                PreparedLabel(
                    index: item.index,
                    name: item.station.name,
                    coordinate: item.station.coordinate,
                    prominent: prominent,
                    size: size,
                    dotRadius: dotRadius,
                    obstacleCentre: CGPoint(x: obstacle.midX, y: obstacle.midY),
                    priority: priority
                ))
        }

        let candidates = prepared.map {
            (index: $0.index, centre: $0.obstacleCentre, size: $0.size, priority: $0.priority)
        }
        let allowed = StationMapRules.selectVisibleLabelIndices(candidates: candidates, padding: 6)
        let nextLabels: [VisibleStationLabel] = prepared.compactMap { item in
            guard allowed.contains(item.index) else { return nil }
            let anchor = StationMapRules.labelAnchor(textSize: item.size, dotRadius: item.dotRadius)
            return VisibleStationLabel(
                index: item.index,
                name: item.name,
                coordinate: item.coordinate,
                prominent: item.prominent,
                size: item.size,
                dotRadius: item.dotRadius,
                anchor: UnitPoint(x: anchor.x, y: anchor.y)
            )
        }
        if canvas.visibleStationLabels != nextLabels { canvas.visibleStationLabels = nextLabels }

        if cityZoom {
            let obstacleSight = StationMapRules.obstacleSight(for: canvas.mapSize)
            let stationCentres = visible.compactMap { projected[$0.index] }
            let labelGeometries = nextLabels.compactMap { label in
                projected[label.index].map {
                    StationMapRules.LabelGeometry(centre: $0, textSize: label.size, dotRadius: label.dotRadius)
                }
            }
            let staticObstacles = StationMapRules.staticObstacles(
                stationCentres: stationCentres,
                stationTapSize: StationMarker.cityTapSize,
                labels: labelGeometries,
                in: obstacleSight
            )
            let cacheKey = canvas.stationObstacleCacheKey(
                revision: store.revision,
                cityZoom: true,
                selection: selection,
                dynamicTypeSize: dynamicTypeSize
            )
            canvas.stationObstacleCache = StationMapRules.StaticObstacleCache(
                key: cacheKey,
                obstacles: staticObstacles,
                usedLiveProjection: projection.usedLiveProjection && canvas.hasSettledCamera
            )
        } else {
            canvas.invalidateStationObstacles()
        }
    }

    private struct ProjectedStations {
        let points: [Int: CGPoint]
        /// True when points came from MapKit's live `MapProxy.convert` (or there were no stations
        /// to project), false when the first-frame linear region fallback was used.
        let usedLiveProjection: Bool
    }

    private func projectStations(
        _ stations: [VisibleStation],
        in region: MKCoordinateRegion,
        with proxy: MapProxy
    ) -> ProjectedStations {
        var points: [Int: CGPoint] = Dictionary(minimumCapacity: stations.count)
        for item in stations {
            if let point = proxy.convert(item.station.coordinate.location, to: .local) {
                points[item.index] = point
            }
        }
        guard points.isEmpty, !stations.isEmpty, region.span.latitudeDelta > 0, region.span.longitudeDelta > 0 else {
            return ProjectedStations(points: points, usedLiveProjection: !points.isEmpty || stations.isEmpty)
        }
        // Fallback when MapKit's proxy has not yet laid out its projection on the first frame.
        let width = canvas.mapSize.width
        let height = canvas.mapSize.height
        for item in stations {
            let dx = (item.station.coordinate.longitude - region.center.longitude) / region.span.longitudeDelta
            let dy = (region.center.latitude - item.station.coordinate.latitude) / region.span.latitudeDelta
            points[item.index] = CGPoint(x: width / 2 + dx * width, y: height / 2 + dy * height)
        }
        return ProjectedStations(points: points, usedLiveProjection: false)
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
                let targetDistance =
                    following == keepsZoomFor ? canvas.cameraDistance : min(canvas.cameraDistance, 25_000)
                if coordinate.latitude != canvas.cameraCenter.latitude
                    || coordinate.longitude != canvas.cameraCenter.longitude
                    || targetDistance != canvas.cameraDistance
                {
                    canvas.invalidateStationObstacles()
                }
                position = .camera(
                    MapCamera(
                        centerCoordinate: coordinate.location,
                        distance: targetDistance,
                        heading: canvas.cameraHeading,
                        pitch: canvas.cameraPitch))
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

/// Static track casings and line stripes. Uses stable `ForEach` identities so toggling selection
/// dims polylines in place instead of removing and re-adding every `MKPolyline` overlay.
private struct TracksLayer: MapContent {
    let canvas: MapCanvasState
    let casingTint: Color

    var body: some MapContent {
        let activeLines = canvas.activeLines
        ForEach(canvas.casings) { casing in
            let highlighted = MapFocus.isTrackHighlighted(lines: casing.lines, activeLines: activeLines)
            MapPolyline(coordinates: casing.coordinates)
                .stroke(highlighted ? casingTint : casingTint.opacity(0.24), style: casing.style)
        }
        ForEach(canvas.singleStripes) { stripe in
            let highlighted = MapFocus.isLineHighlighted(stripe.id.line, activeLines: activeLines)
            MapPolyline(coordinates: stripe.coordinates)
                .stroke(highlighted ? stripe.color : stripe.color.opacity(0.28), style: stripe.style)
        }
        ForEach(canvas.sharedStripes) { stripe in
            let highlighted = MapFocus.isLineHighlighted(stripe.id.line, activeLines: activeLines)
            MapPolyline(coordinates: stripe.coordinates)
                .stroke(highlighted ? stripe.color : stripe.color.opacity(0.28), style: stripe.style)
        }
    }
}

/// Station annotations isolated from `TrainsMap.body` so `standingStations` changes do not
/// re-evaluate track polylines.
private struct StationsLayer: MapContent {
    let trains: TrainsModel
    let canvas: MapCanvasState
    let selection: PageSelection?
    let open: MapOpener

    var body: some MapContent {
        let cityZoom = trains.cityZoom
        // At country zoom a train standing at a station draws its ring, and a tap on that ring
        // opens the station, so the station's own marker goes. Under the train its tap area
        // would be the ring alone, too small for a finger or VoiceOver, and a larger one would
        // take the taps around the train: MapKit gives a touch to the annotation whose frame
        // holds it.
        let underTrains = cityZoom ? Set<Int>() : trains.standingStations
        // Sibling label annotations anchor cleanly below each station dot so dots stay dead-centre
        // on the rail polyline, long names are never clipped, and hub names stay visible even when
        // a train stands on a station at country zoom. Rendered before markers so dots win touches.
        ForEach(canvas.visibleStationLabels) { label in
            Annotation("", coordinate: label.coordinate.location, anchor: label.anchor) {
                StationMapLabel(name: label.name, prominent: label.prominent, size: label.size)
                    .onTapGesture { open(.station(label.index)) }
                    // The station's marker already speaks its name, so hide the decorative label
                    // after the tap gesture (matching `MapTrainLabel`).
                    .accessibilityHidden(true)
            }
            .annotationTitles(.hidden)
        }
        ForEach(canvas.visibleStations) { item in
            if !underTrains.contains(item.index) {
                Annotation("", coordinate: item.station.coordinate.location, anchor: .center) {
                    StationMarker(
                        name: item.station.name, station: item.index, chosen: selection == .station(item.index),
                        interchange: item.interchange, compact: !cityZoom, open: open)
                }
                .annotationTitles(.hidden)
            }
        }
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some MapContent {
        let cityZoom = trains.cityZoom
        let allMoving = trains.moving(for: store.revision)
        let chosen = trains.chosen(for: store.revision)
        // At city zoom, skip off-screen trains outside the padded region so 30 FPS frames only
        // animate markers near the rider's viewport. Country zoom keeps every train rendered.
        let visibleMoving: [TrainState] =
            if cityZoom, let region = trains.region {
                allMoving.filter { $0.id == chosen?.id || region.holds($0.coordinate) }
            } else {
                allMoving
            }
        let markers = visibleMoving.map(marker(of:))
        let placedLabels = cityZoom ? makePlacedLabels(of: markers, chosen: chosen?.id) : []

        ForEach(placedLabels) { item in
            Annotation("", coordinate: item.coordinate.location, anchor: item.anchor) {
                MapTrainLabel(
                    destination: item.destination, heading: item.heading, train: item.id, open: open,
                    shown: item.shown, dimmed: item.dimmed, canvas: canvas)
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
                heading: marker.look.heading, anchor: UnitPoint(x: anchor.x, y: anchor.y), shown: size != nil,
                dimmed: marker.look.dimmed)
        }
    }

    private func labelSides(of markers: [TrainMarker], chosen: TrainState.ID?) -> [TrainState.ID: LabelPlacer.Side] {
        let scale = labelScale
        // On some frames, while the camera follows a train, the map can't convert a coordinate
        // to a point at all. Placing no labels then would take each label off for one frame and
        // bring it back on the next, and MapKit, fading the old one out, would show two.
        guard let first = markers.first, proxy.convert(first.coordinate.location, to: .local) != nil else {
            return canvas.labelMemory.sides
        }
        let sight = StationMapRules.obstacleSight(for: canvas.mapSize)
        let point = { (coordinate: Coordinate) in proxy.convert(coordinate.location, to: .local).flatMap { sight.contains($0) ? $0 : nil } }
        let square = { (centre: CGPoint, side: CGFloat) in CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side)
        }
        // The chosen train is drawn 1.3 times as large.
        let trainFrames = markers.compactMap { marker in
            point(marker.coordinate).map { square($0, TrainCapsule.size * scale * (marker.id == chosen ? 1.3 : 1)) }
        }
        let cacheKey = canvas.stationObstacleCacheKey(
            revision: store.revision,
            cityZoom: true,
            selection: selection,
            dynamicTypeSize: dynamicTypeSize
        )
        let staticStationObstacles: [CGRect]
        if let cached = canvas.stationObstacleCache?.obstacles(for: cacheKey) {
            staticStationObstacles = cached
        } else {
            let stationCentres = canvas.visibleStations.compactMap { point($0.station.coordinate) }
            let stationLabels = canvas.visibleStationLabels.compactMap { label in
                point(label.coordinate).map {
                    StationMapRules.LabelGeometry(centre: $0, textSize: label.size, dotRadius: label.dotRadius)
                }
            }
            staticStationObstacles = StationMapRules.staticObstacles(
                stationCentres: stationCentres,
                stationTapSize: StationMarker.cityTapSize,
                labels: stationLabels,
                in: sight
            )
        }
        var obstacles = trainFrames + staticStationObstacles
        // The “Vievis” chip over a chosen train that stands at a station: its annotation hangs
        // above the station, about 120 points wide.
        if let chosen = markers.first(where: { $0.id == chosen }), let station = chosen.look.standingAt,
            let coordinate = store.timetable?.stations[station].coordinate, let centre = point(coordinate)
        {
            let height = 44 + 22 * markerStyle.scale
            obstacles.append(CGRect(x: centre.x - 60, y: centre.y - height, width: 120, height: height))
        }
        let labelled = markers.filter { $0.id == chosen } + markers.filter { $0.id != chosen }
        var ids: [TrainState.ID] = []
        var labels: [LabelPlacer.Label] = []
        for marker in labelled {
            guard let destination = marker.look.destination, let size = canvas.labelSizes[destination],
                let centre = point(marker.coordinate)
            else { continue }
            ids.append(marker.id)
            labels.append(LabelPlacer.Label(centre: centre, size: size, preferred: canvas.labelMemory.sides[marker.id]))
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
        let line = trip?.line ?? 0
        let chosen = selection == .train(train.id)
        let dimmed = !chosen && !MapFocus.isLineHighlighted(line, activeLines: canvas.activeLines)
        let quantizedHeading = ((train.heading - canvas.cameraHeading) * 2).rounded() / 2
        return TrainMarker(
            coordinate: train.coordinate,
            look: TrainLook(
                id: train.id, color: palette.color(forLine: line), heading: quantizedHeading,
                destination: destination,
                // One rule, the engine's, for the ring drawn and the ring tapped: a train boarding at
                // its first station stands there as much as one halfway along its trip.
                standingAt: standing, standingName: standingName,
                stationChosen: standing.map { selection == .station($0) } ?? false, chosen: chosen, dimmed: dimmed))
    }
}

private struct PlacedTrainLabel: Identifiable {
    let id: TrainState.ID
    let coordinate: Coordinate
    let destination: String
    let heading: Double
    let anchor: UnitPoint
    let shown: Bool
    let dimmed: Bool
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
    /// Softened when another line or station is focused on the map.
    let dimmed: Bool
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
            stationName: look.standingName, stationChosen: look.stationChosen, chosen: look.chosen, compact: compact,
            dimmed: look.dimmed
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
    let dimmed: Bool
    let canvas: MapCanvasState

    var body: some View {
        TrainLabel(destination: destination, heading: heading)
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: {
                canvas.recordLabelSize($0, for: destination)
            }
            .opacity(shown ? (dimmed ? 0.45 : 1) : 0)
            .onTapGesture { open(.train(train)) }
            // The train's marker already says where it goes.
            .accessibilityHidden(true)
    }
}

/// “Vievis” over a chosen train that stands at a station: one tap opens the station's board.
private struct StationChip: View {
    let name: String
    let station: Int
    @Binding var selection: PageSelection?

    var body: some View {
        Button {
            selection = .station(station)
        } label: {
            Text(verbatim: name)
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

/// Dark border drawn beneath a single or shared track corridor so line colours separate from the map.
private struct TrackCasing: Identifiable, Equatable {
    let id: Int
    let lines: [Int]
    let coordinates: [CLLocationCoordinate2D]
    let width: CGFloat

    var style: StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .butt, lineJoin: .round) }

    static func == (lhs: TrackCasing, rhs: TrackCasing) -> Bool {
        lhs.id == rhs.id && lhs.lines == rhs.lines && lhs.width == rhs.width
            && lhs.coordinates.count == rhs.coordinates.count
            && zip(lhs.coordinates, rhs.coordinates).allSatisfy {
                $0.latitude == $1.latitude && $0.longitude == $1.longitude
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
            // A train or a station takes its own taps — cancel any pending panel lowering too so
            // tapping a marker within the double-tap window never collapses the page it opens.
            if sequence(first: touch.view, next: { $0?.superview }).contains(where: { $0 is MKAnnotationView }) {
                waiting?.cancel()
                return false
            }
            return true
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
