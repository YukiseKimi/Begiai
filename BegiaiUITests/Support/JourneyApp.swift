import XCTest

@MainActor
struct JourneyApp {
    nonisolated static let sealedNow = "2026-11-17T15:55:00Z"
    /// The timetable of 17 Nov 2026 that every journey uses, so a fresh shipped timetable
    /// does not move the trains that the journeys expect. The simulator reads it in place.
    nonisolated static let frozenTimetable = URL(filePath: #filePath)
        .deletingLastPathComponent().appending(path: "../../Fixtures/timetable-20261117.json").standardizedFileURL.path

    /// The journeys read English labels, so the app runs in English whatever the simulator's language.
    nonisolated static let english = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]

    let app = XCUIApplication()
    private let clock = Clock()
    private let language: [String]

    /// `locale`, such as "lt_LT", runs the app in that language and region instead, for shots
    /// that read no labels.
    init(locale: String? = nil) {
        language =
            locale.map { ["-AppleLanguages", "(\(Locale(identifier: $0).language.languageCode?.identifier ?? $0))", "-AppleLocale", $0] }
            ?? Self.english
    }

    private final class Clock {
        var now = JourneyApp.sealedNow
    }

    enum Opening {
        case map
        /// The welcome sheet of a first launch; it needs --welcome in a sealed launch.
        case welcome

        var page: String {
            switch self {
            case .map: A11yID.Map.page
            case .welcome: A11yID.Welcome.title
            }
        }

        var arguments: [String] { self == .welcome ? ["--welcome"] : [] }
    }

    /// Cached wide-screen detection via SpringBoard's already-running window before launching the
    /// app, so narrow-only or Duo-only journeys skip without paying a cold launch.
    static let knownWideScreen: Bool? = {
        let size = XCUIApplication(bundleIdentifier: "com.apple.springboard").windows.firstMatch.frame.size
        guard size.width > 0, size.height > 0 else { return nil }
        return min(size.width, size.height) >= 600
    }()

    /// `largeText` starts the app at the largest accessibility text size, whatever the simulator's setting.
    /// `speed` runs the clock that many times faster than real time, for a recording.
    func launch(
        _ opening: Opening = .map, at now: String = sealedNow, largeText: Bool = false, speed: Int? = nil,
        timetable: String? = nil, extraArguments: [String] = [],
        file: StaticString = #filePath, line: UInt = #line
    ) {
        clock.now = now
        let text = largeText ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : []
        let fast = speed.map { ["--speed", String($0)] } ?? []
        start(
            opening, now: now, timetable: timetable ?? Self.frozenTimetable,
            arguments: ["--reset"] + opening.arguments + text + fast + extraArguments, file: file, line: line)
    }

    /// Starts the app again with its stars and settings. `welcome` asks for the welcome
    /// sheet, which shows only if the user never closed it.
    func relaunch(_ opening: Opening = .map, welcome: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        app.terminate()
        start(opening, now: clock.now, timetable: Self.frozenTimetable, arguments: welcome ? ["--welcome"] : [], file: file, line: line)
    }

    private func start(_ opening: Opening, now: String, timetable: String, arguments: [String], file: StaticString, line: UInt) {
        FailureScreens.watch()
        app.launchArguments = ["--sealed", "--now", now, "--timetable", timetable] + language + arguments
        app.launch()
        wait(for: element(opening.page), "the opening's page", on: "Launch", timeout: 15, file: file, line: line)
    }

    /// The tabs. A `Tab` has no identifier to find it by: iOS 27 drops one set with
    /// `accessibilityIdentifier` now and then.
    enum TabPlace: Int {
        case map
        case lineDiagram

        /// The tab's title, in English, as the journeys run the app.
        var title: String {
            switch self {
            case .map: "Map"
            case .lineDiagram: "Line Diagram"
            }
        }
    }

    /// The tab's button, by its place in the tab bar on an iPhone. Where the tabs are not in a
    /// tab bar, such as on the side of an iPhone Duo's screen, by its title among the buttons.
    func tab(_ place: TabPlace) -> XCUIElement {
        let bar = app.tabBars.buttons
        if bar.firstMatch.exists { return bar.element(boundBy: place.rawValue) }
        let side = app.buttons.matching(NSPredicate(format: "label == %@", place.title)).firstMatch
        if side.exists { return side }
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in bar.firstMatch.exists || side.exists }, object: nil)
        _ = XCTWaiter.wait(for: [ready], timeout: 3)
        return bar.firstMatch.exists ? bar.element(boundBy: place.rawValue) : side
    }

    /// Single-IPC snapshot read of all descendants whose identifier is in `identifiers`.
    func snapshotElements(identifiers: Set<String>) -> [XCUIElementSnapshot] {
        guard let root = try? app.snapshot() else { return [] }
        var found: [XCUIElementSnapshot] = []
        var stack: [XCUIElementSnapshot] = [root]
        while let node = stack.popLast() {
            if identifiers.contains(node.identifier) { found.append(node) }
            stack.append(contentsOf: node.children)
        }
        return found
    }

    /// The app's window. Its frame is the screen as the app lays it out, in the same space as
    /// the elements' frames. The app's own frame is not: on the open iPhone Duo, held wide, it
    /// stays 669 × 951 points, as if upright, while the window and the elements are 951 × 669.
    var window: XCUIElement { app.windows.firstMatch }

    /// The spot `point` points from the window's top left corner, in the elements' space.
    func spot(_ point: CGPoint) -> XCUICoordinate {
        window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y))
    }

    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", identifier)).firstMatch
    }

    @discardableResult
    func wait(
        for element: XCUIElement, _ what: String, on screen: String, timeout: TimeInterval = 10,
        file: StaticString = #filePath, line: UInt = #line
    ) -> XCUIElement {
        XCTAssertTrue(
            element.waitForExistence(timeout: timeout),
            "\(screen): \(what) never appeared", file: file, line: line)
        return element
    }
}
