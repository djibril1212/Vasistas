import Foundation

/// Actions made of several steps: let the screen settle, scroll until something shows, wait for it.
public struct Navigator {
    let phone: PhoneControl
    /// Called before every step, so a pause stops a long search.
    let check: () throws -> Void
    /// How long to wait between two captures while the screen is still moving.
    let beat: TimeInterval
    let recognize: ScreenText.Recognizer

    public init(phone: PhoneControl, check: @escaping () throws -> Void = {}, beat: TimeInterval = 0.25,
                recognize: @escaping ScreenText.Recognizer = ScreenText.words) {
        self.phone = phone
        self.check = check
        self.beat = beat
        self.recognize = recognize
    }

    /// Where to look for something that isn't on screen.
    public enum Heading: String, CaseIterable {
        case down, up, left, right
    }

    public struct Sighting {
        public let look: Look
        /// Where the text is, empty if it isn't on screen.
        public let matches: [Word]
        /// Swipes that moved the screen.
        public let swipes: Int
    }

    /// During an iOS navigation transition both pages can be in the accessibility
    /// tree. Confirm the same control twice before handing a point to the caller.
    public func confirmedTarget(for search: Inspection) throws -> Element {
        func read() throws -> Element {
            try check()
            let controls = try phone.elements()
            try check()
            return try search.target(in: controls)
        }
        let first = try read()
        Thread.sleep(forTimeInterval: beat)
        guard try read() == first else {
            throw Failure("The control changed while the screen was moving. Inspect it again before tapping.")
        }
        return first
    }

    /// The screen once it stops moving, or after a few tries if it never does.
    public func settledScreen(first: TimeInterval? = nil) throws -> Screen {
        Thread.sleep(forTimeInterval: first ?? beat)
        var screen = try phone.screen()
        for _ in 0..<8 {
            Thread.sleep(forTimeInterval: beat)
            let next = try phone.screen()
            let still = ScreenText.similar(screen.jpeg, next.jpeg)
            screen = next
            if still { break }
        }
        return screen
    }

    /// Scrolls until the text shows, a swipe changes nothing, or `limit` swipes were made.
    public func scroll(to query: String, toward heading: Heading = .down, limit: Int = 8) throws -> Sighting {
        var previous: (jpeg: Data, names: [String])?
        var swipes = 0
        while true {
            try check()
            let screen = try settledScreen()
            let look = try Look.read(screen, from: phone, recognize: recognize)
            let matches = look.locate(query)
            // Rows that look alike can fool the picture, so what they say has to match too.
            let names = look.elements.map(\.label) + look.words.map(\.text)
            let stuck = previous.map { ScreenText.similar($0.jpeg, screen.jpeg) && $0.names == names } ?? false
            if !matches.isEmpty || stuck || swipes >= limit {
                return Sighting(look: look, matches: matches, swipes: stuck ? swipes - 1 : swipes)
            }
            previous = (screen.jpeg, names)
            try check()
            try advance(heading, on: screen)
            swipes += 1
        }
    }

    /// One swipe to see further in a direction.
    private func advance(_ heading: Heading, on screen: Screen) throws {
        let (w, h) = (Double(screen.width), Double(screen.height))
        // The finger moves against the direction we want to look in.
        let path: (Double, Double, Double, Double)
        switch heading {
        case .down: path = (w / 2, h * 0.7, w / 2, h * 0.35)
        case .up: path = (w / 2, h * 0.35, w / 2, h * 0.7)
        case .right: path = (w * 0.8, h / 2, w * 0.2, h / 2)
        case .left: path = (w * 0.2, h / 2, w * 0.8, h / 2)
        }
        // A slow swipe keeps momentum from flying past anything.
        try phone.swipe(x1: path.0, y1: path.1, x2: path.2, y2: path.3, hold: 0, duration: 0.5)
    }

    public struct Reading {
        /// What the list says, row by row, in the order of the screen.
        public let rows: [String]
        public let swipes: Int
        /// False when the swipe limit came first.
        public let ended: Bool
    }

    /// Scrolls through a list and gathers what it says, until a swipe brings nothing new.
    public func collect(toward heading: Heading = .down, limit: Int = 10) throws -> Reading {
        var all: [String] = []
        var previous: [String] = []
        var swipes = 0
        while true {
            try check()
            let screen = try settledScreen()
            let rows = Self.rows(of: try Look.read(screen, from: phone, recognize: recognize))
            // What the last screen already showed is not new, headers and tab bars included.
            var known = previous.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
            let fresh = rows.filter { row in
                guard let count = known[row], count > 0 else { return true }
                known[row] = count - 1
                return false
            }
            if heading == .up || heading == .left { all.insert(contentsOf: fresh, at: 0) } else { all += fresh }
            let ended = swipes > 0 && fresh.isEmpty
            if ended || swipes >= limit || all.count >= 1000 {
                return Reading(rows: all, swipes: ended ? swipes - 1 : swipes, ended: ended)
            }
            previous = rows
            try check()
            try advance(heading, on: screen)
            swipes += 1
        }
    }

    /// Everything on screen, grouped into the lines a person would read.
    static func rows(of look: Look) -> [String] {
        // The clock and the battery change on their own.
        let top = look.screen.height > look.screen.width ? look.screen.height * 6 / 100 : 0
        var items = look.elements.map { element -> (x: Int, y: Int, text: String) in
            let value = element.value.isEmpty || element.value == element.label ? "" : " = " + element.value
            return (element.x, element.y, element.label + value)
        }
        items += look.words.map { ($0.x, $0.y, $0.text) }
        var lines: [(y: Int, items: [(x: Int, text: String)])] = []
        for item in items.filter({ $0.y > top && !$0.text.isEmpty }).sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            if let last = lines.indices.last, item.y - lines[last].y <= 8 {
                if !lines[last].items.contains(where: { $0.text == item.text }) {
                    lines[last].items.append((item.x, item.text))
                }
            } else {
                lines.append((item.y, [(item.x, item.text)]))
            }
        }
        return lines.map { $0.items.sorted { $0.x < $1.x }.map(\.text).joined(separator: " · ") }
    }

    /// Looks until the text is there, or until it is gone. `met` is false when time ran out.
    public func wait(for query: String, gone: Bool = false, timeout: TimeInterval = 10) throws
        -> (sighting: Sighting, met: Bool) {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        func remaining() -> TimeInterval { max(0, deadline - ProcessInfo.processInfo.systemUptime) }
        while true {
            try check()
            let look = try Look.read(try phone.screen(), from: phone) { screen, budget in
                // Zero asks for one observation without polling.
                try recognize(screen, timeout == 0 ? budget : min(budget, remaining()))
            }
            let matches = look.locate(query)
            let met = matches.isEmpty == gone
            if !met { Thread.sleep(forTimeInterval: min(beat * 2, remaining())) }
            if met || remaining() == 0 { return (Sighting(look: look, matches: matches, swipes: 0), met) }
        }
    }
}
