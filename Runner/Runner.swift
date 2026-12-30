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
        var panel: Panel?
        listener.stateUpdateHandler = { state in
            RunLoop.main.perform {
                guard !finished else { return }
                switch state {
                case .ready where panel == nil:
                    panel = Panel()
                    lastCommand = Date()
                    print("VASISTAS_READY")
                case .failed(let error):
                    print("VASISTAS_LISTENER_FAILED \(error)")
                    finished = true
                default: break
                }
            }
        }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            // Only the developer tunnel may connect: other devices on the network are refused.
            guard Self.isDeveloperTunnel(connection) else { return connection.cancel() }
            Self.readLine(connection, Data()) { line in
                RunLoop.main.perform {
                    guard !finished, let request = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                          request["token"] as? String == token else { return connection.cancel() }
                    // A client polling health must not keep an idle session alive.
                    let cmd = request["cmd"] as? String
                    let probing = cmd == "ping" || (cmd == "access" && request["probe"] as? Bool == true)
                    if !probing && !Panel.stopped { lastCommand = Date() }
                    self.problem = nil
                    var body = Data()
                    var reply: [String: Any] = [:]
                    if cmd == "stop" { finished = true }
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

        while !finished && Date().timeIntervalSince(lastCommand) < idle {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        // Stop accepting commands, including those already queued on the run loop.
        finished = true
        listener.cancel()
        // The last reply still has its own connection.
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
        withExtendedLifetime(panel) {}
    }

    private static func isDeveloperTunnel(_ connection: NWConnection) -> Bool {
        #if targetEnvironment(simulator)
        // A simulator shares the Mac's network, and there is no tunnel: the Mac itself only.
        if case let .hostPort(host, _) = connection.endpoint {
            if case let .ipv4(address) = host, address.rawValue.first == 127 { return true }
            if case let .ipv6(address) = host, address == .loopback { return true }
        }
        #endif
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

    /// Turns a point of what is on screen into one of the upright phone, which is where iOS
    /// expects touches even when the app in front lies on its side.
    private func upright(_ size: CGSize) -> (CGPoint) -> CGPoint {
        guard size.width > size.height else { return { $0 } }
        if XCUIDevice.shared.orientation == .landscapeRight {
            return { CGPoint(x: $0.y, y: size.width - $0.x) }
        }
        return { CGPoint(x: size.height - $0.y, y: $0.x) }
    }

    private var snapshots: [XCUIElementSnapshot] {
        VasistasSnapshots().compactMap { $0 as? XCUIElementSnapshot }
    }

    private func run(_ request: [String: Any]) -> ([String: Any], Data) {
        func number(_ key: String) -> Double { (request[key] as? NSNumber)?.doubleValue ?? 0 }
        func text(_ key: String) -> String { request[key] as? String ?? "" }
        func point(_ x: String, _ y: String, in size: CGSize) -> CGPoint? {
            guard let px = request[x] as? Double, let py = request[y] as? Double,
                  px >= 0, py >= 0, px < size.width, py < size.height else { return nil }
            return CGPoint(x: px, y: py)
        }
        let outside = "The point is outside the current screen. Check the screen and try again."
        func report(_ failure: String?) -> ([String: Any], Data) { (failure.map { ["error": $0] } ?? [:], Data()) }
        let command = text("cmd")
        // Stopped from the phone: nothing is seen or touched until it is allowed there.
        if Panel.stopped && command != "ping" { return (["error": Self.stoppedOnPhone], Data()) }

        switch command {
        case "ping", "access":
            return ([:], Data())
        case "screen":
            var image = XCUIScreen.main.screenshot().image
            // Turned on its side, the capture is only flagged as such. Draw it upright, so that
            // whoever reads the file sees what the coordinates describe.
            if image.imageOrientation != .up {
                let format = UIGraphicsImageRendererFormat()
                format.scale = image.scale
                image = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }
            }
            guard let jpeg = image.jpegData(compressionQuality: 0.8) else {
                return report("Couldn't capture the screen.")
            }
            return (["width": image.size.width, "height": image.size.height], jpeg)
        case "elements":
            let roots = snapshots
            guard !roots.isEmpty else { return report("iOS didn't describe the screen.") }
            let body = try? JSONSerialization.data(withJSONObject: Elements.describe(roots))
            return ([:], body ?? Data())
        case "tap":
            let size = XCUIScreen.main.screenshot().image.size
            guard let touch = point("x", "y", in: size) else { return report(outside) }
            let target = upright(size)(touch)
            if number("count") == 2, let failure = VasistasTouch(target, target, 0, 0, 0) { return report(failure) }
            return report(VasistasTouch(target, target, number("hold"), 0, 0))
        case "swipe":
            let size = XCUIScreen.main.screenshot().image.size
            guard let start = point("x1", "y1", in: size),
                  let end = point("x2", "y2", in: size) else { return report(outside) }
            let turned = upright(size)
            let move = number("duration") > 0 ? number("duration") : 0.2
            return report(VasistasTouch(turned(start), turned(end), number("hold"), move,
                                        number("linger")))
        case "back":
            let size = XCUIScreen.main.screenshot().image.size
            let target = upright(size)
            if let button = Elements.backButton(snapshots) {
                return report(VasistasTouch(target(button), target(button), 0, 0, 0))
            }
            // No named button: swipe from the left edge, as a thumb would.
            return report(VasistasTouch(target(CGPoint(x: 1, y: size.height / 2)),
                                        target(CGPoint(x: size.width * 0.85, y: size.height / 2)), 0, 0.3, 0))
        case "pinch":
            let size = XCUIScreen.main.screenshot().image.size
            guard let center = point("x", "y", in: size) else { return report(outside) }
            return report(VasistasPinch(upright(size)(center), number("from"), number("to"), 0.4))
        case "type":
            var typed = text("text")
            guard var deletions = Int(exactly: number("delete")), (0...2000).contains(deletions) else {
                return report("Invalid delete count.")
            }
            if request["clear"] as? Bool == true {
                let length = VasistasFocusedLength(VasistasSnapshots())
                guard length >= 0 else { return report("No field has the keyboard. Tap the field first.") }
                deletions += length
            }
            typed = String(repeating: "\u{8}", count: min(max(deletions, 0), 2000)) + typed
            return report(typed.isEmpty ? nil : VasistasType(typed))
        case "home":
            XCUIDevice.shared.press(.home)
        case "gesture":
            switch text("name") {
            case "app_switcher": return report(openSwitcher())
            case "spotlight": return report(openSearch())
            default: return report("Unknown gesture.")
            }
        case "press":
            return report(press(text("button")))
        case "rotate":
            let turns: [String: UIDeviceOrientation] =
                ["portrait": .portrait, "landscape": .landscapeLeft, "landscape_right": .landscapeRight]
            guard let turn = turns[text("orientation")] else { return report("Unknown orientation.") }
            XCUIDevice.shared.orientation = turn
        case "open":
            guard !text("bundle").isEmpty else { return report("Missing bundle identifier.") }
            XCUIApplication(bundleIdentifier: text("bundle")).activate()
        case "close":
            guard !text("bundle").isEmpty else { return report("Missing bundle identifier.") }
            XCUIApplication(bundleIdentifier: text("bundle")).terminate()
        case "url":
            guard let url = URL(string: text("url")), url.scheme != nil else { return report("That isn't a link.") }
            guard #available(iOS 16.4, *) else { return report("Opening links needs iOS 16.4.") }
            XCUIDevice.shared.system.open(url)
            // iOS gives up waiting for a slow app, though the link may well have been opened.
            if problem?.contains("Timed out") == true {
                problem = "The link was sent, but the app is slow to open. Look at the screen before retrying."
            }
        case "siri":
            guard !text("text").isEmpty else { return report("Say something.") }
            XCUIDevice.shared.siriService.activate(voiceRecognitionText: text("text"))
        default:
            return report("Unknown command.")
        }
        return ([:], Data())
    }

    private static let stoppedOnPhone = "stopped-on-phone"

    /// Looks at the screen until `done`, for as long as an animation may take.
    private func appears(within seconds: TimeInterval = 1.5, _ done: ([XCUIElementSnapshot]) -> Bool) -> Bool {
        let deadline = Date(timeIntervalSinceNow: seconds)
        repeat {
            if Panel.stopped { return false }
            if done(snapshots) { return true }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        } while Date() < deadline
        return false
    }

    /// One touch of several. The person may have stopped access since the one before.
    private func touch(_ start: CGPoint, _ end: CGPoint, move: Double = 0, linger: Double = 0) -> String? {
        Panel.stopped ? Self.stoppedOnPhone : VasistasTouch(start, end, 0, move, linger)
    }

    /// Up from the bottom edge, then resting. From an app, going as far as the middle of the screen
    /// means Home. The exact limit depends on the iPhone, so what came of it is checked.
    private func openSwitcher() -> String? {
        if Elements.showsSwitcher(snapshots) { return nil }
        for (height, move, linger) in [(0.7, 0.6, 0.8), (0.8, 0.8, 1.2), (0.6, 1.0, 1.2)] {
            let size = XCUIScreen.main.screenshot().image.size
            let turned = upright(size)
            if let failure = touch(turned(CGPoint(x: size.width / 2, y: size.height - 1)),
                                   turned(CGPoint(x: size.width / 2, y: size.height * height)),
                                   move: move, linger: linger) { return failure }
            if appears(Elements.showsSwitcher) { return nil }
        }
        return Panel.stopped ? Self.stoppedOnPhone : "The app switcher didn't open. Look at the screen before retrying."
    }

    private func openSearch() -> String? {
        if Elements.showsSearch(snapshots) { return nil }
        // Going Home from an app returns to the page it was opened from, a second time to the first.
        for _ in 0..<2 {
            if Panel.stopped { return Self.stoppedOnPhone }
            XCUIDevice.shared.press(.home)
            var home: [XCUIElementSnapshot] = []
            guard appears(within: 3, { home = $0; return Elements.homeScreen($0) != nil }) else { continue }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.4))
            let size = XCUIScreen.main.screenshot().image.size
            let turned = upright(size)
            if let pill = Elements.searchPill(home) {
                if let failure = touch(turned(pill), turned(pill)) { return failure }
                if appears(Elements.showsSearch) { return nil }
            }
            // The button can be turned off in Settings. A pull works too, but a widget under the
            // finger would keep it for itself.
            let start = Elements.clearOfWidgets(home, in: size)
            if let failure = touch(turned(start), turned(CGPoint(x: start.x, y: start.y + size.height * 0.3)),
                                   move: 0.25) { return failure }
            if appears(Elements.showsSearch) { return nil }
        }
        return Panel.stopped ? Self.stoppedOnPhone : "Search didn't open. Look at the screen before retrying."
    }

    private func press(_ name: String) -> String? {
        if name == "home" {
            XCUIDevice.shared.press(.home)
            return nil
        }
        #if targetEnvironment(simulator)
        return "A simulator has no hardware buttons."
        #else
        var button: XCUIDevice.Button?
        switch name {
        case "volume_up": button = .volumeUp
        case "volume_down": button = .volumeDown
        case "action": button = .action
        default: break
        }
        if name == "camera", #available(iOS 18.0, *) { button = .camera }
        guard let button else { return "Unknown button." }
        if #available(iOS 16.0, *), !XCUIDevice.shared.hasHardwareButton(button) {
            return "This iPhone has no such button."
        }
        XCUIDevice.shared.press(button)
        return nil
        #endif
    }
}
