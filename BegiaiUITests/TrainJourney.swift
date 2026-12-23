import XCTest

final class TrainJourney: JourneyCase {
    @MainActor
    func testATappedTrainOpensItsOwnPage() {
        let journey = JourneyApp()
        journey.launch(.map)
        let map = MapScreen(journey: journey)

        let destination = map.openFirstTrain()
        let train = TrainScreen(journey: journey)
        train.expectTrain(to: destination)
        train.expectWhereTheTrainIs()
        train.back()
        map.expectLines()
    }

    @MainActor
    func testATapOnATrainsLabelOpensTheTrain() {
        cleansUpLiveActivities = true
        let journey = JourneyApp()
        journey.launch(.map)
        let map = MapScreen(journey: journey)
        let train = TrainScreen(journey: journey)

        let destination = map.openFirstTrain()
        // Follow zooms the map in to the train, where the labels show.
        train.follow()
        map.expectTrainFollowed(to: destination)
        train.back()
        map.tapLabel(ofTrainTo: destination)
        train.expectTrain(to: destination)
        // Back let the map go, and the Lock Screen kept the train: Show train brings it back.
        train.showTrain()
        train.unfollow()
    }

    @MainActor
    func testWhereTheTrainIsOpensThatStationsBoard() {
        let journey = JourneyApp()
        journey.launch(.map)
        MapScreen(journey: journey).openFirstTrain()
        let station = TrainScreen(journey: journey).openPlace()
        BoardScreen(journey: journey).expectBoard(of: station)
    }

    @MainActor
    func testATrainAtAStationLeadsToTheStation() {
        let journey = JourneyApp()
        journey.launch(.map)
        let map = MapScreen(journey: journey)
        guard let station = map.openTrainStandingAtAStation() else {
            XCTFail("Map: at 17:55 no train stands at a big station above the panel")
            return
        }
        map.openStationChip(station)
        BoardScreen(journey: journey).expectBoard(of: station)
    }

    /// Drag keeps the page open; a shaky tap or double-tap closes the page once without lowering
    /// the panel; a second tap on an empty map lowers the panel on narrow screens.
    @MainActor
    func testMapTapsAndDragsManageTheOpenPage() {
        let journey = JourneyApp()
        journey.launch(.map)
        let map = MapScreen(journey: journey)
        let train = TrainScreen(journey: journey)

        // A drag keeps the open page in place.
        let destination = map.openFirstTrain()
        train.expectTrain(to: destination)
        map.dragOutsideThePanel()
        train.expectTrain(to: destination)

        // A shaky tap (5 pt slide) still closes the page.
        map.shakyTapOutsideThePanel()
        map.expectNoPage()

        // A double-tap closes the page once without also lowering the panel.
        let second = map.openFirstTrain()
        train.expectTrain(to: second)
        map.doubleTapOutsideThePanel()
        map.expectNoPage()
        map.expectPanel("Half")

        // On a narrow screen, another tap on the empty map lowers the panel to Small.
        if !map.hasColumn() {
            map.tapOutsideThePanel()
            map.expectPanel("Small")
        }
    }

    /// With no page open, a double-tap zooms the map, and its taps do not lower the panel:
    /// that would move the map and stop the zoom.
    @MainActor
    func testADoubleTapOnTheMapZoomsAndKeepsThePanel() {
        let journey = JourneyApp()
        journey.launch(.map)
        let map = MapScreen(journey: journey)

        map.expectPanel("Half")
        let before = map.trainsInSight()
        map.doubleTapOutsideThePanel()
        let zoomed = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in map.trainsInSight() < before }, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [zoomed], timeout: 5), .completed,
            "Map: \(map.trainsInSight()) trains show after a double-tap, \(before) before: it did not zoom")
        map.expectPanel("Half")
    }
}
