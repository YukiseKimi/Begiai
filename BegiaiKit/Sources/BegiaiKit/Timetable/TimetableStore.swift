import CoreLocation
import Foundation
import Observation
import os

@MainActor
@Observable
public final class TimetableStore {
    public enum State: Equatable {
        case loading
        case ready
        case failed(String)
    }

    /// A piece of rail, drawn once, with the lines whose trains run on it, sorted by line id.
    public struct Track: Identifiable, Sendable {
        public let id: Int
        public let lines: [Int]
        public let coordinates: [CLLocationCoordinate2D]
        /// Per-line stripe offsets in points (in `lines` order), oriented consistently with the
        /// track's heading. Empty for single-line tracks.
        public let stripeOffsets: [Double]
        /// Per-vertex degree shift per metre of lateral offset, precomputed at decode time.
        /// Empty for single-line tracks.
        public let offsetVectors: [TrackOffsetVector]

        /// Returns coordinates shifted laterally by `metres` using the precomputed unit vectors.
        public func offsetCoordinates(by metres: Double) -> [CLLocationCoordinate2D] {
            guard coordinates.count > 1, metres != 0, offsetVectors.count == coordinates.count else {
                return coordinates
            }
            return coordinates.indices.map { index in
                let point = coordinates[index]
                let step = offsetVectors[index]
                return CLLocationCoordinate2D(
                    latitude: point.latitude + step.latPerMetre * metres,
                    longitude: point.longitude + step.lonPerMetre * metres)
            }
        }
    }

    public private(set) var state: State = .loading
    public private(set) var timetable: Timetable?
    public private(set) var engine: MotionEngine?
    public private(set) var tracks: [Track] = []
    public private(set) var bigStations: Set<Int> = []
    /// The diagram of each line, by line index.
    public private(set) var diagrams: [LineDiagram] = []
    /// The palette slot of each line, by line index: lines that share track differ.
    public private(set) var lineColours: [Int] = []
    /// Goes up by one each time a timetable is shown, so views that keep work made from the
    /// last one (trains, stripes) know to make it again.
    public private(set) var revision = 0

    private let feed: TimetableFeed?
    private var isLoading = false
    private var isAdopting = false
    private var lastCandidates: [URL] = []

    public init(feed: TimetableFeed? = nil) {
        self.feed = feed
    }

    public func load(from url: URL) async {
        await load(from: [url])
    }

    /// Loads the first timetable in `urls` that decodes and passes its check: a saved copy
    /// that is broken falls back to the one that the app ships.
    public func load(from urls: [URL]) async {
        guard !isLoading, state != .ready, timetable == nil else { return }
        isLoading = true
        defer { isLoading = false }
        lastCandidates = urls
        state = .loading
        var problems: [String] = []
        for url in urls {
            guard !Task.isCancelled else { return }
            do {
                let loaded = try await Self.decode(url)
                show(loaded)
                state = .ready
                return
            } catch {
                Logger.begiai("timetable").error(
                    "The timetable \(url.lastPathComponent, privacy: .public) did not load: \(String(describing: error), privacy: .public)")
                problems.append(String(describing: error))
            }
        }
        state = .failed(problems.joined(separator: "; "))
    }

    /// Retries loading from the last candidate URLs when the previous load failed.
    public func reload() async {
        guard case .failed = state, !lastCandidates.isEmpty else { return }
        await load(from: lastCandidates)
    }

    /// Swaps in the timetable that the feed saved, if it is newer than the loaded one. A saved
    /// copy that does not decode or pass its check leaves the loaded timetable in place.
    /// `stillIdle` is asked just before the swap: when it says no, the loaded timetable stays
    /// and the saved copy waits for the next call.
    public func adoptPending(stillIdle: @MainActor () -> Bool = { true }) async {
        guard !isAdopting, state == .ready, let feed, let loaded = timetable?.feedDate,
            let url = await feed.pending(newerThan: loaded)
        else { return }
        isAdopting = true
        defer { isAdopting = false }
        do {
            let decoded = try await Self.decode(url)
            guard let current = self.timetable?.feedDate, decoded.timetable.feedDate > current, stillIdle() else { return }
            show(decoded)
        } catch {
            Logger.begiai("timetable").error(
                "The saved timetable \(url.lastPathComponent, privacy: .public) was not adopted: \(String(describing: error), privacy: .public)"
            )
        }
    }

    private struct LoadedBundle: Sendable {
        let timetable: Timetable
        let engine: MotionEngine
        let tracks: [Track]
        let bigStations: Set<Int>
        let diagrams: [LineDiagram]
        let lineColours: [Int]
    }

    private func show(_ loaded: LoadedBundle) {
        tracks = loaded.tracks
        lineColours = loaded.lineColours
        timetable = loaded.timetable
        engine = loaded.engine
        bigStations = loaded.bigStations
        diagrams = loaded.diagrams
        revision += 1
    }

    @concurrent
    private static func decode(_ url: URL) async throws -> LoadedBundle {
        let timetable = try JSONDecoder().decode(Timetable.self, from: Data(contentsOf: url))
        try timetable.check()
        let runs = timetable.trackRuns()
        let tracks = runs.enumerated().map { index, run in
            let coordinates = run.coordinates.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            let isShared = run.lines.count > 1
            return Track(
                id: index, lines: run.lines, coordinates: coordinates,
                stripeOffsets: isShared ? TrackStripes.offsets(count: run.lines.count, along: run.coordinates) : [],
                offsetVectors: isShared ? run.coordinates.unitOffsetVectors() : [])
        }
        let engine = MotionEngine(timetable: timetable)
        return LoadedBundle(
            timetable: timetable, engine: engine, tracks: tracks, bigStations: engine.bigStations(),
            diagrams: LineDiagram.all(in: timetable), lineColours: timetable.lineColours(runs: runs))
    }
}
