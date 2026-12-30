import XCTest

/// Names and places of what is on screen, as VoiceOver would know them.
enum Elements {
    private static let containers: Set<XCUIElement.ElementType> =
        [.application, .window, .scrollView, .navigationBar, .toolbar, .tabBar, .table, .collectionView]
    private static let kinds: [XCUIElement.ElementType: String] = [
        .button: "button", .key: "button", .staticText: "text", .textField: "field", .searchField: "field",
        .textView: "field", .secureTextField: "password", .switch: "switch", .link: "link",
        .image: "image", .icon: "icon", .cell: "row", .slider: "slider"]

    private static func first(_ roots: [XCUIElementSnapshot],
                              where matches: (XCUIElementSnapshot) -> Bool) -> XCUIElementSnapshot? {
        for node in roots {
            if matches(node) { return node }
            if let found = first(node.children, where: matches) { return found }
        }
        return nil
    }

    private static func middle(_ node: XCUIElementSnapshot?) -> CGPoint? {
        node.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
    }

    /// The back button of the navigation bar in front, if there is one: UIKit names it.
    static func backButton(_ roots: [XCUIElementSnapshot]) -> CGPoint? {
        middle(first(roots) { $0.identifier == "BackButton" && $0.frame.width > 0 })
    }

    // What the Home Screen calls its own parts, whatever the language.

    static func showsSwitcher(_ roots: [XCUIElementSnapshot]) -> Bool {
        first(roots) { $0.identifier.hasPrefix("AppSwitcher") || $0.identifier.hasPrefix("SBSwitcher") } != nil
    }

    /// Search takes the keyboard as it opens. Nothing else does on the Home Screen.
    static func showsSearch(_ roots: [XCUIElementSnapshot]) -> Bool {
        first(roots) { $0.identifier == "SpotlightSearchField" } != nil
            || (homeScreen(roots) != nil && VasistasFocusedLength(roots) >= 0)
    }

    static func homeScreen(_ roots: [XCUIElementSnapshot]) -> XCUIElementSnapshot? {
        first(roots) { $0.identifier == "Home screen icons" }
    }

    static func searchPill(_ roots: [XCUIElementSnapshot]) -> CGPoint? {
        middle(first(roots) { $0.identifier == "spotlight-pill" && $0.frame.width > 0 })
    }

    /// Where a finger can pull the Home Screen down without landing on a widget, which may scroll.
    static func clearOfWidgets(_ roots: [XCUIElementSnapshot], in size: CGSize) -> CGPoint {
        var widgets: [CGRect] = []
        func walk(_ node: XCUIElementSnapshot) {
            // An app takes one place of four across, a widget at least two.
            if node.elementType == .icon, node.frame.width > size.width * 0.3 { widgets.append(node.frame) }
            node.children.forEach(walk)
        }
        roots.forEach(walk)
        for y in stride(from: 0.4, through: 0.65, by: 0.05) {
            for x in [0.5, 0.02, 0.98] {
                let point = CGPoint(x: size.width * x, y: size.height * y)
                if !widgets.contains(where: { $0.contains(point) }) { return point }
            }
        }
        return CGPoint(x: size.width / 2, y: size.height * 0.4)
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
