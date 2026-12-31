import BegiaiKit
import MapKit
import SwiftUI

/// Compact right-edge Liquid Glass control stack: a unified camera pill (Locate, `3D`/`2D`,
/// and fit Lithuania) above a secondary pill (Display options and About) and the auto-hiding
/// MapKit compass.
struct MapControlsStack: View {
    let timetable: Timetable?
    let canvas: MapCanvasState
    @Binding var position: MapCameraPosition
    @Binding var locationNote: LocationNote?
    @Binding var panelHeight: PanelHeight
    @Binding var following: TrainState.ID?
    let mapScope: Namespace.ID

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                VStack(spacing: 0) {
                    LocateButton(
                        position: $position, locationNote: $locationNote, panelHeight: $panelHeight,
                        following: $following, standalone: false)
                    Divider()
                        .frame(width: 24)
                    PerspectiveButton(canvas: canvas, position: $position)
                    Divider()
                        .frame(width: 24)
                    FitLithuaniaButton(canvas: canvas, position: $position, following: $following)
                }
                .glassEffect(in: .capsule)

                VStack(spacing: 0) {
                    MapDisplayOptionsButton(standalone: false)
                    Divider()
                        .frame(width: 24)
                    AboutButton(timetable: timetable, standalone: false)
                }
                .glassEffect(in: .capsule)

                MapCompass(scope: mapScope)
            }
        }
    }
}

private struct PerspectiveButton: View {
    let canvas: MapCanvasState
    @Binding var position: MapCameraPosition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let is3D = canvas.is3D
        Button {
            let nextPitch = MapPerspective.toggledPitch(from: canvas.cameraPitch)
            let entering3D = MapPerspective.is3D(pitch: nextPitch)
            let distance =
                entering3D
                ? MapPerspective.targetDistance(whenEntering3D: canvas.cameraDistance)
                : canvas.cameraDistance
            canvas.setPitch(nextPitch)
            if entering3D { canvas.cameraDistance = distance }
            let camera = MapCamera(
                centerCoordinate: canvas.cameraCenter, distance: distance, heading: canvas.cameraHeading,
                pitch: nextPitch)
            withAnimation(reduceMotion ? nil : .default) {
                position = .camera(camera)
            }
        } label: {
            PerspectiveLabel(is3D: is3D)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(is3D ? Text(.mapPerspective2D) : Text(.mapPerspective3D))
        .accessibilityShowsLargeContentViewer {
            Label {
                Text(is3D ? .mapPerspective2D : .mapPerspective3D)
            } icon: {
                Image(systemName: is3D ? "view.2d" : "view.3d")
            }
        }
        .accessibilityIdentifier(A11yID.Map.perspective)
    }
}

private struct PerspectiveLabel: View {
    let is3D: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var size = 44.0

    var body: some View {
        if typeSize.isAccessibilitySize {
            MapCircleLabel(systemName: is3D ? "view.2d" : "view.3d")
                .foregroundStyle(is3D ? Color.accentColor : Color.primary)
        } else {
            Text(verbatim: is3D ? "2D" : "3D")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(is3D ? Color.accentColor : Color.primary)
                .frame(minWidth: size, minHeight: size)
                .contentShape(.rect)
        }
    }
}

private struct FitLithuaniaButton: View {
    let canvas: MapCanvasState
    @Binding var position: MapCameraPosition
    @Binding var following: TrainState.ID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            following = nil
            canvas.setPitch(MapPerspective.flatPitch)
            canvas.invalidateStationObstacles()
            withAnimation(reduceMotion ? nil : .default) {
                position = .region(.lithuania)
            }
        } label: {
            MapCircleLabel(systemName: "viewfinder")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(.mapFitLithuania))
        .accessibilityShowsLargeContentViewer {
            Label {
                Text(.mapFitLithuania)
            } icon: {
                Image(systemName: "viewfinder")
            }
        }
        .accessibilityIdentifier(A11yID.Map.fitNetwork)
    }
}
