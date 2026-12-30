import XCTest

final class LocateJourney: JourneyCase {
    @MainActor
    func testLocationIsAskedOnlyAfterATapOnLocate() {
        let journey = JourneyApp()
        journey.app.resetAuthorizationStatus(for: .location)
        journey.launch(.map)

        let map = MapScreen(journey: journey)
        map.expectNoLocationPrompt()
        map.tapLocate()
        map.expectLocationPrompt()
    }

    @MainActor
    func testPerspectiveToggles3DAndFitLithuaniaResetsTo2D() {
        let journey = JourneyApp()
        journey.launch(.map)

        let map = MapScreen(journey: journey)
        map.expectPerspective(is3D: false)
        map.togglePerspective()
        map.expectPerspective(is3D: true)
        map.tapFitNetwork()
        map.expectPerspective(is3D: false)
    }

    @MainActor
    func testStatusPillAndDisplayPopoverSyncWithAbout() {
        let journey = JourneyApp()
        journey.launch(.map)

        let map = MapScreen(journey: journey)
        // SealedWorld.day is 15:55 UTC, which is 17:55 in Vilnius (EET).
        map.expectStatusPill(time: "17:55")
        map.openDisplayOptions()
        map.selectAppearance("Dark")
        journey.wait(
            for: journey.app.switches.matching(identifier: A11yID.About.largerMarkers).firstMatch,
            "the Larger markers toggle", on: "Display options")
        journey.wait(
            for: journey.app.switches.matching(identifier: A11yID.About.highContrast).firstMatch,
            "the High contrast toggle", on: "Display options")
        map.dismissDisplayOptions()

        let about = AboutScreen(journey: journey)
        about.open()
        let picker = about.appearancePicker()
        XCTAssertTrue(picker.buttons["Dark"].isSelected, "About: Map appearance did not stay synced to Dark")
        about.close()
    }

    @MainActor
    func testTimetableScrubberExpandsScrubsAndResetsToLive() {
        let journey = JourneyApp()
        journey.launch(.map)

        let map = MapScreen(journey: journey)
        // SealedWorld.day is 15:55 UTC, which is 17:55 in Vilnius (EET).
        map.expectStatusPill(time: "17:55")
        map.expectScrubberCollapsed()

        map.toggleScrubber()
        map.expectScrubberExpanded()

        map.scrubTimeline(toFraction: 0.35)
        map.expectStatusPillTime(not: "17:55")

        let scrubbedLabel = map.statusPillLabel()
        map.toggleScrubberPlay()
        map.expectStatusPillLabel(changesFrom: scrubbedLabel)
        map.toggleScrubberPlay()

        map.tapScrubberNow()
        map.expectStatusPill(time: "17:55")
    }
}
