import BegiaiKit
import Foundation
import SwiftData
import os

struct HermeticLaunch {
    let isSealed: Bool
    let time: any TimeSource
    let starFolder: URL?
    /// Where `@AppStorage` keeps the app's settings: a suite of its own in a sealed launch.
    let settings: UserDefaults
    /// Where the app gets a newer timetable. A sealed launch has none, so it never goes to the network.
    let feed: TimetableFeed?
    /// False in a sealed launch without --welcome, so that the journeys start on the map.
    let mayWelcome: Bool
    /// The timetable to load instead of the shipped one: only a sealed launch sets it.
    let timetable: URL?
    /// True in a sealed launch with --reset: the app ends the Live Activities that an earlier
    /// run left, as it empties the star folder.
    let endsActivities: Bool

    private static let sealedSettings = "com.mannychau.begiai.sealed"

    static func read(bundle: Bundle = .main, arguments: [String] = ProcessInfo.processInfo.arguments) -> HermeticLaunch {
        let allowed = bundle.object(forInfoDictionaryKey: "BegiaiSealedLaunch") as? String == "YES"
        let launch: SealedLaunch?
        do {
            launch = try SealedLaunch.read(arguments: arguments, allowed: allowed)
        } catch {
            fatalError("Sealed launch: \(error)")
        }
        guard let launch else {
            // Prefer the shared App Group Timetable folder so Home Screen widgets see downloaded
            // updates offline; fall back to Caches if the container is unavailable.
            let folder =
                SharedWidgetStore.sharedTimetableFolder()
                ?? URL.cachesDirectory.appending(path: SharedWidgetStore.timetableDirectoryName, directoryHint: .isDirectory)
            return HermeticLaunch(
                isSealed: false, time: SystemTime(), starFolder: nil, settings: .standard, feed: TimetableFeed(folder: folder),
                mayWelcome: true, timetable: nil, endsActivities: false)
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "BegiaiSealed", directoryHint: .isDirectory)
        guard let settings = UserDefaults(suiteName: sealedSettings) else { fatalError("Sealed launch: no settings suite") }
        if launch.reset {
            do {
                if FileManager.default.fileExists(atPath: folder.path) {
                    try FileManager.default.removeItem(at: folder)
                }
            } catch {
                Logger.begiai("sealed").error("Could not clear sealed folder: \(String(describing: error), privacy: .public)")
            }
            settings.removePersistentDomain(forName: sealedSettings)
        }
        let time: any TimeSource =
            if let speed = launch.speed {
                FastClock(start: launch.now ?? .now, speed: speed)
            } else {
                launch.now.map { FixedTime(now: $0) } ?? SystemTime()
            }
        return HermeticLaunch(
            isSealed: true, time: time, starFolder: folder, settings: settings, feed: nil, mayWelcome: launch.welcome,
            timetable: launch.timetable, endsActivities: launch.reset)
    }

    func starContainer() -> ModelContainer {
        do {
            return try StarStorage.container(sealedFolder: starFolder)
        } catch {
            Logger.begiai("stars")
                .fault("The star store did not open; stars stay in memory: \(String(describing: error), privacy: .public)")
            do {
                return try ModelContainer(for: Star.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            } catch {
                fatalError("No star store can open: \(error)")
            }
        }
    }
}

private struct FixedTime: TimeSource {
    let now: Date
    var isPinned: Bool { true }
}
