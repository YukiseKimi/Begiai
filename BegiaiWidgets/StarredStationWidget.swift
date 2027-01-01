import AppIntents
import BegiaiKit
import SwiftUI
import WidgetKit

// MARK: - App Intents Configuration

nonisolated struct StationEntity: AppEntity, Hashable, Sendable {
    let id: String
    let name: String
    let isStarred: Bool

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Widget.StationType"))
    static let defaultQuery = StationEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        if isStarred {
            DisplayRepresentation(
                title: LocalizedStringResource(stringLiteral: name),
                image: .init(systemName: "star.fill")
            )
        } else {
            DisplayRepresentation(title: LocalizedStringResource(stringLiteral: name))
        }
    }
}

nonisolated struct StationEntityQuery: EntityStringQuery, Sendable {
    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        let starred = Set(SharedWidgetStore.readStarredStations())
        return identifiers.map { StationEntity(id: $0, name: $0, isStarred: starred.contains($0)) }
    }

    func entities(matching string: String) async throws -> [StationEntity] {
        let starred = Set(SharedWidgetStore.readStarredStations())
        guard let engine = await WidgetTimetableLoader.loadEngine() else {
            return SharedWidgetStore.readStarredStations()
                .filter { $0.localizedStandardContains(string) }
                .map { StationEntity(id: $0, name: $0, isStarred: true) }
        }
        let matches = StationSearch.matches(string, inFolded: engine.foldedStationNames, calls: engine.callsPerStation)
        return matches.map { index in
            let name = engine.stationNames[index]
            return StationEntity(id: name, name: name, isStarred: starred.contains(name))
        }
    }

    func suggestedEntities() async throws -> [StationEntity] {
        let starredOrdered = SharedWidgetStore.readStarredStations()
        let starredSet = Set(starredOrdered)
        guard let engine = await WidgetTimetableLoader.loadEngine() else {
            return starredOrdered.map { StationEntity(id: $0, name: $0, isStarred: true) }
        }

        var result: [StationEntity] = []
        var included: Set<String> = []

        // Starred stations come first in the same order as the app.
        for name in starredOrdered where engine.stationIndexByName[name] != nil {
            try Task.checkCancellation()
            if included.insert(name).inserted {
                result.append(StationEntity(id: name, name: name, isStarred: true))
            }
        }

        // Remaining stations follow, busiest first, then alphabetically.
        let remaining = engine.stationNames.indices
            .filter { !starredSet.contains(engine.stationNames[$0]) }
            .sorted { lhs, rhs in
                let lhsCalls = engine.callsPerStation[lhs]
                let rhsCalls = engine.callsPerStation[rhs]
                if lhsCalls != rhsCalls { return lhsCalls > rhsCalls }
                return engine.stationNames[lhs] < engine.stationNames[rhs]
            }

        for index in remaining {
            try Task.checkCancellation()
            let name = engine.stationNames[index]
            if included.insert(name).inserted {
                result.append(StationEntity(id: name, name: name, isStarred: false))
            }
        }
        return result
    }

    func defaultResult() async -> StationEntity? {
        nil
    }
}

struct SelectStationIntent: WidgetConfigurationIntent {
    nonisolated static let title: LocalizedStringResource = "Widget.ConfigTitle"
    nonisolated static let description = IntentDescription("Widget.ConfigDescription")

    @Parameter(title: "Widget.StationParameter")
    var station: StationEntity?

    nonisolated init() {}

    init(station: StationEntity?) {
        self.station = station
    }
}

// MARK: - Offline Timetable Loader

nonisolated enum WidgetTimetableLoader: Sendable {
    private static let cache = Cache()

    static func loadEngine(allowCache: Bool = true) async -> MotionEngine? {
        guard let bundled = Bundle.main.url(forResource: "timetable", withExtension: "json") else { return nil }
        return await cache.load(bundled: bundled, allowCache: allowCache)
    }

    /// Keeps the most recently decoded engine in memory for a short window so widget configuration
    /// search keystrokes do not re-read and re-decode `timetable.json`, without touching file
    /// timestamp APIs. Explicit timeline reloads pass `allowCache: false` so newly downloaded feeds
    /// take effect immediately.
    private actor Cache {
        private static let lifetime: Duration = .seconds(60)
        private var cached: (loadedAt: ContinuousClock.Instant, engine: MotionEngine)?

        func load(bundled: URL, allowCache: Bool) async -> MotionEngine? {
            if allowCache, let cached, cached.loadedAt.duration(to: ContinuousClock.now) < Self.lifetime {
                return cached.engine
            }
            let candidates = await SharedWidgetStore.timetableCandidates(bundled: bundled)
            if allowCache, let cached, cached.loadedAt.duration(to: ContinuousClock.now) < Self.lifetime {
                return cached.engine
            }
            for url in candidates {
                guard !Task.isCancelled else { return nil }
                if let data = try? Data(contentsOf: url),
                    let timetable = try? JSONDecoder().decode(Timetable.self, from: data),
                    (try? timetable.check()) != nil
                {
                    let engine = MotionEngine(timetable: timetable)
                    cached = (ContinuousClock.now, engine)
                    return engine
                }
            }
            return nil
        }
    }
}

// MARK: - Timeline Provider

nonisolated struct StationWidgetEntry: TimelineEntry, Sendable {
    let date: Date
    let snapshot: StationWidgetSnapshot
}

nonisolated struct StarredStationProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> StationWidgetEntry {
        StationWidgetEntry(date: .now, snapshot: .placeholder())
    }

    func snapshot(for configuration: SelectStationIntent, in context: Context) async -> StationWidgetEntry {
        let now = Date.now
        let configuredName = configuration.station?.name
        if context.isPreview, configuredName == nil, SharedWidgetStore.readStarredStations().isEmpty {
            return StationWidgetEntry(date: now, snapshot: .placeholder(at: now))
        }
        guard let engine = await WidgetTimetableLoader.loadEngine() else {
            return StationWidgetEntry(date: now, snapshot: context.isPreview ? .placeholder(at: now) : .empty)
        }
        let starred = SharedWidgetStore.readStarredStations()
        let snapshot = StarredStationWidgetTimeline.snapshot(
            for: configuredName,
            starredStations: starred,
            engine: engine,
            at: now,
            limit: 5
        )
        return StationWidgetEntry(date: now, snapshot: snapshot)
    }

    func timeline(for configuration: SelectStationIntent, in context: Context) async -> Timeline<StationWidgetEntry> {
        let now = Date.now
        let configuredName = configuration.station?.name
        guard let engine = await WidgetTimetableLoader.loadEngine(allowCache: false) else {
            return Timeline(
                entries: [StationWidgetEntry(date: now, snapshot: .empty)],
                policy: .after(now.addingTimeInterval(3600))
            )
        }
        let starred = SharedWidgetStore.readStarredStations()
        let rawEntries = StarredStationWidgetTimeline.entries(
            for: configuredName,
            starredStations: starred,
            engine: engine,
            from: now,
            limit: 5,
            maxEntries: 16
        )
        let entries = rawEntries.map { StationWidgetEntry(date: $0.date, snapshot: $0.snapshot) }
        let policy: TimelineReloadPolicy =
            switch StarredStationWidgetTimeline.reloadPolicy(for: rawEntries, at: now) {
            case .never: .never
            case .after(let date): .after(date)
            case .atEnd: .atEnd
            }
        return Timeline(entries: entries, policy: policy)
    }
}

// MARK: - Widget Definition

struct StarredStationWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: SharedWidgetStore.widgetKind,
            intent: SelectStationIntent.self,
            provider: StarredStationProvider()
        ) { entry in
            StarredStationWidgetView(entry: entry)
        }
        .configurationDisplayName(.widgetDisplayName)
        .description(.widgetDescription)
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Widget Views

struct StarredStationWidgetView: View {
    let entry: StationWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let stationName = entry.snapshot.stationName {
                switch family {
                case .systemMedium:
                    MediumStationView(stationName: stationName, departures: entry.snapshot.departures)
                default:
                    SmallStationView(stationName: stationName, departures: entry.snapshot.departures)
                }
            } else {
                EmptyStationWidgetView(compact: family == .systemSmall)
            }
        }
        .environment(\.widgetReferenceDate, entry.date)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(entry.snapshot.linkURL)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

extension EnvironmentValues {
    @Entry var widgetReferenceDate: Date = .distantPast
}

private struct StationWidgetHeader: View {
    let name: String
    let showScheduledBadge: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "star.fill")
                .font(.caption2)
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
            Text(verbatim: name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityAddTraits(.isHeader)
            if showScheduledBadge {
                Spacer(minLength: 6)
                Text(.widgetScheduled)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }
}

private struct SmallStationView: View {
    let stationName: String
    let departures: [StationWidgetDeparture]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            StationWidgetHeader(name: stationName, showScheduledBadge: false)
            if departures.isEmpty {
                Spacer(minLength: 0)
                Text(.widgetNoDepartures)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(departures.prefix(3)) { departure in
                        SmallDepartureRow(departure: departure)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

private struct SmallDepartureRow: View {
    let departure: StationWidgetDeparture

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(lineSlot: departure.colourSlot))
                .frame(width: 3)
                .accessibilityHidden(true)
            SmallDepartureDetails(departure: departure)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

private struct SmallDepartureDetails: View {
    let departure: StationWidgetDeparture
    @Environment(\.widgetReferenceDate) private var referenceDate

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: departure.destination)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            HStack(spacing: 4) {
                Text(verbatim: departure.time.vilniusTime)
                    .font(.caption2.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize()
                if departure.tomorrow {
                    Text(.widgetTomorrow)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if departure.time.timeIntervalSince(referenceDate) <= 3600 {
                    Spacer(minLength: 2)
                    WidgetCountdown(departureTime: departure.time, referenceDate: referenceDate)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.primary)
                }
            }
        }
    }
}

private struct MediumStationView: View {
    let stationName: String
    let departures: [StationWidgetDeparture]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            StationWidgetHeader(name: stationName, showScheduledBadge: true)
            if departures.isEmpty {
                Spacer(minLength: 0)
                Text(.widgetNoDepartures)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(departures.prefix(4)) { departure in
                        MediumDepartureRow(departure: departure)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

private struct MediumDepartureRow: View {
    let departure: StationWidgetDeparture
    @Environment(\.widgetReferenceDate) private var referenceDate

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(lineSlot: departure.colourSlot))
                .frame(width: 3, height: 18)
                .accessibilityHidden(true)
            Text(verbatim: departure.time.vilniusTime)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .fixedSize()
            Text(verbatim: departure.destination)
                .font(.subheadline)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
            if departure.tomorrow {
                Text(.widgetTomorrow)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            } else if departure.startsHere {
                ViewThatFits(in: .horizontal) {
                    Label {
                        Text(.widgetStartsHere)
                    } icon: {
                        Image(systemName: "arrow.up.forward.circle")
                    }
                    .lineLimit(1)
                    .fixedSize()

                    Image(systemName: "arrow.up.forward.circle")
                        .accessibilityLabel(Text(.widgetStartsHere))
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(.green)
            }
            Spacer(minLength: 4)
            if !departure.tomorrow, departure.time.timeIntervalSince(referenceDate) <= 3600 {
                WidgetCountdown(departureTime: departure.time, referenceDate: referenceDate)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Live countdown shown within an hour of departure, using a hidden reference string to keep
/// its width compact so WidgetKit never stretches it over the station name.
private struct WidgetCountdown: View {
    let departureTime: Date
    let referenceDate: Date
    @Environment(\.locale) private var locale

    var body: some View {
        if departureTime <= referenceDate {
            Text(.widgetNow)
                .fixedSize()
        } else {
            // Pin the concrete locale identifier so SpringBoard does not fall back to English
            // when rendering live `Text(.dateRange(...))` in non-English locales, while still
            // respecting SwiftUI preview/environment locale overrides.
            let fixedLocale = Locale(identifier: locale.identifier)
            let narrowStyle = Date.ComponentsFormatStyle(style: .narrow, locale: fixedLocale, fields: [.hour, .minute])
            let wideStyle = Date.ComponentsFormatStyle(style: .wide, locale: fixedLocale, fields: [.hour, .minute])
            // Reserve the wider of 59 min ("59 min") and 60 min ("1 godz." in Polish) so the live
            // range never clips at the 60-minute boundary.
            let widest59 = (referenceDate..<referenceDate.addingTimeInterval(59 * 60)).formatted(narrowStyle)
            let widest60 = (referenceDate..<referenceDate.addingTimeInterval(60 * 60)).formatted(narrowStyle)
            ZStack(alignment: .trailing) {
                Text(verbatim: widest59)
                Text(verbatim: widest60)
            }
            .hidden()
            .overlay(alignment: .trailing) {
                Text(.dateRange(endingAt: departureTime), format: narrowStyle)
            }
            .monospacedDigit()
            .fixedSize()
            .environment(\.locale, fixedLocale)
            // Speak the wide form so VoiceOver never reads "12m" as "12 metres".
            .accessibilityLabel(Text(.dateRange(endingAt: departureTime), format: wideStyle))
        }
    }
}

private struct EmptyStationWidgetView: View {
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            Image(systemName: "star.fill")
                .font(compact ? .body : .title3)
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
            Text(.widgetEmptyTitle)
                .font(compact ? .subheadline.weight(.semibold) : .headline)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Text(.widgetEmptyMessage)
                .font(compact ? .caption : .subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Placeholder & Preview Sample Data

extension StationWidgetSnapshot {
    nonisolated static func placeholder(at now: Date = .now) -> StationWidgetSnapshot {
        let day = ServiceDate(now)
        func after(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }
        return StationWidgetSnapshot(
            stationName: "Vilnius",
            departures: [
                StationWidgetDeparture(
                    id: Departure.ID(trip: 0, day: day, stop: 0),
                    time: after(12),
                    destination: "Kaunas",
                    line: 0,
                    colourSlot: 4,
                    startsHere: true,
                    tomorrow: false
                ),
                StationWidgetDeparture(
                    id: Departure.ID(trip: 1, day: day, stop: 0),
                    time: after(28),
                    destination: "Trakai",
                    line: 1,
                    colourSlot: 1,
                    startsHere: true,
                    tomorrow: false
                ),
                StationWidgetDeparture(
                    id: Departure.ID(trip: 2, day: day, stop: 1),
                    time: after(54),
                    destination: "Klaipėda",
                    line: 2,
                    colourSlot: 6,
                    startsHere: false,
                    tomorrow: false
                ),
                StationWidgetDeparture(
                    id: Departure.ID(trip: 3, day: day, stop: 0),
                    time: after(95),
                    destination: "Šiauliai",
                    line: 3,
                    colourSlot: 2,
                    startsHere: true,
                    tomorrow: false
                ),
            ]
        )
    }
}
