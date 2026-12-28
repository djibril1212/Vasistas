import Foundation
import VasistasKit

let help = """
vasistas: let your Mac, and your agents, see and touch your iPhone.

  vasistas setup [--device UDID] [--team ID]   Run once, from the Vasistas folder
  vasistas start | stop                        Start or end the runner on the iPhone
  vasistas view                                Window with the live screen
  vasistas mcp                                 Tool server for coding agents
  vasistas pause | resume                      Cut off or allow agents
  vasistas doctor                              Check what is missing
  vasistas screen [file.jpg]                   Save a screenshot and print its text
  vasistas tap X Y | tap TEXT                  Touch a position or a visible text
  vasistas swipe X1 Y1 X2 Y2
  vasistas type TEXT | home | open BUNDLE | apps
  vasistas clipboard [TEXT]                    Read, or replace, the iPhone clipboard
"""

@main
enum CLI {
    static func main() {
        do { try run(Array(CommandLine.arguments.dropFirst())) }
        catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }

    static func run(_ arguments: [String]) throws {
        let store = Store()
        let phone = Phone(store: store)
        // The tool server's standard output carries only protocol messages.
        phone.log = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }
        let rest = Array(arguments.dropFirst())
        func numbers(_ count: Int) -> [Double]? {
            let values = rest.compactMap(Double.init)
            return values.count == count && rest.count == count ? values : nil
        }

        switch arguments.first {
        case "setup": try setup(rest, store)
        case "start": try phone.start()
        case "stop": phone.stop(); print("Runner stopped.")
        case "view": Window.open(phone: phone, store: store)
        case "mcp":
            phone.beforeSending = { try store.requireActive() }
            MCPServer(phone: phone, store: store).run()
        case "pause": try store.setPaused(true); print("Agents are cut off until `vasistas resume`.")
        case "resume": try store.setPaused(false); print("Agents may use the iPhone again.")
        case "doctor": try doctor(store, phone)
        case "screen":
            let screen = try phone.screen()
            if let path = rest.first { try screen.jpeg.write(to: URL(fileURLWithPath: path)) }
            for word in try ScreenText.words(in: screen) { print("\(word.x),\(word.y) \(word.text)") }
        case "tap":
            if let point = numbers(2) { try phone.tap(x: point[0], y: point[1], hold: 0, double: false) }
            else {
                guard !rest.isEmpty else { throw Failure(help) }
                let words = try ScreenText.words(in: try phone.screen())
                let word = try ScreenText.find(rest.joined(separator: " "), in: words)
                try phone.tap(x: Double(word.x), y: Double(word.y), hold: 0, double: false)
            }
        case "swipe":
            guard let p = numbers(4) else { throw Failure(help) }
            try phone.swipe(x1: p[0], y1: p[1], x2: p[2], y2: p[3], hold: 0)
        case "type": try phone.type(rest.joined(separator: " "))
        case "home": try phone.home()
        case "open":
            guard let bundle = rest.first else { throw Failure(help) }
            try phone.open(bundle: bundle)
        case "apps": for app in try phone.apps() { print("\(app.name)\t\(app.bundle)") }
        case "clipboard":
            if rest.isEmpty { print(try phone.readClipboard()) }
            else { try phone.writeClipboard(rest.joined(separator: " ")) }
        default: print(help)
        }
    }

    static func setup(_ arguments: [String], _ store: Store) throws {
        func option(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        let runner = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Runner")
        guard FileManager.default.fileExists(atPath: runner.appendingPathComponent("Runner.swift").path) else {
            throw Failure("Run setup from the Vasistas folder, the one that contains Runner/.")
        }
        var device = option("--device")
        if device == nil {
            let devices = try Apple.devices()
            guard devices.count == 1 else {
                throw Failure(devices.isEmpty ? "No iPhone found. Connect it once by cable, unlock it and trust this Mac."
                              : "Several devices. Pick one with --device:\n" +
                                devices.map { "  \($0.udid)  \($0.name)" }.joined(separator: "\n"))
            }
            device = devices[0].udid
        }
        var team = option("--team")
        if team == nil {
            let teams = try Apple.teams()
            guard teams.count == 1 else {
                throw Failure(teams.isEmpty ? "No signing certificate. Add your Apple account in Xcode → Settings → Accounts, then build any app once."
                              : "Several teams. Pick one with --team: " + teams.joined(separator: ", "))
            }
            team = teams[0]
        }
        try store.save(Config(device: device!, team: team!, runner: runner.path))
        print("Saved. Next: `vasistas start` with the iPhone unlocked.")
    }

    static func doctor(_ store: Store, _ phone: Phone) throws {
        func check(_ name: String, _ ok: Bool, _ fix: String) { print(ok ? "✓ \(name)" : "✗ \(name): \(fix)") }
        check("Xcode", FileManager.default.fileExists(atPath: "/Applications/Xcode.app"), "install Xcode from the App Store")
        let tools = (try? Shell.run("/usr/sbin/DevToolsSecurity", ["-status"]).text) ?? ""
        check("Mac developer mode", tools.contains("enabled"), "run: sudo DevToolsSecurity -enable")
        let config = try? store.config()
        check("Setup", config != nil, "run `vasistas setup` from the Vasistas folder")
        let devices = (try? Apple.devices()) ?? []
        check("iPhone known to this Mac", devices.contains { $0.udid == config?.device }, "connect it by cable and trust the Mac")
        check("Runner running", phone.isRunning, "run `vasistas start`")
        if store.paused { print("! Agents are paused. `vasistas resume` allows them.") }
    }
}
