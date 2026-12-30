import Foundation

/// Something an agent did. Kept on this Mac so the window can show it.
/// What was typed or copied is never part of it.
public struct Activity: Codable, Equatable, Identifiable {
    public enum Kind: String, Codable {
        case look, tap, swipe, type, home, open, apps, clipboard, search, wait
        case gesture, zoom, rotate, button, link, close, voice, read
    }

    public var id: UUID
    public var date: Date
    public var kind: Kind
    public var title: String
    public var failed: Bool
    /// Where the screen was touched, in points.
    public var x: Double?
    public var y: Double?

    public init(kind: Kind, title: String, date: Date = Date(), failed: Bool = false,
                x: Double? = nil, y: Double? = nil) {
        id = UUID()
        self.kind = kind
        self.title = title
        self.date = date
        self.failed = failed
        self.x = x
        self.y = y
    }

    /// Describes a tool call. Returns nil for tools this version doesn't have.
    init?(tool: String, arguments: [String: Any]) {
        func string(_ key: String) -> String {
            let text = Look.clean(arguments[key] as? String ?? "")
            return String(String.UnicodeScalarView(text.unicodeScalars.prefix(40)))
        }
        func number(_ key: String) -> Int? { (arguments[key] as? NSNumber)?.intValue }

        switch tool {
        case "phone_inspect": self.init(kind: .look, title: "Inspected controls")
        case "phone_screen": self.init(kind: .look, title: "Looked at the screen")
        case "phone_tap":
            let verb = arguments["double"] as? Bool == true ? "Double tap"
                : (number("hold") ?? 0) > 0 ? "Long press" : "Tap"
            let target = !string("text").isEmpty ? "“\(string("text"))”"
                : "at \(number("x") ?? 0), \(number("y") ?? 0)"
            self.init(kind: .tap, title: "\(verb) \(target)")
        case "phone_swipe": self.init(kind: .swipe, title: "Swipe \(string("direction"))".trimmingCharacters(in: .whitespaces))
        case "phone_type":
            let count = (arguments["text"] as? String ?? "").count
            self.init(kind: .type, title: count > 0 ? "Typed \(count) characters" : "Erased text")
        case "phone_home": self.init(kind: .home, title: "Went Home")
        case "phone_open_app": self.init(kind: .open, title: "Open \(string("app"))")
        case "phone_apps": self.init(kind: .apps, title: "Listed the apps")
        case "phone_clipboard_read": self.init(kind: .clipboard, title: "Read the clipboard")
        case "phone_clipboard_write": self.init(kind: .clipboard, title: "Wrote to the clipboard")
        case "phone_scroll_to": self.init(kind: .search, title: "Scroll to “\(string("text"))”")
        case "phone_wait_for":
            let leaving = arguments["gone"] as? Bool == true ? " to leave" : ""
            self.init(kind: .wait, title: "Wait for “\(string("text"))”\(leaving)")
        case "phone_gesture":
            let name = string("name").replacingOccurrences(of: "_", with: " ")
            self.init(kind: .gesture, title: name == "back" ? "Went back" : "Open \(name)")
        case "phone_pinch": self.init(kind: .zoom, title: "Zoom \(string("zoom"))")
        case "phone_rotate": self.init(kind: .rotate, title: "Turn to \(string("orientation").replacingOccurrences(of: "_", with: " "))")
        case "phone_press": self.init(kind: .button, title: "Press \(string("button").replacingOccurrences(of: "_", with: " "))")
        // Only the site: the rest of a link can carry anything.
        case "phone_open_url":
            self.init(kind: .link, title: "Open a link" + (URL(string: string("url"))?.host.map { " to \($0)" } ?? ""))
        case "phone_close_app": self.init(kind: .close, title: "Close \(string("app"))")
        case "phone_siri": self.init(kind: .voice, title: "Asked Siri")
        case "phone_read_list": self.init(kind: .read, title: "Read through a list")
        default: return nil
        }
    }
}

extension Store {
    private static let activityLimit = 100

    /// Oldest first.
    public func activities() -> [Activity] { read([Activity].self, "activity.json") ?? [] }

    /// A history that can't be written must never stop an action.
    func record(_ activity: Activity) {
        try? write(Array((activities() + [activity]).suffix(Self.activityLimit)), "activity.json")
    }

    public func clearActivities() {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("activity.json"))
    }
}
