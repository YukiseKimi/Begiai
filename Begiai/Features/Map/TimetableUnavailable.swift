import BegiaiKit
import SwiftUI

/// What a tab shows while the timetable loads, or when it failed: the same words on each tab,
/// so no tab spins for ever.
struct TimetableUnavailable: View {
    let state: TimetableStore.State
    var onRetry: (@MainActor () async -> Void)?

    var body: some View {
        switch state {
        case .loading:
            ProgressView {
                Text(.timetableLoading)
            }
        case .failed:
            ContentUnavailableView {
                Label {
                    Text(.mapLoadFailed)
                        .accessibilityIdentifier(A11yID.Timetable.failed)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                        .symbolRenderingMode(.hierarchical)
                }
            } description: {
                Text(.mapLoadFailedDetail)
            } actions: {
                if let onRetry {
                    Button {
                        Task { await onRetry() }
                    } label: {
                        Text(.timetableRetry)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        case .ready:
            EmptyView()
        }
    }
}

#Preview {
    TimetableUnavailable(state: .failed("No file")) {}
}
