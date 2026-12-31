enum A11yID {
    enum Map {
        static let page = "map.page"
        static let runningCount = "map.runningCount"
        static let train = "map.train"
        static let panel = "map.panel"
        static let lineName = "map.lineName"
        static let lineStar = "map.lineStar"
        static let filter = "map.filter"
        static let station = "map.station"
        static let firstTrain = "map.firstTrain"
        static let locate = "map.locate"
        static let perspective = "map.perspective"
        static let fitNetwork = "map.fitNetwork"
        static let statusPill = "map.statusPill"
        static let scrubberPlay = "map.scrubberPlay"
        static let scrubberTimeline = "map.scrubberTimeline"
        static let scrubberNow = "map.scrubberNow"
        static let displayOptions = "map.displayOptions"
        static let appearancePicker = "map.appearancePicker"
        static let starredStation = "map.starredStation"
        static let stationChip = "map.stationChip"
        static let search = "map.search"
        static let searchResult = "map.searchResult"
        static let lineSearchResult = "map.lineSearchResult"
        static let column = "map.column"
        static let trainGone = "map.trainGone"
    }

    enum Train {
        static let title = "train.title"
        static let back = "train.back"
        static let follow = "train.follow"
        static let stop = "train.stop"
        static let now = "train.now"
        static let source = "train.source"
    }

    enum Board {
        static let title = "board.title"
        static let back = "board.back"
        static let row = "board.row"
        static let star = "board.star"
        static let changeLine = "board.changeLine"
    }

    enum LineDetail {
        static let title = "lineDetail.title"
        static let back = "lineDetail.back"
        static let star = "lineDetail.star"
        static let frequency = "lineDetail.frequency"
        static let train = "lineDetail.train"
        static let stop = "lineDetail.stop"
    }

    enum LineDiagram {
        static let page = "lineDiagram.page"
        static let chip = "lineDiagram.chip"
        static let frequency = "lineDiagram.frequency"
        static let station = "lineDiagram.station"
        static let train = "lineDiagram.train"
        static let column = "lineDiagram.column"
    }

    enum Timetable {
        static let stale = "timetable.stale"
        static let failed = "timetable.failed"
    }

    enum Welcome {
        static let title = "welcome.title"
        static let next = "welcome.next"
    }

    enum About {
        static let open = "about.open"
        static let close = "about.close"
        static let timetableDate = "about.timetableDate"
        static let source = "about.source"
        static let unofficial = "about.unofficial"
        static let tipThanks = "about.tipThanks"
        static let tipWaiting = "about.tipWaiting"
        static let tipFailed = "about.tipFailed"
        static let largerMarkers = "about.largerMarkers"
        static let highContrast = "about.highContrast"
    }

    enum Notices {
        static let link = "notices.link"
    }

    /// In the widget extension: the Live Activity of a followed train.
    enum LiveActivity {
        static let title = "liveActivity.title"
        static let bar = "liveActivity.bar"
        static let next = "liveActivity.next"
        static let end = "liveActivity.end"
        static let compactNext = "liveActivity.compactNext"
        static let compactEnd = "liveActivity.compactEnd"
    }

    struct Entry {
        let id: String
        let element: String
        let screen: String
    }

    static let entries: [Entry] = [
        Entry(id: Map.page, element: "the Map tab's content", screen: "Map"),
        Entry(id: Map.runningCount, element: "the count of trains running now", screen: "Map"),
        Entry(id: Map.train, element: "each train on the map", screen: "Map"),
        Entry(id: Map.panel, element: "the handle of the line panel", screen: "Map"),
        Entry(id: Map.lineName, element: "the name and train count of each line row", screen: "Map"),
        Entry(id: Map.lineStar, element: "the star button in each line row", screen: "Map"),
        Entry(id: Map.filter, element: "the All, Starred and International filter", screen: "Map"),
        Entry(id: Train.title, element: "the title of a train's page", screen: "Train"),
        Entry(id: Train.back, element: "the Lines button on a train's page, or its Close button in a sheet", screen: "Train"),
        Entry(id: Train.follow, element: "the Follow button on a train's page", screen: "Train"),
        Entry(id: Train.stop, element: "each stop in a train's stop list", screen: "Train"),
        Entry(id: Train.now, element: "where the train is now: its next stop, or the station it stands at", screen: "Train"),
        Entry(id: Train.source, element: "the Scheduled badge on a train's page", screen: "Train"),
        Entry(id: Map.locate, element: "the Locate button on the map", screen: "Map"),
        Entry(id: Map.perspective, element: "the 3D/2D perspective button on the map", screen: "Map"),
        Entry(id: Map.fitNetwork, element: "the button that fits all of Lithuania on the map", screen: "Map"),
        Entry(id: Map.statusPill, element: "the Vilnius clock and running train count pill on the map", screen: "Map"),
        Entry(id: Map.scrubberPlay, element: "the play and pause button on the timetable scrubber", screen: "Map"),
        Entry(id: Map.scrubberTimeline, element: "the 24-hour timetable histogram and playhead scrubber", screen: "Map"),
        Entry(id: Map.scrubberNow, element: "the Now button that returns the map to live time", screen: "Map"),
        Entry(id: Map.displayOptions, element: "the display options button on the map", screen: "Map"),
        Entry(id: Map.appearancePicker, element: "the Auto, Light and Dark map appearance picker", screen: "Map, About"),
        Entry(id: Map.firstTrain, element: "the first train on the night card", screen: "Map"),
        Entry(id: Map.station, element: "each station marker on the map", screen: "Map"),
        Entry(id: Map.starredStation, element: "each starred station with its next train, above the lines", screen: "Map"),
        Entry(id: Map.stationChip, element: "the station button over a chosen train that stands at a station", screen: "Map"),
        Entry(id: Map.search, element: "the field that finds a station or line, above the line filter", screen: "Map"),
        Entry(id: Map.searchResult, element: "each station found by the search field", screen: "Map"),
        Entry(id: Map.lineSearchResult, element: "each line found by the search field", screen: "Map"),
        Entry(id: Map.column, element: "the glass column that holds the panel beside the map on a wide screen", screen: "Map"),
        Entry(id: Map.trainGone, element: "the note that a linked train has finished its trip", screen: "Map"),
        Entry(id: Board.title, element: "the station name on its board", screen: "Board"),
        Entry(id: Board.back, element: "the Lines button on a station board, or its Close button in a sheet", screen: "Board"),
        Entry(id: Board.row, element: "each departure on a station board", screen: "Board"),
        Entry(id: Board.star, element: "the star button of a station board", screen: "Board"),
        Entry(
            id: Board.changeLine, element: "each serving line button in the Changes section of an interchange station board",
            screen: "Board"),
        Entry(id: LineDetail.title, element: "the line name on a line detail page", screen: "Line Detail"),
        Entry(id: LineDetail.back, element: "the Lines button on a line detail page", screen: "Line Detail"),
        Entry(id: LineDetail.star, element: "the star button on a line detail page", screen: "Line Detail"),
        Entry(id: LineDetail.frequency, element: "how often trains leave on a line detail page", screen: "Line Detail"),
        Entry(id: LineDetail.train, element: "each active train on a line detail page", screen: "Line Detail"),
        Entry(id: LineDetail.stop, element: "each ordered stop on a line detail page", screen: "Line Detail"),
        Entry(id: LineDiagram.page, element: "the name of the line on the Line Diagram tab", screen: "Line Diagram"),
        Entry(id: LineDiagram.chip, element: "each line chip at the top of the Line Diagram", screen: "Line Diagram"),
        Entry(id: LineDiagram.frequency, element: "how often the trains of the chosen line leave", screen: "Line Diagram"),
        Entry(id: LineDiagram.station, element: "each station on the line diagram", screen: "Line Diagram"),
        Entry(id: LineDiagram.train, element: "each train on the line diagram", screen: "Line Diagram"),
        Entry(id: LineDiagram.column, element: "the glass column that holds a station's board on a wide screen", screen: "Line Diagram"),
        Entry(id: Welcome.title, element: "the title of the welcome card that shows", screen: "Welcome"),
        Entry(id: Welcome.next, element: "the Next or Start button of the welcome sheet", screen: "Welcome"),
        Entry(id: About.open, element: "the ⓘ button on the map", screen: "Map"),
        Entry(id: About.close, element: "the close button of About", screen: "About"),
        Entry(id: About.timetableDate, element: "the date of the timetable in use", screen: "About"),
        Entry(id: About.source, element: "the link to the timetable source", screen: "About"),
        Entry(id: About.unofficial, element: "the note that the app is not from LTG", screen: "About"),
        Entry(id: About.largerMarkers, element: "the Larger markers toggle", screen: "About, Map"),
        Entry(id: About.highContrast, element: "the High contrast toggle", screen: "About, Map"),
        Entry(id: About.tipThanks, element: "the thank-you after a completed tip", screen: "About"),
        Entry(id: About.tipWaiting, element: "the waiting note after a pending tip", screen: "About"),
        Entry(id: About.tipFailed, element: "the failure note after a failed tip", screen: "About"),
        Entry(id: Notices.link, element: "the link to LTG Link's notices", screen: "Line Diagram, Train"),
        Entry(id: Timetable.stale, element: "the note that the timetable is old", screen: "Map, Line Diagram"),
        Entry(id: Timetable.failed, element: "the message shown when the timetable fails to load", screen: "Map, Line Diagram"),
        Entry(id: LiveActivity.title, element: "the title of a followed train's Live Activity", screen: "Lock Screen"),
        Entry(id: LiveActivity.bar, element: "the journey bar of a followed train's Live Activity", screen: "Lock Screen, Dynamic Island"),
        Entry(id: LiveActivity.next, element: "the next stop of a followed train's Live Activity", screen: "Lock Screen"),
        Entry(id: LiveActivity.end, element: "the last stop and its time in a followed train's Live Activity", screen: "Lock Screen"),
        Entry(id: LiveActivity.compactNext, element: "the next stop's time in the Dynamic Island", screen: "Dynamic Island"),
        Entry(id: LiveActivity.compactEnd, element: "the time to the last stop in the Dynamic Island", screen: "Dynamic Island"),
    ]
}
