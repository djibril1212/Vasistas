import CryptoKit
import Foundation

/// Xcode makes the app that hosts UI tests with no icon and no launch screen, so it sits blank on the
/// Home Screen and iOS shrinks it to a small old phone's size. This gives it both, then signs it again.
public enum RunnerApp {
    public static func brand(_ app: URL, icon: URL, simulator: Bool = false) throws {
        let files = FileManager.default
        let work = files.temporaryDirectory.appendingPathComponent("vasistas-icon-" + UUID().uuidString)
        defer { try? files.removeItem(at: work) }
        let set = work.appendingPathComponent("Assets.xcassets/AppIcon.appiconset")
        try files.createDirectory(at: set, withIntermediateDirectories: true)
        try files.copyItem(at: icon, to: set.appendingPathComponent("Icon.png"))
        try Data(#"{"images":[{"filename":"Icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#.utf8)
            .write(to: set.appendingPathComponent("Contents.json"))

        // The signature to reproduce, read before anything changes.
        let identity = try signer(of: app, in: work)
        let entitlements = work.appendingPathComponent("entitlements.plist")
        try run("/usr/bin/codesign", ["-d", "--xml", "--entitlements", entitlements.path, app.path])
        let spare = work.appendingPathComponent("spare.app")
        try files.copyItem(at: app, to: spare)

        do {
            let partial = work.appendingPathComponent("partial.plist")
            try run("/usr/bin/xcrun", ["actool", work.appendingPathComponent("Assets.xcassets").path,
                                       "--compile", app.path, "--app-icon", "AppIcon",
                                       "--platform", simulator ? "iphonesimulator" : "iphoneos",
                                       "--minimum-deployment-target", "17.0",
                                       "--target-device", "iphone", "--target-device", "ipad",
                                       "--output-partial-info-plist", partial.path])
            let infoFile = app.appendingPathComponent("Info.plist")
            var info = try plist(infoFile)
            info.merge(try plist(partial)) { $1 }
            info["CFBundleDisplayName"] = "Vasistas"
            info["UILaunchScreen"] = [String: Any]()
            try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0).write(to: infoFile)

            var sign = ["--force", "--sign", identity, "--generate-entitlement-der"]
            if files.fileExists(atPath: entitlements.path) { sign += ["--entitlements", entitlements.path] }
            try run("/usr/bin/codesign", sign + [app.path])
        } catch {
            // A half-changed app wouldn't install: put the original back.
            try? files.removeItem(at: app)
            try? files.copyItem(at: spare, to: app)
            throw error
        }
    }

    /// The certificate's fingerprint, or "-" for a simulator's local signature.
    private static func signer(of app: URL, in folder: URL) throws -> String {
        let prefix = folder.appendingPathComponent("certificate").path
        try run("/usr/bin/codesign", ["-d", "--extract-certificates=" + prefix, app.path])
        guard let leaf = try? Data(contentsOf: URL(fileURLWithPath: prefix + "0")) else { return "-" }
        return Insecure.SHA1.hash(data: leaf).map { String(format: "%02X", $0) }.joined()
    }

    private static func plist(_ url: URL) throws -> [String: Any] {
        let object = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return object as? [String: Any] ?? [:]
    }

    private static func run(_ path: String, _ arguments: [String]) throws {
        let result = try Shell.run(path, arguments, environment: Apple.environment)
        guard result.status == 0 else {
            let reason = (result.errors + result.text).split(separator: "\n").last.map(String.init)
            throw Failure(reason ?? "\(path) failed.")
        }
    }
}
