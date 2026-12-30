import CryptoKit
import Foundation

/// An Android phone, reached with adb. The Vasistas app on the phone speaks the protocol of the
/// iPhone runner, so only starting a session and a few errands differ.
public enum Android {
    /// Marks a phone chosen in Setup as an Android one.
    static let team = "android"
    /// The phone's answer to a key it doesn't know, or no longer.
    static let noSession = "no-session"
    static let package = "dev.vasistas.phone"

    static var adb: String? {
        let environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let folders = [environment["ANDROID_HOME"], environment["ANDROID_SDK_ROOT"], home + "/Library/Android/sdk"]
            .compactMap { $0.map { $0 + "/platform-tools" } } + ["/opt/homebrew/bin", "/usr/local/bin"]
        return folders.map { $0 + "/adb" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    @discardableResult
    static func run(_ arguments: [String], on device: String? = nil, input: String = "") throws -> String {
        guard let adb else {
            throw Failure("adb is missing. Install Android's platform tools: brew install android-platform-tools")
        }
        let result = try Shell.run(adb, (device.map { ["-s", $0] } ?? []) + arguments, input: Data(input.utf8))
        guard result.status == 0 else {
            let reason = result.errors.split(separator: "\n").last.map(String.init) ?? "Couldn't reach the Android phone."
            throw Failure(reason.contains("unauthorized") ? "Unlock the phone and allow this computer to debug it." : reason)
        }
        return result.text
    }

    public static func devices() throws -> [Device] { devices(in: try run(["devices", "-l"])) }

    static func devices(in text: String) -> [Device] {
        text.split(separator: "\n").dropFirst().compactMap { line in
            let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard words.count > 1, words[1] == "device" else { return nil }
            let model = words.first { $0.hasPrefix("model:") }?.dropFirst(6).replacingOccurrences(of: "_", with: " ")
            return Device(udid: words[0], name: model ?? "Android")
        }
    }

    /// Both ends show they hold the key without saying it: another program may have taken the port.
    static func proof(_ key: String, _ what: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(what.utf8), using: SymmetricKey(data: Data(key.utf8)))
            .map { String(format: "%02x", $0) }.joined()
    }

    // Through standard input: other programs on the Mac can read command lines.
    private static func call(_ method: String, on device: String) throws -> String {
        try run(["shell"], on: device, input: "content call --uri content://\(package).session --method \(method)\n")
    }

    /// Asked through adb too, so that nothing else can pretend the session is over.
    static func end(_ device: String) throws -> Bool {
        let ended = try call("end", on: device).contains("VASISTAS_ENDED")
        _ = try? run(["forward", "--remove", "tcp:\(Link.port)"], on: device)
        return ended
    }

    /// Hands the phone the key of a new session and opens the way to it. adb is the only one the app listens to.
    static func connect(_ device: String, token: String) throws {
        guard try run(["shell", "pm", "path", package], on: device).contains("package:") else {
            throw Failure("Vasistas isn't on this phone yet. Install Vasistas.apk, then try again.")
        }
        let answer = try call("begin --extra token:s:\(token)", on: device)
        if answer.contains("VASISTAS_SERVICE_OFF") {
            throw Failure("On the phone, open Vasistas and turn it on in Accessibility, then try again.")
        }
        if answer.contains("VASISTAS_PAIRING") { throw Failure(WiFi.explain("pairing")) }
        guard answer.contains("VASISTAS_READY") else { throw Failure("Vasistas on the phone didn't answer. Open it, then try again.") }
        try run(["forward", "tcp:\(Link.port)", "tcp:\(Link.port)"], on: device)
    }
}

extension Config {
    var isAndroid: Bool { team == Android.team || team == WiFi.team }
}
