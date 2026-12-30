import BegiaiKit
import SwiftUI

/// The field above the line filter that finds a station or line by name.
struct StationSearchField: View {
    @Bindable var query: StationQuery
    /// The map tab holds the focus: it raises the panel for the keyboard, and puts the keyboard
    /// away when the panel goes down. One FocusState, not a copy kept in step with it: two
    /// copies that set each other can disagree while the keyboard comes and goes, and then
    /// the field loses and takes back the keyboard, and the app does not settle.
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            // A field's own prompt keeps to one line and is cut at the field's edge, with no
            // “…”. This prompt wraps at large text sizes, and the field grows to hold it.
            Text(.mapSearch)
                .foregroundStyle(.quietText)
                .opacity(query.isEmpty ? 1 : 0)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
                .overlay {
                    // An empty prompt, so the field does not draw its label as a second prompt.
                    TextField(text: $query.text, prompt: Text(verbatim: "")) {
                        Text(.mapSearch)
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused(focused)
                    .frame(maxHeight: .infinity)
                    // The prompt is empty, and VoiceOver does not read the field's label.
                    .accessibilityLabel(Text(.mapSearch))
                    .accessibilityIdentifier(A11yID.Map.search)
                }
            // The query keeps isEmpty as the text changes, so this body runs again only when the
            // field empties or fills, not at each keystroke.
            if !query.isEmpty {
                Button {
                    query.text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(.mapSearchClear))
            }
        }
        .padding(.leading, 12)
        // A capsule while the field is one line high; taller, its corners keep that radius.
        .background(.fill.tertiary, in: .rect(cornerRadius: 22))
    }
}

/// Unified station and line search results in the map panel: stations show serving line dots and
/// next departure time; lines open their detail page and frame the line corridor on the map.
struct StationResults: View {
    let engine: MotionEngine
    let now: Date
    let settled: [TrainState]
    let settledLineDigest: Int
    let query: StationQuery
    @State private var stations: [FoundStation] = []
    @State private var earliestNextDeparture: Date?
    @State private var lines: [FoundLine] = []

    private var searchKey: SearchKey {
        SearchKey(
            queryRevision: query.revision,
            minute: Int(now.timeIntervalSinceReferenceDate / 60),
            departurePassed: earliestNextDeparture.map { now > $0 } ?? false,
            feedDate: engine.timetable.feedDate,
            digest: settledLineDigest)
    }

    var body: some View {
        let isEmpty = stations.isEmpty && lines.isEmpty
        List {
            if !stations.isEmpty {
                Section {
                    ForEach(stations) { station in
                        StationResultRow(
                            index: station.index, name: station.name, lines: station.lines, nextTime: station.nextTime
                        )
                        .listRowBackground(Color.clear)
                    }
                } header: {
                    if !lines.isEmpty {
                        Text(.mapSearchStations)
                    }
                }
            }
            if !lines.isEmpty {
                Section {
                    ForEach(lines) { line in
                        LineResultRow(line: line)
                            .listRowBackground(Color.clear)
                    }
                } header: {
                    Text(.mapLines)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        // The note stays in place as the rider types, and shows only while nothing is found.
        .overlay {
            ContentUnavailableView(.mapSearchNone, systemImage: "magnifyingglass")
                .opacity(isEmpty ? 1 : 0)
                .allowsHitTesting(isEmpty)
                .accessibilityHidden(!isEmpty)
        }
        .onChange(of: searchKey, initial: true) {
            refresh()
        }
    }

    private func refresh() {
        let text = query.text
        let stationIndices = StationSearch.matches(
            text, inFolded: engine.foldedStationNames, calls: engine.callsPerStation)
        var earliest: Date?
        let nextStations = stationIndices.map { index in
            let lineDots =
                engine.linesByStation.indices.contains(index)
                ? Array(engine.linesByStation[index].prefix(6)) : []
            let nextDeparture = engine.departures(from: index, at: now, limit: 1).first?.time
            if let nextDeparture {
                earliest = earliest.map { min($0, nextDeparture) } ?? nextDeparture
            }
            return FoundStation(
                index: index, name: engine.stationNames[index], lines: lineDots, nextTime: nextDeparture?.vilniusTime)
        }
        if nextStations != stations { stations = nextStations }
        if earliest != earliestNextDeparture { earliestNextDeparture = earliest }

        let summaries = engine.lineSummaries(at: now, trains: settled)
        let lineCount = engine.timetable.lines.count
        var trainsByLine = Array(repeating: 0, count: lineCount)
        var tripsByLine = Array(repeating: 0, count: lineCount)
        for summary in summaries where trainsByLine.indices.contains(summary.id) {
            trainsByLine[summary.id] = summary.trainsNow
            tripsByLine[summary.id] = summary.tripsToday
        }
        let lineIndices = StationSearch.matches(
            text, inFolded: engine.foldedLineNames, calls: tripsByLine)
        let nextLines = lineIndices.map { index in
            FoundLine(
                index: index, name: engine.timetable.lines[index].name, trainsNow: trainsByLine[index])
        }
        if nextLines != lines { lines = nextLines }
    }
}

private struct SearchKey: Equatable {
    let queryRevision: Int
    let minute: Int
    let departurePassed: Bool
    let feedDate: Int
    let digest: Int
}

/// A station matched by search, with up to six serving line indices and its next departure clock time.
private struct FoundStation: Identifiable, Equatable {
    let index: Int
    let name: String
    let lines: [Int]
    let nextTime: String?

    var id: Int { index }
}

/// A line matched by search, with its active train count.
private struct FoundLine: Identifiable, Equatable {
    let index: Int
    let name: String
    let trainsNow: Int

    var id: Int { index }
}

private struct StationResultRow: View {
    let index: Int
    let name: String
    let lines: [Int]
    let nextTime: String?
    @Environment(\.mapPanelRouter) private var router

    var body: some View {
        Button {
            // The search raised the panel; at half height the map shows again beside the board.
            router?.openStation(index, lowerPanel: true)
        } label: {
            StationResultLabel(name: name, lines: lines, nextTime: nextTime)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(nextTime.map { Text(.searchNextDeparture(time: $0)) } ?? Text(verbatim: ""))
        .accessibilityHint(Text(.boardStationHint))
        .accessibilityIdentifier(A11yID.Map.searchResult)
    }
}

private struct StationResultLabel: View {
    let name: String
    let lines: [Int]
    let nextTime: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: name)
                    .font(.body)
                if !lines.isEmpty {
                    StationLineDots(lines: lines)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let nextTime {
                Text(verbatim: nextTime)
                    .font(.subheadline)
                    .foregroundStyle(.quietText)
                    .monospacedDigit()
            }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

private struct StationLineDots: View {
    let lines: [Int]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(lines, id: \.self) { line in
                LineDot(line: line)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct LineDot: View {
    let line: Int
    @Environment(\.linePalette) private var palette

    var body: some View {
        Circle()
            .fill(palette.color(forLine: line))
            .frame(width: 8, height: 8)
    }
}

private struct LineResultRow: View {
    let line: FoundLine
    @Environment(\.mapPanelRouter) private var router

    var body: some View {
        Button {
            // The search raised the panel; at half height the framed line corridor shows above it.
            router?.openLine(line.index, lowerPanel: true)
        } label: {
            LineResultLabel(line: line.index, name: line.name, trainsNow: line.trainsNow)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityInputLabels([Text(verbatim: line.name)])
        .accessibilityHint(Text(.lineDetailHint))
        .accessibilityIdentifier(A11yID.Map.lineSearchResult)
    }
}

private struct LineResultLabel: View {
    let line: Int
    let name: String
    let trainsNow: Int
    @Environment(\.linePalette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(palette.color(forLine: line))
                .frame(width: 5, height: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                    .font(.body.weight(.medium))
                Text(.lineTrainsNow(count: trainsNow))
                    .font(.subheadline)
                    .foregroundStyle(.quietText)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

#Preview {
    @Previewable @State var query = StationQuery(text: "kau")
    @Previewable @FocusState var focused: Bool
    let timetable = Timetable(
        feedDate: 20_261_119,
        stations: [
            Station(name: "Vilnius", coordinate: Coordinate(latitude: 54.67, longitude: 25.28)),
            Station(name: "Kaišiadorys", coordinate: Coordinate(latitude: 54.86, longitude: 24.45)),
            Station(name: "Kaunas", coordinate: Coordinate(latitude: 54.89, longitude: 23.93)),
        ],
        lines: [Line(name: "Vilnius – Kaunas", ends: [0, 2], international: false)],
        shapes: [], trips: [], services: [])
    VStack {
        StationSearchField(query: query, focused: $focused)
            .padding(.horizontal)
        StationResults(
            engine: MotionEngine(timetable: timetable), now: .now, settled: [], settledLineDigest: 0, query: query)
    }
}
