import BegiaiKit
import SwiftUI

/// Always-visible floating HUD pill showing the Vilnius clock and running train count.
/// Tapping toggles the 24-hour timetable scrubber. Reads `trains.now`, `trains.settled(for:)`,
/// and `previewClock` inside its own body so ticks and scrubber state changes never re-evaluate
/// `TrainsMap` or `TracksLayer`.
struct MapStatusPill: View {
    let trains: TrainsModel
    let revision: Int
    let previewClock: PreviewClock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let now = trains.now {
            let timeText = Vilnius.clockText(for: now)
            let runningCount = trains.settled(for: revision).count

            Button {
                withAnimation(reduceMotion ? nil : .snappy) {
                    previewClock.isExpanded.toggle()
                }
            } label: {
                MapStatusPillLabel(
                    timeText: timeText,
                    runningCount: runningCount,
                    isExpanded: previewClock.isExpanded,
                    runKind: previewClock.runKind
                )
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: previewClock.isExpanded)
            .accessibilityLabel(
                Text(
                    .mapStatusSummary(
                        time: timeText,
                        trains: String(localized: .mapStatusTrains(count: runningCount))
                    )
                )
            )
            .accessibilityValue(previewClock.runKind.accessibilityStatus.map { Text($0) } ?? Text(verbatim: ""))
            .accessibilityHint(Text(previewClock.isExpanded ? .mapScrubberHideHint : .mapScrubberShowHint))
            .accessibilityShowsLargeContentViewer {
                Label {
                    Text(
                        .mapStatusSummary(
                            time: timeText,
                            trains: String(localized: .mapStatusTrains(count: runningCount))
                        )
                    )
                } icon: {
                    Image(systemName: "clock")
                }
            }
            .accessibilityIdentifier(A11yID.Map.statusPill)
        }
    }
}

/// Pure visual capsule for the Vilnius clock and train count, wrapped by `MapStatusPill` as a button label.
/// Switches to an icon-only capsule at accessibility text sizes (matching `IconOnlyAtLargeSizes`) so the
/// HUD never clips or crowds the map while Large Content Viewer and VoiceOver keep the full summary.
struct MapStatusPillLabel: View {
    let timeText: String
    let runningCount: Int
    var isExpanded = false
    var runKind: PreviewClock.RunKind = .live

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            CompactPill(isExpanded: isExpanded, runKind: runKind, runningCount: runningCount)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        } else {
            FullPill(
                timeText: timeText, runningCount: runningCount, isExpanded: isExpanded, runKind: runKind
            )
        }
    }

    private struct CompactPill: View {
        let isExpanded: Bool
        let runKind: PreviewClock.RunKind
        let runningCount: Int
        @ScaledMetric(relativeTo: .footnote) private var dotSize = 7.0
        @ScaledMetric(relativeTo: .title3) private var minHeight = 44.0

        private var dotColor: Color {
            switch runKind {
            case .live: runningCount > 0 ? Color.green : Color.orange.opacity(0.8)
            case .paused, .playing: Color.orange
            }
        }

        private var symbolName: String {
            switch runKind {
            case .live: "clock"
            case .paused: "clock.arrow.trianglehead.counterclockwise.rotate.90"
            case .playing: "play.fill"
            }
        }

        var body: some View {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: dotSize, height: dotSize)
                Image(systemName: symbolName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(runKind == .live ? Color.primary : Color.orange)
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: minHeight)
            .background(Color(.systemBackground), in: .capsule)
            .glassEffect(in: .capsule)
            .accessibilityHidden(true)
        }
    }

    private struct FullPill: View {
        let timeText: String
        let runningCount: Int
        let isExpanded: Bool
        let runKind: PreviewClock.RunKind
        @ScaledMetric(relativeTo: .footnote) private var dotSize = 7.0
        @ScaledMetric(relativeTo: .title3) private var minHeight = 44.0

        private var dotColor: Color {
            switch runKind {
            case .live: runningCount > 0 ? Color.green : Color.orange.opacity(0.8)
            case .paused, .playing: Color.orange
            }
        }

        var body: some View {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: dotSize, height: dotSize)
                    .accessibilityHidden(true)
                switch runKind {
                case .live:
                    EmptyView()
                case .paused:
                    Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.orange)
                        .accessibilityHidden(true)
                case .playing:
                    Text(verbatim: "30×")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color.orange)
                        .accessibilityHidden(true)
                }
                Text(verbatim: timeText)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                Text(verbatim: "·")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityHidden(true)
                Text(.mapStatusTrains(count: runningCount))
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14)
            .frame(minHeight: minHeight)
            .glassEffect(in: .capsule)
        }
    }
}

#Preview {
    VStack(spacing: 12) {
        MapStatusPillLabel(timeText: "17:55", runningCount: 24)
        MapStatusPillLabel(timeText: "08:30", runningCount: 19, isExpanded: true, runKind: .paused)
        MapStatusPillLabel(timeText: "12:15", runningCount: 14, isExpanded: true, runKind: .playing)
        MapStatusPillLabel(timeText: "02:15", runningCount: 0)
    }
    .padding()
}

extension PreviewClock.RunKind {
    fileprivate var accessibilityStatus: LocalizedStringResource? {
        switch self {
        case .live: nil
        case .paused: .mapScrubberPreviewValue
        case .playing: .mapScrubberPlayingValue
        }
    }
}
