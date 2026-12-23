import XCTest

/// Accessibility audits, Dynamic Type XXXL, High Contrast, Lithuanian locale, and error-state
/// smoke checks across the main screens.
final class AccessibilityAndErrorJourney: JourneyCase {
    @MainActor
    func testAccessibilityAuditAndLargeTextAndHighContrast() throws {
        let journey = JourneyApp()
        journey.launch(.map, largeText: true)

        let map = MapScreen(journey: journey)
        map.expectLines()
        try journey.app.performAccessibilityAudit(Self.mapKitOwns)

        // Open a train page and verify accessibility at XXXL text size.
        let destination = map.openFirstTrain()
        let train = TrainScreen(journey: journey)
        train.expectTrain(to: destination)
        try journey.app.performAccessibilityAudit(Self.mapKitOwns)

        // Open its station board and verify accessibility at XXXL text size.
        let station = train.openPlace()
        BoardScreen(journey: journey).expectBoard(of: station)
        try journey.app.performAccessibilityAudit(Self.mapKitOwns)

        // Return to map and toggle High Contrast in About.
        journey.wait(for: journey.element(A11yID.Board.back), "the back button", on: "Board").tap()
        let about = AboutScreen(journey: journey)
        about.open()
        let contrast = journey.app.switches.matching(identifier: A11yID.About.highContrast).firstMatch
        for _ in 0..<4 where !contrast.isHittable { journey.app.swipeUp() }
        journey.wait(for: contrast, "the High contrast switch", on: "About")
        contrast.switches.firstMatch.tap()
        about.close()
    }

    /// MapKit owns the size of its Legal link: only that link's hit-area issue is left out.
    private static func mapKitOwns(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        issue.auditType == .hitRegion && issue.detailedDescription.contains("MKAttributionLabel")
    }

    @MainActor
    func testLithuanianLocaleRendersMapAndLineDiagram() {
        let journey = JourneyApp(locale: "lt_LT")
        journey.launch(.map)

        let map = MapScreen(journey: journey)
        map.expectEveryCountedTrainOnTheMap()
        let diagramTab = journey.app.tabBars.buttons.element(boundBy: 1)
        if diagramTab.exists {
            diagramTab.tap()
            journey.wait(for: journey.element(A11yID.LineDiagram.page), "the line name", on: "Line Diagram (lt_LT)")
        }
    }

    @MainActor
    func testCorruptTimetableShowsUnavailableMessage() throws {
        let bad = FileManager.default.temporaryDirectory
            .appending(path: "corrupt-timetable-\(UUID().uuidString).json")
        try Data("{ invalid json".utf8).write(to: bad)
        defer { try? FileManager.default.removeItem(at: bad) }

        let journey = JourneyApp()
        journey.launch(.map, timetable: bad.path)
        journey.wait(for: journey.element(A11yID.Timetable.failed), "the timetable failure message", on: "Map")
    }
}
