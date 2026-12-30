import Foundation

public struct Config: Codable, Equatable {
    public var device: String
    public var team: String
    public var runner: String
    public init(device: String, team: String, runner: String) {
        self.device = device
        self.team = team
        self.runner = runner
    }
    public var bundleIdentifier: String { "dev.vasistas.\(team.lowercased()).runner" }
}

/// Its own type, so that no fallback swallows it.
public struct Paused: LocalizedError {
    /// Stopped with the button on the iPhone, which nothing on the Mac can undo.
    public var onPhone = false
    public init(onPhone: Bool = false) { self.onPhone = onPhone }

    public var errorDescription: String? {
        onPhone
            ? "The user stopped access on the phone itself. Stop here; only they can allow it again, in the Vasistas app on the phone."
            : "The user paused phone access. Stop here; they can allow it again with `vasistas resume`."
    }
}

public struct RunnerStopped: LocalizedError {
    public var errorDescription: String? {
        "Runner stopped on the Mac. Choose Start Runner in Vasistas or run `vasistas start`."
    }
}

/// What the Mac needs to talk to a running runner.
struct Session: Codable, Equatable {
    var token: String
    var address: String?
    var device: String?
    var team: String?

    /// The iPhone is reached through Apple's own encrypted tunnel. Android's way in is a port that
    /// another program could hold, so there the key itself is never sent: see `Link`. Over Wi-Fi, the
    /// channel is encrypted and the phone has to show the certificate it was paired with.
    func sign(_ payload: [String: Any]) -> [String: Any] {
        var payload = payload
        payload["token"] = token
        if team == Android.team { payload["handshake"] = true }
        if team == WiFi.team { payload["pin"] = device ?? "" }
        return payload
    }
}

/// Everything Vasistas keeps lives in one private folder, `~/.vasistas`.
public struct Store {
    public let folder: URL
    public init(folder: URL? = nil) {
        let override = ProcessInfo.processInfo.environment["VASISTAS_HOME"].map { URL(fileURLWithPath: $0) }
        self.folder = folder ?? override ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".vasistas")
    }

    func url(_ name: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return folder.appendingPathComponent(name)
    }

    func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func write<T: Encodable>(_ value: T, _ name: String) throws {
        let url = try url(name)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public func config() throws -> Config {
        guard let config = read(Config.self, "config.json") else {
            throw Failure("Vasistas isn't set up yet. Run `vasistas setup` from its folder.")
        }
        return config
    }

    /// Where to build the runner from. Xcode writes next to the project it opens, which would
    /// break the signature of the app that carries it, so an app's copy is built from here.
    func runnerSources(_ config: Config) throws -> URL {
        let sources = URL(fileURLWithPath: config.runner)
        guard sources.pathComponents.contains(where: { $0.hasSuffix(".app") }) else { return sources }
        guard FileManager.default.fileExists(atPath: sources.appendingPathComponent("Runner.swift").path) else {
            throw Failure("Vasistas was moved. Open it and choose Set Up This iPhone again.")
        }
        // Copied each time, dates included: an updated app brings its runner, an unchanged one rebuilds nothing.
        let copy = try url("Runner")
        if FileManager.default.fileExists(atPath: copy.path) { try FileManager.default.removeItem(at: copy) }
        try FileManager.default.copyItem(at: sources, to: copy)
        return copy
    }

    func withRunnerLock(_ body: () throws -> Void) throws {
        let lock = Darwin.open(try url("start.lock").path, O_CREAT | O_RDWR, 0o600)
        guard lock >= 0 else { throw Failure("Cannot open the runner lock.") }
        defer { Darwin.close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw Failure("Cannot lock the runner.") }
        try body()
    }

    var currentSession: Session? {
        guard let session = read(Session.self, "session.json") else { return nil }
        // Local simulator sessions have no physical device and cannot use devicectl.
        if session.device == nil && ["::1", "127.0.0.1"].contains(session.address), (try? config()) == nil {
            return session
        }
        guard let config = try? config(), session.device == config.device, session.team == config.team else {
            return nil
        }
        return session
    }

    func forget(_ session: Session) {
        guard currentSession == session else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("session.json"))
    }

    public func save(_ config: Config) throws {
        try withRunnerLock {
            if let previous = try? self.config(),
               previous.device != config.device || previous.team != config.team,
               read(Session.self, "session.json") != nil {
                guard runnerStopped else {
                    throw Failure("Stop Runner before changing iPhone or signing team.")
                }
                try FileManager.default.removeItem(at: folder.appendingPathComponent("session.json"))
            }
            try write(config, "config.json")
        }
    }

    /// An explicit stop survives the mirror's refresh loop and other Mac clients.
    public var runnerStopped: Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent("runner-stopped").path)
    }
    func setRunnerStopped(_ stopped: Bool) throws { try flag("runner-stopped", stopped) }
    func requireRunnerEnabled() throws {
        if runnerStopped { throw RunnerStopped() }
    }

    /// Whether agents act without asking first. Off unless the user turned it on.
    public var autonomous: Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent("autonomous").path)
    }
    public func setAutonomous(_ autonomous: Bool) throws { try flag("autonomous", autonomous) }

    /// The off switch for agents. The app and the command line keep working.
    public var paused: Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent("paused").path) }
    /// Agents call this right before acting: a pause can arrive while an action is being prepared.
    public func requireActive() throws {
        if paused { throw Paused() }
        try requireRunnerEnabled()
    }
    public func setPaused(_ paused: Bool) throws { try flag("paused", paused) }

    /// A switch is a file that is there or not, so that every process sees it at once.
    private func flag(_ name: String, _ on: Bool) throws {
        let url = try url(name)
        if on { try Data().write(to: url) }
        else if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}
