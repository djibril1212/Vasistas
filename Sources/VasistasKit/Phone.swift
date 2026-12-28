import Foundation

public struct Screen {
    public let jpeg: Data
    /// Size in points. Touch coordinates use this space, origin at the top left.
    public let width: Int
    public let height: Int
}

/// What an agent or the window can do with a phone.
public protocol PhoneControl {
    func screen() throws -> Screen
    func elements() throws -> Controls
    func tap(x: Double, y: Double, hold: Double, double: Bool) throws
    func swipe(x1: Double, y1: Double, x2: Double, y2: Double, hold: Double) throws
    func type(_ text: String) throws
    func home() throws
    func open(bundle: String) throws
    func apps() throws -> [App]
    func readClipboard() throws -> String
    func writeClipboard(_ text: String) throws
}

/// A real iPhone, driven through the runner.
public final class Phone: PhoneControl, @unchecked Sendable {
    private let store: Store
    public var log: (String) -> Void = { _ in }
    /// Checked right before each command leaves, including after a slow start. Throwing cancels it.
    public var beforeSending: () throws -> Void = {}

    public init(store: Store = Store()) { self.store = store }

    // MARK: Runner lifecycle

    private var derivedData: URL { store.folder.appendingPathComponent("build") }
    private var runnerLog: URL { store.folder.appendingPathComponent("runner.log") }

    public var isRunning: Bool {
        guard let session = store.read(Session.self, "session.json"), let address = session.address else { return false }
        return (try? Link.request(address, ["cmd": "ping", "token": session.token], timeout: 10))?.0["ok"] as? Bool == true
    }

    /// Builds, signs and launches the runner unless it already answers.
    public func start() throws {
        let lock = Darwin.open(try store.url("start.lock").path, O_CREAT | O_RDWR, 0o600)
        defer { close(lock) }
        flock(lock, LOCK_EX)
        if isRunning { return }
        let config = try store.config()
        let project = URL(fileURLWithPath: config.runner).appendingPathComponent("VasistasRunner.xcodeproj").path
        let destination = ["-project", project, "-scheme", "VasistasRunner", "-destination", "id=" + config.device,
                           "-derivedDataPath", derivedData.path]
        log("Preparing the runner on the iPhone…")
        let build = try Shell.run("/usr/bin/xcrun", ["xcodebuild", "build-for-testing"] + destination +
            ["-allowProvisioningUpdates", "DEVELOPMENT_TEAM=" + config.team,
             "VASISTAS_BUNDLE_ID=" + config.bundleIdentifier], environment: Apple.environment)
        try (build.text + build.errors).write(to: try store.url("build.log"), atomically: true, encoding: .utf8)
        guard build.status == 0 else { throw Failure(Self.explain(build.text + build.errors, log: "build.log")) }

        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw Failure("Couldn't create a session key.")
        }
        var session = Session(token: bytes.map { String(format: "%02x", $0) }.joined())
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

        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline {
            let text = (try? String(contentsOf: runnerLog, encoding: .utf8)) ?? ""
            if text.contains("VASISTAS_READY") {
                session.address = try Apple.tunnelAddress(config.device)
                try store.write(session, "session.json")
                if isRunning { return log("Ready.") }
            }
            if !process.isRunning { throw Failure(Self.explain(text, log: "runner.log")) }
            Thread.sleep(forTimeInterval: 1)
        }
        process.terminate()
        throw Failure("The runner didn't answer in time. Unlock the iPhone and look at ~/.vasistas/runner.log.")
    }

    static func explain(_ output: String, log: String) -> String {
        let known: [(String, String)] = [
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

    public func stop() {
        guard let session = store.read(Session.self, "session.json"), let address = session.address else { return }
        _ = try? Link.request(address, ["cmd": "stop", "token": session.token], timeout: 10)
        try? FileManager.default.removeItem(at: store.folder.appendingPathComponent("session.json"))
    }

    @discardableResult
    private func send(_ payload: [String: Any]) throws -> ([String: Any], Data) {
        func attempt() throws -> ([String: Any], Data) {
            guard let session = store.read(Session.self, "session.json"), let address = session.address else {
                throw Link.Unreachable()
            }
            try beforeSending()
            var payload = payload
            payload["token"] = session.token
            return try Link.request(address, payload)
        }
        let reply: ([String: Any], Data)
        do { reply = try attempt() } catch is Link.Unreachable {
            // Nothing was sent, so starting the runner and sending once more is safe.
            try start()
            reply = try attempt()
        }
        guard reply.0["ok"] as? Bool == true else {
            let error = reply.0["error"] as? String ?? "The iPhone refused the command."
            throw Failure(error.contains("Locked") ? "The iPhone is locked. It has to be unlocked by hand, then try again." : error)
        }
        return reply
    }

    // MARK: Actions

    public func screen() throws -> Screen {
        let (header, jpeg) = try send(["cmd": "screen"])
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

    public func swipe(x1: Double, y1: Double, x2: Double, y2: Double, hold: Double = 0) throws {
        try send(["cmd": "swipe", "x1": x1, "y1": y1, "x2": x2, "y2": y2, "hold": hold])
    }

    public func type(_ text: String) throws { try send(["cmd": "type", "text": text]) }
    public func home() throws { try send(["cmd": "home"]) }
    public func open(bundle: String) throws { try send(["cmd": "open", "bundle": bundle]) }
    public func apps() throws -> [App] { try Apple.apps(try store.config().device) }

    public func readClipboard() throws -> String {
        try Apple.devicectl(["device", "pasteboard", "paste", "--device", try store.config().device]).text
    }

    public func writeClipboard(_ text: String) throws {
        _ = try Apple.devicectl(["device", "pasteboard", "copy", "--device", try store.config().device],
                                input: Data(text.utf8))
    }
}
