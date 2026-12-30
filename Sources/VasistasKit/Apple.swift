import Foundation

public struct Device: Equatable {
    public let udid: String
    public let name: String
}

public struct App: Codable, Equatable {
    public let name: String
    public let bundle: String
    public init(name: String, bundle: String) { (self.name, self.bundle) = (name, bundle) }
}

/// Thin wrappers around the developer tools that ship with Xcode.
public enum Apple {
    /// Command line tools alone can't build for a device, so prefer the full Xcode.
    static var environment: [String: String] {
        let xcode = "/Applications/Xcode.app/Contents/Developer"
        if ProcessInfo.processInfo.environment["DEVELOPER_DIR"] == nil && FileManager.default.fileExists(atPath: xcode) {
            return ["DEVELOPER_DIR": xcode]
        }
        return [:]
    }

    static func devicectl(_ arguments: [String], input: Data? = nil) throws -> CommandResult {
        let result = try Shell.run("/usr/bin/xcrun", ["devicectl"] + arguments, input: input, environment: environment)
        guard result.status == 0 else {
            let reason = result.errors.split(separator: "\n").first { $0.contains("ERROR") }
            throw Failure(reason.map(String.init) ?? "Couldn't reach the iPhone. Check that it is paired, unlocked and nearby.")
        }
        return result
    }

    /// devicectl only guarantees its JSON output when written to a file.
    static func devicectlJSON(_ arguments: [String]) throws -> [String: Any] {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("vasistas-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = try devicectl(arguments + ["--json-output", file.path])
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
        return (object as? [String: Any])?["result"] as? [String: Any] ?? [:]
    }

    public static func devices() throws -> [Device] {
        parseDevices(try devicectlJSON(["list", "devices"]))
    }

    static func parseDevices(_ result: [String: Any]) -> [Device] {
        (result["devices"] as? [[String: Any]] ?? []).compactMap { entry in
            let hardware = entry["hardwareProperties"] as? [String: Any] ?? [:]
            let properties = entry["deviceProperties"] as? [String: Any] ?? [:]
            guard hardware["reality"] as? String == "physical", hardware["platform"] as? String == "iOS",
                  let udid = hardware["udid"] as? String else { return nil }
            return Device(udid: udid, name: properties["name"] as? String ?? "iPhone")
        }
    }

    static func tunnelAddress(_ device: String) throws -> String {
        let result = try devicectlJSON(["device", "info", "details", "--device", device])
        let connection = result["connectionProperties"] as? [String: Any]
        guard let address = connection?["tunnelIPAddress"] as? String else {
            throw Failure("No developer connection to the iPhone. Unlock it and check the cable or Wi-Fi.")
        }
        return address
    }

    public static func apps(_ device: String) throws -> [App] {
        let result = try devicectlJSON(["device", "info", "apps", "--device", device, "--include-all-apps"])
        return (result["apps"] as? [[String: Any]] ?? []).compactMap { entry in
            guard let name = entry["name"] as? String, let bundle = entry["bundleIdentifier"] as? String,
                  !bundle.hasPrefix("dev.vasistas.") else { return nil }
            return App(name: name, bundle: bundle)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The team identifiers of this Mac's "Apple Development" certificates.
    public static func teams() throws -> [String] {
        let certificates = try Shell.run("/usr/bin/security",
                                         ["find-certificate", "-a", "-c", "Apple Development", "-p"]).text
        var teams: [String] = []
        for block in certificates.components(separatedBy: "-----END CERTIFICATE-----") where block.contains("BEGIN") {
            let pem = Data((block + "-----END CERTIFICATE-----\n").utf8)
            let subject = try Shell.run("/usr/bin/openssl", ["x509", "-noout", "-subject", "-nameopt", "multiline"],
                                        input: pem).text
            guard let line = subject.split(separator: "\n").first(where: { $0.contains("organizationalUnitName") }),
                  let team = line.split(separator: "=").last?.trimmingCharacters(in: .whitespaces),
                  !teams.contains(team) else { continue }
            teams.append(team)
        }
        return teams
    }
}
