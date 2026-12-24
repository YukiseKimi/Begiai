import BegiaiKit
import SwiftUI

/// How a page in the panel or a sheet goes away: back to the line list, or the sheet closes.
enum PageExit {
    case back
    case close
}

/// What a page's Back or Close button does: clear the open page, or dismiss the sheet that
/// shows it, with the sheet's own dismiss action. A sheet's content closes with dismiss and
/// leaves the state that presents it alone.
enum PageClose {
    case selection(Binding<PageSelection?>)
    case station(Binding<Int?>)
    case dismiss(DismissAction)
}

extension EnvironmentValues {
    /// How the open page closes, which its Back or Close button reads: the binding that
    /// opened it, or the dismiss action of the sheet that shows it.
    @Entry var pageClose: PageClose?
}

/// Opens a train on the Map tab: its page, and the map following it at the zoom it has.
/// Owned once by `RootView` as an `@Observable` instance so redraws never re-inject closures
/// into the environment.
@Observable
final class TrainMapRouter {
    @ObservationIgnored var openTrain: ((TrainState.ID) -> Void)?

    func open(_ train: TrainState.ID) {
        openTrain?(train)
    }
}

/// Value-type Follow control passed to `TrainPage`, replacing per-tick `Binding(get:set:)` closures.
struct FollowControl {
    let state: FollowState
    let train: TrainState
    let timeline: TrainTimeline
    let tripID: String
    let lineName: String
    let colour: Int
    let follower: TrainFollower
    let time: any TimeSource
    @Binding var following: TrainState.ID?

    func tap() {
        let next = state.tapped
        following = next == .following ? train.id : nil
        switch next {
        case .off:
            follower.unfollow()
        case .following where !follower.isFollowing(trip: tripID, day: train.day):
            follower.follow(
                FollowedTrain(
                    timeline: timeline, trip: tripID, day: train.day, line: lineName,
                    colour: colour, shift: Date.now.timeIntervalSince(time.now)))
        case .following, .released:
            break
        }
    }
}

/// What the fixed top of a train's page shows: its heading, and where the train is now.
struct TrainHeading: Equatable {
    /// When the train leaves its first station, as a clock time.
    let time: String
    let origin: String
    let destination: String
    let place: TrainPlace?
}

extension TrainHeading {
    init(timeline: TrainTimeline, now: Date) {
        time = timeline.firstDeparture.vilniusTime
        origin = timeline.origin
        destination = timeline.destination
        place = TrainPlace(timeline: timeline, now: now)
    }
}

/// The stop the train stands at, or runs to next, with its clock time there and the minutes
/// from now to it.
struct TrainPlace: Equatable {
    /// True while the train stands at the stop; false while it runs to it.
    let standing: Bool
    let station: String
    /// The stop's station, by its index in the timetable.
    let stationIndex: Int
    let time: String
    let minutes: Int
}

extension TrainPlace {
    /// Nil once the train has no stop ahead.
    init?(timeline: TrainTimeline, now: Date) {
        let stop: TrainTimeline.Stop
        let time: Date
        if let standingAt = timeline.standingAt {
            stop = timeline.stops[standingAt]
            time = stop.departure
        } else if let nextStop = timeline.nextStop {
            stop = timeline.stops[nextStop]
            time = stop.arrival
        } else {
            return nil
        }
        standing = timeline.standingAt != nil
        station = stop.station
        stationIndex = stop.stationIndex
        self.time = time.vilniusTime
        minutes = time.minutes(after: now)
    }
}

/// The fixed top of a train's page: its controls, and where the train goes and is now. The
/// facts that stay the same (estimated, notices) scroll with the stops, in `StopList`, and at
/// the accessibility text sizes `TrainFacts` does too.
struct TrainPage: View {
    /// Nil once the train is gone.
    let heading: TrainHeading?
    let color: Color
    /// Nil where nothing can follow the train: the page then shows no Follow button.
    var followControl: FollowControl?
    var exit = PageExit.back
    /// Where the place line opens its station's board, so the station of a train is one tap
    /// away, also where trains cover its marker on the map: the panel's own page, or a page in
    /// place in the Line Diagram's sheet, so the sheet stays up.
    @Binding var stationPage: PageSelection?
    /// The facts fill the panel at the accessibility text sizes, so there they are the first
    /// row of `StopList` and scroll away with the stops.
    var factsScroll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                PageExitButton(exit: exit)
                    .accessibilityIdentifier(A11yID.Train.back)
                Spacer()
                if heading != nil, let followControl {
                    FollowButton(control: followControl, color: color)
                        .accessibilityIdentifier(A11yID.Train.follow)
                }
            }
            // The page's controls stop growing at the first accessibility size, so at the largest
            // sizes they leave the panel to where the train goes and where it is.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            // At the largest text sizes “Lines” and “Follow” do not fit side by side and were cut
            // to “Li…” and “F…”: there the buttons show their symbols, and VoiceOver still reads
            // their names.
            .labelStyle(IconOnlyAtLargeSizes())
            if let heading {
                if !factsScroll {
                    TrainFacts(
                        heading: heading, color: color, followed: followControl?.state.isFollowed == true, stationPage: $stationPage)
                }
            } else {
                Text(.trainGone)
                    .foregroundStyle(.quietText)
            }
        }
        .padding(.horizontal)
    }
}

/// Where the train goes and where it is now, beside its line's colour.
struct TrainFacts: View {
    let heading: TrainHeading
    let color: Color
    /// The rider follows the train, so the page says when the Lock Screen can't show it.
    let followed: Bool
    @Binding var stationPage: PageSelection?
    @Environment(TrainFollower.self) private var follower

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            // The line's colour beside the title ties the page to the train on the map.
            Capsule()
                .fill(color)
                .frame(width: 5)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                TrainTitle(time: heading.time, origin: heading.origin, destination: heading.destination)
                if let place = heading.place {
                    PlaceLink(
                        standing: place.standing, station: place.station, stationIndex: place.stationIndex,
                        time: place.time, minutes: place.minutes, stationPage: $stationPage)
                }
                ScheduledBadge()
                if followed, follower.lockScreenUnavailable {
                    LockScreenUnavailableNote()
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Shown when the rider follows a train while Live Activities are off, with a link to Settings.
private struct LockScreenUnavailableNote: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label {
                Text(.trainLockScreenUnavailable)
            } icon: {
                Image(systemName: "bell.slash")
                    .accessibilityHidden(true)
            }
            .labelStyle(FactLabelStyle())
            .font(.footnote)
            .foregroundStyle(.quietText)
            Button {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            } label: {
                Text(.locationOpenSettings)
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
        }
        .padding(.top, 2)
    }
}

/// “17:26 Vilnius → Kaunas”, the page's heading.
private struct TrainTitle: View {
    let time: String
    let origin: String
    let destination: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Text(.trainTitle(time: time, origin: origin, destination: destination))
            .font(.headline)
            // Three lines hold a title up to the largest sizes, where it may need more.
            .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(A11yID.Train.title)
    }
}

/// Follow; Following while the map keeps the train in the middle; Show train once the map was
/// moved away from the followed train, which the Lock Screen still shows.
private struct FollowButton: View {
    let control: FollowControl
    let color: Color
    /// Says whether the followed train's Live Activity shows.
    @Environment(TrainFollower.self) private var follower

    private var state: FollowState { control.state }

    var body: some View {
        Button(action: control.tap) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol)
                    .contentTransition(.symbolEffect(.replace))
            }
            // The capsule takes the colour; the words and the arrow take a colour that reads on it.
            .foregroundStyle(state.isFollowed ? AnyShapeStyle(LineLabelStyle(line: color)) : AnyShapeStyle(.primary))
        }
        .buttonStyle(.bordered)
        // The line's colour while the train is followed, also once the map was moved away.
        .tint(state.isFollowed ? color : .secondary)
        .sensoryFeedback(trigger: state) { _, state in
            switch state {
            case .following: .start
            case .off: .stop
            // A drag on the map lets the train go, and the drag is feedback enough.
            case .released: nil
            }
        }
        .accessibilityValue(
            (state.isFollowed || follower.followed == nil) && follower.onLockScreen ? Text(.trainOnLockScreen) : Text(verbatim: "")
        )
        .accessibilityShowsLargeContentViewer {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol)
            }
        }
    }

    /// As in Maps: filled while the map keeps the train in the middle, an outline when not.
    /// Show train has the arrow in a viewfinder, so its shape tells it from Follow also at the
    /// largest text sizes, where the button shows only its symbol.
    private var symbol: String {
        switch state {
        case .off: "location"
        case .following: "location.fill"
        case .released: "location.viewfinder"
        }
    }

    private var title: LocalizedStringResource {
        switch state {
        case .off: .trainFollow
        case .following: .trainFollowing
        case .released: .trainShowTrain
        }
    }
}

/// “● At Kaišiadorys, leaves at 18:02 · in 3 min”, or the next stop while the train runs:
/// the place, the clock time and the time from now, as a Japanese train page gives them. It
/// is a link to the board of its station.
private struct PlaceLink: View {
    let standing: Bool
    let station: String
    let stationIndex: Int
    let time: String
    /// The minutes from now to `time`.
    let minutes: Int
    @Binding var stationPage: PageSelection?

    var body: some View {
        Button {
            stationPage = .station(stationIndex)
        } label: {
            HStack(spacing: 4) {
                Place(
                    symbol: standing ? "smallcircle.filled.circle" : "arrow.right.circle",
                    text: Text(standing ? .trainAt(station: station, time: time) : .trainNext(station: station, time: time)),
                    minutes: minutes)
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.quietText)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityInputLabels([Text(verbatim: station)])
        .accessibilityHint(Text(.boardStationHint))
        .accessibilityIdentifier(A11yID.Train.now)
    }
}

private struct Place: View {
    let symbol: String
    let text: Text
    let minutes: Int

    var body: some View {
        Label {
            let wait = Text(.trainIn(minutes: minutes)).foregroundStyle(.quietText)
            // One line when it fits; at large text sizes the time from now goes under the place.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    text
                    wait
                }
                VStack(alignment: .leading, spacing: 2) {
                    text
                    wait
                }
            }
        } icon: {
            Image(systemName: symbol)
                .contentTransition(.symbolEffect(.replace))
        }
        .labelStyle(FactLabelStyle())
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The symbol beside the words, the same in the page's fixed top and in a list row, where the
/// system's style tints the symbol and wraps the words under it.
private struct FactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}

/// Says on every train page that the train is drawn from the timetable, as Japan Rail Atlas
/// does on its train cards. Symbol and word, so it does not rest on colour.
private struct ScheduledBadge: View {
    var body: some View {
        Label {
            Text(.mapScheduled)
        } icon: {
            Image(systemName: "calendar.badge.clock")
                .symbolRenderingMode(.monochrome)
        }
        .labelStyle(FactLabelStyle())
        .font(.footnote.bold())
        .foregroundStyle(.quietText)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(.secondary.opacity(0.15), in: .capsule)
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(A11yID.Train.source)
    }
}

/// A label with its title and symbol, or only its symbol at the accessibility text sizes.
struct IconOnlyAtLargeSizes: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Styled(configuration: configuration)
    }

    private struct Styled: View {
        let configuration: LabelStyleConfiguration
        @Environment(\.dynamicTypeSize) private var typeSize

        var body: some View {
            // Two label styles are two types, so no one modifier takes either: a branch it is.
            // A label keeps no state that the switch at the accessibility sizes could lose.
            if typeSize.isAccessibilitySize {
                Label(configuration).labelStyle(.iconOnly)
            } else {
                Label(configuration).labelStyle(.titleAndIcon)
            }
        }
    }
}

/// “< Lines” in the panel; the system Close button in a sheet, where Back would mean a step back.
struct PageExitButton: View {
    let exit: PageExit
    @Environment(\.pageClose) private var close

    var body: some View {
        switch exit {
        case .back:
            Button(.trainBack, systemImage: "chevron.left", action: perform)
                .accessibilityShowsLargeContentViewer {
                    Label {
                        Text(.trainBack)
                    } icon: {
                        Image(systemName: "chevron.left")
                    }
                }
        case .close:
            Button(role: .close, action: perform)
                .buttonStyle(.glass)
                .labelStyle(.iconOnly)
                .accessibilityShowsLargeContentViewer()
        }
    }

    private func perform() {
        switch close {
        case .selection(let selection): selection.wrappedValue = nil
        case .station(let station): station.wrappedValue = nil
        case .dismiss(let dismiss): dismiss()
        // Each place that shows a page sets how it closes; a page that forgets would have a
        // Back button that does nothing, so a debug build stops here.
        case nil: assertionFailure("A page's exit button has no pageClose in its environment")
        }
    }
}

/// A train's stops, under the facts that stay the same; it opens on where the train is.
struct StopList: View {
    /// The train: the list scrolls to where it is once for each train, not each second as the
    /// train moves on.
    let train: TrainState.ID
    let stops: [TrainTimeline.Stop]
    /// The stop the train stands at.
    let standingAt: Int?
    /// The stop the train runs to next.
    let nextStop: Int?
    /// How far the train has come toward `nextStop`.
    let progressToNext: Double
    let color: Color
    /// Where the train goes and is now, as the first row; nil while the page's fixed top shows it.
    let heading: TrainHeading?
    let followed: Bool
    @Binding var stationPage: PageSelection?

    private static let factsID = "facts"

    /// The stop to show first: the one before the train's, so that the page opens on where the train is.
    private var opening: Int? {
        (standingAt ?? nextStop).map { max($0 - 1, 0) }
    }

    var body: some View {
        let lines = stops.map { stop in
            StopLine(
                stop: stop, color: color, here: stop.id == standingAt, next: stop.id == nextStop && standingAt == nil,
                progress: stop.id == nextStop ? progressToNext : nil)
        }
        ScrollViewReader { proxy in
            if let heading {
                // A stack, not a list: a list makes its rows anew when the text size changes,
                // and the accessibility audit, which changes it, then reports text that it
                // can't find again as text that doesn't grow. A train has few stops to hold.
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        TrainFacts(heading: heading, color: color, followed: followed, stationPage: $stationPage)
                            .id(Self.factsID)
                        TimetableNote()
                        ForEach(lines) { line in
                            Divider()
                            StopRow(line: line, stationPage: $stationPage)
                        }
                    }
                    .padding(.horizontal)
                }
                // The Duo's column gives its lists margins; the stack has its own already.
                .contentMargins(.horizontal, 0, for: .scrollContent)
                .task(id: train) {
                    // The facts say where the train is, so each train opens on them.
                    proxy.scrollTo(Self.factsID, anchor: .top)
                }
            } else {
                List {
                    // Above the first stop: it scrolls away with the stops, so they have room.
                    TimetableNote()
                        .listRowBackground(Color.clear)
                    ForEach(lines) { line in
                        StopRow(line: line, stationPage: $stationPage)
                            .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .task(id: train) {
                    if let opening, opening > 0 { proxy.scrollTo(opening, anchor: .top) }
                }
            }
        }
    }
}

/// The facts that stay the same: the page is estimated from the timetable, and where to find notices.
private struct TimetableNote: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(.trainEstimated)
                .font(.footnote)
                .foregroundStyle(.quietText)
            NoticesLink()
                .labelStyle(FactLabelStyle())
        }
    }
}

/// One stop as its row shows it: the stop, its line's colour, and where the train is.
private struct StopLine: Identifiable, Equatable {
    let stop: TrainTimeline.Stop
    let color: Color
    /// The train stands at this stop.
    let here: Bool
    /// The train runs to this stop next.
    let next: Bool
    /// How far the train has come toward this stop, while it runs to it.
    let progress: Double?

    var id: Int { stop.id }
}

private struct StopRow: View {
    let line: StopLine
    @Binding var stationPage: PageSelection?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stop = line.stop
        Button {
            stationPage = .station(stop.stationIndex)
        } label: {
            HStack(spacing: 12) {
                StopMark(color: line.color, passed: stop.passed, progress: line.progress)
                // Side by side at the largest sizes, the time left the name so little room that it
                // broke mid-word: there the time goes under the name.
                let layout =
                    typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Text(verbatim: stop.station)
                        .foregroundStyle(stop.passed ? .quietText : .primary)
                        .fontWeight(line.here || line.next ? .semibold : nil)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: (stop.id == 0 ? stop.departure : stop.arrival).vilniusTime)
                        .monospacedDigit()
                        .foregroundStyle(.quietText)
                }
            }
            // The row takes the height of its tallest part, and the stop mark stretches to it.
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        // The dot and the grey say where the train is; VoiceOver says it in words.
        .accessibilityValue(state.map { Text($0) } ?? Text(verbatim: ""))
        .accessibilityInputLabels([Text(verbatim: stop.station)])
        .accessibilityHint(Text(.boardStationHint))
        .accessibilityIdentifier(A11yID.Train.stop)
    }

    private var state: LocalizedStringResource? {
        if line.here { return .trainStopHere }
        if line.next { return .trainStopNext }
        if line.stop.passed { return .trainStopPassed }
        return nil
    }
}

private struct StopMark: View {
    let color: Color
    let passed: Bool
    let progress: Double?

    var body: some View {
        ZStack(alignment: .center) {
            Rectangle()
                .fill(passed ? color.opacity(0.35) : color)
                .frame(width: 4)
            Circle()
                .fill(passed ? AnyShapeStyle(color) : AnyShapeStyle(.background))
                .strokeBorder(color, lineWidth: 3)
                .frame(width: 14, height: 14)
            if let progress, progress > 0 {
                StopProgressLayout(progress: progress) {
                    Circle()
                        .fill(color)
                        .frame(width: 10, height: 10)
                }
            }
        }
        // At least 44 points tall, and as tall as the row at large text sizes, so the line
        // runs on from row to row unbroken.
        .frame(width: 16)
        .frame(minHeight: 44, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

/// Places the between-stops progress dot proportionally along the row without `GeometryReader`.
private struct StopProgressLayout: Layout {
    let progress: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let centre = bounds.height / 2
        let y = bounds.minY + centre * progress
        for subview in subviews {
            subview.place(at: CGPoint(x: bounds.midX, y: y), anchor: .center, proposal: .unspecified)
        }
    }
}

#Preview {
    TrainPage(heading: nil, color: .blue, stationPage: .constant(nil))
}
