import BegiaiKit
import BegiaiKitTestSupport
import Testing

@Suite("Station search", .sealed, .timeLimit(.minutes(1)))
struct StationSearchTests {
    let names = ["Vilnius", "Kaišiadorys", "Kaunas", "Lentvaris", "Šiauliai", "Pabradė"]

    @Test func aQueryWithoutLithuanianLettersFindsTheStation() {
        #expect(StationSearch.matches("kaisiadorys", in: names) == [1])
        #expect(StationSearch.matches("SIAUL", in: names) == [4])
        #expect(StationSearch.matches("pabrade", in: names) == [5])
    }

    @Test func namesThatStartWithTheQueryComeFirstThenTheOthersByName() {
        #expect(StationSearch.matches("ka", in: names) == [1, 2])
        // “ai” starts no name; it is inside Kaišiadorys and Šiauliai.
        #expect(StationSearch.matches("ai", in: names) == [1, 4])
        #expect(StationSearch.matches("s", in: names) == [4, 1, 2, 3, 0])
    }

    @Test func theBusierStationComesFirstWithinEachGroup() {
        let names = ["Vilkaviškis", "Vilkyčiai", "Vilnius", "Kaunas", "Pakaunė"]
        let calls = [12, 4, 240, 180, 300]
        #expect(StationSearch.matches("vil", in: names, calls: calls) == [2, 0, 1])
        // Pakaunė is the busiest, but its name does not start with “kau”.
        #expect(StationSearch.matches("kau", in: names, calls: calls) == [3, 4])
    }

    @Test func anEmptyQueryFindsNothing() {
        #expect(StationSearch.matches("", in: names).isEmpty)
        #expect(StationSearch.matches("   ", in: names).isEmpty)
    }

    @Test func foldedLineNamesSupportDiacriticInsensitiveUnifiedSearch() {
        let stations = [
            Station(name: "Vilnius", coordinate: Coordinate(latitude: 54.67, longitude: 25.28)),
            Station(name: "Kaunas", coordinate: Coordinate(latitude: 54.89, longitude: 23.93)),
            Station(name: "Šiauliai", coordinate: Coordinate(latitude: 55.93, longitude: 23.31)),
            Station(name: "Klaipėda", coordinate: Coordinate(latitude: 55.71, longitude: 21.13)),
        ]
        let lines = [
            Line(name: "Vilnius – Kaunas", ends: [0, 1], international: false),
            Line(name: "Kaunas – Šiauliai", ends: [1, 2], international: false),
            Line(name: "Šiauliai – Klaipėda", ends: [2, 3], international: false),
        ]
        let timetable = Timetable(
            feedDate: 20_261_119, stations: stations, lines: lines, shapes: [], trips: [], services: [])
        let engine = MotionEngine(timetable: timetable)

        // Prefix match ("Šiauliai – Klaipėda") comes before substring match ("Kaunas – Šiauliai").
        #expect(StationSearch.matches("siaul", inFolded: engine.foldedLineNames) == [2, 1])
        #expect(StationSearch.matches("klaipeda", inFolded: engine.foldedLineNames) == [2])
        #expect(StationSearch.matches("kaunas", inFolded: engine.foldedLineNames) == [1, 0])
    }
}
