import XCTest
@testable import VasistasKit

final class RunnerAppTests: XCTestCase {
    // Opt in with an isolated Xcode build product. Never edit an installed app.
    func testStandaloneLauncher() throws {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["VASISTAS_TEST_HOST"] else {
            throw XCTSkip("Set VASISTAS_TEST_HOST to a disposable runner build.")
        }
        let app = URL(fileURLWithPath: path)
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Runner")
        let simulator = path.contains("Debug-iphonesimulator/")
        try RunnerApp.prepare(app, sources: sources, simulator: simulator)
        let executable = app.appendingPathComponent("VasistasRunner-Runner").path
        let libraries = try Shell.run("/usr/bin/otool", ["-L", executable])
        XCTAssertEqual(libraries.status, 0)
        XCTAssertTrue(libraries.text.contains("UIKit.framework"))
        XCTAssertFalse(libraries.text.contains("XCTest.framework"))
        let plist = try Data(contentsOf: app.appendingPathComponent("Info.plist"))
        let info = try XCTUnwrap(PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any])
        XCTAssertEqual(info["CFBundleDisplayName"] as? String, "Vasistas")
        XCTAssertEqual(info["CFBundleLocalizations"] as? [String], ["en", "fr"])
        let strings = try Data(contentsOf: app.appendingPathComponent("fr.lproj/Localizable.strings"))
        let french = try XCTUnwrap(PropertyListSerialization.propertyList(from: strings, format: nil) as? [String: String])
        XCTAssertEqual(french["Stop access"], "Bloquer l’accès")
        XCTAssertEqual(french["Allow again"], "Autoriser à nouveau")
        XCTAssertEqual(try Data(contentsOf: app.appendingPathComponent("VasistasMark.png")),
                       try Data(contentsOf: sources.appendingPathComponent("Icon.png")))
        XCTAssertNotNil(info["UILaunchScreen"])
        let scenes = try XCTUnwrap(info["UIApplicationSceneManifest"] as? [String: Bool])
        XCTAssertEqual(scenes["UIApplicationSupportsMultipleScenes"], false)
    }
}
