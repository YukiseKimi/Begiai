import BegiaiKit
import SwiftData
import SwiftUI

struct LineDiagramTab: View {
    let store: TimetableStore
    /// The station open in the sheet or column; RootView holds it, so it knows when a page is open.
    @Binding var selection: Int?
    /// Regular on a wide screen such as the open iPhone Duo, where a page opens in a column.
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Kept above the size-class branch so folding/unfolding iPhone Duo preserves the diagram state.
    @State private var diagramState = LineDiagramState()

    var body: some View {
        if let engine = store.engine {
            Group {
                if #available(iOS 27.1, *), sizeClass == .regular {
                    // On a wide screen the station opens in a column over the diagram's
                    // trailing side, as the map's panel does.
                    MapColumn(identifier: A11yID.LineDiagram.column, shows: selection != nil, withinSafeArea: true) {
                        insets in
                        // The diagram stops at its safe area, short of the tab strip on the right
                        // of the open Duo held wide, so the inset is from that safe area's edge.
                        LineDiagramPage(store: store, state: diagramState, selection: $selection)
                            .environment(\.diagramTapCloses, selection != nil)
                            .safeAreaPadding(.trailing, insets.trailing)
                    } panel: {
                        if let station = selection {
                            DiagramSheet(engine: engine, station: station)
                                // Close clears the page open in the column.
                                .environment(\.pageClose, .station($selection))
                                // A new station starts its board afresh, as a new sheet does.
                                .id(station)
                        }
                    }
                } else {
                    LineDiagramPage(store: store, state: diagramState, selection: $selection)
                        .environment(\.diagramTapCloses, false)
                }
            }
            // The sheet holds the page only on a narrow screen: a fold or an unfold moves the page
            // between the sheet and the column, and the dismissed sheet does not close it.
            .sheet(item: $selection[shownIf: !inColumn].asStationSheet) { item in
                DiagramSheetContent(engine: engine, station: item.id)
                    .presentationDetents([.medium, .large])
            }
        } else {
            TimetableUnavailable(state: store.state) {
                await store.reload()
            }
        }
    }

    /// True where the page opens in a column rather than a sheet.
    private var inColumn: Bool {
        guard #available(iOS 27.1, *) else { return false }
        return sizeClass == .regular
    }
}

private struct StationSheetItem: Identifiable {
    let id: Int
}

extension Binding where Value == Int? {
    fileprivate var asStationSheet: Binding<StationSheetItem?> {
        Binding<StationSheetItem?>(
            get: { wrappedValue.map(StationSheetItem.init) },
            set: { wrappedValue = $0?.id }
        )
    }
}

/// Persistent Line Diagram state hoisted above the Duo size-class branch.
@Observable
private final class LineDiagramState {
    /// The lines this second, the same array while they stay the same.
    var lines: [LineSummary] = []
    /// The trains with their places, for the chosen line and the lines beside it, so a page
    /// slides in with its trains. Each line's rows hold on its own stations only.
    var placed: [Int: [SpineTrain]] = [:]
    /// The revision `lines` and `placed` come from: their indices hold in that timetable only.
    var workedOut: Int?
    /// The line of the page in view; it follows the finger, and the chosen line follows it when
    /// the scroll stops.
    var page: Int?
    /// Where the pages are as they slide, for the chips alone: the pages do not read it, so they
    /// are not drawn again on each frame of a slide.
    let progress = PageProgress()
    /// Cached daily frequencies for `(revision, day)`, keyed by line index, so 1 Hz train updates
    /// do not re-scan and re-sort the full day's trips on every tick.
    @ObservationIgnored private var frequencyCacheKey: FrequencyCacheKey?
    @ObservationIgnored private var frequencyCache: [Int: LineFrequency] = [:]

    func frequency(of lineID: Int, on day: ServiceDate, revision: Int, engine: MotionEngine) -> LineFrequency {
        let key = FrequencyCacheKey(revision: revision, day: day)
        if frequencyCacheKey != key {
            frequencyCacheKey = key
            frequencyCache.removeAll(keepingCapacity: true)
        }
        if let cached = frequencyCache[lineID] {
            return cached
        }
        let computed = engine.frequency(of: lineID, on: day)
        frequencyCache[lineID] = computed
        return computed
    }
}

private struct FrequencyCacheKey: Equatable {
    let revision: Int
    let day: ServiceDate
}

/// Where the Line Diagram keeps the name of the last line the rider looked at; a name stays the
/// same in a new timetable.
private enum ChosenLine {
    static let key = "lineDiagram.line"
}

/// The page in the sheet on a narrow screen: Close dismisses the sheet, which clears the open
/// page, and the content leaves the state that presents it alone.
private struct DiagramSheetContent: View {
    let engine: MotionEngine
    let station: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        DiagramSheet(engine: engine, station: station)
            .environment(\.pageClose, .dismiss(dismiss))
    }
}

/// The Line Diagram, once a second: the chips of the lines, and a page for each line with its
/// facts and spine. The pages sit side by side, so a sideways swipe slides to the next line.
private struct LineDiagramPage: View {
    /// The timetable's engine, its revision and the diagram of each line.
    let store: TimetableStore
    @Bindable var state: LineDiagramState
    @Binding var selection: Int?
    @Environment(\.timeSource) private var time
    @Environment(\.scenePhase) private var scenePhase
    @SceneStorage(ChosenLine.key) private var sceneChosenName = ""
    @AppStorage(ChosenLine.key) private var persistedChosenName = ""
    @Query private var stars: [Star]
    /// The line whose name VoiceOver is on: after a swipe up or down on the name, it goes to the
    /// new line's name, as the old page is hidden from VoiceOver.
    @AccessibilityFocusState private var focusedLine: String?
    /// The line VoiceOver's swipe up or down on a name chose. Focus moves to its name once its
    /// page shows, not when it is chosen: until then the page is hidden from VoiceOver.
    @State private var focusOnChosen: String?
    /// Pending VoiceOver focus target applied via `.task(id:)` so SwiftUI cancels stale focus moves.
    @State private var focusTarget: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var chosenName: String {
        sceneChosenName.isEmpty ? persistedChosenName : sceneChosenName
    }

    private func setChosenName(_ name: String) {
        sceneChosenName = name
        persistedChosenName = name
    }

    private var isPaused: Bool {
        scenePhase != .active || time.isPinned
    }

    var body: some View {
        // A fixed start: from `.now`, each drawing would start a new schedule, and its tick
        // would change on every drawing. Paused while backgrounded or on a pinned clock.
        TimelineView(PausablePeriodicSchedule(start: Self.tickStart, interval: 1, paused: isPaused)) { context in
            let day = ServiceDate(time.now)
            // Until the lines of a new timetable are worked out, the old ones are not shown.
            let current = state.workedOut == store.revision
            let lines = current ? state.lines : []
            let chosen = lines.first { $0.name == chosenName } ?? lines.first
            let choose = ChooseLine(
                sceneName: $sceneChosenName, persistedName: $persistedChosenName, focusOnChosen: $focusOnChosen)
            VStack(spacing: 0) {
                LineChips(
                    lines: lines, chosen: chosen?.id, progress: state.progress,
                    sceneChosenName: $sceneChosenName, persistedChosenName: $persistedChosenName
                )
                // A scroll view draws its content into the safe area along its axis; the chips
                // stay in the row's own frame, clear of the status bar and the tab strip that the
                // open Duo shows on the right.
                .clipped()
                if let chosen {
                    let focus = $focusedLine
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(lines) { line in
                                LinePage(
                                    lineID: line.id, lineName: line.name, store: store, day: day,
                                    state: state, current: current,
                                    neighbours: Neighbours(of: line, in: lines),
                                    selection: $selection, focusedLine: focus, choose: choose
                                )
                                .containerRelativeFrame(.horizontal)
                                // Only the chosen line's page is read out and found by the journeys;
                                // the pages beside it are built so that they can slide in.
                                .accessibilityHidden(line.id != chosen.id)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    // Each page comes to rest at its own edge, one page a swipe. Paging by the scroll
                    // view's width would drift where the scroll view runs under the tab strip that
                    // the Duo shows on the right, and the pages, sized to the visible width, do not.
                    .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                    .scrollIndicators(.hidden)
                    // As the chips do: the next page does not show under that tab strip.
                    .clipped()
                    .scrollPosition(id: $state.page)
                    .onScrollGeometryChange(for: Double.self) { geometry in
                        // The pages are the same width, so the offset over that width is the page.
                        let width = geometry.contentSize.width / CGFloat(max(lines.count, 1))
                        return width > 0 ? (geometry.contentOffset.x + geometry.contentInsets.leading) / width : 0
                    } action: { _, position in
                        state.progress.value = position
                    }
                    .onScrollPhaseChange { _, phase in
                        // The chosen line changes when the pages come to rest, not on the way.
                        if phase == .idle, let name = lines.first(where: { $0.id == state.page })?.name, name != chosenName {
                            setChosenName(name)
                        }
                    }
                    .onChange(of: chosen.id, initial: true) { old, new in
                        // A chip or VoiceOver chose the line: slide to its page, or show it at once
                        // with Reduce Motion, and with VoiceOver, which would otherwise scroll to the
                        // focused name while the pages slide.
                        if state.page != new {
                            if old == new || reduceMotion || voiceOver {
                                state.page = new
                            } else {
                                withAnimation(.snappy) { state.page = new }
                            }
                        }
                        // After the page shows, VoiceOver moves to the name of the line it chose. Any
                        // other change of line drops the request, so it never moves focus later.
                        let asked = focusOnChosen
                        focusOnChosen = nil
                        focusTarget = (asked == chosen.name) ? asked : nil
                    }
                    .task(id: focusTarget) {
                        guard let target = focusTarget else { return }
                        focusedLine = target
                        focusTarget = nil
                    }
                } else {
                    ContentUnavailableView(.diagramNoLines, systemImage: "tram")
                }
            }
            // The lines and trains are worked out on the timeline's tick, not on `now`: the clock
            // reads a new time on each drawing, so `now` would work them out again on every
            // drawing their own change causes, and the diagram would never stop drawing.
            .onChange(of: DiagramMoment(revision: store.revision, tick: context.date), initial: true) {
                update(at: time.now)
            }
            .onChange(of: chosenName) {
                update(at: time.now)
            }
            .onChange(of: stars.names(.line)) {
                update(at: time.now)
            }
        }
    }

    /// Where the timeline's ticks are counted from: a whole second, so each tick is one.
    private static let tickStart = Date(timeIntervalSinceReferenceDate: 0)

    /// Works out the lines and the trains of the chosen line and the lines beside it, and keeps
    /// each that is the same as before, so the chips and the spines get the same arrays and
    /// compare them cheaply.
    private func update(at now: Date) {
        guard let engine = store.engine else { return }
        let trains = engine.trains(at: now)
        let latest = engine.lineSummaries(at: now, trains: trains, starred: stars.names(.line))
        if latest != state.lines { state.lines = latest }
        var latestPlaced: [Int: [SpineTrain]] = [:]
        if let index = latest.firstIndex(where: { $0.name == chosenName }) ?? (latest.isEmpty ? nil : 0) {
            for line in latest[max(index - 1, 0)...min(index + 1, latest.count - 1)] {
                let diagram = store.diagrams[line.id]
                latestPlaced[line.id] = trains.compactMap { train in
                    diagram.place(of: train).map { SpineTrain(train: train, place: $0) }
                }
            }
        }
        if latestPlaced != state.placed { state.placed = latestPlaced }
        if state.workedOut != store.revision { state.workedOut = store.revision }
    }
}

/// Value-type line chooser for VoiceOver adjustable actions, replacing per-body closures.
private struct ChooseLine {
    @Binding var sceneName: String
    @Binding var persistedName: String
    @Binding var focusOnChosen: String?

    func callAsFunction(_ name: String) {
        sceneName = name
        persistedName = name
        focusOnChosen = name
    }
}

/// One line's page: its facts and its spine, scrolling up and down.
private struct LinePage: View {
    let lineID: Int
    let lineName: String
    let store: TimetableStore
    /// Service day instead of per-second `Date` so frequency and staleness only recalculate daily.
    let day: ServiceDate
    let state: LineDiagramState
    let current: Bool
    let neighbours: Neighbours
    @Binding var selection: Int?
    var focusedLine: AccessibilityFocusState<String?>.Binding
    let choose: ChooseLine
    @Environment(\.linePalette) private var palette
    @Environment(\.diagramTapCloses) private var tapCloses

    var body: some View {
        ScrollView {
            if let engine = store.engine {
                LineFacts(
                    name: lineName,
                    frequency: state.frequency(of: lineID, on: day, revision: store.revision, engine: engine),
                    staleSince: engine.timetable.staleSince(on: day), neighbours: neighbours,
                    focusedLine: focusedLine, choose: choose)
                LineSpine(
                    stations: store.diagrams[lineID].stations, timetable: engine.timetable,
                    color: palette.color(forLine: lineID),
                    trains: current ? state.placed[lineID] ?? [] : [], selection: $selection)
            }
        }
        .contentShape(.rect)
        .gesture(TapGesture().onEnded { selection = nil }, isEnabled: tapCloses)
    }
}

extension EnvironmentValues {
    /// True where a tap away from the trains and stations closes the open page: in the column,
    /// as a tap on the map closes the map's page. A sheet closes on such a tap by itself.
    @Entry fileprivate var diagramTapCloses = false
}

/// The lines before and after a line, in the order of the chips.
private struct Neighbours {
    let previous: String?
    let next: String?

    init(of chosen: LineSummary, in lines: [LineSummary]) {
        let index = lines.firstIndex { $0.id == chosen.id }
        previous = index.flatMap { $0 > lines.startIndex ? lines[$0 - 1].name : nil }
        next = index.flatMap { $0 + 1 < lines.endIndex ? lines[$0 + 1].name : nil }
    }
}

/// What the diagram's lines and trains are worked out again for: a new second, or a new
/// timetable.
private struct DiagramMoment: Equatable {
    let revision: Int
    /// The timeline's tick: it stays the same between ticks, however often the diagram draws.
    let tick: Date
}

/// A periodic schedule anchored to a fixed date that yields one fixed entry while paused.
private nonisolated struct PausablePeriodicSchedule: TimelineSchedule, Sendable {
    let start: Date
    let interval: TimeInterval
    let paused: Bool

    struct Entries: Sequence, IteratorProtocol, Sendable {
        var periodic: PeriodicTimelineSchedule.Entries?
        var single: Date?

        mutating func next() -> Date? {
            if let date = single {
                single = nil
                return date
            }
            return periodic?.next()
        }
    }

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        guard !paused else { return Entries(periodic: nil, single: start) }
        return Entries(
            periodic: PeriodicTimelineSchedule(from: start, by: interval).entries(from: startDate, mode: mode),
            single: nil)
    }
}

/// The chosen line's name, how often its trains leave, and the notes on what the diagram shows.
private struct LineFacts: View {
    let name: String
    let frequency: LineFrequency
    /// `Timetable.staleSince(on:)`, for the note on an old timetable.
    let staleSince: ServiceDate?
    /// The lines VoiceOver's swipe up and down on the name moves to, as a sideways swipe does.
    let neighbours: Neighbours
    /// VoiceOver's place on the names.
    var focusedLine: AccessibilityFocusState<String?>.Binding
    /// Chooses the line before or after, and moves VoiceOver to its name once its page shows.
    let choose: ChooseLine

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: name)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityAdjustableAction { direction in
                    let line: String? =
                        switch direction {
                        case .increment: neighbours.next
                        case .decrement: neighbours.previous
                        @unknown default: nil
                        }
                    if let line { choose(line) }
                }
                .accessibilityFocused(focusedLine, equals: name)
                .accessibilityIdentifier(A11yID.LineDiagram.page)
            FrequencyText(frequency: frequency)
            Text(.trainEstimated)
                .font(.footnote)
                .foregroundStyle(.secondary)
            StaleNote(since: staleSince)
            NoticesLink()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}

/// Where the pages are as they slide: the index of the page in view, and the fraction of the way
/// to the next one.
@Observable private final class PageProgress {
    var value: Double = 0
}

/// The chips of the lines. The row and its coloured highlight follow the pages as they slide.
private struct LineChips: View {
    let lines: [LineSummary]
    let chosen: Int?
    let progress: PageProgress
    @Binding var sceneChosenName: String
    @Binding var persistedChosenName: String
    @Environment(\.linePalette) private var palette
    /// Each chip's capsule in the row, by its index.
    @State private var capsules: [Int: CGRect] = [:]
    @State private var width: CGFloat = 0
    @State private var position = ScrollPosition()

    var body: some View {
        let at = min(max(progress.value, 0), Double(max(lines.count - 1, 0)))
        let lit = Int(at.rounded())
        // A plain stack: a timetable has about twenty lines, and the row follows the pages.
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(lines.enumerated(), id: \.element.id) { index, line in
                    LineChip(
                        index: index, line: line.id, name: line.name, isChosen: line.id == chosen, isLit: index == lit,
                        highlight: max(0, 1 - abs(at - Double(index))),
                        sceneChosenName: $sceneChosenName, persistedChosenName: $persistedChosenName,
                        capsules: $capsules
                    )
                }
            }
            .background(alignment: .topLeading) {
                if let shown = highlight(at: at) {
                    Capsule()
                        .fill(shown.color)
                        .frame(width: shown.frame.width, height: shown.frame.height)
                        .offset(x: shown.frame.minX, y: shown.frame.minY)
                        .accessibilityHidden(true)
                }
            }
            .coordinateSpace(.named(ChipRow.space))
            .padding(.horizontal)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .onChange(of: RowFollow(at: at, width: width, chips: capsules.count), initial: true) {
            follow(at)
        }
        .sensoryFeedback(.selection, trigger: chosen)
    }

    /// The highlight between the chips of the pages either side of `at`: its frame and its colour
    /// move from one to the other as the page does.
    private func highlight(at: Double) -> (frame: CGRect, color: Color)? {
        let lower = Int(at.rounded(.down))
        guard let from = capsules[lower], lines.indices.contains(lower) else { return nil }
        let upper = min(lower + 1, lines.count - 1)
        let to = capsules[upper] ?? from
        let fraction = at - Double(lower)
        let frame = CGRect(
            x: from.minX + (to.minX - from.minX) * fraction, y: from.minY,
            width: from.width + (to.width - from.width) * fraction, height: from.height)
        let color = palette.color(forLine: lines[lower].id).mix(with: palette.color(forLine: lines[upper].id), by: fraction)
        return (frame, color)
    }

    /// Scrolls the row so the highlight stays in the middle, as far as the row's ends allow.
    private func follow(_ at: Double) {
        let lower = Int(at.rounded(.down))
        guard width > 0, let from = capsules[lower], let last = capsules[capsules.count - 1] else { return }
        let to = capsules[min(lower + 1, capsules.count - 1)] ?? from
        let middle = from.midX + (to.midX - from.midX) * (at - Double(lower))
        // The row's padding of 16 points either side, as `padding(.horizontal)` gives it.
        let end = max(last.maxX + 32 - width, 0)
        position.scrollTo(x: min(max(middle + 16 - width / 2, 0), end))
    }
}

/// What the chip row scrolls again for: the pages moving, its width, or its chips laid out.
private struct RowFollow: Equatable {
    let at: Double
    let width: CGFloat
    let chips: Int
}

private enum ChipRow {
    nonisolated static let space = "lineChips"
}

private struct LineChip: View {
    let index: Int
    /// The line's index in the timetable, which picks its colour.
    let line: Int
    let name: String
    /// The chosen line, for VoiceOver.
    let isChosen: Bool
    /// True while the highlight is mostly on this chip: its name is then written to read on it.
    let isLit: Bool
    /// How much of the highlight is on this chip, from 0 to 1: its own grey fades as it comes.
    let highlight: Double
    @Binding var sceneChosenName: String
    @Binding var persistedChosenName: String
    @Binding var capsules: [Int: CGRect]
    @Environment(\.linePalette) private var palette
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        Button {
            sceneChosenName = name
            persistedChosenName = name
        } label: {
            HStack(spacing: 4) {
                if differentiateWithoutColor, isChosen {
                    Image(systemName: "checkmark")
                        .font(.caption.bold())
                        .accessibilityHidden(true)
                }
                Text(verbatim: name)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(
                isLit
                    ? AnyShapeStyle(ReadableText(background: palette.color(forLine: line)))
                    : AnyShapeStyle(Color.primary)
            )
            .background(Color.secondary.opacity(0.15 * (1 - highlight)), in: .capsule)
            .overlay {
                if differentiateWithoutColor, isChosen {
                    Capsule().stroke(.primary, lineWidth: 1.5)
                }
            }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(ChipRow.space))
            } action: {
                if capsules[index] != $0 { capsules[index] = $0 }
            }
            // The chip looks small; its tap area is the full 44 points high.
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier(A11yID.LineDiagram.chip)
    }
}
