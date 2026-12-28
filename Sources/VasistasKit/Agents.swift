import Foundation

/// The coding agents Vasistas knows how to plug itself into.
public enum Agent: String, CaseIterable, Identifiable {
    case openCode, claudeCode, codex
    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .openCode: return "Open Code"
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        }
    }

    private var program: String {
        switch self {
        case .openCode: return "opencode"
        case .claudeCode: return "claude"
        case .codex: return "codex"
        }
    }

    /// An app opened from the Dock has a bare PATH, so the usual places are looked in.
    private func executable(_ home: URL) -> String? {
        ([".local/bin", ".opencode/bin", ".claude/local", ".bun/bin", ".npm-global/bin"].map { home.appendingPathComponent($0).path }
         + ["/opt/homebrew/bin", "/usr/local/bin"])
            .map { $0 + "/" + program }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func openCodeFolder(_ home: URL) -> URL { home.appendingPathComponent(".config/opencode") }

    public static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    public func isInstalled(home: URL = Agent.home) -> Bool {
        if executable(home) != nil { return true }
        return self == .openCode && FileManager.default.fileExists(atPath: Self.openCodeFolder(home).path)
    }

    public func isConnected(home: URL = Agent.home) -> Bool {
        func json(_ url: URL) -> [String: Any] {
            guard let data = try? Data(contentsOf: url) else { return [:] }
            return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        }
        switch self {
        case .openCode:
            let servers = json(Self.openCodeFolder(home).appendingPathComponent("opencode.json"))["mcp"] as? [String: Any]
            return servers?["vasistas"] != nil
        case .claudeCode:
            let servers = json(home.appendingPathComponent(".claude.json"))["mcpServers"] as? [String: Any]
            return servers?["vasistas"] != nil
        case .codex:
            let config = try? String(contentsOf: home.appendingPathComponent(".codex/config.toml"), encoding: .utf8)
            return config?.contains("[mcp_servers.vasistas]") == true
        }
    }

    /// What to run, or paste, to connect by hand.
    public func instructions(command: String) -> String {
        switch self {
        case .openCode:
            return """
            "mcp": { "vasistas": { "type": "local", "command": ["\(command)", "mcp"], "enabled": true } }
            """
        case .claudeCode: return "claude mcp add --scope user vasistas -- \(Self.quoted(command)) mcp"
        case .codex: return "codex mcp add vasistas -- \(Self.quoted(command)) mcp"
        }
    }

    private static func quoted(_ path: String) -> String {
        path.contains(where: { " '\"$\\".contains($0) }) ? "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" : path
    }

    public func connect(command: String, home: URL = Agent.home) throws {
        if self == .openCode { return try connectOpenCode(command: command, home: home) }
        guard let program = executable(home) else { throw Failure("\(name) isn't installed on this Mac.") }
        // The agent's own command keeps its configuration the way it expects it.
        let scope = self == .claudeCode ? ["--scope", "user"] : []
        // Some of them are scripts that need node from the usual places.
        let path = [URL(fileURLWithPath: program).deletingLastPathComponent().path, "/opt/homebrew/bin",
                    "/usr/local/bin", ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"]
        let result = try Shell.run(program, ["mcp", "add"] + scope + ["vasistas", "--", command, "mcp"],
                                   environment: ["PATH": path.joined(separator: ":")])
        guard result.status == 0 else {
            throw Failure(Look.clean(result.errors.isEmpty ? result.text : result.errors))
        }
    }

    private func connectOpenCode(command: String, home: URL) throws {
        let folder = Self.openCodeFolder(home)
        // Written where a link points to, so that a linked settings file stays linked.
        let file = folder.appendingPathComponent("opencode.json").resolvingSymlinksInPath()
        let byHand = "Open Code's settings couldn't be read safely. Add Vasistas to them by hand."
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent("opencode.jsonc").path) { throw Failure(byHand) }
        var config: [String: Any] = ["$schema": "https://opencode.ai/config.json"]
        if FileManager.default.fileExists(atPath: file.path) {
            // Comments or a syntax slip: rewriting would lose them.
            guard let data = try? Data(contentsOf: file),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure(byHand) }
            config = object
            let backup = folder.appendingPathComponent("opencode.json.before-vasistas")
            if !FileManager.default.fileExists(atPath: backup.path) {
                try FileManager.default.copyItem(at: file, to: backup)
            }
        }
        var servers = config["mcp"] as? [String: Any] ?? [:]
        servers["vasistas"] = ["type": "local", "command": [command, "mcp"], "enabled": true] as [String: Any]
        config["mcp"] = servers
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: config,
                                              options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        // It can hold keys: the new copy is never more open than the old one, not even for a moment.
        let mode = (try? FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions]) ?? 0o600
        let draft = file.deletingLastPathComponent().appendingPathComponent(".vasistas-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: draft.path, contents: data, attributes: [.posixPermissions: mode]),
              rename(draft.path, file.path) == 0 else {
            try? FileManager.default.removeItem(at: draft)
            throw Failure(byHand)
        }
    }
}
