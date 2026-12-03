import XCTest

/// Follow on a train's page puts the train on the Lock Screen and in the Dynamic Island.
/// Each test ends with no Live Activity running.
final class LiveActivityJourney: JourneyCase {
    /// Follow starts the Live Activity of that train, a tap on it opens the train's page with
    /// the map following the train, and Follow off ends it. On the open iPhone Duo it checks all
    /// but the Dynamic Island, then skips to say so.
    @MainActor
    func testFollowPutsTheTrainOnTheLockScreenUntilFollowOff() throws {
        let journey = JourneyApp()
        journey.launch(.map)
        let map = MapScreen(journey: journey)
        let duo = map.hasColumn()
        let destination = map.openFirstTrain()
        let train = TrainScreen(journey: journey)
        let route = train.route()
        let place = train.place()
        train.follow()
        train.back()
        map.expectNoPage()

        let lockScreen = LockScreen(journey: journey)
        if !duo { lockScreen.expectIsland(destination: route.components(separatedBy: " → ").last ?? route) }
        lockScreen.open()
        lockScreen.expectActivity(route: route, place: place)
        lockScreen.openActivity()
        XCTAssertEqual(train.route(), route, "Train: a tap on the Live Activity opened another train")
        train.expectButton(.following)
        map.expectTrainFollowed(to: destination)

        train.unfollow()
        lockScreen.open()
        lockScreen.expectNoActivity()
        lockScreen.close()
        // On a device the open Duo's island stands on the side, in the status bar's column. The
        // Duo simulator (iOS 27.3) draws none: its status bar has no island, as Apple's known issue
        // 187708767 leaves most app extensions unable to run in the Duo runtime.
        try XCTSkipIf(
            duo,
            "Duo: the simulator draws no Dynamic Island, so the island was not checked; the Lock Screen was. Check the island on a device")
    }

    /// A drag on the map lets the train go but keeps it on the Lock Screen. Show train brings
    /// the map back to it and ends nothing; Follow off then ends both.
    @MainActor
    func testADragLetsTheMapGoAndShowTrainBringsItBack() {
        let journey = JourneyApp()
        journey.launch(.map)
        let map = MapScreen(journey: journey)
        let destination = map.openFirstTrain()
        let train = TrainScreen(journey: journey)
        let route = train.route()
        let place = train.place()
        train.follow()
        map.expectTrainFollowed(to: destination)

        map.dragOutsideThePanel(far: true)
        map.expectTrainLetGo(to: destination)
        train.expectButton(.released)
        let lockScreen = LockScreen(journey: journey)
        lockScreen.open()
        lockScreen.expectActivity(route: route, place: place)
        lockScreen.close()

        train.showTrain()
        map.expectTrainFollowed(to: destination)
        lockScreen.open()
        lockScreen.expectActivity(route: route, place: place)
        lockScreen.close()

        train.unfollow()
        lockScreen.open()
        lockScreen.expectNoActivity()
        lockScreen.close()
    }

    /// The followed train outlives a relaunch, and following another train takes its place.
    @MainActor
    func testFollowingAnotherTrainTakesThePlaceOfTheFirst() {
        let journey = JourneyApp()
        journey.launch(.map)
        let map = MapScreen(journey: journey)
        map.openFirstTrain()
        let train = TrainScreen(journey: journey)
        let first = train.route()
        train.follow()

        journey.relaunch()
        let second = map.openFirstTrain(otherThan: first)
        let place = train.place()
        train.follow()

        let lockScreen = LockScreen(journey: journey)
        lockScreen.open()
        lockScreen.expectActivity(route: second, place: place)
        lockScreen.close()
        train.unfollow()
    }

    /// A Live Activity left running makes the next install of the app stop the app that a
    /// test has just launched, and it comes back without its launch arguments. So a test
    /// that fails with a train followed ends its activity: a sealed launch with --reset does.
    override func tearDown() {
        if testRun?.hasSucceeded == false {
            MainActor.assumeIsolated { LockScreen.endActivities() }
        }
        super.tearDown()
    }
}
