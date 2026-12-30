import BegiaiKit
import SwiftUI

/// The fixed top of a line's detail page in the map panel: Back, Star, colour bar, name, and frequency.
struct LineDetailHeader: View {
    let engine: MotionEngine
    let line: Int
    let name: String
    let now: Date
    let starred: Bool
    /// When true at accessibility text sizes, the title and frequency scroll inside `LineDetailContent`.
    var factsScroll = false
    var exit = PageExit.back
    @Environment(\.linePalette) private var palette
    @State private var frequency: LineFrequency?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                PageExitButton(exit: exit)
                    .accessibilityShowsLargeContentViewer {
                        Label(.trainBack, systemImage: "chevron.left")
                    }
                    .accessibilityIdentifier(A11yID.LineDetail.back)
                Spacer()
                StarButton(kind: .line, name: name, starred: starred)
                    .accessibilityShowsLargeContentViewer {
                        Label(
                            starred ? .starRemove(name: name) : .starAdd(name: name),
                            systemImage: starred ? "star.fill" : "star")
                    }
                    .accessibilityIdentifier(A11yID.LineDetail.star)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .labelStyle(IconOnlyAtLargeSizes())
            if !factsScroll {
                LineDetailHeading(name: name, color: palette.color(forLine: line), frequency: frequency)
            }
        }
        .padding(.horizontal)
        .onChange(
            of: LineFrequencyKey(line: line, day: ServiceDate(now), feedDate: engine.timetable.feedDate, visible: !factsScroll),
            initial: true
        ) {
            if !factsScroll {
                frequency = engine.frequency(of: line, on: ServiceDate(now))
            }
        }
    }
}

/// Line colour bar, name, and rush/midday frequency shown in the header or scrolled at large sizes.
private struct LineDetailHeading: View {
    let name: String
    let color: Color
    let frequency: LineFrequency?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Capsule()
                .fill(color)
                .frame(width: 5)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: name)
                    .font(.headline)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(A11yID.LineDetail.title)
                if let frequency {
                    FrequencyText(frequency: frequency, quiet: true, identifier: A11yID.LineDetail.frequency)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The scrolling body of a line's detail page: active trains running on this line first, then ordered stops.
struct LineDetailContent: View {
    let engine: MotionEngine
    let line: Int
    let name: String
    let diagram: LineDiagram?
    let now: Date
    let settled: [TrainState]
    var factsScroll = false
    @Environment(\.linePalette) private var palette
    @State private var activeTrains: [LineActiveTrain] = []
    @State private var stops: [LineStopItem] = []
    @State private var frequency: LineFrequency?

    var body: some View {
        let color = palette.color(forLine: line)
        List {
            if factsScroll {
                LineDetailHeading(name: name, color: color, frequency: frequency)
                    .listRowBackground(Color.clear)
            }
            Section {
                if activeTrains.isEmpty {
                    Text(.lineDetailNoTrainsNow)
                        .font(.subheadline)
                        .foregroundStyle(.quietText)
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(activeTrains) { train in
                        LineTrainRow(train: train, color: color)
                            .listRowBackground(Color.clear)
                    }
                }
            } header: {
                Text(.lineDetailTrainsNow)
            }
            if !stops.isEmpty {
                Section {
                    ForEach(stops) { stop in
                        LineStopRow(stop: stop, color: color)
                            .listRowBackground(Color.clear)
                    }
                } header: {
                    Text(.lineDetailStops)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .onChange(
            of: LineTrainsKey(line: line, now: now, settledCount: settled.count),
            initial: true
        ) {
            refreshTrains()
        }
        .onChange(
            of: LineStopsKey(line: line, feedDate: engine.timetable.feedDate, stopCount: diagram?.stations.count ?? 0),
            initial: true
        ) {
            refreshStops()
        }
        .onChange(
            of: LineFrequencyKey(line: line, day: ServiceDate(now), feedDate: engine.timetable.feedDate, visible: factsScroll),
            initial: true
        ) {
            if factsScroll {
                frequency = engine.frequency(of: line, on: ServiceDate(now))
            }
        }
    }

    private func refreshTrains() {
        let trips = engine.timetable.trips
        var candidates: [(directionRank: Int, firstDeparture: Date, item: LineActiveTrain)] = []
        for train in settled where trips.indices.contains(train.trip) && trips[train.trip].line == line {
            let timeline = engine.timeline(of: train)
            let directionRank = diagram?.place(of: train)?.direction == .up ? 1 : 0
            let item = LineActiveTrain(
                id: train.id,
                firstDepartureTime: timeline.firstDeparture.vilniusTime,
                destination: timeline.destination,
                place: TrainPlace(timeline: timeline, now: now))
            candidates.append((directionRank, timeline.firstDeparture, item))
        }
        candidates.sort {
            ($0.directionRank, $0.firstDeparture, $0.item.id.trip)
                < ($1.directionRank, $1.firstDeparture, $1.item.id.trip)
        }
        let built = candidates.map(\.item)
        if built != activeTrains { activeTrains = built }
    }

    private func refreshStops() {
        guard let stationIndices = diagram?.stations else {
            if !stops.isEmpty { stops = [] }
            return
        }
        let valid = stationIndices.filter { engine.stationNames.indices.contains($0) }
        let lastIndex = valid.count - 1
        let built = valid.enumerated().map { offset, station in
            LineStopItem(
                id: station,
                name: engine.stationNames[station],
                isFirst: offset == 0,
                isLast: offset == lastIndex)
        }
        if built != stops { stops = built }
    }
}

private struct LineTrainRow: View {
    let train: LineActiveTrain
    let color: Color
    @Environment(\.mapPanelRouter) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {
            router?.openTrain(train.id)
        } label: {
            let layout =
                typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            HStack(spacing: 12) {
                Circle()
                    .fill(color)
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(.lineDetailTrain(time: train.firstDepartureTime, destination: train.destination))
                            .font(.body.weight(.medium))
                            .monospacedDigit()
                        if let place = train.place {
                            Text(
                                place.standing
                                    ? .trainAt(station: place.station, time: place.time)
                                    : .trainNext(station: place.station, time: place.time)
                            )
                            .font(.subheadline)
                            .foregroundStyle(.quietText)
                            .monospacedDigit()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let minutes = train.place?.minutes, minutes <= 60 {
                        Text(minutes == 0 ? .boardNow : .trainIn(minutes: minutes))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                    }
                }
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11yID.LineDetail.train)
    }
}

private struct LineStopRow: View {
    let stop: LineStopItem
    let color: Color
    @Environment(\.mapPanelRouter) private var router

    var body: some View {
        Button {
            router?.openStation(stop.id)
        } label: {
            HStack(spacing: 12) {
                LineDetailStopMark(color: color, isFirst: stop.isFirst, isLast: stop.isLast)
                Text(verbatim: stop.name)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: stop.name))
        .accessibilityHint(Text(.boardStationHint))
        .accessibilityIdentifier(A11yID.LineDetail.stop)
    }
}

private struct LineDetailStopMark: View {
    let color: Color
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(isFirst ? Color.clear : color)
                .frame(width: 3)
            Rectangle()
                .fill(isLast ? Color.clear : color)
                .frame(width: 3)
        }
        .overlay {
            Circle()
                .fill(.background)
                .strokeBorder(color, lineWidth: 2.5)
                .frame(width: 11, height: 11)
        }
        .frame(width: 14)
        .frame(minHeight: 44, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

private struct LineActiveTrain: Identifiable, Equatable {
    let id: TrainState.ID
    let firstDepartureTime: String
    let destination: String
    let place: TrainPlace?
}

private struct LineStopItem: Identifiable, Equatable {
    let id: Int
    let name: String
    let isFirst: Bool
    let isLast: Bool
}

private struct LineFrequencyKey: Equatable {
    let line: Int
    let day: ServiceDate
    let feedDate: Int
    var visible = true
}

private struct LineTrainsKey: Equatable {
    let line: Int
    let now: Date
    let settledCount: Int
}

private struct LineStopsKey: Equatable {
    let line: Int
    let feedDate: Int
    let stopCount: Int
}
