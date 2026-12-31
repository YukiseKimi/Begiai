import XCTest

@MainActor
struct BoardScreen {
    let journey: JourneyApp

    func expectBoard(of station: String, file: StaticString = #filePath, line: UInt = #line) {
        let title = journey.wait(for: journey.element(A11yID.Board.title), "the station's name", on: "Board", file: file, line: line)
        XCTAssertEqual(title.label, station, "Board: the board is for \(title.label), not \(station)", file: file, line: line)
        let rows = journey.app.descendants(matching: .any).matching(identifier: A11yID.Board.row)
        journey.wait(for: rows.firstMatch, "a departure", on: "Board", file: file, line: line)
        XCTAssertTrue((1...8).contains(rows.count), "Board: \(rows.count) departures, not 1 to 8", file: file, line: line)
    }

    func star(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Board.star), "the star", on: "Board", file: file, line: line).tap()
    }

    func back(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(for: journey.element(A11yID.Board.back), "the Lines button", on: "Board", file: file, line: line).tap()
    }

    /// Taps the first departure on the board and returns its destination name.
    @discardableResult
    func openFirstDeparture(file: StaticString = #filePath, line: UInt = #line) -> String {
        let rows = journey.app.descendants(matching: .any).matching(identifier: A11yID.Board.row)
        let first = journey.wait(for: rows.firstMatch, "a departure", on: "Board", file: file, line: line)
        let parts = first.label.split(separator: ", ").map(String.init)
        let destination = parts.first { part in
            part.wholeMatch(of: /\d{1,2}:\d{2}/) == nil
                && part != "now"
                && part != "Starts here"
                && part.wholeMatch(of: /in \d+ min/) == nil
        }
        guard let destination else {
            XCTFail("Board: could not read destination from departure \(first.label)", file: file, line: line)
            return ""
        }
        first.tap()
        return destination
    }

    /// Scrolls until the Changes section is visible, asserts at least two serving lines, taps the
    /// first hittable line button (excluding `currentLine` if given), and returns its line name.
    @discardableResult
    func openChangeLine(excluding currentLine: String? = nil, file: StaticString = #filePath, line: UInt = #line) -> String {
        let lines = journey.app.descendants(matching: .any).matching(identifier: A11yID.Board.changeLine)
        let boardScroll = journey.app.scrollViews.containing(.any, identifier: A11yID.Board.row).firstMatch
        let pick = {
            lines.allElementsBoundByIndex.first { element in
                guard element.isHittable else { return false }
                return currentLine.map { element.label != $0 } ?? true
            }
        }
        for _ in 0..<6 where pick() == nil {
            let targetScroll = boardScroll.exists ? boardScroll : journey.app.scrollViews.firstMatch
            if targetScroll.exists { targetScroll.swipeUp() }
        }
        journey.wait(for: lines.firstMatch, "a serving line in Changes", on: "Board", file: file, line: line)
        XCTAssertGreaterThanOrEqual(
            lines.count, 2, "Board: expected at least 2 serving lines in Changes, got \(lines.count)",
            file: file, line: line)
        guard let target = pick() else {
            XCTFail(
                "Board: no hittable Change line button found (labels: \(lines.allElementsBoundByIndex.map(\.label)))",
                file: file, line: line)
            return ""
        }
        let name = target.label
        target.tap()
        return name
    }

    /// Each departure within the hour says its minutes from now, and no later one does.
    /// `now` is the sealed time in Vilnius, as hours and minutes.
    /// With `busy`, at least one train leaves within the hour.
    func expectMinutesWithinTheHour(
        now: (hour: Int, minute: Int), busy: Bool = false, file: StaticString = #filePath, line: UInt = #line
    ) {
        let rows = journey.app.descendants(matching: .any).matching(identifier: A11yID.Board.row)
        journey.wait(for: rows.firstMatch, "a departure", on: "Board", file: file, line: line)
        let clock = /(\d{1,2}):(\d{2})/
        let start = now.hour * 60 + now.minute
        var counted = 0
        // The rows go down in time, so a clock time earlier than the row above is the next day.
        var previous = start
        var dayStart = 0
        for row in rows.allElementsBoundByIndex {
            guard let match = row.label.firstMatch(of: clock), let hour = Int(match.1), let minute = Int(match.2) else {
                XCTFail("Board: a departure reads \(row.label)", file: file, line: line)
                continue
            }
            let clockMinute = hour * 60 + minute
            if clockMinute < previous { dayStart += 24 * 60 }
            previous = clockMinute
            let away = dayStart + clockMinute - start
            let expected = away == 0 ? "now" : "in \(away) min"
            if away <= 60 {
                counted += 1
                // The row can show before its countdown does, so wait for it a little.
                let says = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", expected), object: row)
                XCTAssertEqual(
                    XCTWaiter.wait(for: [says], timeout: 3), .completed, "Board: \(row.label) does not say \(expected)",
                    file: file, line: line)
            } else {
                XCTAssertFalse(row.label.contains(" min"), "Board: \(row.label) counts minutes past the hour", file: file, line: line)
            }
        }
        if busy {
            XCTAssertGreaterThan(counted, 0, "Board: no train leaves within the hour", file: file, line: line)
        }
    }
}
