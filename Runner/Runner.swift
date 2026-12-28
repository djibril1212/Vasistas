import Network
import XCTest

/// Runs on the iPhone as a UI test. It listens on the encrypted developer tunnel
/// and applies the Mac's commands to whatever is on screen.
final class VasistasRunner: XCTestCase {
    private var problem: String?

    // A command that fails is reported to the Mac instead of ending the test.
    override func record(_ issue: XCTIssue) { problem = issue.compactDescription }

    func testServe() throws {
        let environment = ProcessInfo.processInfo.environment
        let token = environment["VASISTAS_TOKEN"] ?? ""
        guard token.count >= 32, let port = NWEndpoint.Port(environment["VASISTAS_PORT"] ?? "") else {
            return XCTFail("Start the runner with `vasistas start`.")
        }
        let idle = TimeInterval(environment["VASISTAS_IDLE_SECONDS"] ?? "") ?? 1800
        var lastCommand = Date()
        var finished = false

        let listener = try NWListener(using: .tcp, on: port)
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            // Only the developer tunnel may connect: other devices on the network are refused.
            guard Self.isDeveloperTunnel(connection) else { return connection.cancel() }
            Self.readLine(connection, Data()) { line in
                RunLoop.main.perform {
                    guard let request = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                          request["token"] as? String == token else { return connection.cancel() }
                    lastCommand = Date()
                    self.problem = nil
                    var body = Data()
                    var reply: [String: Any] = [:]
                    if request["cmd"] as? String == "stop" { finished = true }
                    else { (reply, body) = self.run(request) }
                    reply["ok"] = self.problem == nil && reply["error"] == nil
                    if let problem = self.problem { reply["error"] = problem }
                    reply["bytes"] = body.count
                    var message = (try? JSONSerialization.data(withJSONObject: reply)) ?? Data("{}".utf8)
                    message.append(0x0A)
                    message.append(body)
                    connection.send(content: message, completion: .contentProcessed { _ in connection.cancel() })
                }
            }
        }
        listener.start(queue: .global())
        print("VASISTAS_READY")

        while !finished && Date().timeIntervalSince(lastCommand) < idle {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        // Give the last reply time to leave.
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
        listener.cancel()
    }

    private static func isDeveloperTunnel(_ connection: NWConnection) -> Bool {
        guard case let .hostPort(host, _) = connection.endpoint, case let .ipv6(address) = host,
              address.rawValue.first == 0xfd,
              // Tailscale also uses a private range on a tunnel interface.
              !address.rawValue.starts(with: [0xfd, 0x7a, 0x11, 0x5c, 0xa1, 0xe0]),
              let interface = address.interface ?? connection.currentPath?.availableInterfaces.first
        else { return false }
        return interface.name.hasPrefix("utun")
    }

    private static func readLine(_ connection: NWConnection, _ buffer: Data, done: @escaping (Data) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
            var buffer = buffer
            buffer.append(data ?? Data())
            if let end = buffer.firstIndex(of: 0x0A) { return done(buffer[..<end]) }
            if isComplete || error != nil || buffer.count > 262_144 { return connection.cancel() }
            readLine(connection, buffer, done: done)
        }
    }

    private func run(_ request: [String: Any]) -> ([String: Any], Data) {
        func number(_ key: String) -> Double { (request[key] as? NSNumber)?.doubleValue ?? 0 }
        func point(_ x: String, _ y: String) -> CGPoint { CGPoint(x: number(x), y: number(y)) }
        func report(_ failure: String?) -> ([String: Any], Data) { (failure.map { ["error": $0] } ?? [:], Data()) }

        switch request["cmd"] as? String {
        case "ping":
            return ([:], Data())
        case "screen":
            let image = XCUIScreen.main.screenshot().image
            guard let jpeg = image.jpegData(compressionQuality: 0.8) else {
                return (["error": "Couldn't capture the screen."], Data())
            }
            return (["width": image.size.width, "height": image.size.height], jpeg)
        case "elements":
            return elements()
        case "tap":
            let target = point("x", "y")
            if number("count") == 2, let failure = VasistasTouch(target, target, 0, 0) { return report(failure) }
            return report(VasistasTouch(target, target, number("hold"), 0))
        case "swipe":
            let move = number("duration") > 0 ? number("duration") : 0.2
            return report(VasistasTouch(point("x1", "y1"), point("x2", "y2"), number("hold"), move))
        case "type":
            return report(VasistasType(request["text"] as? String ?? ""))
        case "home":
            XCUIDevice.shared.press(.home)
        case "open":
            guard let bundle = request["bundle"] as? String, !bundle.isEmpty else {
                return (["error": "Missing bundle identifier."], Data())
            }
            XCUIApplication(bundleIdentifier: bundle).activate()
        default:
            return (["error": "Unknown command."], Data())
        }
        return ([:], Data())
    }

    /// Names and places of what is on screen, as VoiceOver would know them.
    private func elements() -> ([String: Any], Data) {
        let roots = VasistasSnapshots().compactMap { $0 as? XCUIElementSnapshot }
        guard !roots.isEmpty else { return (["error": "iOS didn't describe the screen."], Data()) }
        let bounds = UIScreen.main.bounds
        let containers: Set<XCUIElement.ElementType> = [.application, .window, .scrollView, .navigationBar,
                                                       .toolbar, .tabBar, .table, .collectionView]
        let kinds: [XCUIElement.ElementType: String] = [
            .button: "button", .key: "button", .staticText: "text", .textField: "field", .searchField: "field",
            .textView: "field", .secureTextField: "password", .switch: "switch", .link: "link",
            .image: "image", .icon: "icon", .cell: "row", .slider: "slider"]
        var found: [[String: Any]] = []
        var keyboard = false

        func walk(_ node: XCUIElementSnapshot, _ origin: CGPoint) {
            let type = node.elementType
            let frame = node.frame.offsetBy(dx: origin.x, dy: origin.y)
            // The keys of the on-screen keyboard would drown everything else.
            if type == .keyboard { if bounds.intersects(frame) { keyboard = true }; return }
            let label = node.label.isEmpty ? node.placeholderValue ?? "" : node.label
            // What is typed in a password field stays on the phone.
            let value = type == .secureTextField ? "" : node.value.map { "\($0)" } ?? ""
            if !containers.contains(type), !label.isEmpty || !value.isEmpty, frame.width > 0, frame.height > 0,
               bounds.contains(CGPoint(x: frame.midX, y: frame.midY)), found.count < 400 {
                // Counted in code points: a single character can be arbitrarily long.
                func short(_ text: String) -> String { String(String.UnicodeScalarView(text.unicodeScalars.prefix(400))) }
                found.append(["kind": kinds[type] ?? "item", "label": short(label), "value": short(value), "x": Int(frame.midX), "y": Int(frame.midY),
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

        let body = try? JSONSerialization.data(withJSONObject: ["elements": found, "keyboard": keyboard])
        return ([:], body ?? Data())
    }
}
