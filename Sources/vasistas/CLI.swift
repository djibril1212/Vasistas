import Foundation
import VasistasKit
import VasistasUI

private let commands: [(String, [(String, String)])] = [
    ("Set up", [("setup [--device UDID] [--team ID]", "Run once, from the Vasistas folder"),
                ("setup --android [--device ID]", "Use an Android phone instead (early)"),
                ("setup --android --wifi [ADDRESS]", "Pair that phone over Wi-Fi, without a cable"),
                ("doctor", "Check what is missing")]),
    ("Run", [("start | stop", "Start or end the runner on the iPhone"),
             ("status [--json]", "Check access without starting a session"),
             ("view", "Open the Mac app"),
             ("mcp", "Tool server for coding agents"),
             ("pause | resume", "Cut off or allow agents"),
             ("autonomy [ask | full]", "Whether agents ask before sensitive actions"),
             ("history [clear]", "What agents did lately")]),
    ("Phone", [("screen [file.jpg]", "Save a screenshot and print what is on it"),
               ("inspect [--kind K] [--limit N] [Q]", "Find named controls without a screenshot"),
               ("tap X Y | tap TEXT", "Touch a position or a visible text"),
               ("tap --kind KIND LABEL", "Touch one exact iOS label of this kind"),
               ("swipe X1 Y1 X2 Y2", "Drag a finger"),
               ("find TEXT", "Scroll down until the text shows"),
               ("read", "Scroll through a list and print all its text"),
               ("wait TEXT", "Wait up to 30 seconds for the text"),
               ("type TEXT", "Type into the focused field"),
               ("back | home | apps", "Move around"),
               ("open BUNDLE | close BUNDLE", "Start or quit an app"),
               ("url LINK", "Open a web address or app link"),
               ("gesture NAME", "notifications, control_center, app_switcher, spotlight"),
               ("pinch in|out", "Zoom with two fingers"),
               ("rotate portrait|landscape", "Turn the screen"),
               ("press BUTTON", "volume_up, volume_down, action, camera"),
               ("siri TEXT", "Ask Siri"),
               ("clipboard [TEXT]", "Read, or replace, the iPhone clipboard")])
]

private var help: String {
    var lines = [Style.bold("vasistas") + Style.dim("  your iPhone, from your Mac and your agents")]
    for (title, entries) in commands {
        lines += ["", Style.dim(title)]
        lines += entries.map { "  " + $0.0.padding(toLength: 36, withPad: " ", startingAt: 0) + Style.dim($0.1) }
    }
    return lines.joined(separator: "\n")
}

/// Colour only when a person is reading.
enum Style {
    private static let on = isatty(STDOUT_FILENO) != 0 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil
    private static func wrap(_ code: String, _ text: String) -> String {
        on ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text
    }
    static func bold(_ text: String) -> String { wrap("1", text) }
    static func dim(_ text: String) -> String { wrap("2", text) }
    static func green(_ text: String) -> String { wrap("32", text) }
    static func red(_ text: String) -> String { wrap("31", text) }
}

@main
enum CLI {
    static func main() {
        var arguments = Array(CommandLine.arguments.dropFirst())
        // Opened from the Finder or the Dock, the app shows its window.
        if arguments.isEmpty && Bundle.main.bundlePath.hasSuffix(".app") { arguments = ["view"] }
        // The app runs its own main loop.
        if arguments.first == "view" { return VasistasApp.main() }
        do { try run(arguments) }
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
        case "prepare-text": try TextModel.prepare() // Started by Vasistas itself.
        case "setup": try setup(rest, store)
        case "start": try phone.start()
        case "stop": try phone.stop(); print("Runner stopped.")
        case "mcp":
            phone.beforeSending = { try store.requireActive() }
            MCPServer(phone: phone, store: store).run()
        case "pause": try store.setPaused(true); print("Agents are cut off until `vasistas resume`.")
        case "resume": try store.setPaused(false); print("Agents may use the iPhone again.")
        case "autonomy":
            switch rest.first {
            case "ask": try store.setAutonomous(false)
            case "full":
                // A person has to say so: an agent running commands must not grant itself this.
                guard isatty(STDIN_FILENO) != 0 else { throw Failure("Run this yourself in a terminal, or use the app.") }
                print("Agents will send, buy, delete and change settings without your go-ahead. Type “yes” to allow it.")
                guard readLine() == "yes" else { return print("Nothing changed.") }
                try store.setAutonomous(true)
            case nil: break
            default: throw Failure(help)
            }
            print(store.autonomous ? "Agents act without asking." : "Agents ask before sensitive actions.")
        case "doctor": try doctor(store, phone)
        case "status":
            guard rest.isEmpty || rest == ["--json"] else { throw Failure(help) }
            let status = phone.status()
            if rest.isEmpty {
                print("\(status.rawValue) — \(status.explanation)")
                print(store.paused ? "Agents are paused." : "Agents are not paused.")
            } else {
                let info: [String: Any] = ["runner": status.rawValue, "agentsPaused": store.paused]
                let data = try JSONSerialization.data(withJSONObject: info, options: .sortedKeys)
                print(String(decoding: data, as: UTF8.self))
            }
        case "history":
            if rest.first == "clear" { store.clearActivities(); return print("History cleared.") }
            let time = DateFormatter()
            time.dateFormat = "d MMM HH:mm:ss"
            let activities = store.activities()
            if activities.isEmpty { print("No agent activity yet.") }
            for item in activities {
                print("\(Style.dim(time.string(from: item.date)))  \(item.failed ? Style.red("✗") : " ") \(item.title)")
            }
        case "inspect":
            var args = rest[...]
            var kind: String?
            var limit: Int?
            while let flag = args.first, flag.hasPrefix("--") {
                args = args.dropFirst()
                if flag == "--" { break }
                guard let value = args.popFirst() else { throw Failure(help) }
                switch flag {
                case "--kind" where kind == nil: kind = value
                case "--limit" where limit == nil:
                    guard let count = Int(value) else { throw Failure("Use an integer limit between 1 and 200.") }
                    limit = count
                default: throw Failure(help)
                }
            }
            let search = try Inspection(query: args.isEmpty ? nil : args.joined(separator: " "),
                                        kind: kind, limit: limit ?? 60)
            print(try search.report(for: phone.elements()))
        case "find":
            guard !rest.isEmpty else { throw Failure(help) }
            let text = rest.joined(separator: " ")
            let sighting = try Navigator(phone: phone).scroll(to: text)
            guard let word = sighting.matches.first else { throw Failure("“\(text)” didn't show up.") }
            print("\(word.x),\(word.y)  \(word.text)")
        case "wait":
            guard !rest.isEmpty else { throw Failure(help) }
            let text = rest.joined(separator: " ")
            let outcome = try Navigator(phone: phone).wait(for: text, timeout: 30)
            guard let word = outcome.sighting.matches.first else { throw Failure("“\(text)” didn't appear.") }
            print("\(word.x),\(word.y)  \(word.text)")
        case "read":
            for row in try Navigator(phone: phone).collect().rows { print(row) }
        case "back": try phone.back()
        case "gesture":
            guard let gesture = rest.first.flatMap(SystemGesture.init) else { throw Failure(help) }
            try gesture.perform(on: phone)
        case "pinch":
            guard rest == ["in"] || rest == ["out"] else { throw Failure(help) }
            try phone.zoom(in: rest == ["in"])
        case "rotate":
            guard let orientation = rest.first.flatMap(Orientation.init) else { throw Failure(help) }
            try phone.rotate(orientation)
        case "press":
            guard let button = rest.first.flatMap(HardwareButton.init) else { throw Failure(help) }
            try phone.press(button)
        case "close":
            guard let bundle = rest.first else { throw Failure(help) }
            try phone.close(bundle: bundle)
        case "url":
            guard let link = rest.first else { throw Failure(help) }
            try phone.openLink(link)
        case "siri":
            guard !rest.isEmpty else { throw Failure(help) }
            try phone.siri(rest.joined(separator: " "))
        case "screen":
            let screen = try phone.screen()
            if let path = rest.first { try screen.jpeg.write(to: URL(fileURLWithPath: path)) }
            print(try Look.read(screen, from: phone, allowPartial: true).description)
        case "tap":
            if rest.first == "--kind" {
                guard rest.count >= 3 else { throw Failure(help) }
                let search = try Inspection(query: rest.dropFirst(2).joined(separator: " "), kind: rest[1])
                let item = try Navigator(phone: phone).confirmedTarget(for: search)
                try phone.tap(x: Double(item.x), y: Double(item.y))
            } else if let point = numbers(2) {
                try phone.tap(x: point[0], y: point[1])
            } else {
                guard !rest.isEmpty else { throw Failure(help) }
                let word = try Look.read(try phone.screen(), from: phone).find(rest.joined(separator: " "))
                try phone.tap(x: Double(word.x), y: Double(word.y), hold: 0, double: false)
            }
        case "swipe":
            guard let p = numbers(4) else { throw Failure(help) }
            try phone.swipe(x1: p[0], y1: p[1], x2: p[2], y2: p[3])
        case "type": try phone.type(rest.joined(separator: " "))
        case "home": try phone.home()
        case "open":
            guard let bundle = rest.first else { throw Failure(help) }
            try phone.open(bundle: bundle)
        case "apps": for app in try phone.apps() { print("\(app.name)\t\(app.bundle)") }
        case "clipboard":
            if rest.isEmpty { print(try phone.readClipboard()) }
            else { try phone.writeClipboard(rest.joined(separator: " ")) }
        case nil, "help", "--help", "-h": print(help)
        // A mistyped command must not look like a success to a script or an agent.
        default: throw Failure("Unknown command “\(arguments[0])”. Run `vasistas help` for the list.")
        }
    }

    static func setup(_ arguments: [String], _ store: Store) throws {
        func option(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        if arguments.contains("--wifi") {
            guard arguments.contains("--android") else { throw Failure("Only an Android phone is paired this way: add --android.") }
            let address = option("--wifi").flatMap { $0.hasPrefix("-") ? nil : $0 }
            try pair(address, store)
            return print("Paired. Next: `vasistas start` with the phone unlocked.")
        }
        if arguments.contains("--android") {
            try Setup.configureAndroid(device: option("--device"), store: store)
            return print("Saved. Next: `vasistas start` with the phone unlocked.")
        }
        let runner = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Runner")
        try Setup.configure(runner: runner, device: option("--device"), team: option("--team"), store: store)
        print("Saved. Next: `vasistas start` with the iPhone unlocked.")
    }

    static func pair(_ address: String?, _ store: Store) throws {
        var target = address
        if target == nil {
            print("Looking for phones on this network…")
            let phones = WiFi.nearby()
            guard phones.count == 1 else {
                throw Failure(phones.isEmpty
                    ? "No phone found. In Vasistas on the phone, choose Connect over Wi-Fi, then try again, or add the address it shows."
                    : "Several phones: \(phones.joined(separator: ", ")). Add the address that the right one shows.")
            }
            target = phones[0]
        }
        try WiFi.pair(target!, isAddress: address != nil, store: store) { code in
            print("\n  \(Style.bold(code.prefix(3) + " " + code.suffix(3)))\n")
            print("Does the phone show the same code? [y/N] ", terminator: "")
            fflush(stdout)
            guard ["y", "yes", "o", "oui"].contains(readLine()?.lowercased()) else { return false }
            print("Now say so on the phone too.")
            return true
        }
    }

    static func doctor(_ store: Store, _ phone: Phone) throws {
        for check in Setup.checks(store: store, phone: phone) {
            print(check.ok ? "\(Style.green("✓")) \(check.name)"
                  : "\(Style.red("✗")) \(check.name)  \(Style.dim(check.fix))")
        }
        if store.paused { print("! Agents are paused. `vasistas resume` allows them.") }
        if store.autonomous { print("! Agents act without asking. `vasistas autonomy ask` restores the question.") }
    }
}
