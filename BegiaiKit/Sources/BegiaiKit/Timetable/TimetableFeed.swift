import Foundation

/// Gets a newer timetable from GitHub Pages at most one time each day, and keeps it in a
/// folder of its own. Each step that fails keeps the copy that the app has.
public struct TimetableFeed: Sendable {
    public typealias Fetch = @Sendable (URL) async throws -> Data

    public enum Outcome: Equatable, Sendable {
        /// The last check was less than a day ago.
        case tooSoon
        /// The feed has no newer timetable of a format that this app reads.
        case upToDate
        /// A newer timetable is saved. The store adopts it at the next launch, or when the app
        /// comes back to the front with no train or station open.
        case saved(feedDate: Int)
        case failed(String)
    }

    public static let pages = URL(string: "https://yukisekimi.github.io/Begiai/")!

    private actor Serializer {
        private var inFlight: Task<Outcome, Never>?

        func run(_ work: @escaping @Sendable () async -> Outcome) async -> Outcome {
            if let existing = inFlight { return await existing.value }
            let task = Task { await work() }
            inFlight = task
            let outcome = await task.value
            inFlight = nil
            return outcome
        }
    }

    private let base: URL
    private let folder: URL
    private let fetch: Fetch
    private let serializer = Serializer()

    public init(base: URL = pages, folder: URL, fetch: @escaping Fetch = TimetableFeed.download) {
        self.base = base
        self.folder = folder
        self.fetch = fetch
    }

    /// The timetables to try at launch, best first: the saved one only when it is newer than
    /// the one that the app ships.
    @concurrent
    public func candidates(bundled: URL) async -> [URL] {
        guard let saved = savedFeedDate(), let shipped = Self.feedDate(of: bundled), saved > shipped
        else { return [bundled] }
        return [savedTimetable, bundled]
    }

    /// The saved timetable, if its feed date is later than `loaded`.
    @concurrent
    func pending(newerThan loaded: Int) async -> URL? {
        guard let saved = savedFeedDate(), saved > loaded else { return nil }
        return savedTimetable
    }

    /// Saves a newer timetable than `loaded` if the feed has one. A network error or transient
    /// mismatch does not count as a completed check, so the next launch tries again. A saved copy
    /// that failed to load is not `loaded`, so the feed replaces it.
    @concurrent
    public func refresh(now: Date, loaded: Int) async -> Outcome {
        await serializer.run { await performRefresh(now: now, loaded: loaded) }
    }

    private func performRefresh(now: Date, loaded: Int) async -> Outcome {
        if let last = lastCheck, now.timeIntervalSince(last) < 24 * 3600, now >= last { return .tooSoon }
        let manifestData: Data
        do {
            manifestData = try await fetch(base.appending(path: "manifest.json"))
        } catch {
            return .failed("no manifest: \(error)")
        }
        do {
            let manifest = try JSONDecoder().decode(Manifest.self, from: manifestData)
            guard manifest.format == Timetable.format, manifest.feedDate > loaded else {
                record(check: now)
                return .upToDate
            }
            let data: Data
            do {
                data = try await fetch(base.appending(path: "timetable.json"))
            } catch {
                return .failed("no bundle: \(error)")
            }
            guard manifest.names(data) else { return .failed("the bundle is not the one that the manifest names") }
            let timetable = try JSONDecoder().decode(Timetable.self, from: data)
            try timetable.check()
            guard timetable.feedDate == manifest.feedDate else { return .failed("the bundle has another feed date") }
            try FileManager.default.createDirectory(at: savedTimetable.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: savedTimetable, options: .atomic)
            try? manifestData.write(to: savedManifest, options: .atomic)
            record(check: now)
            return .saved(feedDate: timetable.feedDate)
        } catch {
            return .failed(String(describing: error))
        }
    }

    public static func download(_ url: URL) async throws -> Data {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    /// One folder for each format, so that an app that reads a new format never tries a copy
    /// of the old one.
    private var savedTimetable: URL { folder.appending(path: "format-\(Timetable.format)/timetable.json") }
    private var savedManifest: URL { folder.appending(path: "format-\(Timetable.format)/manifest.json") }
    private var checkFile: URL { folder.appending(path: "checked-at") }

    private func savedFeedDate() -> Int? {
        guard FileManager.default.fileExists(atPath: savedTimetable.path) else { return nil }
        if let data = try? Data(contentsOf: savedManifest),
            let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
            manifest.format == Timetable.format
        {
            return manifest.feedDate
        }
        return Self.feedDate(of: savedTimetable)
    }

    private var lastCheck: Date? {
        guard let text = try? String(contentsOf: checkFile, encoding: .utf8) else { return nil }
        return try? Date(text, strategy: .iso8601)
    }

    private func record(check now: Date) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data(now.ISO8601Format().utf8).write(to: checkFile, options: .atomic)
    }

    private struct Head: Decodable {
        let feedDate: Int
    }

    /// The feed date of a timetable file, or nil if there is no readable file. Reads a short
    /// prefix first to avoid decoding the entire bundle when `feedDate` sits near the top.
    static func feedDate(of url: URL) -> Int? {
        if let handle = try? FileHandle(forReadingFrom: url) {
            defer { try? handle.close() }
            if let prefix = try? handle.read(upToCount: 512) {
                let text = String(decoding: prefix, as: UTF8.self)
                if let match = text.firstMatch(of: /"feedDate"\s*:\s*(\d+)\s*[,}]/),
                    let value = Int(match.output.1)
                {
                    return value
                }
            }
        }
        return (try? Data(contentsOf: url)).flatMap { data in try? JSONDecoder().decode(Head.self, from: data).feedDate }
    }
}
