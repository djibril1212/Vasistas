import Foundation

public struct Screen {
    public let jpeg: Data
    /// Size in points. Touch coordinates use this space, origin at the top left.
    public let width: Int
    public let height: Int
    public init(jpeg: Data, width: Int, height: Int) {
        (self.jpeg, self.width, self.height) = (jpeg, width, height)
    }
}

/// The buttons of the phone that can be pressed from the Mac.
public enum HardwareButton: String, CaseIterable {
    case volumeUp = "volume_up", volumeDown = "volume_down", action, camera
}

/// Which way up the phone is told to be.
public enum Orientation: String, CaseIterable {
    case portrait, landscape, landscapeRight = "landscape_right"
}

/// Health of the selected runner. The Mac's separate agent pause lives in Store.
public enum RunnerStatus: String, Sendable {
    case unconfigured, offline, stopped, blocked, ready, unreachable, incompatible

    public var explanation: String {
        switch self {
        case .unconfigured: return "Choose an iPhone in Setup or run `vasistas setup`."
        case .offline: return "No session is running. The next phone request can start one."
        case .stopped: return "The Mac stopped automatic connections. Start Runner on the Mac to reconnect."
        case .blocked: return "Access is blocked on the iPhone. Only the person holding it can allow access there."
        case .ready: return "The runner answers and allows access."
        case .unreachable: return "The last session did not answer. Check the connection and unlock the iPhone."
        case .incompatible: return "Update the runner with `vasistas stop` followed by `vasistas start`."
        }
    }
}

/// What an agent or the app can do with a phone.
public protocol PhoneControl {
    func status() -> RunnerStatus
    func screen() throws -> Screen
    func elements() throws -> Controls
    func tap(x: Double, y: Double, hold: Double, double: Bool) throws
    /// `duration` is how long the finger takes to travel, 0 for a quick swipe, and `linger`
    /// how long it rests before lifting.
    func swipe(x1: Double, y1: Double, x2: Double, y2: Double, hold: Double, duration: Double, linger: Double) throws
    /// Two fingers around a point, `from` and `to` points apart.
    func pinch(x: Double, y: Double, from: Double, to: Double) throws
    /// The back button of the screen in front, or a swipe from its left edge.
    func back() throws
    /// `delete` erases that many characters first, `clear` everything in the focused field.
    func type(_ text: String, delete: Int, clear: Bool) throws
    /// True when the phone has its own way to do this. Otherwise a swipe imitates it.
    func perform(_ gesture: SystemGesture) throws -> Bool
    func home() throws
    func press(_ button: HardwareButton) throws
    func rotate(_ orientation: Orientation) throws
    func open(bundle: String) throws
    func close(bundle: String) throws
    func openLink(_ url: String) throws
    func siri(_ request: String) throws
    func apps() throws -> [App]
    func readClipboard() throws -> String
    func writeClipboard(_ text: String) throws
}

extension PhoneControl {
    public func status() -> RunnerStatus { .offline }
    public func perform(_ gesture: SystemGesture) throws -> Bool { false }

    public func swipe(x1: Double, y1: Double, x2: Double, y2: Double, hold: Double = 0,
                      duration: Double = 0) throws {
        try swipe(x1: x1, y1: y1, x2: x2, y2: y2, hold: hold, duration: duration, linger: 0)
    }

    public func type(_ text: String) throws { try type(text, delete: 0, clear: false) }
}

/// A real iPhone, driven through the runner.
public final class Phone: PhoneControl, @unchecked Sendable {
    private let store: Store
    public var log: (String) -> Void = { _ in }
    /// Checked right before each command leaves, including after a slow start. Throwing cancels it.
    public var beforeSending: () throws -> Void = {}

    typealias Request = (String, [String: Any], Int) throws -> ([String: Any], Data)
    private let request: Request

    public convenience init(store: Store = Store()) { self.init(store: store) { try Link.request($0, $1, timeout: $2) } }

    init(store: Store, request: @escaping Request) {
        self.store = store
        self.request = request
    }

    // MARK: Runner lifecycle

    private var derivedData: URL { store.folder.appendingPathComponent("build") }
    private var runnerLog: URL { store.folder.appendingPathComponent("runner.log") }

    public var isRunning: Bool {
        guard let session = store.currentSession else { return false }
        return responds(session)
    }

    /// Ask an existing runner for access without starting it or reading the screen.
    /// A ping alone succeeds even after Stop access on the iPhone.
    public func status() -> RunnerStatus {
        if store.runnerStopped { return .stopped }
        guard let session = store.currentSession, let address = session.address,
              !address.isEmpty, !session.token.isEmpty else {
            return (try? store.config()) == nil ? .unconfigured : .offline
        }
        let reply: [String: Any]
        do {
            try beforeSending()
            reply = try request(address, session.sign(["cmd": "access", "probe": true]), 2).0
        } catch let error as Link.Unreachable where error.refused || error.ended {
            // The session ended by itself, after 30 idle minutes for instance.
            return store.runnerStopped ? .stopped : .offline
        } catch {
            return store.runnerStopped ? .stopped : .unreachable
        }
        // A stop or a new connection can win the race with a slow probe.
        if store.runnerStopped { return .stopped }
        guard store.currentSession == session else { return .offline }
        switch reply["error"] as? String {
        case Android.noSession, "not-paired": return .offline
        case "stopped-on-phone": return .blocked
        case "Unknown command.": return .incompatible
        case nil where reply["ok"] as? Bool == true: return .ready
        default: return .unreachable
        }
    }

    private func responds(_ session: Session) -> Bool {
        guard let address = session.address else { return false }
        return (try? request(address, session.sign(["cmd": "ping"]), 10))?.0["ok"] as? Bool == true
    }

    public func start() throws {
        try store.withRunnerLock {
            let wasStopped = store.runnerStopped
            try launch()
            if wasStopped { try store.setRunnerStopped(false) }
        }
    }

    private func launch() throws {
        let config = try store.config()
        // Beginning again costs nothing there, and saves waiting twice for a phone that is away.
        if config.team == WiFi.team { return try launchWiFi(config) }
        if isRunning { return }
        if config.isAndroid { return try launchAndroid(config) }
        let sources = try store.runnerSources(config)
        let project = sources.appendingPathComponent("VasistasRunner.xcodeproj").path
        let destination = ["-project", project, "-scheme", "VasistasRunner", "-destination", "id=" + config.device,
                           "-derivedDataPath", derivedData.path]
        log("Preparing the runner on the iPhone…")
        let build = try Shell.run("/usr/bin/xcrun", ["xcodebuild", "build-for-testing"] + destination +
            ["-allowProvisioningUpdates", "DEVELOPMENT_TEAM=" + config.team,
             "VASISTAS_BUNDLE_ID=" + config.bundleIdentifier], environment: Apple.environment)
        try (build.text + build.errors).write(to: try store.url("build.log"), atomically: true, encoding: .utf8)
        guard build.status == 0 else { throw Failure(Self.explain(build.text + build.errors, log: "build.log")) }
        let host = derivedData.appendingPathComponent("Build/Products/Debug-iphoneos/VasistasRunner-Runner.app")
        try RunnerApp.prepare(host, sources: sources)

        var session = Session(token: try Self.newKey(), device: config.device, team: config.team)
        // Old test reports would pile up, one per start.
        try? FileManager.default.removeItem(at: derivedData.appendingPathComponent("Logs/Test"))
        FileManager.default.createFile(atPath: try store.url("runner.log").path, contents: nil,
                                       attributes: [.posixPermissions: 0o600])
        let process = Process()
        // nohup keeps the runner alive after this command exits.
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        process.arguments = ["/usr/bin/xcrun", "xcodebuild", "test-without-building"] + destination
        process.environment = ProcessInfo.processInfo.environment.merging(Apple.environment) { $1 }
            .merging(["TEST_RUNNER_VASISTAS_TOKEN": session.token,
                      "TEST_RUNNER_VASISTAS_PORT": String(Link.port)]) { $1 }
        let output = try FileHandle(forWritingTo: runnerLog)
        process.standardOutput = output
        process.standardError = output
        process.standardInput = FileHandle.nullDevice
        try process.run()
        var connected = false
        defer {
            if !connected && process.isRunning { process.terminate() }
        }

        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline {
            let text = (try? String(contentsOf: runnerLog, encoding: .utf8)) ?? ""
            if !process.isRunning || text.contains("VASISTAS_XCTEST_UNAVAILABLE") || text.contains("VASISTAS_LISTENER_FAILED") {
                throw Failure(Self.explain(text, log: "runner.log"))
            }
            if text.contains("VASISTAS_READY") {
                session.address = try Apple.tunnelAddress(config.device)
                if try publishIfReady(session) {
                    connected = true
                    return log("Ready.")
                }
            }
            Thread.sleep(forTimeInterval: 1)
        }
        throw Failure("The runner didn't answer in time. Unlock the iPhone and look at ~/.vasistas/runner.log.")
    }

    static func newKey() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw Failure("Couldn't create a session key.")
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private func launchAndroid(_ config: Config) throws {
        let session = Session(token: try Self.newKey(), address: "127.0.0.1", device: config.device, team: config.team)
        try Android.connect(config.device, token: session.token)
        guard try publishIfReady(session) else { throw Failure("The phone didn't answer. Unlock it, then try again.") }
        log("Ready.")
    }

    private func launchWiFi(_ config: Config) throws {
        let session = try WiFi.session(config, store: store)
        let reply: [String: Any]
        do { reply = try request(session.address ?? "", session.sign(["cmd": "begin"]), 10).0 } catch is Link.Unreachable {
            throw Failure("Couldn't reach the phone. Unlock it and check that it is on the same Wi-Fi, with Vasistas on in Accessibility.")
        }
        if let error = reply["error"] as? String { throw Failure(WiFi.explain(error)) }
        try store.write(session, "session.json")
        log("Ready.")
    }

    private var isAndroid: Bool { (try? store.config())?.isAndroid == true }

    // Other clients must never see a half-started session.
    func publishIfReady(_ session: Session) throws -> Bool {
        guard responds(session) else { return false }
        try store.write(session, "session.json")
        return true
    }

    static func explain(_ output: String, log: String) -> String {
        let known: [(String, String)] = [
            ("VASISTAS_XCTEST_UNAVAILABLE", "XCTest could not load. Check Xcode and iOS compatibility, then run vasistas start on the Mac."),
            ("VASISTAS_LISTENER_FAILED", "The iPhone could not listen for commands. Check whether another runner is active, then try again."),
            ("not been explicitly trusted", "Trust your developer profile on the iPhone: Settings → General → VPN & Device Management."),
            ("Developer Mode disabled", "Turn on Developer Mode on the iPhone: Settings → Privacy & Security."),
            ("DevToolsSecurity", "Enable developer tools on the Mac: sudo DevToolsSecurity -enable"),
            ("No Account for Team", "Sign in to your Apple account in Xcode → Settings → Accounts."),
            ("device is locked", "Unlock the iPhone, then try again."),
            ("Unlock ", "Unlock the iPhone, then try again.")
        ]
        if let match = known.first(where: { output.contains($0.0) }) { return match.1 }
        let error = output.split(separator: "\n").first { $0.contains("error:") }
        return "The runner couldn't start. " + (error.map(String.init) ?? "See ~/.vasistas/\(log).")
    }

    public func stop() throws {
        // Block new requests immediately, even while a build holds the lock.
        try store.setRunnerStopped(true)
        try store.withRunnerLock {
            try store.setRunnerStopped(true)
            guard let session = store.read(Session.self, "session.json"), let address = session.address else { return }
            let confirmed: Bool
            do {
                confirmed = try session.team == Android.team ? Android.end(session.device ?? "")
                    : request(address, session.sign(["cmd": "stop"]), 10).0["ok"] as? Bool == true
            } catch let error as Link.Unreachable where error.refused && session.team != WiFi.team {
                confirmed = true // Nothing listens: there is no session left to stop.
            } catch {
                confirmed = false
            }
            guard confirmed else {
                throw Failure("Reconnection is off. The iPhone did not confirm the stop. To block access there, open Vasistas and tap Stop access.")
            }
            try FileManager.default.removeItem(at: store.folder.appendingPathComponent("session.json"))
        }
    }

    @discardableResult
    private func send(_ payload: [String: Any], in expected: Session? = nil) throws -> ([String: Any], Data, Session) {
        // Typing takes as long as the text is, and iOS waits for the app a link or Siri brings up.
        let slow = ["url", "siri", "open"].contains(payload["cmd"] as? String)
        let patience = (slow ? 150 : 60) + (payload["text"] as? String ?? "").count / 10
        func attempt() throws -> ([String: Any], Data, Session) {
            try store.requireRunnerEnabled()
            guard let session = store.currentSession, let address = session.address else { throw Link.Unreachable() }
            if let expected, expected != session { throw Failure("The iPhone session changed. Try again.") }
            try beforeSending()
            do {
                let (header, data) = try request(address, session.sign(payload), patience)
                if header["error"] as? String == Android.noSession { throw Link.Unreachable() }
                return (header, data, session)
            } catch let failure as Failure where session.team == Android.team {
                // adb takes calls even with nobody behind it. Forget a session that is really gone, so
                // that the next request begins another. This one may have run: it isn't repeated.
                if !responds(session) { store.forget(session) }
                throw failure
            }
        }
        let reply: ([String: Any], Data, Session)
        do { reply = try attempt() } catch is Link.Unreachable {
            guard expected == nil else { throw Failure("The iPhone session ended during the request.") }
            // Nothing was sent, so starting the runner is safe.
            try store.withRunnerLock {
                try store.requireRunnerEnabled()
                try launch()
            }
            // A touch or text was chosen on a screen that may be long gone by now.
            if ["tap", "swipe", "pinch", "back", "type"].contains(payload["cmd"] as? String) {
                throw Failure("The connection to the iPhone had to be restarted. Nothing was sent: "
                              + "look at the screen, then try again.")
            }
            reply = try attempt()
        }
        guard reply.0["ok"] as? Bool == true else {
            let error = reply.0["error"] as? String ?? "The iPhone refused the command."
            if error == "stopped-on-phone" { throw Paused(onPhone: true) }
            if reply.2.team == WiFi.team, WiFi.explain(error) != error { throw Failure(WiFi.explain(error)) }
            if error == "Unknown command." {
                throw Failure("The runner on the iPhone is older than this Mac. Run `vasistas stop`, then `vasistas start`.")
            }
            throw Failure(error.contains("Locked") ? "The iPhone is locked. It has to be unlocked by hand, then try again." : error)
        }
        return reply
    }

    // MARK: Actions

    public func screen() throws -> Screen {
        let (header, jpeg, _) = try send(["cmd": "screen"])
        guard let width = header["width"] as? Double, let height = header["height"] as? Double, !jpeg.isEmpty else {
            throw Failure("Couldn't capture the screen.")
        }
        return Screen(jpeg: jpeg, width: Int(width), height: Int(height))
    }

    public func elements() throws -> Controls {
        try JSONDecoder().decode(Controls.self, from: try send(["cmd": "elements"]).1)
    }

    public func tap(x: Double, y: Double, hold: Double = 0, double: Bool = false) throws {
        try send(["cmd": "tap", "x": x, "y": y, "hold": hold, "count": double ? 2 : 1])
    }

    public func swipe(x1: Double, y1: Double, x2: Double, y2: Double, hold: Double, duration: Double,
                      linger: Double) throws {
        try send(["cmd": "swipe", "x1": x1, "y1": y1, "x2": x2, "y2": y2,
                  "hold": hold, "duration": duration, "linger": linger])
    }

    public func pinch(x: Double, y: Double, from: Double, to: Double) throws {
        try send(["cmd": "pinch", "x": x, "y": y, "from": from, "to": to])
    }

    public func back() throws { try send(["cmd": "back"]) }

    public func type(_ text: String, delete: Int, clear: Bool) throws {
        try send(["cmd": "type", "text": text, "delete": delete, "clear": clear])
    }

    public func home() throws { try send(["cmd": "home"]) }
    public func press(_ button: HardwareButton) throws { try send(["cmd": "press", "button": button.rawValue]) }
    public func rotate(_ orientation: Orientation) throws {
        try send(["cmd": "rotate", "orientation": orientation.rawValue])
    }
    public func open(bundle: String) throws { try send(["cmd": "open", "bundle": bundle]) }
    public func close(bundle: String) throws { try send(["cmd": "close", "bundle": bundle]) }
    /// Android has a button of its own for most of these. On an iPhone, the runner looks at what
    /// the two gestures that easily miss have opened.
    public func perform(_ gesture: SystemGesture) throws -> Bool {
        guard isAndroid || gesture == .spotlight || gesture == .appSwitcher else { return false }
        try send(["cmd": "gesture", "name": gesture.rawValue])
        return true
    }
    public func openLink(_ url: String) throws { try send(["cmd": "url", "url": url]) }
    public func siri(_ request: String) throws { try send(["cmd": "siri", "text": request]) }

    // devicectl talks directly to a device. Ask that same device's runner
    // first, then recheck reads before returning their contents to a client.
    func withDeviceAccess<T>(reading: Bool, _ operation: (String) throws -> T) throws -> T {
        let session = try send(["cmd": "access"]).2
        guard let device = session.device, store.currentSession == session else {
            throw Failure("This session is not associated with the selected iPhone.")
        }
        try store.requireRunnerEnabled()
        try beforeSending()
        let value = try operation(device)
        if reading {
            try send(["cmd": "access"], in: session)
            try store.requireRunnerEnabled()
            try beforeSending()
        }
        return value
    }

    public func apps() throws -> [App] {
        if isAndroid {
            return try JSONDecoder().decode([App].self, from: try send(["cmd": "apps"]).1).sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        }
        return try withDeviceAccess(reading: true, Apple.apps)
    }

    public func readClipboard() throws -> String {
        if isAndroid { return String(decoding: try send(["cmd": "clipboard"]).1, as: UTF8.self) }
        return try withDeviceAccess(reading: true) { device in
            try Apple.devicectl(["device", "pasteboard", "paste", "--device", device]).text
        }
    }

    public func writeClipboard(_ text: String) throws {
        if isAndroid {
            try send(["cmd": "clipboard", "text": text])
            return
        }
        try withDeviceAccess(reading: false) { device in
            _ = try Apple.devicectl(["device", "pasteboard", "copy", "--device", device], input: Data(text.utf8))
        }
    }
}
