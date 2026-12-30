import BegiaiKit
import SwiftUI

/// Isolated bottom overlay observing `previewClock.isExpanded` so opening or closing the
/// scrubber never re-evaluates `TrainsMap` or its track and station layers.
struct TimetableScrubberOverlay: View {
    let store: TimetableStore
    let trains: TrainsModel
    let previewClock: PreviewClock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if previewClock.isExpanded, store.state == .ready {
                TimetableScrubber(store: store, trains: trains, previewClock: previewClock)
                    .frame(maxWidth: 440)
                    .padding(.horizontal, 12)
                    .geometryGroup()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: previewClock.isExpanded)
    }
}

/// Floating Liquid Glass 24-hour rush-hour histogram with play/pause (30×), interactive
/// timeline playhead, and one-tap live reset.
struct TimetableScrubber: View {
    let store: TimetableStore
    let trains: TrainsModel
    let previewClock: PreviewClock
    @State private var histogram: TimetableHistogram?
    @Environment(\.timeSource) private var time
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct HistogramKey: Equatable {
        let revision: Int
        let day: ServiceDate
    }

    var body: some View {
        let displayDate = trains.now ?? previewClock.currentDate(base: time)
        let activeDay = previewClock.previewDay ?? ServiceDate(displayDate)
        let runningCount = trains.settled(for: store.revision).count
        let fraction = PreviewTimeRules.fraction(of: displayDate, on: activeDay)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))

        layout {
            ScrubberPlayControl(previewClock: previewClock)
                .layoutPriority(1)
            TimetableHistogramChart(
                histogram: histogram,
                fraction: fraction,
                displayDate: displayDate,
                activeDay: activeDay,
                runningCount: runningCount,
                previewClock: previewClock
            )
            ScrubberNowButton(previewClock: previewClock)
                .layoutPriority(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        // Solid at accessibility sizes so map colours behind glass never reduce legibility.
        .background(typeSize.isAccessibilitySize ? Color(.systemBackground) : .clear)
        .clipShape(shape)
        .glassEffect(in: shape)
        .onChange(of: HistogramKey(revision: store.revision, day: activeDay), initial: true) { _, key in
            histogram = store.engine?.histogram(on: key.day)
        }
    }
}

private struct ScrubberPlayControl: View {
    let previewClock: PreviewClock
    @Environment(\.timeSource) private var time

    var body: some View {
        HStack(spacing: 4) {
            Button {
                previewClock.togglePlay(base: time)
            } label: {
                Image(systemName: previewClock.isPlaying ? "pause.fill" : "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(previewClock.isPlaying ? Color.accentColor : Color.primary)
                    .frame(width: 36, height: 36)
                    .background(
                        previewClock.isPlaying ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.08),
                        in: .circle
                    )
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: previewClock.isPlaying)
            .accessibilityLabel(Text(previewClock.isPlaying ? .mapScrubberPause : .mapScrubberPlay))
            .accessibilityIdentifier(A11yID.Map.scrubberPlay)

            Text(verbatim: "30×")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(previewClock.isPlaying ? Color.accentColor : Color.quietText)
                .lineLimit(1)
                .layoutPriority(1)
                .accessibilityHidden(true)
        }
    }
}

private struct ScrubberNowButton: View {
    let previewClock: PreviewClock

    var body: some View {
        Button {
            previewClock.resetToLive()
        } label: {
            NowButtonLabel(isPreviewing: previewClock.isPreviewing)
        }
        .buttonStyle(.plain)
        .disabled(!previewClock.isPreviewing)
        .sensoryFeedback(.selection, trigger: previewClock.isPreviewing) { wasPreviewing, isPreviewing in
            wasPreviewing && !isPreviewing
        }
        .accessibilityLabel(Text(.mapScrubberNowLabel))
        .accessibilityIdentifier(A11yID.Map.scrubberNow)
    }
}

private struct NowButtonLabel: View {
    let isPreviewing: Bool
    @ScaledMetric(relativeTo: .footnote) private var dotSize = 6.0

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isPreviewing ? Color.white : Color.green.opacity(0.85))
                .frame(width: dotSize, height: dotSize)
                .accessibilityHidden(true)
            Text(.mapScrubberNow)
                .font(.footnote.weight(.semibold))
        }
        .foregroundStyle(isPreviewing ? Color.white : Color.quietText)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            isPreviewing ? Color.accentColor : Color.primary.opacity(0.06),
            in: .capsule
        )
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

private struct TimetableHistogramChart: View {
    let histogram: TimetableHistogram?
    let fraction: Double
    let displayDate: Date
    let activeDay: ServiceDate
    let runningCount: Int
    let previewClock: PreviewClock
    @State private var chartWidth: CGFloat = 0
    @State private var scrubbedHour: Int?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 2) {
            Canvas { context, size in
                drawHistogram(in: context, size: size)
            }
            .frame(height: 32)
            if !typeSize.isAccessibilitySize {
                HourAxisLabels()
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            chartWidth = $0
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    scrub(atX: value.location.x)
                }
                .onEnded { _ in
                    scrubbedHour = nil
                }
        )
        .sensoryFeedback(.selection, trigger: scrubbedHour) { previous, current in
            previous != nil && current != nil && previous != current
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(.mapScrubberTimelineLabel))
        .accessibilityValue(
            Text(
                .mapScrubberTimelineValue(
                    time: Vilnius.clockText(for: displayDate),
                    trains: String(localized: .mapStatusTrains(count: runningCount))
                )
            )
        )
        .accessibilityAdjustableAction { direction in
            step(direction: direction)
        }
        .accessibilityIdentifier(A11yID.Map.scrubberTimeline)
    }

    private func scrub(atX x: CGFloat) {
        guard chartWidth > 0 else { return }
        let target = PreviewTimeRules.date(forFraction: Double(x / chartWidth), on: activeDay)
        previewClock.scrub(to: target, on: activeDay)
        scrubbedHour = Vilnius.calendar.component(.hour, from: target)
    }

    private func step(direction: AccessibilityAdjustmentDirection) {
        let minutes =
            switch direction {
            case .increment: PreviewTimeRules.stepMinutes
            case .decrement: -PreviewTimeRules.stepMinutes
            @unknown default: 0
            }
        guard minutes != 0 else { return }
        let target = PreviewTimeRules.stepped(from: displayDate, minutes: minutes, on: activeDay)
        previewClock.scrub(to: target, on: activeDay)
        scrubbedHour = Vilnius.calendar.component(.hour, from: target)
    }

    private func drawHistogram(in context: GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let buckets = histogram?.buckets ?? []
        let count = buckets.count
        let peak = max(1, histogram?.maxCount ?? 1)
        let playheadX = CGFloat(fraction) * size.width
        let futureColor = Color.primary.opacity(colorScheme == .dark ? 0.32 : 0.24)
        let emptyColor = Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.12)

        if count > 0 {
            let slotWidth = size.width / CGFloat(count)
            let gap = min(1.5, slotWidth * 0.25)
            let barWidth = max(1, slotWidth - gap)
            let maxBarHeight = max(4, size.height - 5)

            for index in 0..<count {
                let x = CGFloat(index) * slotWidth + gap * 0.5
                let value = buckets[index]
                let ratio = CGFloat(value) / CGFloat(peak)
                let barHeight = value > 0 ? max(3, ratio * maxBarHeight) : 1.5
                let rect = CGRect(x: x, y: size.height - barHeight, width: barWidth, height: barHeight)
                let passed = (x + barWidth * 0.5) <= playheadX
                let color: Color =
                    if value == 0 {
                        emptyColor
                    } else if passed {
                        Color.accentColor.opacity(0.92)
                    } else {
                        futureColor
                    }
                context.fill(Path(roundedRect: rect, cornerRadius: barWidth * 0.5), with: .color(color))
            }
        }

        let clampedX = min(max(playheadX, 3.5), size.width - 3.5)
        let lineRect = CGRect(x: clampedX - 1, y: 2, width: 2, height: size.height - 2)
        context.fill(Path(roundedRect: lineRect, cornerRadius: 1), with: .color(Color.orange))
        let knobRect = CGRect(x: clampedX - 3.5, y: 0, width: 7, height: 7)
        context.fill(Path(ellipseIn: knobRect), with: .color(Color.orange))
    }
}

private struct HourAxisLabels: View {
    var body: some View {
        HStack {
            Text(verbatim: "00")
            Spacer(minLength: 0)
            Text(verbatim: "06")
            Spacer(minLength: 0)
            Text(verbatim: "12")
            Spacer(minLength: 0)
            Text(verbatim: "18")
            Spacer(minLength: 0)
            Text(verbatim: "24")
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.quietText)
        .lineLimit(1)
        .accessibilityHidden(true)
    }
}

#Preview {
    @Previewable @State var store = TimetableStore()
    @Previewable @State var trains = TrainsModel()
    @Previewable @State var clock = PreviewClock()
    TimetableScrubber(store: store, trains: trains, previewClock: clock)
        .padding()
        .task { await store.load(from: Bundle.main.bundleURL.appending(path: "timetable.json")) }
}
