import BegiaiKit
import SwiftUI

// The map's panel has a header (the count and the search, a train's page or a station's name)
// and a list (the lines, a train's stops or a station's board). The sheet on an iPhone drags by
// its header and scrolls its list, so the two are views of their own; the column on a wide
// screen shows the header above the list.

/// Opens a station board from a row inside the panel, optionally lowering the sheet to half height.
struct OpenStationAction {
    let selection: Binding<PageSelection?>
    let height: Binding<PanelHeight>?

    func callAsFunction(_ index: Int) {
        selection.wrappedValue = .station(index)
        height?.wrappedValue = .half
    }
}

extension EnvironmentValues {
    @Entry var openStation: OpenStationAction?
}

/// The top of the map's panel: the count and the search, a train's page, or a station's name.
struct MapPanelHeader: View {
    /// The name of each station, by its index in the timetable.
    let stationNames: [String]
    let now: Date
    /// How many trains the map shows, which the header counts.
    let running: Int
    /// The chosen train's stops, and its line's colour.
    let timeline: TrainTimeline?
    let color: Color
    @Binding var selection: PageSelection?
    /// Follow on the train's page: it keeps the train in the middle of the map and on the Lock
    /// Screen; nil hides the button.
    let followControl: FollowControl?
    /// The train's facts scroll with its stops, in `MapPanelContent`.
    let factsScroll: Bool
    /// The sheet's height, or `.full` in the Duo column.
    let height: PanelHeight
    @Binding var filter: LineFilter
    let query: StationQuery
    /// The search field's focus, which the map tab holds.
    var searchFocused: FocusState<Bool>.Binding
    let stars: [Star]

    var body: some View {
        switch selection {
        case .train:
            TrainPage(
                heading: timeline.map { TrainHeading(timeline: $0, now: now) }, color: color, followControl: followControl,
                stationPage: $selection, factsScroll: factsScroll
            )
            // Back clears the panel's page.
            .environment(\.pageClose, .selection($selection))
        case .station(let index):
            if stationNames.indices.contains(index) {
                let name = stationNames[index]
                StationHeader(name: name, starred: stars.names(.station).contains(name))
                    .environment(\.pageClose, .selection($selection))
            }
        case nil:
            LinesHeader(running: running, height: height, filter: $filter, query: query, focused: searchFocused)
        }
    }
}

/// The header over the lines: how many trains run, the search field, and the filter.
private struct LinesHeader: View {
    let running: Int
    let height: PanelHeight
    @Binding var filter: LineFilter
    let query: StationQuery
    var focused: FocusState<Bool>.Binding

    var body: some View {
        VStack(spacing: 10) {
            if running > 0 {
                // The same margins as the field, so at large text sizes the count and
                // “Scheduled” wrap inside the panel instead of running to its edges.
                // Capped, so at the largest sizes the header leaves the half panel room for lines.
                RunningHeader(count: running)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .padding(.horizontal)
            }
            // At night, with no trains, the field still finds a station's first trains.
            StationSearchField(query: query, focused: focused)
                .padding(.horizontal)
            // A Small panel keeps the count and the field; the filter needs room for the lines,
            // and goes while the field searches, as it filters lines, not stations.
            if running > 0, height != .peek, !query.searching {
                LineFilterPicker(filter: $filter)
                    .padding(.horizontal)
            }
        }
    }
}

/// The list of the map's panel: the lines, a train's stops, a station's board, or the stations
/// the search finds, under the note that Locate leaves.
struct MapPanelContent: View {
    let engine: MotionEngine
    let now: Date
    /// The trains on the map, by the second.
    let settled: [TrainState]
    /// The chosen train's stops, and its line's colour.
    let timeline: TrainTimeline?
    let color: Color
    /// The rider follows the chosen train.
    let followed: Bool
    /// The train's facts are the first row of its stops, not in `MapPanelHeader`.
    let factsScroll: Bool
    @Binding var selection: PageSelection?
    /// The sheet's height, which a search result lowers.
    @Binding var height: PanelHeight
    let filter: LineFilter
    let query: StationQuery
    @Binding var locationNote: LocationNote?
    let stars: [Star]

    var body: some View {
        VStack(spacing: 0) {
            if let note = locationNote {
                LocationNoteView(note: note, shown: $locationNote)
            }
            switch selection {
            case .train(let train):
                if let timeline {
                    StopList(
                        train: train, stops: timeline.stops, standingAt: timeline.standingAt, nextStop: timeline.nextStop,
                        progressToNext: timeline.progressToNext, color: color,
                        heading: factsScroll ? TrainHeading(timeline: timeline, now: now) : nil, followed: followed, stationPage: $selection
                    )
                }
            case .station(let index):
                if engine.timetable.stations.indices.contains(index) {
                    StationBoard(engine: engine, station: index, now: now)
                }
            case nil:
                if query.searching {
                    StationResults(
                        names: engine.stationNames, foldedNames: engine.foldedStationNames, calls: engine.callsPerStation,
                        query: query
                    )
                    .environment(\.openStation, OpenStationAction(selection: $selection, height: $height))
                } else if settled.isEmpty {
                    if let first = engine.firstTrain(after: now) {
                        VStack(spacing: 12) {
                            StaleNote(since: engine.timetable.staleSince(on: ServiceDate(now)))
                                .padding(.horizontal)
                            FirstTrainCard(time: first.time, origin: first.origin, destination: first.destination)
                        }
                    } else {
                        VStack(spacing: 12) {
                            StaleNote(since: engine.timetable.staleSince(on: ServiceDate(now)))
                                .padding(.horizontal)
                            ContentUnavailableView(
                                .mapNoUpcomingTrains,
                                systemImage: "calendar.badge.exclamationmark",
                                description: Text(.mapNoUpcomingTrainsDetail)
                            )
                        }
                    }
                } else {
                    LineList(engine: engine, now: now, settled: settled, filter: filter, stars: stars)
                        .environment(\.openStation, OpenStationAction(selection: $selection, height: nil))
                }
            }
        }
    }
}

/// The lines with their trains now, under the starred stations with their next trains.
private struct LineList: View {
    let engine: MotionEngine
    let now: Date
    let settled: [TrainState]
    let filter: LineFilter
    let stars: [Star]
    @State private var rows: [LineRowItem] = []
    @State private var stations: [StarredStation] = []
    @State private var staleSince: ServiceDate?

    private var momentKey: LineListKey {
        let minute = Int(now.timeIntervalSinceReferenceDate / 60)
        let departurePassed = stations.contains { station in
            station.next.map { now > $0.time } ?? false
        }
        var hasher = Hasher()
        for train in settled {
            hasher.combine(engine.timetable.trips[train.trip].line)
        }
        hasher.combine(settled.count)
        for star in stars {
            hasher.combine(star.kind)
            hasher.combine(star.name)
        }
        hasher.combine(stars.count)
        return LineListKey(
            minute: minute, departurePassed: departurePassed, filter: filter,
            feedDate: engine.timetable.feedDate, digest: hasher.finalize())
    }

    var body: some View {
        List {
            if staleSince != nil {
                StaleNote(since: staleSince)
                    .listRowBackground(Color.clear)
            }
            if !stations.isEmpty {
                Section {
                    ForEach(stations) { station in
                        StarredStationRow(station: station)
                            .listRowBackground(Color.clear)
                    }
                } header: {
                    Text(.mapYourStations)
                }
            }
            Section {
                ForEach(rows) { row in
                    LineRow(line: row.id, name: row.name, trainsNow: row.trainsNow, starred: row.starred)
                        .listRowBackground(Color.clear)
                }
            } header: {
                if !stations.isEmpty {
                    Text(.mapLines)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if rows.isEmpty, stations.isEmpty {
                switch filter {
                case .starred:
                    ContentUnavailableView(.lineNoneStarred, systemImage: "star", description: Text(.lineNoneStarredDetail))
                case .international:
                    ContentUnavailableView(
                        .lineNoneInternational,
                        systemImage: "globe",
                        description: Text(.lineNoneInternationalDetail)
                    )
                case .all:
                    EmptyView()
                }
            }
        }
        .onChange(of: momentKey, initial: true) {
            refresh()
        }
    }

    private func refresh() {
        let starredLines = stars.names(.line)
        let updatedRows = engine.lineSummaries(at: now, trains: settled, starred: starredLines)
            .filter { filter.includes($0, starred: starredLines) }
            .map { LineRowItem(id: $0.id, name: $0.name, trainsNow: $0.trainsNow, starred: starredLines.contains($0.name)) }
        if updatedRows != rows { rows = updatedRows }
        staleSince = engine.timetable.staleSince(on: ServiceDate(now))
        stations =
            filter == .international
            ? [] : StarredStation.all(stars.names(.station), engine: engine, now: now)
    }
}

private struct LineRowItem: Identifiable, Equatable {
    let id: Int
    let name: String
    let trainsNow: Int
    let starred: Bool
}

/// Constant-time change key for `LineList` so 1 Hz body evaluations do not walk arrays/sets.
private struct LineListKey: Equatable {
    let minute: Int
    let departurePassed: Bool
    let filter: LineFilter
    let feedDate: Int
    let digest: Int
}
