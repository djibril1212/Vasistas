import CryptoKit
import Foundation

/// Prepare Xcode's generated test host for both Home Screen and test launches.
/// Keep its bundle ID, test plug-in and original signing entitlements.
public enum RunnerApp {
    public static func prepare(_ app: URL, sources: URL, simulator: Bool = false) throws {
        let files = FileManager.default
        let work = files.temporaryDirectory.appendingPathComponent("vasistas-host-" + UUID().uuidString)
        defer { try? files.removeItem(at: work) }
        let set = work.appendingPathComponent("Assets.xcassets/AppIcon.appiconset")
        try files.createDirectory(at: set, withIntermediateDirectories: true)
        try files.copyItem(at: sources.appendingPathComponent("Icon.png"), to: set.appendingPathComponent("Icon.png"))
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
            guard let executable = info["CFBundleExecutable"] as? String,
                  executable == "VasistasRunner-Runner" else {
                throw Failure("Unexpected Xcode test host executable.")
            }
            // XCTest is only available during a test. Link UIKit alone at launch
            // and let Launcher load XCTest after Xcode supplies the session.
            let sdk = simulator ? "iphonesimulator" : "iphoneos"
            let target = "arm64-apple-ios17.0" + (simulator ? "-simulator" : "")
            let paths = ["@executable_path/Frameworks", "/System/Developer/Library/Frameworks",
                         "/System/Developer/usr/lib", "/Developer/Library/Frameworks", "/Developer/usr/lib"]
            let binary = work.appendingPathComponent(executable)
            try run("/usr/bin/xcrun", ["--sdk", sdk, "swiftc", "-target", target, "-parse-as-library",
                                       "-module-name", "VasistasHost", "-O",
                                       sources.appendingPathComponent("Launcher.swift").path,
                                       sources.appendingPathComponent("Panel.swift").path,
                                       "-o", binary.path] + paths.flatMap { ["-Xlinker", "-rpath", "-Xlinker", $0] })
            let destination = app.appendingPathComponent(executable)
            try files.removeItem(at: destination)
            try files.copyItem(at: binary, to: destination)
            // Both the Home Screen launcher and the UI test display the panel
            // using the main bundle. Refresh its resources even on a reused build.
            try Data(contentsOf: sources.appendingPathComponent("Icon.png"))
                .write(to: app.appendingPathComponent("VasistasMark.png"), options: .atomic)
            let french = "fr.lproj/Localizable.strings"
            try files.createDirectory(at: app.appendingPathComponent("fr.lproj"), withIntermediateDirectories: true)
            try Data(contentsOf: sources.appendingPathComponent(french))
                .write(to: app.appendingPathComponent(french), options: .atomic)
            info["CFBundleDevelopmentRegion"] = "en"
            info["CFBundleLocalizations"] = ["en", "fr"]
            info["UIApplicationSceneManifest"] = ["UIApplicationSupportsMultipleScenes": false]
            info["CFBundleDisplayName"] = "Vasistas"
            info["UILaunchScreen"] = [String: Any]()
            try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0).write(to: infoFile)

            var sign = ["--force", "--sign", identity, "--generate-entitlement-der"]
            if files.fileExists(atPath: entitlements.path) { sign += ["--entitlements", entitlements.path] }
            try run("/usr/bin/codesign", sign + [app.path])
            try run("/usr/bin/codesign", ["--verify", "--strict", app.path])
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
