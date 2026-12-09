import BegiaiKit
import BegiaiKitTestSupport
import Foundation
import Testing

@Suite("Timetable check", .sealed, .timeLimit(.minutes(1)))
struct TimetableCheckTests {
    @Test func theShippedTimetablePasses() throws {
        try JSONDecoder().decode(Timetable.self, from: Data(contentsOf: SealedWorld.shippedTimetable)).check()
    }

    @Test func emptyCollectionsAndInvalidReferencesFailCheck() {
        var noStations = FourStations.timetable
        noStations.stations = []
        #expect(throws: TimetableProblem.empty("stations")) { try noStations.check() }

        var noLines = FourStations.timetable
        noLines.lines = []
        #expect(throws: TimetableProblem.empty("lines")) { try noLines.check() }

        var noTrips = FourStations.timetable
        noTrips.trips = []
        #expect(throws: TimetableProblem.empty("trips")) { try noTrips.check() }

        var badEnds = FourStations.timetable
        badEnds.lines[0].ends = []
        #expect(throws: TimetableProblem.outOfRange("the ends of line 0")) { try badEnds.check() }

        var shortShape = FourStations.timetable
        shortShape.shapes[0].points = [shortShape.shapes[0].points[0]]
        #expect(throws: TimetableProblem.outOfRange("trip stopping")) { try shortShape.check() }

        var oneStop = FourStations.timetable
        oneStop.trips[0].stops = [oneStop.trips[0].stops[0]]
        #expect(throws: TimetableProblem.outOfRange("the stops of trip stopping")) { try oneStop.check() }
    }

    @Test func aStopAtAStationThatIsNotThereFails() {
        var timetable = FourStations.timetable
        timetable.trips[0].stops[1].station = 9
        #expect(throws: TimetableProblem.outOfRange("the stops of trip stopping")) { try timetable.check() }
    }

    @Test func aTimetableWithNoTripOnItsFeedDateFails() {
        var timetable = FourStations.timetable
        timetable.feedDate = 20_250_101
        #expect(throws: TimetableProblem.noServiceOnFeedDate(20_250_101)) { try timetable.check() }
    }

    @Test func aManifestNamesOnlyItsOwnBundle() {
        let bundle = Data("{\"feedDate\":1}".utf8)
        let manifest = Manifest(bundle: bundle, feedDate: 20_261_117)
        #expect(manifest.format == Timetable.format)
        #expect(manifest.names(bundle))
        #expect(!manifest.names(Data("{\"feedDate\":2}".utf8)))
    }
}

@Suite("Service date from a number", .sealed, .timeLimit(.minutes(1)))
struct ServiceDateNumberTests {
    @Test func aRealDateReadsBackAndAnImpossibleOneDoesNot() {
        #expect(ServiceDate(number: 20_261_117) == ServiceDate(year: 2026, month: 11, day: 17))
        #expect(ServiceDate(number: 20_280_229) == ServiceDate(year: 2028, month: 2, day: 29))
        #expect(ServiceDate(number: 20_260_229) == nil)
        #expect(ServiceDate(number: 20_260_231) == nil)
        #expect(ServiceDate(number: 20_261_300) == nil)
        #expect(ServiceDate(number: 0) == nil)
        #expect(ServiceDate(number: -20_261_117) == nil)
    }
}

@Suite("An old timetable", .sealed, .timeLimit(.minutes(1)))
struct StaleTimetableTests {
    @Test func aTimetableIsOldThreeDaysAfterItWasBuiltInVilnius() throws {
        let timetable = FourStations.timetable  // built on 17 Nov 2026
        let lateOn19th = try Date("2026-11-19T21:59:00Z", strategy: .iso8601)  // 23:59 in Vilnius
        let earlyOn20th = try Date("2026-11-19T22:01:00Z", strategy: .iso8601)  // 00:01 in Vilnius
        #expect(!timetable.isStale(at: lateOn19th))
        #expect(timetable.isStale(at: earlyOn20th))
    }
}
