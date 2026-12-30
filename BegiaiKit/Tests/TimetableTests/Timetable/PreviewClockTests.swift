import BegiaiKit
import BegiaiKitTestSupport
import Foundation
import Testing

@Suite("Preview clock state machine", .sealed, .timeLimit(.minutes(1)))
@MainActor
struct PreviewClockTests {
    private struct FixedTime: TimeSource {
        let now: Date
        var isPinned: Bool { true }
    }

    let tuesday = ServiceDate(year: 2026, month: 11, day: 17)

    @Test func startsLiveAndPassesThroughBaseTimeSource() {
        let baseNow = tuesday.midnight.addingTimeInterval(17 * 3600 + 55 * 60)
        let base = FixedTime(now: baseNow)
        let clock = PreviewClock()

        #expect(clock.runKind == .live)
        #expect(!clock.isPreviewing)
        #expect(!clock.isPlaying)
        #expect(clock.activeDay(base: base) == tuesday)
        #expect(clock.currentDate(base: base) == baseNow)
        #expect(clock.activeTimeSource(wrapping: base).now == baseNow)
    }

    @Test func scrubEntersPausedModePinsTimeSourceAndLocksDay() {
        let baseNow = tuesday.midnight.addingTimeInterval(17 * 3600 + 55 * 60)
        let base = FixedTime(now: baseNow)
        let target = tuesday.midnight.addingTimeInterval(8 * 3600 + 30 * 60)
        let clock = PreviewClock()

        clock.scrub(to: target, on: tuesday)

        #expect(clock.runKind == .paused)
        #expect(clock.isPreviewing)
        #expect(!clock.isPlaying)
        #expect(clock.previewDay == tuesday)
        #expect(clock.currentDate(base: base) == target)

        let source = clock.activeTimeSource(wrapping: base)
        #expect(source.isPinned)
        #expect(source.now == target)
    }

    @Test func togglePlayAdvancesAtThirtyXAndPausesAtCurrentSimulatedTime() {
        let baseNow = tuesday.midnight.addingTimeInterval(8 * 3600)
        let base = FixedTime(now: baseNow)
        let wallStart = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = PreviewClock()

        clock.togglePlay(base: base, realNow: wallStart)
        #expect(clock.runKind == .playing)
        #expect(clock.isPreviewing)
        #expect(clock.isPlaying)
        #expect(!clock.activeTimeSource(wrapping: base, realNow: wallStart).isPinned)

        // 20 real seconds at 30x = 10 simulated minutes -> 08:10.
        let tenMinutesLater = baseNow.addingTimeInterval(10 * 60)
        let wallAfter20s = wallStart.addingTimeInterval(20)
        #expect(clock.currentDate(base: base, realNow: wallAfter20s) == tenMinutesLater)

        // Pausing captures the simulated timestamp so later wall-clock advances hold steady.
        clock.togglePlay(base: base, realNow: wallAfter20s)
        #expect(clock.runKind == .paused)
        #expect(clock.playbackBegan == nil)
        #expect(clock.currentDate(base: base, realNow: wallAfter20s.addingTimeInterval(600)) == tenMinutesLater)
    }

    @Test func scrubInterruptsPlaybackAndResetReturnsToLive() {
        let baseNow = tuesday.midnight.addingTimeInterval(12 * 3600)
        let base = FixedTime(now: baseNow)
        let wallStart = Date(timeIntervalSince1970: 1_800_000_000)
        let scrubbed = tuesday.midnight.addingTimeInterval(19 * 3600 + 15 * 60)
        let clock = PreviewClock()

        clock.togglePlay(base: base, realNow: wallStart)
        clock.scrub(to: scrubbed, on: tuesday)
        #expect(clock.runKind == .paused)
        #expect(clock.playbackBegan == nil)
        #expect(clock.currentDate(base: base) == scrubbed)

        clock.resetToLive()
        #expect(clock.runKind == .live)
        #expect(!clock.isPreviewing)
        #expect(clock.previewDate == nil)
        #expect(clock.previewDay == nil)
        #expect(clock.currentDate(base: base) == baseNow)
    }

    @Test func playbackOnFallBackEarlyMorningDoesNotJumpAcrossDay() {
        let fallBack = ServiceDate(year: 2026, month: 10, day: 25)
        let earlyMorning = fallBack.midnight.addingTimeInterval(30 * 60)  // 00:30+03:00
        let base = FixedTime(now: earlyMorning)
        let wallStart = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = PreviewClock()

        clock.togglePlay(base: base, realNow: wallStart)
        // 10 real seconds at 30x = 5 simulated minutes -> 00:35+03:00 on the same fall-back day.
        let result = clock.currentDate(base: base, realNow: wallStart.addingTimeInterval(10))
        #expect(result == fallBack.midnight.addingTimeInterval(35 * 60))
        #expect(ServiceDate(result) == fallBack)
    }
}
