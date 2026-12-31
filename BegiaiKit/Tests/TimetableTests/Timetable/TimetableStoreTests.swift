import BegiaiKit
import BegiaiKitTestSupport
import Foundation
import Testing

@MainActor
@Suite("Timetable store", .sealed, .timeLimit(.minutes(1)))
struct TimetableStoreTests {
    @Test func theStoreLoadsAShippedTimetable() async throws {
        let url = try #require(TestWorld.current).folder.appending(path: "timetable.json")
        try JSONEncoder().encode(ThreeStops.timetable).write(to: url)
        let store = TimetableStore()
        await store.load(from: url)
        #expect(store.state == .ready)
        #expect(store.timetable?.trips.count == 1)
        #expect(store.tracks.map(\.lines) == [[0]])
        #expect(store.interchangeStations.isEmpty)
    }

    @Test func aBrokenTimetableFailsInsteadOfShowingAnEmptyMap() async throws {
        let url = try #require(TestWorld.current).folder.appending(path: "timetable.json")
        try Data("{}".utf8).write(to: url)
        let store = TimetableStore()
        await store.load(from: url)
        #expect(store.timetable == nil)
        guard case .failed = store.state else {
            Issue.record("state is \(store.state)")
            return
        }
    }
}

@MainActor
@Suite("Timetable store, two copies", .sealed, .timeLimit(.minutes(1)))
struct TimetableStoreFallbackTests {
    @Test func aBrokenSavedCopyFallsBackToTheShippedOne() async throws {
        let folder = try #require(TestWorld.current).folder
        let saved = folder.appending(path: "saved.json")
        let shipped = folder.appending(path: "shipped.json")
        var bad = FourStations.timetable
        bad.trips[0].shape = 9
        try JSONEncoder().encode(bad).write(to: saved)
        try JSONEncoder().encode(FourStations.timetable).write(to: shipped)
        let store = TimetableStore()
        await store.load(from: [saved, shipped])
        #expect(store.state == .ready)
        #expect(store.timetable == FourStations.timetable)
    }
}

@MainActor
@Suite("Timetable store, a newer saved copy", .sealed, .timeLimit(.minutes(1)))
struct TimetableStorePendingTests {
    let now = SealedWorld.day

    @Test func aNewerSavedTimetableReplacesTheLoadedOneAndUpdatesDerivedState() async throws {
        let feed = try FakePages(feedDate: 20_261_118).feed()
        let store = try await loadedStore(feedDate: 20_261_117, feed: feed)
        let loadedRevision = store.revision
        #expect(await feed.refresh(now: now, loaded: 20_261_117) == .saved(feedDate: 20_261_118))
        await store.adoptPending()
        #expect(store.timetable?.feedDate == 20_261_118)
        #expect(store.revision == loadedRevision + 1)
        #expect(store.engine?.timetable.feedDate == 20_261_118)
        #expect(!store.tracks.isEmpty)
        #expect(store.diagrams.count == store.timetable?.lines.count)
        #expect(store.lineColours.count == store.timetable?.lines.count)
        #expect(store.interchangeStations == [1, 2])
        #expect(store.state == .ready)
    }

    @Test func concurrentAdoptPendingAdoptsOnce() async throws {
        let feed = try FakePages(feedDate: 20_261_118).feed()
        let store = try await loadedStore(feedDate: 20_261_117, feed: feed)
        let loadedRevision = store.revision
        #expect(await feed.refresh(now: now, loaded: 20_261_117) == .saved(feedDate: 20_261_118))
        async let first: Void = store.adoptPending()
        async let second: Void = store.adoptPending()
        _ = await (first, second)
        #expect(store.revision == loadedRevision + 1)
    }

    @Test func aPageOpenedDuringTheSwapKeepsTheLoadedTimetableUntilTheNextCall() async throws {
        let feed = try FakePages(feedDate: 20_261_118).feed()
        let store = try await loadedStore(feedDate: 20_261_117, feed: feed)
        let loaded = store.revision
        #expect(await feed.refresh(now: now, loaded: 20_261_117) == .saved(feedDate: 20_261_118))
        await store.adoptPending { false }
        #expect(store.timetable?.feedDate == 20_261_117)
        #expect(store.revision == loaded)
        await store.adoptPending()
        #expect(store.timetable?.feedDate == 20_261_118)
    }

    @Test func idleFlippingMidDecodeAbortsSwapAndResetsIsAdopting() async throws {
        let feed = try FakePages(feedDate: 20_261_118).feed()
        let store = try await loadedStore(feedDate: 20_261_117, feed: feed)
        let loadedRevision = store.revision
        #expect(await feed.refresh(now: now, loaded: 20_261_117) == .saved(feedDate: 20_261_118))
        var isIdle = true
        var stillIdleChecks = 0
        let adoption = Task {
            await store.adoptPending {
                stillIdleChecks += 1
                return isIdle
            }
        }
        // Flip before awaiting so `stillIdle()` deterministically observes `false` after decode.
        isIdle = false
        await adoption.value
        #expect(stillIdleChecks == 1)
        #expect(store.timetable?.feedDate == 20_261_117)
        #expect(store.revision == loadedRevision)
        #expect(store.state == .ready)
        isIdle = true
        await store.adoptPending {
            stillIdleChecks += 1
            return isIdle
        }
        #expect(stillIdleChecks == 2)
        #expect(store.timetable?.feedDate == 20_261_118)
        #expect(store.revision == loadedRevision + 1)
        #expect(store.state == .ready)
    }

    @Test func concurrentAdoptPendingWhenBusyMidFlightLeavesStoreCleanAndUnwedged() async throws {
        let feed = try FakePages(feedDate: 20_261_118).feed()
        let store = try await loadedStore(feedDate: 20_261_117, feed: feed)
        let loadedRevision = store.revision
        #expect(await feed.refresh(now: now, loaded: 20_261_117) == .saved(feedDate: 20_261_118))
        var isIdle = true
        var stillIdleChecks = 0
        let first = Task {
            await store.adoptPending {
                stillIdleChecks += 1
                return isIdle
            }
        }
        let second = Task {
            await store.adoptPending {
                stillIdleChecks += 1
                return isIdle
            }
        }
        // `isAdopting` is claimed synchronously on `@MainActor` before the first `await`,
        // so the second concurrent caller returns immediately and `stillIdle` runs exactly once.
        isIdle = false
        await first.value
        await second.value
        #expect(stillIdleChecks == 1)
        #expect(store.timetable?.feedDate == 20_261_117)
        #expect(store.revision == loadedRevision)
        #expect(store.state == .ready)
        await store.adoptPending { true }
        #expect(store.timetable?.feedDate == 20_261_118)
        #expect(store.revision == loadedRevision + 1)
        #expect(store.state == .ready)
    }

    @Test func aSavedTimetableNoNewerThanTheLoadedOneIsNotUsed() async throws {
        let feed = try FakePages(feedDate: 20_261_118).feed()
        #expect(await feed.refresh(now: now, loaded: 20_261_117) == .saved(feedDate: 20_261_118))
        let store = try await loadedStore(feedDate: 20_261_120, feed: feed)
        await store.adoptPending()
        #expect(store.timetable?.feedDate == 20_261_120)
    }

    @Test func aBrokenNewerSavedTimetableKeepsTheLoadedOne() async throws {
        let feed = try FakePages(feedDate: 20_261_118).feed()
        let store = try await loadedStore(feedDate: 20_261_117, feed: feed)
        #expect(await feed.refresh(now: now, loaded: 20_261_117) == .saved(feedDate: 20_261_118))
        let other = try #require(TestWorld.current).folder.appending(path: "other.json")
        let saved = try #require(await feed.candidates(bundled: try write(feedDate: 20_261_117, to: other)).first)
        var bad = FourStations.timetable
        bad.feedDate = 20_261_118
        bad.trips[0].shape = 9
        try JSONEncoder().encode(bad).write(to: saved)
        await store.adoptPending()
        #expect(store.timetable?.feedDate == 20_261_117)
        #expect(store.state == .ready)
    }

    private func loadedStore(feedDate: Int, feed: TimetableFeed) async throws -> TimetableStore {
        let url = try write(feedDate: feedDate, to: try #require(TestWorld.current).folder.appending(path: "bundled.json"))
        let store = TimetableStore(feed: feed)
        await store.load(from: url)
        try #require(store.state == .ready)
        return store
    }

    private func write(feedDate: Int, to url: URL) throws -> URL {
        var timetable = FourStations.timetable
        timetable.feedDate = feedDate
        try JSONEncoder().encode(timetable).write(to: url)
        return url
    }
}
