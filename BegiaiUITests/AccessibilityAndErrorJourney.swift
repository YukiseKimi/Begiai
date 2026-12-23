import XCTest

/// Accessibility audits, Dynamic Type XXXL, High Contrast, Lithuanian locale, and error-state
/// smoke checks across the main screens.
final class AccessibilityAndErrorJourney: JourneyCase {
    // One audit per screen: a journey stops at its first failure, so in one test an issue on the
    // map would hide the train page and the board.

    @MainActor
    func testTheMapPassesTheAuditAtTheLargestText() throws {
        let journey = JourneyApp()
        journey.launch(.map, largeText: true)
        // The Duo's column has no heights, and the audit finds no text in the map's picture there.
        if MapScreen(journey: journey).hasColumn() { return try audit(journey) }
        // What the audit reads as text in the picture is a test of its own, below.
        try audit(journey, for: XCUIAccessibilityAuditType.all.subtracting([.elementDetection, .textClipped]))
        // At full height the panel shows whole lines, and covers most of the map.
        journey.wait(for: journey.element(A11yID.Map.panel), "the panel's handle", on: "Map").tap()
        try audit(journey)
    }

    /// Fails as expected: the audit finds text in the map's picture that VoiceOver can't reach,
    /// and names no element for it. It is probably MapKit's place names, not proven: on a map
    /// style without names the audit found nothing. So a new unnamed issue in the app's own text
    /// could be missed at half height; at full height, above, the map runs every check. An issue
    /// that names an element fails for real, and so does this test once the audit finds nothing.
    @MainActor
    func testTheMapHasNoTextOutOfVoiceOversReach() throws {
        let onTheDuo = "Duo: the audit finds no such text there; the map's audit, above, runs every check"
        try XCTSkipIf(JourneyApp.knownWideScreen == true, onTheDuo)
        let journey = JourneyApp()
        journey.launch(.map, largeText: true)
        try XCTSkipIf(MapScreen(journey: journey).hasColumn(), onTheDuo)
        holdStill(journey)
        let placeNames = XCTExpectedFailure.Options()
        placeNames.isStrict = true
        placeNames.issueMatcher = { ["Potentially inaccessible text", "Text clipped"].contains($0.compactDescription) }
        try XCTExpectFailure("The audit probably reads MapKit's place names as the app's text", options: placeNames) {
            try journey.app.performAccessibilityAudit(for: [.elementDetection, .textClipped]) { issue in
                if let element = issue.element {
                    XCTFail("Map: \(issue.compactDescription) on \(element.label), which is not a place name of MapKit's")
                }
                return false
            }
        }
    }

    @MainActor
    func testATrainPagePassesTheAuditAtTheLargestText() throws {
        let journey = JourneyApp()
        journey.launch(.map, largeText: true)
        MapScreen(journey: journey).openFirstTrain()
        journey.wait(for: journey.element(A11yID.Train.title), "the train's title", on: "Train")
        try audit(journey)
    }

    @MainActor
    func testTheStopsAreInReachAtTheLargestText() throws {
        let journey = JourneyApp()
        journey.launch(.map, largeText: true)
        let destination = MapScreen(journey: journey).openFirstTrain()
        TrainScreen(journey: journey).expectTrain(to: destination)
        try audit(journey)
    }

    @MainActor
    func testABoardPassesTheAuditAtTheLargestText() throws {
        let journey = JourneyApp()
        openABoard(journey)
        try audit(journey)
    }

    /// The rows that the panel's edge cuts as the board opens are in full view here.
    @MainActor
    func testAScrolledBoardPassesTheAuditAtTheLargestText() throws {
        let journey = JourneyApp()
        openABoard(journey)
        journey.app.scrollViews.firstMatch.swipeUp(velocity: .slow)
        try audit(journey)
    }

    @MainActor
    private func openABoard(_ journey: JourneyApp) {
        journey.launch(.map, largeText: true)
        MapScreen(journey: journey).openFirstTrain()
        let station = TrainScreen(journey: journey).openPlace()
        BoardScreen(journey: journey).expectBoard(of: station)
    }

    @MainActor
    func testHighContrastTurnsOnAtTheLargestText() {
        let journey = JourneyApp()
        journey.launch(.map, largeText: true)
        let about = AboutScreen(journey: journey)
        about.open()
        let contrast = journey.app.switches.matching(identifier: A11yID.About.highContrast).firstMatch
        for _ in 0..<4 where !contrast.isHittable { journey.app.swipeUp() }
        journey.wait(for: contrast, "the High contrast switch", on: "About")
        XCTAssertEqual(contrast.value as? String, "0", "About: High contrast is on before the tap")
        contrast.switches.firstMatch.tap()
        let on = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: contrast)
        XCTAssertEqual(
            XCTWaiter.wait(for: [on], timeout: 5), .completed,
            "About: High contrast is \(contrast.value ?? "gone") after the tap, not 1")
        about.close()
    }

    /// Waits until the picture stops changing. A panel on its way up gives false contrast issues,
    /// and the map draws its place names a moment after its trains.
    @MainActor
    private func holdStill(_ journey: JourneyApp) {
        var last = Data()
        for _ in 0..<10 {
            let picture = journey.app.screenshot().pngRepresentation
            if picture == last { break }
            last = picture
        }
    }

    /// Audits the screen. Contrast goes first and alone: the other checks change the text size,
    /// and after that the audit no longer names the element of a contrast issue, or gives a frame
    /// from the list's new place.
    @MainActor
    private func audit(_ journey: JourneyApp, for types: XCUIAccessibilityAuditType = .all) throws {
        holdStill(journey)
        if types.contains(.contrast) {
            try journey.app.performAccessibilityAudit(for: .contrast) { Self.isCutByItsList($0, in: journey.app) }
        }
        try journey.app.performAccessibilityAudit(for: types.subtracting(.contrast), Self.isMapKitsLegalLink)
    }

    /// A list row that the list's edge cuts, or hides past it: the audit measures the whole
    /// frame, also the part that is not drawn, so it measures the tab bar or the map there. Only
    /// that row's contrast is left out, so each screen is audited where whole rows show too.
    @MainActor
    private static func isCutByItsList(_ issue: XCUIAccessibilityAuditIssue, in app: XCUIApplication) -> Bool {
        guard issue.auditType == .contrast, let element = issue.element else { return false }
        let (label, frame) = (element.label, element.frame)
        let lists = app.collectionViews.allElementsBoundByIndex + app.scrollViews.allElementsBoundByIndex
        return lists.contains { list in
            !list.frame.insetBy(dx: -1, dy: -1).contains(frame)
                && list.staticTexts.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
                    .contains { $0.frame == frame }
        }
    }

    /// MapKit owns the size of its Legal link: only that link's hit-area issue is left out.
    private static func isMapKitsLegalLink(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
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
