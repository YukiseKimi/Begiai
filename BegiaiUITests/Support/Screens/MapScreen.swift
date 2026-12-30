import XCTest

@MainActor
struct MapScreen {
    let journey: JourneyApp

    func expectEveryCountedTrainOnTheMap(file: StaticString = #filePath, line: UInt = #line) {
        let header = journey.wait(
            for: journey.element(A11yID.Map.runningCount), "the running count", on: "Map",
            timeout: 15, file: file, line: line)
        let count = Int(header.value as? String ?? "") ?? 0
        XCTAssertGreaterThan(count, 0, "Map: no train runs at the sealed time", file: file, line: line)
        // The header can show before the map has drawn its markers.
        let trains = journey.app.descendants(matching: .any).matching(identifier: A11yID.Map.train)
        let drawn = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in trains.count == count }, object: nil)
        _ = XCTWaiter.wait(for: [drawn], timeout: 10)
        XCTAssertEqual(
            trains.count, count, "Map: the header counts \(count) trains, the map shows \(trains.count)",
            file: file, line: line)
    }

    func starTopLine(file: StaticString = #filePath, line: UInt = #line) -> String {
        let name = journey.wait(for: journey.element(A11yID.Map.lineName), "the top line", on: "Map", file: file, line: line).label
        journey.wait(for: journey.element(A11yID.Map.lineStar), "the top line's star", on: "Map", file: file, line: line).tap()
        return name
    }

    /// Taps the top line row in the map panel to open its detail page, and returns the line's name.
    @discardableResult
    func openTopLine(file: StaticString = #filePath, line: UInt = #line) -> String {
        let row = journey.wait(for: journey.element(A11yID.Map.lineName), "the top line", on: "Map", file: file, line: line)
        let label = row.label
        let name =
            if let comma = label.range(of: ", ", options: .backwards) {
                String(label[..<comma.lowerBound])
            } else {
                label
            }
        row.tap()
        return name
    }

    func showStarred(file: StaticString = #filePath, line: UInt = #line) {
        let filter = journey.wait(for: journey.element(A11yID.Map.filter), "the line filter", on: "Map", file: file, line: line)
        journey.wait(for: filter.buttons["Starred"], "the Starred segment", on: "Map", file: file, line: line).tap()
    }

    func expectOnlyLine(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let names = journey.app.descendants(matching: .any).matching(identifier: A11yID.Map.lineName)
        let settled = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in names.count == 1 && names.firstMatch.label == name }, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [settled], timeout: 5), .completed,
            "Map (Starred): the list is \(names.allElementsBoundByIndex.map(\.label)), not [\(name)]", file: file, line: line)
    }

    @discardableResult
    func openFirstTrain(file: StaticString = #filePath, line: UInt = #line) -> String {
        guard let train = movingTrainsAboveThePanel(file: file, line: line).first else {
            XCTFail("Map: no train shows above the panel", file: file, line: line)
            return ""
        }
        return open(train, file: file, line: line)
    }

    /// Opens the first train above the panel, or the first to one of `destinations`, in order,
    /// for the shots. A station's name is the same in each language, so this works in any
    /// language. A tap on the centre of a train at a station opens the station, so where that
    /// happens it goes back and taps the train beyond the station's ring, above, below or to a
    /// side. A tap beside the train can open a train next to it, so the page's route must end
    /// at the station; a train that another marker covers is left for the next.
    func openFirstTrain(to destinations: [String], file: StaticString = #filePath, line: UInt = #line) {
        guard !destinations.isEmpty else {
            if let first = movingTrainsAboveThePanel(file: file, line: line).first {
                journey.spot(centre(of: first.frame)).tap()
            }
            return
        }
        journey.wait(for: journey.element(A11yID.Map.train), "a train", on: "Map", file: file, line: line)
        let sight = mapInSight(file: file, line: line)
        // A name can come through the environment with its letters decomposed, “e” and “˙”.
        let names = destinations.map(\.precomposedStringWithCanonicalMapping)
        let title = journey.element(A11yID.Train.title)
        // The trains move on, so a train covered now may be clear a few seconds later.
        for _ in 0..<4 {
            let all = journey.app.descendants(matching: .any).matching(identifier: A11yID.Map.train).allElementsBoundByIndex
            // “Train to Kaunas, scheduled”, “Traukinys į stotį Kaunas, pagal tvarkaraštį”.
            let trains = names.flatMap { name in
                all.filter {
                    $0.label.precomposedStringWithCanonicalMapping.contains(name + ",") && $0.isHittable
                        && sight.contains(centre(of: $0.frame))
                }
                .map { (name, $0.frame) }
            }
            for (name, train) in trains {
                let reach = train.height * 0.38
                let spots = [(0, 0), (0, reach), (0, -reach), (reach, 0), (-reach, 0)]
                    .map { CGPoint(x: train.midX + $0.0, y: train.midY + $0.1) }
                for spot in spots {
                    journey.spot(spot).tap()
                    if title.waitForExistence(timeout: 3) {
                        if title.label.precomposedStringWithCanonicalMapping.hasSuffix(name) { return }
                        TrainScreen(journey: journey).back(file: file, line: line)
                        _ = title.waitForNonExistence(timeout: 3)
                    }
                    let board = journey.element(A11yID.Board.back)
                    if board.exists { board.tap() }
                }
            }
            _ = XCTWaiter.wait(for: [XCTestExpectation(description: "move")], timeout: 5)
        }
        XCTFail("Map: no train to \(destinations.formatted()) opens from above the panel", file: file, line: line)
    }

    /// Opens the first train whose page has another route than `route` (“Vilnius → Kaunas”),
    /// and returns its route. Each train with that route opens and closes again.
    func openFirstTrain(otherThan route: String, file: StaticString = #filePath, line: UInt = #line) -> String {
        let page = TrainScreen(journey: journey)
        for train in movingTrainsAboveThePanel(file: file, line: line) {
            open(train, file: file, line: line)
            let opened = page.route(file: file, line: line)
            if opened != route { return opened }
            page.back(file: file, line: line)
            expectLines(file: file, line: line)
        }
        XCTFail("Map: no train above the panel goes other than \(route)", file: file, line: line)
        return ""
    }

    /// A train marker read from a single accessibility snapshot.
    private struct TrainMark {
        let label: String
        let frame: CGRect
    }

    /// The trains above the panel that a tap opens: moving, so the tap opens the train and
    /// not its station, and clear of every station marker, every standing train, and every floating
    /// map HUD control. Read from one snapshot (1 IPC).
    private func movingTrainsAboveThePanel(file: StaticString, line: UInt) -> [TrainMark] {
        journey.wait(for: journey.element(A11yID.Map.train), "a train", on: "Map", file: file, line: line)
        let sight = mapInSight(file: file, line: line)
        let nodes = journey.snapshotElements(identifiers: [
            A11yID.Map.train, A11yID.Map.station, A11yID.Map.statusPill,
            A11yID.Map.locate, A11yID.Map.perspective, A11yID.Map.fitNetwork,
            A11yID.Map.displayOptions, A11yID.About.open,
        ])
        let blocked = nodes.filter { $0.identifier != A11yID.Map.train || Self.standsAt(node: $0) != nil }.map(\.frame)
        return nodes.compactMap { node -> TrainMark? in
            guard node.identifier == A11yID.Map.train,
                !node.frame.isEmpty,
                sight.contains(centre(of: node.frame)),
                Self.standsAt(node: node) == nil,
                blocked.allSatisfy({ !$0.intersects(node.frame) })
            else { return nil }
            return TrainMark(label: node.label, frame: node.frame)
        }
    }

    /// Taps a train and returns its destination, from its VoiceOver label.
    @discardableResult
    private func open(_ train: TrainMark, file: StaticString, line: UInt) -> String {
        let label = train.label
        journey.spot(centre(of: train.frame)).tap()
        guard let range = label.range(of: "Train to "), let end = label.range(of: ", scheduled") else {
            XCTFail("Map: a train reads \(label)", file: file, line: line)
            return ""
        }
        return String(label[range.upperBound..<end.lowerBound])
    }

    /// The station a train stands at, from its VoiceOver value “Standing at Vilnius”; nil while
    /// it runs. The station's own marker under the train is hidden from VoiceOver.
    static func standsAt(value: Any?) -> String? {
        guard let value = value as? String, value.hasPrefix(standingPrefix) else { return nil }
        return String(value.dropFirst(standingPrefix.count))
    }

    private static func standsAt(node: XCUIElementSnapshot) -> String? {
        node.identifier == A11yID.Map.train ? standsAt(value: node.value) : nil
    }

    private static let standingPrefix = "Standing at "

    /// Opens a train that stands at a station at country zoom. A tap on its centre opens the
    /// station, so the tap goes on the train beyond its station ring. Tries each such train.
    /// Returns the station's name, or nil when no train stands at a station.
    func openTrainStandingAtAStation(file: StaticString = #filePath, line: UInt = #line) -> String? {
        journey.wait(for: journey.element(A11yID.Map.train), "a train", on: "Map", file: file, line: line)
        let sight = mapInSight(file: file, line: line)
        let trains = journey.app.descendants(matching: .any).matching(identifier: A11yID.Map.train).allElementsBoundByIndex
            .filter { Self.standsAt(value: $0.value) != nil }
            .map(\.frame).filter { sight.contains(centre(of: $0)) }
        let page = TrainScreen(journey: journey)
        for train in trains {
            // On the train beyond its station ring: past the ring radius (8 points at city zoom, 6 at
            // country zoom), inside the train.
            journey.spot(CGPoint(x: train.midX, y: train.midY + train.height * 0.38)).tap()
            let now = journey.element(A11yID.Train.now)
            guard now.waitForExistence(timeout: 3) else { continue }
            if now.label.hasPrefix("At ") { return page.place(file: file, line: line) }
            page.back(file: file, line: line)
        }
        return nil
    }

    /// The button over a chosen train names its station, and a tap opens the station's board.
    func openStationChip(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let chip = journey.wait(
            for: journey.element(A11yID.Map.stationChip), "the station button over the train", on: "Map", file: file, line: line)
        XCTAssertEqual(chip.label, name, "Map: the station button reads \(chip.label), not \(name)", file: file, line: line)
        chip.tap()
    }

    /// A starred station shows above the lines with its next train, and a tap opens its board.
    func openStarredStation(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = journey.wait(
            for: journey.element(A11yID.Map.starredStation), "the starred station", on: "Map", file: file, line: line)
        XCTAssertTrue(
            row.label.hasPrefix(name) && (row.label.contains("Next: ") || row.label.contains("No trains")),
            "Map: the starred station reads \(row.label)", file: file, line: line)
        row.tap()
    }

    /// Types into the station search above the line filter, expects the stations found to be
    /// just `expected`, in that order, and opens the first one.
    func searchStation(_ query: String, expect expected: [String], file: StaticString = #filePath, line: UInt = #line) {
        let field = journey.wait(for: journey.element(A11yID.Map.search), "the station search", on: "Map", file: file, line: line)
        field.tap()
        field.typeText(query)
        let results = journey.app.descendants(matching: .any).matching(identifier: A11yID.Map.searchResult)
        let settled = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in results.count == expected.count && results.allElementsBoundByIndex.map(\.label) == expected },
            object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [settled], timeout: 5), .completed,
            "Map (search): \(query) finds \(results.allElementsBoundByIndex.map(\.label)), not \(expected)",
            file: file, line: line)
        results.firstMatch.tap()
    }

    /// Types into the unified search field, verifies both a matching station and a matching line
    /// appear, and opens the matching line's detail page.
    func searchLine(
        _ query: String, expectingStation station: String, andLinePrefix linePrefix: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let field = journey.wait(for: journey.element(A11yID.Map.search), "the search field", on: "Map", file: file, line: line)
        field.tap()
        field.typeText(query)
        let stations = journey.app.descendants(matching: .any).matching(identifier: A11yID.Map.searchResult)
        let lines = journey.app.descendants(matching: .any).matching(identifier: A11yID.Map.lineSearchResult)
        let settled = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                stations.allElementsBoundByIndex.contains { $0.label == station }
                    && lines.allElementsBoundByIndex.contains { $0.label.hasPrefix(linePrefix) }
            }, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [settled], timeout: 5), .completed,
            "Map (search): \(query) found stations \(stations.allElementsBoundByIndex.map(\.label)) "
                + "and lines \(lines.allElementsBoundByIndex.map(\.label)), expected \(station) and \(linePrefix)…",
            file: file, line: line)
        let target = lines.allElementsBoundByIndex.first { $0.label.hasPrefix(linePrefix) }
        XCTAssertNotNil(target, "Map (search): no line result starting with \(linePrefix)", file: file, line: line)
        target?.tap()
    }

    /// The glass column that holds the panel beside the map on a wide screen, such as the open
    /// iPhone Duo. An iPhone has none: its panel is a sheet over the bottom of the map.
    var column: XCUIElement { journey.element(A11yID.Map.column) }

    /// True on a wide screen, where the panel is a column with no heights to drag or step.
    func hasColumn(file: StaticString = #filePath, line: UInt = #line) -> Bool {
        expectLines(file: file, line: line)
        return column.exists
    }

    /// Taps the label of the train to `destination` nearest the middle of the map, not its
    /// marker. Labels show at city zoom, as after Follow. VoiceOver reads no label, and a label
    /// takes the first free side of its marker, so the tap tries each side in the app's order,
    /// right, left, below, above, until the train's page opens.
    func tapLabel(ofTrainTo destination: String, file: StaticString = #filePath, line: UInt = #line) {
        let sight = followSight(file: file, line: line)
        let middle = CGPoint(x: sight.midX, y: sight.midY)
        let trains = journey.app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", A11yID.Map.train))
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Train to \(destination),"))
        let nearest = trains.allElementsBoundByIndex.min {
            hypot($0.frame.midX - middle.x, $0.frame.midY - middle.y) < hypot($1.frame.midX - middle.x, $1.frame.midY - middle.y)
        }
        guard let frame = nearest?.frame else {
            return XCTFail("Map: no train to \(destination) shows", file: file, line: line)
        }
        // The app's gaps: 0.65 of the marker's width and 4 points sideways, half of it and 4 points
        // up or down; then a few points into the label.
        let (across, down) = (frame.width * 0.65 + 4 + 12, frame.width / 2 + 4 + 8)
        let sides = [CGVector(dx: across, dy: 0), CGVector(dx: -across, dy: 0), CGVector(dx: 0, dy: down), CGVector(dx: 0, dy: -down)]
        let title = journey.element(A11yID.Train.title)
        for side in sides where !title.exists {
            journey.spot(CGPoint(x: frame.midX + side.dx, y: frame.midY + side.dy)).tap()
            _ = title.waitForExistence(timeout: 2)
        }
    }

    /// Once the map follows a train to `destination`, such a train stands near the middle of
    /// the map in sight: beside the column, or above the panel and under the status bar.
    func expectTrainFollowed(to destination: String, file: StaticString = #filePath, line: UInt = #line) {
        expectTrain(to: destination, inTheMiddle: true, file: file, line: line)
    }

    /// Once the map was moved away from a followed train to `destination`, no such train
    /// stands near the middle of the map in sight.
    func expectTrainLetGo(to destination: String, file: StaticString = #filePath, line: UInt = #line) {
        expectTrain(to: destination, inTheMiddle: false, file: file, line: line)
    }

    private func expectTrain(to destination: String, inTheMiddle: Bool, file: StaticString, line: UInt) {
        let sight = followSight(file: file, line: line)
        let middle = CGPoint(x: sight.midX, y: sight.midY)
        let trains = journey.app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", A11yID.Map.train))
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Train to \(destination),"))
        // The marker centre is the square's midpoint (labels sit in separate annotations).
        let marker = { (frame: CGRect) in CGPoint(x: frame.midX, y: frame.midY) }
        let centred = {
            trains.allElementsBoundByIndex.contains { hypot(marker($0.frame).x - middle.x, marker($0.frame).y - middle.y) < 40 }
        }
        // Let go, the train is still on the map, only away from the middle.
        let expected = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in inTheMiddle ? centred() : trains.count > 0 && !centred() }, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [expected], timeout: 10), .completed,
            "Map: \(inTheMiddle ? "no train to \(destination) stands" : "no train to \(destination) shows, or one stands") near "
                + "\(middle), the middle of the map in sight: "
                + trains.allElementsBoundByIndex.map { "\($0.frame)" }.joined(separator: ", "), file: file, line: line)
    }

    /// The map that the camera keeps a followed train in the middle of. Above the sheet it starts
    /// under the status bar, where the Locate button stands at the top of the map's safe area.
    private func followSight(file: StaticString, line: UInt) -> CGRect {
        guard !column.exists else { return mapInSight(file: file, line: line) }
        let top = journey.wait(for: journey.element(A11yID.Map.locate), "the Locate button", on: "Map", file: file, line: line)
            .frame.minY
        let panel = journey.wait(for: journey.element(A11yID.Map.panel), "the panel's handle", on: "Map", file: file, line: line)
        return CGRect(x: 0, y: top, width: journey.window.frame.width, height: panel.frame.minY - top)
    }

    /// The map where the panel does not cover it, above a half-height sheet or before the column,
    /// and inside the map's safe area. The Locate button stands at the top and trailing edges of
    /// that area. Outside it, iOS takes a tap: on the open iPhone Duo the status bar stands down
    /// the top right of the map, and a tap on a station there opens Control Centre.
    private func mapInSight(file: StaticString, line: UInt) -> CGRect {
        let locate = journey.wait(for: journey.element(A11yID.Map.locate), "the Locate button", on: "Map", file: file, line: line)
            .frame
        let size = journey.window.frame.size
        let bottom = column.exists ? size.height : size.height * 0.45
        return CGRect(x: 0, y: locate.minY, width: locate.maxX, height: bottom - locate.minY)
    }

    /// The map where the panel does not cover it, `margin` points from the panel's edge.
    private func clearOfThePanel(by margin: CGFloat, file: StaticString, line: UInt) -> CGRect {
        let size = journey.window.frame.size
        if column.exists { return CGRect(x: 0, y: 0, width: column.frame.minX - margin, height: size.height) }
        let panel = journey.wait(for: journey.element(A11yID.Map.panel), "the panel's handle", on: "Map", file: file, line: line)
        return CGRect(x: 0, y: 0, width: size.width, height: panel.frame.minY - margin)
    }

    private func centre(of frame: CGRect) -> CGPoint {
        CGPoint(x: frame.midX, y: frame.midY)
    }

    /// The panel's handle says how tall the panel is: Small, Half or Full. A column has no
    /// heights: it stays beside the map at the screen's full height.
    func expectPanel(_ height: String, file: StaticString = #filePath, line: UInt = #line) {
        if column.exists {
            XCTAssertTrue(column.isHittable, "Map: the column does not show", file: file, line: line)
            return
        }
        let handle = journey.wait(for: journey.element(A11yID.Map.panel), "the panel's handle", on: "Map", file: file, line: line)
        let said = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", height), object: handle)
        XCTAssertEqual(
            XCTWaiter.wait(for: [said], timeout: 3), .completed,
            "Map: the panel's handle says \(handle.value ?? "nothing"), not \(height)", file: file, line: line)
    }

    func tapPanelHandle(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Map.panel), "the panel's handle", on: "Map", file: file, line: line).tap()
    }

    /// Holds the panel's handle and drags it slowly to `height` of the screen from the top, the
    /// way a finger moves it, so that the panel follows the finger the whole way.
    func dragPanelHandle(toHeight height: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        let handle = journey.wait(for: journey.element(A11yID.Map.panel), "the panel's handle", on: "Map", file: file, line: line)
        let size = journey.window.frame.size
        let target = journey.spot(CGPoint(x: size.width * 0.5, y: size.height * height))
        handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.2, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// Taps the map above the panel where no train or station is, as a rider taps outside the panel.
    func tapOutsideThePanel(file: StaticString = #filePath, line: UInt = #line) {
        emptySpot(file: file, line: line)?.tap()
    }

    /// Double-taps the map above the panel where no train or station is, as a rider zooms in.
    func doubleTapOutsideThePanel(file: StaticString = #filePath, line: UInt = #line) {
        emptySpot(file: file, line: line)?.doubleTap()
    }

    /// Taps the map above the panel with a finger that slides 5 points, as on a moving train.
    func shakyTapOutsideThePanel(file: StaticString = #filePath, line: UInt = #line) {
        guard let spot = emptySpot(file: file, line: line) else { return }
        spot.press(forDuration: 0.05, thenDragTo: spot.withOffset(CGVector(dx: 3, dy: 4)))
    }

    /// Drags the map from a spot above the panel where no train or station is, as a rider moves
    /// the map: a little, or `far`, enough to move a followed train well away from the middle.
    func dragOutsideThePanel(far: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        guard let spot = emptySpot(file: file, line: line) else { return }
        spot.press(forDuration: 0.05, thenDragTo: spot.withOffset(far ? CGVector(dx: 60, dy: -60) : CGVector(dx: 20, dy: 15)))
    }

    /// A spot of the map above the panel, clear of the trains, the stations, the status bar, the
    /// buttons at the top right and the panel's top edge.
    private func emptySpot(file: StaticString, line: UInt) -> XCUICoordinate? {
        let sight = clearOfThePanel(by: 40, file: file, line: line)
        // Beside a column the buttons at the top right stand where the spots are.
        let markers = journey.snapshotElements(identifiers: [
            A11yID.Map.train, A11yID.Map.station, A11yID.Map.perspective, A11yID.Map.fitNetwork,
            A11yID.Map.locate, A11yID.Map.statusPill, A11yID.Map.scrubberPlay, A11yID.Map.scrubberTimeline,
            A11yID.Map.scrubberNow, A11yID.Map.displayOptions, A11yID.About.open,
        ]).map { $0.frame.insetBy(dx: -30, dy: -30) }
        let size = journey.window.frame.size
        let spots = stride(from: 0.15, through: 0.6, by: 0.05).flatMap { x in
            stride(from: 0.15, to: 0.45, by: 0.03).map { y in CGPoint(x: size.width * x, y: size.height * y) }
        }
        guard let spot = spots.first(where: { spot in sight.contains(spot) && markers.allSatisfy { !$0.contains(spot) } })
        else {
            XCTFail("Map: no empty spot of the map shows above the panel", file: file, line: line)
            return nil
        }
        return journey.spot(spot)
    }

    func expectNoPage(file: StaticString = #filePath, line: UInt = #line) {
        expectLines(file: file, line: line)
        XCTAssertFalse(journey.element(A11yID.Train.title).exists, "Map: the train page is still open", file: file, line: line)
        XCTAssertFalse(journey.element(A11yID.Board.title).exists, "Map: the station board is still open", file: file, line: line)
        XCTAssertFalse(journey.element(A11yID.LineDetail.title).exists, "Map: the line detail page is still open", file: file, line: line)
    }

    func expectLines(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Map.runningCount), "the running count", on: "Map", file: file, line: line)
    }

    func openStationAboveThePanel(file: StaticString = #filePath, line: UInt = #line) -> String {
        journey.wait(for: journey.element(A11yID.Map.station), "a station", on: "Map", file: file, line: line)
        let sight = mapInSight(file: file, line: line)
        let stations = journey.app.descendants(matching: .any).matching(identifier: A11yID.Map.station).allElementsBoundByIndex
        let blocked = journey.snapshotElements(identifiers: [
            A11yID.Map.train, A11yID.Map.statusPill, A11yID.Map.locate,
            A11yID.Map.perspective, A11yID.Map.fitNetwork, A11yID.Map.displayOptions, A11yID.About.open,
        ]).map(\.frame)
        let clear = { (station: XCUIElement) in blocked.allSatisfy { !$0.intersects(station.frame) } }
        guard let station = stations.first(where: { $0.isHittable && sight.contains(centre(of: $0.frame)) && clear($0) }) else {
            XCTFail("Map: no station shows above the panel", file: file, line: line)
            return ""
        }
        let name = station.label
        station.tap()
        return name
    }

    /// Taps the centre of a station ring that a standing train covers, and returns the station's
    /// name, read from the train, or nil when no train stands at a station above the panel.
    func openStationUnderATrain(file: StaticString = #filePath, line: UInt = #line) -> String? {
        journey.wait(for: journey.element(A11yID.Map.train), "a train", on: "Map", file: file, line: line)
        let sight = mapInSight(file: file, line: line)
        let trains = journey.app.descendants(matching: .any).matching(identifier: A11yID.Map.train).allElementsBoundByIndex
            .map { (frame: $0.frame, station: Self.standsAt(value: $0.value)) }
        // A ring that only trains standing at that station cover, each centred on it, so
        // whichever one takes the tap, the tap is on its station ring.
        guard
            let standing = trains.first(where: { candidate in
                guard let station = candidate.station else { return false }
                let middle = centre(of: candidate.frame)
                let over = trains.filter { $0.frame.contains(middle) }
                return sight.contains(middle)
                    && over.allSatisfy { train in
                        train.station == station && hypot(train.frame.midX - middle.x, train.frame.midY - middle.y) < 4
                    }
            }),
            let name = standing.station
        else { return nil }
        journey.spot(centre(of: standing.frame)).tap()
        return name
    }

    func expectFirstTrain(file: StaticString = #filePath, line: UInt = #line) {
        let card = journey.wait(
            for: journey.element(A11yID.Map.firstTrain), "the first train", on: "Map at night",
            file: file, line: line)
        XCTAssertTrue(card.label.contains("→"), "Map at night: the card reads \(card.label)", file: file, line: line)
        let trains = journey.app.descendants(matching: .any).matching(identifier: A11yID.Map.train)
        XCTAssertEqual(trains.count, 0, "Map at night: \(trains.count) trains show", file: file, line: line)
    }

    /// The note that the timetable is old, with its day and month: “17 Nov” or “Nov 17”, as the locale writes it.
    func expectStaleNote(day: Int, month: String, file: StaticString = #filePath, line: UInt = #line) {
        let note = journey.wait(for: journey.element(A11yID.Timetable.stale), "the old-timetable note", on: "Map", file: file, line: line)
        let dated = note.label.contains("\(day) \(month)") || note.label.contains("\(month) \(day)")
        XCTAssertTrue(note.label.hasPrefix("Timetable from") && dated, "Map: the note reads \(note.label)", file: file, line: line)
    }

    func expectNoStaleNote(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Map.runningCount), "the running count", on: "Map", file: file, line: line)
        XCTAssertFalse(journey.element(A11yID.Timetable.stale).exists, "Map: a fresh timetable says it is old", file: file, line: line)
    }

    /// The trains on the screen above the panel, or before the column. Fewer show once the map zooms in.
    func trainsInSight(file: StaticString = #filePath, line: UInt = #line) -> Int {
        journey.wait(for: journey.element(A11yID.Map.train), "a train", on: "Map", timeout: 15, file: file, line: line)
        let sight = clearOfThePanel(by: 0, file: file, line: line)
        return journey.snapshotElements(identifiers: [A11yID.Map.train])
            .count { sight.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
    }

    /// The width of a train marker on the map, in points.
    func trainWidth(file: StaticString = #filePath, line: UInt = #line) -> CGFloat {
        journey.wait(for: journey.element(A11yID.Map.train), "a train", on: "Map", timeout: 15, file: file, line: line).frame.width
    }

    private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    func expectNoLocationPrompt(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Map.runningCount), "the running count", on: "Map", file: file, line: line)
        XCTAssertFalse(
            springboard.alerts.firstMatch.exists || journey.app.alerts.firstMatch.exists,
            "Map: a prompt shows before any tap", file: file, line: line)
    }

    func tapLocate(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Map.locate), "the Locate button", on: "Map", file: file, line: line).tap()
    }

    func togglePerspective(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Map.perspective), "the 3D/2D button", on: "Map", file: file, line: line).tap()
    }

    func expectPerspective(is3D: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let button = journey.wait(for: journey.element(A11yID.Map.perspective), "the 3D/2D button", on: "Map", file: file, line: line)
        let expected = is3D ? "Switch to 2D map" : "Switch to 3D map"
        let matched = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in button.label == expected }, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [matched], timeout: 5), .completed,
            "Map: the perspective button reads \(button.label), expected \(expected)", file: file, line: line)
    }

    func tapFitNetwork(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Map.fitNetwork), "the fit Lithuania button", on: "Map", file: file, line: line).tap()
    }

    func expectStatusPill(time expectedTime: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let pill = journey.wait(for: journey.element(A11yID.Map.statusPill), "the map status pill", on: "Map", file: file, line: line)
        if let expectedTime {
            let matched = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in pill.label.contains(expectedTime) }, object: nil)
            XCTAssertEqual(
                XCTWaiter.wait(for: [matched], timeout: 5), .completed,
                "Map: the status pill reads \(pill.label), expected time \(expectedTime)", file: file, line: line)
        }
        XCTAssertTrue(
            pill.label.localizedCaseInsensitiveContains("train"),
            "Map: the status pill reads \(pill.label), expected a train count", file: file, line: line)
    }

    func expectStatusPillTime(not excludedTime: String, file: StaticString = #filePath, line: UInt = #line) {
        let pill = journey.wait(for: journey.element(A11yID.Map.statusPill), "the map status pill", on: "Map", file: file, line: line)
        let changed = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in !pill.label.contains(excludedTime) }, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [changed], timeout: 5), .completed,
            "Map: the status pill stayed at \(pill.label), expected time other than \(excludedTime)", file: file, line: line)
    }

    func expectScrubberCollapsed(file: StaticString = #filePath, line: UInt = #line) {
        _ = journey.wait(for: journey.element(A11yID.Map.statusPill), "the map status pill", on: "Map", file: file, line: line)
        XCTAssertFalse(
            journey.element(A11yID.Map.scrubberTimeline).exists,
            "Map: the timetable scrubber should start collapsed", file: file, line: line)
    }

    func toggleScrubber(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Map.statusPill), "the map status pill", on: "Map", file: file, line: line).tap()
    }

    func expectScrubberExpanded(file: StaticString = #filePath, line: UInt = #line) {
        _ = journey.wait(for: journey.element(A11yID.Map.scrubberPlay), "the scrubber play button", on: "Map", file: file, line: line)
        _ = journey.wait(for: journey.element(A11yID.Map.scrubberTimeline), "the scrubber timeline", on: "Map", file: file, line: line)
        _ = journey.wait(for: journey.element(A11yID.Map.scrubberNow), "the scrubber Now button", on: "Map", file: file, line: line)
    }

    func scrubTimeline(toFraction fraction: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        let timeline = journey.wait(
            for: journey.element(A11yID.Map.scrubberTimeline), "the scrubber timeline", on: "Map", file: file, line: line)
        let start = timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let target = timeline.coordinate(withNormalizedOffset: CGVector(dx: fraction, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: target)
    }

    func statusPillLabel(file: StaticString = #filePath, line: UInt = #line) -> String {
        journey.wait(for: journey.element(A11yID.Map.statusPill), "the map status pill", on: "Map", file: file, line: line).label
    }

    func expectStatusPillLabel(changesFrom previous: String, timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line)
    {
        let pill = journey.wait(for: journey.element(A11yID.Map.statusPill), "the map status pill", on: "Map", file: file, line: line)
        let changed = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in pill.label != previous }, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [changed], timeout: timeout), .completed,
            "Map: the status pill stayed at \(pill.label), expected playback to advance past \(previous)",
            file: file, line: line)
    }

    func toggleScrubberPlay(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Map.scrubberPlay), "the scrubber play button", on: "Map", file: file, line: line).tap()
    }

    func tapScrubberNow(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Map.scrubberNow), "the scrubber Now button", on: "Map", file: file, line: line).tap()
    }

    func openDisplayOptions(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Map.displayOptions), "the Display options button", on: "Map", file: file, line: line)
            .tap()
        journey.wait(
            for: journey.element(A11yID.Map.appearancePicker), "the map appearance picker", on: "Display options", file: file, line: line)
    }

    func selectAppearance(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let picker = journey.wait(
            for: journey.element(A11yID.Map.appearancePicker), "the map appearance picker", on: "Display options", file: file, line: line)
        let segment = journey.wait(
            for: picker.buttons[name], "the \(name) appearance segment", on: "Display options", file: file, line: line)
        segment.tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: segment)
        XCTAssertEqual(
            XCTWaiter.wait(for: [selected], timeout: 3), .completed,
            "Display options: \(name) did not become selected", file: file, line: line)
    }

    func dismissDisplayOptions(file: StaticString = #filePath, line: UInt = #line) {
        let picker = journey.element(A11yID.Map.appearancePicker)
        let window = journey.window.frame
        let dismissPoint = CGPoint(x: 24, y: min(window.height - 60, picker.frame.maxY + 140))
        journey.spot(dismissPoint).tap()
        XCTAssertTrue(
            picker.waitForNonExistence(timeout: 5), "Display options: the popover stayed open after tapping outside",
            file: file, line: line)
    }

    func expectControlsClearOfColumn(columnMinX: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        for (id, name) in [
            (A11yID.Map.statusPill, "the map status pill"),
            (A11yID.Map.perspective, "the 3D/2D button"),
            (A11yID.Map.fitNetwork, "the fit Lithuania button"),
            (A11yID.Map.locate, "the Locate button"),
            (A11yID.Map.displayOptions, "the Display options button"),
            (A11yID.About.open, "the About button"),
        ] {
            let button = journey.wait(for: journey.element(id), name, on: "Map", file: file, line: line)
            XCTAssertTrue(button.isHittable, "Map: \(name) is not hittable beside the column", file: file, line: line)
            XCTAssertLessThanOrEqual(
                button.frame.maxX, columnMinX,
                "Map: \(name) (\(button.frame.maxX)) overlaps the column (\(columnMinX))", file: file, line: line)
        }
    }

    func expectLocationPrompt(file: StaticString = #filePath, line: UInt = #line) {
        let shown = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in self.springboard.alerts.firstMatch.exists || self.journey.app.alerts.firstMatch.exists },
            object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [shown], timeout: 10), .completed, "Map: the location prompt never appeared",
            file: file, line: line)
        let alert = springboard.alerts.firstMatch.exists ? springboard.alerts.firstMatch : journey.app.alerts.firstMatch
        XCTAssertGreaterThanOrEqual(alert.buttons.count, 2, "Map: the prompt offers no choice", file: file, line: line)
        alert.buttons.element(boundBy: 1).tap()
    }
}
