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
}
