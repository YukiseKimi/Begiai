import SwiftUI

struct RunningHeader: View {
    let count: Int

    var body: some View {
        // One line when it fits; at large text sizes “Scheduled” goes under the count, not over it.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                Text(.mapRunningNow(count: count))
                    .contentTransition(.numericText())
                    .accessibilityIdentifier(A11yID.Map.runningCount)
                    .accessibilityValue(Text(verbatim: String(count)))
                Text(verbatim: "·")
                    .accessibilityHidden(true)
                Label {
                    Text(.mapScheduled)
                } icon: {
                    Image(systemName: "calendar.badge.clock")
                        .symbolRenderingMode(.monochrome)
                        .imageScale(.small)
                }
                .foregroundStyle(.quietText)
            }
            // Each line keeps the height it needs to wrap.
            VStack(spacing: 2) {
                Text(.mapRunningNow(count: count))
                    .contentTransition(.numericText())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(A11yID.Map.runningCount)
                    .accessibilityValue(Text(verbatim: String(count)))
                Label {
                    Text(.mapScheduled)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "calendar.badge.clock")
                        .symbolRenderingMode(.monochrome)
                        .imageScale(.small)
                }
                .foregroundStyle(.quietText)
            }
            .multilineTextAlignment(.center)
        }
        .font(.subheadline.weight(.semibold))
    }
}

#Preview {
    RunningHeader(count: 27)
}
