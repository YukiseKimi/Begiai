import Foundation

/// Single-writer shared storage between the main app and the Home Screen widget extension,
/// backed by the App Group container. The main app is the sole writer of starred station names
/// and downloaded timetables; the widget extension reads them offline without touching SwiftData.
public enum SharedWidgetStore: Sendable {
    public static let appGroupID = "group.com.mannychau.begiai"
    public static let widgetKind = "StarredStationWidget"
    public static let starredStationsFilename = "starred-stations.json"
    public static let timetableDirectoryName = "Timetable"

    public static func defaultContainerURL(fileManager: FileManager = .default) -> URL? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    /// Keeps re-downloadable timetable files inside `Library/Caches` of the App Group container so
    /// iCloud never backs them up while still letting widgets read them offline.
    public static func sharedTimetableFolder(containerURL: URL? = defaultContainerURL()) -> URL? {
        containerURL?
            .appending(path: "Library/Caches", directoryHint: .isDirectory)
            .appending(path: timetableDirectoryName, directoryHint: .isDirectory)
    }

    /// Reads the ordered list of starred station names from `starred-stations.json` in `folder`.
    /// Returns an empty list if the container is unavailable or the file cannot be read.
    public static func readStarredStations(in folder: URL? = defaultContainerURL()) -> [String] {
        guard let folder else { return [] }
        let fileURL = folder.appending(path: starredStationsFilename)
        guard let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return deduplicated(decoded)
    }

    /// Atomically writes the ordered list of starred station names to `starred-stations.json`
    /// in `folder`. Does nothing when `folder` is nil (for example, in an environment without
    /// an App Group container).
    public static func writeStarredStations(_ names: [String], in folder: URL? = defaultContainerURL()) throws {
        guard let folder else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(deduplicated(names))
        try data.write(to: folder.appending(path: starredStationsFilename), options: .atomic)
    }

    /// Returns timetable candidate URLs, newest first, choosing between the shared feed folder
    /// and the bundled fallback timetable.
    @concurrent
    public static func timetableCandidates(
        sharedTimetableFolder: URL? = sharedTimetableFolder(),
        bundled: URL
    ) async -> [URL] {
        guard let sharedTimetableFolder else { return [bundled] }
        return await TimetableFeed(folder: sharedTimetableFolder).candidates(bundled: bundled)
    }

    /// Returns the newest available timetable URL between the shared feed folder and `bundled`.
    @concurrent
    public static func newestTimetableURL(
        sharedTimetableFolder: URL? = sharedTimetableFolder(),
        bundled: URL
    ) async -> URL {
        await timetableCandidates(sharedTimetableFolder: sharedTimetableFolder, bundled: bundled).first ?? bundled
    }

    private static func deduplicated(_ names: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        result.reserveCapacity(names.count)
        for name in names {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(name).inserted else { continue }
            result.append(name)
        }
        return result
    }
}

/// A link to a station's departure board, `begiai://station?name=<encoded>`:
/// a tap on the Home Screen widget opens the Map tab directly to that station's board.
public struct StationLink: Equatable, Hashable, Sendable {
    public static let scheme = TrainLink.scheme
    static let host = "station"

    public let name: String

    public init(name: String) {
        self.name = name
    }

    /// Nil for a link that is not a station's, or whose station name is missing or blank.
    public init?(url: URL) {
        guard url.scheme == Self.scheme, url.host() == Self.host,
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
            let name = items.first(where: { $0.name == "name" })?.value,
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        self.init(name: name)
    }

    public var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = Self.host
        components.queryItems = [URLQueryItem(name: "name", value: name)]
        return components.url!
    }

    public static func url(for stationName: String) -> URL {
        StationLink(name: stationName).url
    }
}

extension MotionEngine {
    /// The station index a link names, or nil when the timetable has no station with that name.
    public func stationIndex(for link: StationLink) -> Int? {
        stationIndexByName[link.name]
    }
}
