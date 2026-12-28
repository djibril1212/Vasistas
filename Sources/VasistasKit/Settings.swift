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
    public var errorDescription: String? {
        "The user paused phone access. Stop here; they can allow it again with `vasistas resume`."
    }
}

/// What the Mac needs to talk to a running runner.
struct Session: Codable {
    var token: String
    var address: String?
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
    public func save(_ config: Config) throws { try write(config, "config.json") }

    /// The off switch for agents. The window and the command line keep working.
    public var paused: Bool {
        get { FileManager.default.fileExists(atPath: folder.appendingPathComponent("paused").path) }
    }
    /// Agents call this right before acting: a pause can arrive while an action is being prepared.
    public func requireActive() throws {
        if paused { throw Paused() }
    }
    public func setPaused(_ paused: Bool) throws {
        let url = try url("paused")
        if paused { try Data().write(to: url) }
        else if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}
