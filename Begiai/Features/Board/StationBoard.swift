import BegiaiKit
import SwiftUI

/// An open station's board: its next departures and, at interchange stations, the serving lines
/// below it, for the map's panel and the Line Diagram's sheet, each with `StationHeader` above it.
/// The map's panel lays out a header, which drags to resize it, apart from a content area, which
/// scrolls; so the header and the board are two views.
struct StationBoard: View {
    let engine: MotionEngine
    let station: Int
    let now: Date
    /// Optional fixed-anchor timeline tick; when provided, `onChange` keys on `tick` instead of
    /// `now` so redraws never trigger another fetch.
    var tick: Date?
    /// The next departures, the same array while they stay the same, so the board compares
    /// them cheaply each second.
    @State private var departures: [Departure] = []
    /// Serving lines for this station, updated only when the station or timetable changes rather
    /// than on every 1 Hz tick.
    @State private var servingLines: [StationChangeLine] = []

    private func loadServingLines() -> [StationChangeLine] {
        guard engine.linesByStation.indices.contains(station) else { return [] }
        let timetableLines = engine.timetable.lines
        return engine.linesByStation[station].compactMap { line in
            guard timetableLines.indices.contains(line) else { return nil }
            return StationChangeLine(id: line, name: timetableLines[line].name)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LEDBoard(departures: departures, now: now)
                if servingLines.count >= 2 {
                    StationChangesSection(lines: servingLines)
                }
            }
            .padding(.bottom, 12)
        }
        .onChange(of: StationLinesKey(station: station, feedDate: engine.timetable.feedDate), initial: true) {
            let latest = loadServingLines()
            if latest != servingLines { servingLines = latest }
        }
        .onChange(of: BoardMoment(station: station, tick: tick ?? now), initial: true) {
            let latest = engine.departures(from: station, at: now)
            if latest != departures { departures = latest }
        }
    }
}

/// Routes a serving-line tap from an interchange station board outside the Map panel (such as
/// `LineDiagramTab`) without forwarding closures through intermediate views.
@Observable
final class StationLineRouter {
    @ObservationIgnored var onSelectLine: ((Int) -> Void)?

    func selectLine(_ line: Int) {
        onSelectLine?(line)
    }
}

extension EnvironmentValues {
    @Entry var stationLineRouter: StationLineRouter?
}

private struct StationChangeLine: Identifiable, Equatable {
    let id: Int
    let name: String
}

/// Transfer lines serving an interchange station, shown below the LED departure board.
private struct StationChangesSection: View {
    let lines: [StationChangeLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(.boardChanges)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.quietText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 8) {
                ForEach(lines) { line in
                    ChangeLineButton(line: line)
                }
            }
        }
        .padding(.horizontal)
    }
}

private struct ChangeLineButton: View {
    let line: StationChangeLine
    @Environment(\.linePalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.mapPanelRouter) private var mapPanelRouter
    @Environment(\.stationLineRouter) private var stationLineRouter
    @Environment(\.pageClose) private var pageClose

    var body: some View {
        Button {
            if let stationLineRouter {
                stationLineRouter.selectLine(line.id)
                pageClose?()
            } else {
                mapPanelRouter?.openLine(line.id)
            }
        } label: {
            Text(verbatim: line.name)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(palette.color(forLine: line.id))
                        .frame(width: 4)
                        .padding(.vertical, 2)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(.fill.tertiary, in: .rect(cornerRadius: 12))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: line.name))
        .accessibilityHint(Text(.boardOpenLineHint))
        .accessibilityIdentifier(A11yID.Board.changeLine)
    }
}

private struct StationLinesKey: Equatable {
    let station: Int
    let feedDate: Int
}

private struct BoardMoment: Equatable {
    let station: Int
    let tick: Date
}
