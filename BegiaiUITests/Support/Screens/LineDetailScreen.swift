import XCTest

@MainActor
struct LineDetailScreen {
    let journey: JourneyApp

    func expectLine(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let title = journey.wait(
            for: journey.element(A11yID.LineDetail.title), "the line's name", on: "Line Detail", file: file, line: line)
        XCTAssertEqual(
            title.label, name, "Line Detail: title is \(title.label), not \(name)", file: file, line: line)
        journey.wait(
            for: journey.element(A11yID.LineDetail.frequency), "the line's frequency", on: "Line Detail", file: file, line: line)
    }

    func expectLine(containing fragment: String, file: StaticString = #filePath, line: UInt = #line) {
        let title = journey.wait(
            for: journey.element(A11yID.LineDetail.title), "the line's name", on: "Line Detail", file: file, line: line)
        XCTAssertTrue(
            title.label.contains(fragment), "Line Detail: title is \(title.label), expected \(fragment)",
            file: file, line: line)
        journey.wait(
            for: journey.element(A11yID.LineDetail.frequency), "the line's frequency", on: "Line Detail", file: file, line: line)
    }

    /// Scrolls until the ordered stops section is hittable, taps the first stop, and returns its name.
    @discardableResult
    func openFirstStop(file: StaticString = #filePath, line: UInt = #line) -> String {
        let stops = journey.app.descendants(matching: .any).matching(identifier: A11yID.LineDetail.stop)
        let list = journey.app.collectionViews.firstMatch
        for _ in 0..<5 where !stops.firstMatch.isHittable {
            if list.exists { list.swipeUp() }
        }
        let first = journey.wait(for: stops.firstMatch, "a stop on the line", on: "Line Detail", file: file, line: line)
        let name = first.label
        first.tap()
        return name
    }

    func back(file: StaticString = #filePath, line: UInt = #line) {
        journey.wait(
            for: journey.element(A11yID.LineDetail.back), "the Lines button", on: "Line Detail", file: file, line: line
        ).tap()
    }
}
