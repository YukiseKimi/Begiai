import BegiaiKit
import SwiftUI

/// Always-visible floating HUD pill showing the live Vilnius clock and running train count.
/// Reads `trains.now` and `trains.settled(for:)` inside its own body so 1 Hz clock ticks
/// re-evaluate only this pill and never re-evaluate `TrainsMap` or `TracksLayer`.
struct MapStatusPill: View {
    let trains: TrainsModel
    let revision: Int

    var body: some View {
        if let now = trains.now {
            MapStatusPillLabel(
                timeText: Vilnius.clockText(for: now),
                runningCount: trains.settled(for: revision).count)
        }
    }
}

/// Pure visual capsule for the Vilnius clock and train count, separated from `TrainsModel`
/// so future interactions (such as a timetable scrubber) can wrap it cleanly as a button label.
struct MapStatusPillLabel: View {
    let timeText: String
    let runningCount: Int

    var body: some View {
        Sized(timeText: timeText, runningCount: runningCount)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private struct Sized: View {
        let timeText: String
        let runningCount: Int
        @ScaledMetric(relativeTo: .footnote) private var dotSize = 7.0
        @ScaledMetric(relativeTo: .title3) private var minHeight = 44.0

        var body: some View {
            HStack(spacing: 6) {
                Circle()
                    .fill(runningCount > 0 ? Color.green : Color.orange.opacity(0.8))
                    .frame(width: dotSize, height: dotSize)
                    .accessibilityHidden(true)
                Text(verbatim: timeText)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                Text(verbatim: "·")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.quietText)
                    .accessibilityHidden(true)
                Text(.mapStatusTrains(count: runningCount))
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14)
            .frame(minHeight: minHeight)
            .glassEffect(in: .capsule)
            .accessibilityElement(children: .combine)
            .accessibilityShowsLargeContentViewer {
                Label {
                    Text(
                        .mapStatusSummary(
                            time: timeText, trains: String(localized: .mapStatusTrains(count: runningCount))))
                } icon: {
                    Image(systemName: "clock")
                }
            }
            .accessibilityIdentifier(A11yID.Map.statusPill)
        }
    }
}

#Preview {
    VStack(spacing: 12) {
        MapStatusPillLabel(timeText: "17:55", runningCount: 24)
        MapStatusPillLabel(timeText: "02:15", runningCount: 0)
    }
    .padding()
}
