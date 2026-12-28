import Foundation

/// Something iOS names on screen: its centre and size, in touch points.
public struct Element: Codable, Equatable {
    public var kind: String
    public var label: String
    public var value: String
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    func contains(_ px: Int, _ py: Int) -> Bool { abs(px - x) <= width / 2 + 4 && abs(py - y) <= height / 2 + 4 }
}

public struct Controls: Codable, Equatable {
    public var elements: [Element]
    public var keyboard: Bool
}

/// The screen as an agent reads it: the picture, what iOS names, and the text it doesn't.
public struct Look {
    public let screen: Screen
    public let elements: [Element]
    public let keyboard: Bool
    /// Text read from the picture that no element already says.
    public let words: [Word]

    public init(screen: Screen, controls: Controls?, words: [Word]) {
        self.screen = screen
        keyboard = controls?.keyboard ?? false
        // iOS often reports a control and its wrapper. The smaller one is the precise one.
        var kept: [Element] = []
        for element in (controls?.elements ?? []).sorted(by: { $0.width * $0.height < $1.width * $1.height }) {
            let repeated = kept.contains {
                $0.label == element.label && $0.value == element.value && element.contains($0.x, $0.y)
            }
            if !repeated { kept.append(element) }
        }
        elements = kept.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        func plain(_ text: String) -> String { ScreenText.fold(text).filter { !$0.isWhitespace } }
        self.words = words.filter { word in
            !kept.contains { $0.contains(word.x, word.y) && plain($0.label + $0.value).contains(plain(word.text)) }
        }
    }

    /// Reads a capture. Without element names, the picture's text still works.
    public static func read(_ screen: Screen, from phone: PhoneControl) throws -> Look {
        Look(screen: screen, controls: try? phone.elements(), words: try ScreenText.words(in: screen))
    }

    public var description: String {
        var lines = ["Screen \(screen.width)x\(screen.height)."]
        if keyboard { lines.append("The keyboard is open.") }
        if !elements.isEmpty {
            lines.append("Elements as x,y kind name:")
            lines += elements.prefix(200).map {
                let value = $0.value.isEmpty || $0.value == $0.label ? "" : " = \($0.value)"
                return "\($0.x),\($0.y) \($0.kind) \($0.label)\(value)".replacingOccurrences(of: "\n", with: " ")
            }
        }
        if !words.isEmpty {
            lines.append(elements.isEmpty ? "Text as x,y:" : "Other text in the picture:")
            lines += words.map { "\($0.x),\($0.y) \($0.text)" }
        }
        return lines.joined(separator: "\n")
    }

    /// Where to tap for a name or a text. Exact matches come first, then named elements before picture text.
    public func find(_ query: String) throws -> Word {
        let named = elements.flatMap { element in
            [element.label, element.value].filter { !$0.isEmpty }.map { Word(text: $0, x: element.x, y: element.y) }
        }
        for exact in [true, false] {
            for candidates in [named, words] {
                let found = ScreenText.matches(query, in: candidates, exact: exact)
                if !found.isEmpty { return try ScreenText.only(found, for: query) }
            }
        }
        return try ScreenText.only([], for: query)
    }
}
