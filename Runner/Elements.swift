import XCTest

/// Names and places of what is on screen, as VoiceOver would know them.
enum Elements {
    private static let containers: Set<XCUIElement.ElementType> =
        [.application, .window, .scrollView, .navigationBar, .toolbar, .tabBar, .table, .collectionView]
    private static let kinds: [XCUIElement.ElementType: String] = [
        .button: "button", .key: "button", .staticText: "text", .textField: "field", .searchField: "field",
        .textView: "field", .secureTextField: "password", .switch: "switch", .link: "link",
        .image: "image", .icon: "icon", .cell: "row", .slider: "slider"]

    /// The back button of the navigation bar in front, if there is one: UIKit names it.
    static func backButton(_ roots: [XCUIElementSnapshot]) -> CGPoint? {
        for node in roots {
            if node.identifier == "BackButton", node.frame.width > 0 {
                return CGPoint(x: node.frame.midX, y: node.frame.midY)
            }
            if let found = backButton(node.children) { return found }
        }
        return nil
    }

    static func describe(_ roots: [XCUIElementSnapshot]) -> [String: Any] {
        // The apps in front say how big the screen is, and which way up. This process's own idea
        // of it can't be trusted: iOS may run it in a smaller compatibility size.
        let largest = roots.map(\.frame).max { $0.width * $0.height < $1.width * $1.height }
        let bounds = largest.map { CGRect(origin: .zero, size: CGSize(width: $0.maxX, height: $0.maxY)) }
            ?? UIScreen.main.bounds
        var found: [[String: Any]] = []
        var keyboard = false

        func walk(_ node: XCUIElementSnapshot, _ origin: CGPoint) {
            let type = node.elementType
            let frame = node.frame.offsetBy(dx: origin.x, dy: origin.y)
            // The keys of the on-screen keyboard would drown everything else.
            if type == .keyboard { if bounds.intersects(frame) { keyboard = true }; return }
            // Scroll bars say nothing about what is there.
            if type == .scrollBar { return }
            let label = node.label.isEmpty ? node.placeholderValue ?? "" : node.label
            // What is typed in a password field stays on the phone.
            let value = type == .secureTextField ? "" : node.value.map { "\($0)" } ?? ""
            if !containers.contains(type), !label.isEmpty || !value.isEmpty, frame.width > 0, frame.height > 0,
               bounds.contains(CGPoint(x: frame.midX, y: frame.midY)), found.count < 500 {
                // Counted in code points: a single character can be arbitrarily long.
                func short(_ text: String) -> String {
                    String(String.UnicodeScalarView(text.unicodeScalars.prefix(2000)))
                }
                found.append(["kind": kinds[type] ?? "item", "label": short(label), "value": short(value),
                              "x": Int(frame.midX), "y": Int(frame.midY),
                              "width": Int(frame.width), "height": Int(frame.height)])
            }
            for child in node.children {
                // What another process draws, a widget for one, counts from its own corner.
                let inner = child.frame
                let restarts = inner.origin == .zero && frame.origin != .zero &&
                    abs(inner.width - frame.width) < 1 && abs(inner.height - frame.height) < 1
                walk(child, restarts ? frame.origin : origin)
            }
        }
        roots.forEach { walk($0, .zero) }
        return ["elements": found, "keyboard": keyboard]
    }
}
