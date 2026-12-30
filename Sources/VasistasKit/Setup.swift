import Foundation

/// One thing Vasistas needs, whether it is there, and how to get it.
public struct Check: Identifiable, Equatable {
    public let name: String
    public let ok: Bool
    public let fix: String
    public var id: String { name }
}

/// First run and health: shared by the command line and the app.
public enum Setup {
    public static func checks(store: Store = Store(), phone: Phone) -> [Check] {
        if let config = try? store.config(), config.isAndroid {
            let status = phone.status()
            if config.team == WiFi.team {
                return [
                    Check(name: "Paired over Wi-Fi", ok: store.read(WiFi.Pairing.self, "wifi.json") != nil,
                          fix: "Pair the phone again."),
                    Check(name: "Phone access", ok: status == .ready, fix: status.explanation)
                ]
            }
            return [
                Check(name: "adb", ok: Android.adb != nil, fix: "In Terminal: brew install android-platform-tools"),
                Check(name: "Phone connected", ok: ((try? Android.devices()) ?? []).contains { $0.udid == config.device },
                      fix: "Turn on USB debugging, connect the phone and allow this computer."),
                Check(name: "Phone access", ok: status == .ready, fix: status.explanation)
            ]
        }
        let tools = (try? Shell.run("/usr/sbin/DevToolsSecurity", ["-status"]).text) ?? ""
        let config = try? store.config()
        let devices = (try? Apple.devices()) ?? []
        let status = phone.status()
        return [
            Check(name: "Xcode", ok: FileManager.default.fileExists(atPath: "/Applications/Xcode.app"),
                  fix: "Install Xcode from the App Store."),
            Check(name: "Mac developer mode", ok: tools.contains("enabled"),
                  fix: "In Terminal: sudo DevToolsSecurity -enable"),
            Check(name: "Setup", ok: config != nil, fix: "Run `vasistas setup` from the Vasistas folder, or set up in the app."),
            Check(name: "iPhone known to this Mac", ok: devices.contains { $0.udid == config?.device },
                  fix: "Connect it by cable, unlock it and trust the Mac."),
            Check(name: "Runner access", ok: status == .ready, fix: status.explanation)
        ]
    }

    /// Records which Android phone to use, through adb.
    public static func configureAndroid(device: String? = nil, store: Store = Store()) throws {
        var device = device
        if device == nil {
            let devices = try Android.devices()
            guard devices.count == 1 else {
                throw Failure(devices.isEmpty ? "No Android phone found. Turn on USB debugging, connect it and allow this computer."
                              : "Several phones. Pick one with --device:\n" +
                                devices.map { "  \($0.udid)  \($0.name)" }.joined(separator: "\n"))
            }
            device = devices[0].udid
        }
        try store.save(Config(device: device!, team: Android.team, runner: ""))
    }

    /// Records which iPhone, which signing team, and where the runner's sources are.
    public static func configure(runner: URL, device: String? = nil, team: String? = nil, store: Store = Store()) throws {
        guard FileManager.default.fileExists(atPath: runner.appendingPathComponent("Runner.swift").path) else {
            throw Failure("Run setup from the Vasistas folder, the one that contains Runner/.")
        }
        var device = device
        if device == nil {
            let devices = try Apple.devices()
            guard devices.count == 1 else {
                throw Failure(devices.isEmpty ? "No iPhone found. Connect it once by cable, unlock it and trust this Mac."
                              : "Several devices. Pick one with --device:\n" +
                                devices.map { "  \($0.udid)  \($0.name)" }.joined(separator: "\n"))
            }
            device = devices[0].udid
        }
        var team = team
        if team == nil {
            let teams = try Apple.teams()
            guard teams.count == 1 else {
                throw Failure(teams.isEmpty ? "No signing certificate. Add your Apple account in Xcode → Settings → Accounts, then build any app once."
                              : "Several teams. Pick one with --team: " + teams.joined(separator: ", "))
            }
            team = teams[0]
        }
        try store.save(Config(device: device!, team: team!, runner: runner.path))
    }
}
