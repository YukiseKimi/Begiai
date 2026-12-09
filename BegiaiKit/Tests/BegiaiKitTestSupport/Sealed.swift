import BegiaiKit
import Foundation
import Synchronization
import Testing

public enum SealedWorld {
    /// The time that the journeys pin: 15:55 UTC, the evening peak at 17:55 in Vilnius.
    public static let now = "2026-11-17T15:55:00Z"
    public static let day = try! Date(now, strategy: .iso8601)

    /// Root of the Begiai repository, resolved once in one place.
    public static let repoRoot = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .standardizedFileURL

    public static let shippedTimetable = repoRoot.appending(path: "Begiai/timetable.json")
    public static let frozenTimetable = repoRoot.appending(path: "Fixtures/timetable-20261117.json")
}

/// The world of one sealed test: a temporary folder created lazily on first access so purely
/// in-memory tests do not churn the filesystem.
public final class TestWorld: Sendable {
    private let path: URL
    private let created = Mutex<Bool>(false)

    init(path: URL) {
        self.path = path
    }

    public var folder: URL {
        created.withLock { didCreate in
            if !didCreate {
                try? FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
                didCreate = true
            }
        }
        return path
    }

    func cleanup() {
        let shouldRemove = created.withLock { $0 }
        if shouldRemove {
            try? FileManager.default.removeItem(at: path)
        }
    }

    @TaskLocal public static var current: TestWorld?
}

public struct SealedTrait: TestTrait, SuiteTrait, TestScoping {
    public var isRecursive: Bool { true }

    public func provideScope(
        for test: Test, testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        guard testCase != nil || !test.isSuite else { return try await function() }
        let path = FileManager.default.temporaryDirectory
            .appending(path: "BegiaiKitTests.\(UUID().uuidString)", directoryHint: .isDirectory)
        let world = TestWorld(path: path)
        defer { world.cleanup() }
        try await TestWorld.$current.withValue(world) {
            try await function()
        }
    }
}

extension Trait where Self == SealedTrait {
    public static var sealed: SealedTrait { SealedTrait() }
}
