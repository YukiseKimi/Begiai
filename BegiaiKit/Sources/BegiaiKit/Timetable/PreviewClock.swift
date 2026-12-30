import Foundation
import Observation

/// Holds the map's timetable preview clock state (live, scrubbed/paused, or playing at 30×)
/// and whether the floating 24-hour scrubber overlay is expanded.
@MainActor
@Observable
public final class PreviewClock {
    public enum RunKind: Equatable, Sendable {
        case live
        case paused
        case playing
    }

    public private(set) var runKind: RunKind = .live
    /// The scrubbed/paused target timestamp, or the anchor timestamp where 30× playback began.
    public private(set) var previewDate: Date?
    /// Wall-clock instant when 30× playback began; nil outside `.playing`.
    public private(set) var playbackBegan: Date?
    /// Active Vilnius service day locked when previewing so DST boundary scrubs never jump days.
    public private(set) var previewDay: ServiceDate?
    public var isExpanded = false

    public var isPreviewing: Bool { runKind != .live }
    public var isPlaying: Bool { runKind == .playing }

    public init() {}

    public func activeDay(base: any TimeSource) -> ServiceDate {
        previewDay ?? ServiceDate(base.now)
    }

    public func currentDate(base: any TimeSource, realNow: Date = Date()) -> Date {
        switch runKind {
        case .live:
            return base.now
        case .paused:
            return previewDate ?? base.now
        case .playing:
            guard let anchor = previewDate, let began = playbackBegan else { return base.now }
            let day = previewDay ?? ServiceDate(anchor)
            let elapsed = max(0, realNow.timeIntervalSince(began))
            return PreviewTimeRules.advanced(from: anchor, elapsedRealSeconds: elapsed, on: day)
        }
    }

    public func scrub(to date: Date, on day: ServiceDate? = nil) {
        let targetDay = day ?? previewDay ?? ServiceDate(date)
        if previewDay != targetDay { previewDay = targetDay }
        if runKind != .paused {
            runKind = .paused
            if playbackBegan != nil { playbackBegan = nil }
        }
        if previewDate != date { previewDate = date }
    }

    public func togglePlay(base: any TimeSource, realNow: Date = Date()) {
        if runKind == .playing {
            let current = currentDate(base: base, realNow: realNow)
            runKind = .paused
            previewDate = current
            playbackBegan = nil
        } else {
            let anchor = currentDate(base: base, realNow: realNow)
            if previewDay == nil { previewDay = ServiceDate(anchor) }
            runKind = .playing
            previewDate = anchor
            playbackBegan = realNow
        }
    }

    public func resetToLive() {
        if runKind != .live { runKind = .live }
        if previewDate != nil { previewDate = nil }
        if playbackBegan != nil { playbackBegan = nil }
        if previewDay != nil { previewDay = nil }
    }

    public func activeTimeSource(wrapping base: any TimeSource, realNow: Date = Date()) -> any TimeSource {
        switch runKind {
        case .live:
            return base
        case .paused:
            return PinnedPreviewTimeSource(now: previewDate ?? base.now)
        case .playing:
            let anchor = previewDate ?? base.now
            let began = playbackBegan ?? realNow
            let day = previewDay ?? ServiceDate(anchor)
            return PlayingPreviewTimeSource(anchor: anchor, began: began, day: day)
        }
    }
}

private struct PinnedPreviewTimeSource: TimeSource {
    let now: Date
    var isPinned: Bool { true }
}

private struct PlayingPreviewTimeSource: TimeSource {
    let anchor: Date
    let began: Date
    let day: ServiceDate

    var isPinned: Bool { false }

    var now: Date {
        PreviewTimeRules.advanced(
            from: anchor,
            elapsedRealSeconds: max(0, Date().timeIntervalSince(began)),
            on: day
        )
    }
}
