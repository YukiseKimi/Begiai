import XCTest

final class StationJourney: JourneyCase {
    @MainActor
    func testATappedStationShowsItsNextDepartures() {
        let journey = JourneyApp()
        journey.launch(.map)

        let station = MapScreen(journey: journey).openStationAboveThePanel()
        let board = BoardScreen(journey: journey)
        board.expectBoard(of: station)
        // The sealed time, 15:55 UTC, is 17:55 in Vilnius.
        board.expectMinutesWithinTheHour(now: (17, 55))
    }

    @MainActor
    func testASearchWithoutLithuanianLettersOpensTheStationsBoard() {
        let journey = JourneyApp()
        journey.launch(.map)
        MapScreen(journey: journey).searchStation("kaisiad", expect: ["Kaišiadorys"])
        BoardScreen(journey: journey).expectBoard(of: "Kaišiadorys")
    }

    @MainActor
    func testAStationUnderATrainStillOpensItsBoard() {
        let journey = JourneyApp()
        journey.launch(.map)
        guard let station = MapScreen(journey: journey).openStationUnderATrain() else {
            XCTFail("Map: at 17:55 no train covers a station above the panel")
            return
        }
        BoardScreen(journey: journey).expectBoard(of: station)
    }

    @MainActor
    func testTappingALineOpensItsDetailAndStopBoard() {
        let journey = JourneyApp()
        journey.launch(.map)
        let map = MapScreen(journey: journey)

        let line = map.openTopLine()
        let detail = LineDetailScreen(journey: journey)
        detail.expectLine(line)

        let stop = detail.openFirstStop()
        let board = BoardScreen(journey: journey)
        board.expectBoard(of: stop)
        board.back()
        map.expectNoPage()
    }

    @MainActor
    func testUnifiedSearchFindsStationsAndLinesWithoutLithuanianLetters() {
        let journey = JourneyApp()
        journey.launch(.map)
        let map = MapScreen(journey: journey)

        map.searchLine("siaul", expectingStation: "Šiauliai", andLinePrefix: "Šiauliai –")
        let detail = LineDetailScreen(journey: journey)
        detail.expectLine(containing: "Šiauliai")
        detail.back()
        map.expectNoPage()
    }

    @MainActor
    func testTappingADepartureOpensItsTrainPage() {
        let journey = JourneyApp()
        journey.launch(.map)

        MapScreen(journey: journey).searchStation("kaisiad", expect: ["Kaišiadorys"])
        let board = BoardScreen(journey: journey)
        board.expectBoard(of: "Kaišiadorys")
        let runningDestination = board.openFirstDeparture()
        let train = TrainScreen(journey: journey)
        train.expectTrain(to: runningDestination)
        train.expectButton(.off)

        train.back()
        let diagram = LineDiagramScreen(journey: journey)
        diagram.open()
        let station = diagram.openAStation()
        board.expectBoard(of: station)
        let futureDestination = board.openFirstDeparture()
        train.expectTrain(to: futureDestination)
        XCTAssertFalse(
            journey.element(A11yID.Train.follow).exists,
            "Train: a future departure should not show the Follow button before it runs")
    }

    @MainActor
    func testAnInterchangeStationShowsChangesAndOpensThatLine() {
        let journey = JourneyApp()
        journey.launch(.map)

        MapScreen(journey: journey).searchStation("vilnius", expect: ["Vilnius"])
        let board = BoardScreen(journey: journey)
        board.expectBoard(of: "Vilnius")
        let mapLine = board.openChangeLine()
        let detail = LineDetailScreen(journey: journey)
        detail.expectLine(mapLine)

        let diagram = LineDiagramScreen(journey: journey)
        diagram.open()
        let beforeLine = diagram.lineName
        let station = diagram.openAStation()
        board.expectBoard(of: station)
        let diagramLine = board.openChangeLine(excluding: beforeLine)
        diagram.expectTheSheetClosed()
        let title = journey.element(A11yID.LineDiagram.page)
        let switched = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", diagramLine), object: title)
        XCTAssertEqual(
            XCTWaiter.wait(for: [switched], timeout: 5), .completed,
            "Line Diagram: tapping \(diagramLine) in Changes left the diagram on \(title.label)")
    }
}
