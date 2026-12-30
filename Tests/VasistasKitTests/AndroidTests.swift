import XCTest
@testable import VasistasKit

final class AndroidTests: XCTestCase {
    private let store = Store(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let session = Session(token: "key", address: "127.0.0.1", device: "pixel", team: Android.team)

    override func setUpWithError() throws {
        try store.save(Config(device: "pixel", team: Android.team, runner: ""))
        try store.write(session, "session.json")
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: store.folder) }

    func testOnlyPhonesThatAllowedThisComputerAreListed() {
        let list = """
        List of devices attached
        8A1X0Y       device usb:1-1 product:cheetah model:Pixel_7_Pro device:cheetah transport_id:1
        R58N         unauthorized usb:1-2 transport_id:2
        emulator-5554 offline

        """
        XCTAssertEqual(Android.devices(in: list), [Device(udid: "8A1X0Y", name: "Pixel 7 Pro")])
    }

    func testSystemGesturesUseThePhonesOwnButtons() throws {
        var sent: [[String: Any]] = []
        let phone = Phone(store: store) { _, payload, _ in sent.append(payload); return (["ok": true], Data()) }
        try SystemGesture.appSwitcher.perform(on: phone)
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(sent[0]["cmd"] as? String, "gesture")
        XCTAssertEqual(sent[0]["name"] as? String, "app_switcher")
    }

    func testAppsAndClipboardComeFromThePhoneItself() throws {
        let phone = Phone(store: store) { _, payload, _ in
            payload["cmd"] as? String == "apps"
                ? (["ok": true], Data(#"[{"name":"Maps","bundle":"b"},{"name":"Clock","bundle":"a"}]"#.utf8))
                : (["ok": true], Data("é 🎉".utf8))
        }
        XCTAssertEqual(try phone.apps().map(\.name), ["Clock", "Maps"])
        XCTAssertEqual(try phone.readClipboard(), "é 🎉")
    }

    func testAKeyThePhoneForgotReadsAsAnEndedSession() {
        let phone = Phone(store: store) { _, _, _ in (["ok": false, "error": Android.noSession], Data()) }
        XCTAssertEqual(phone.status(), .offline)
    }

    /// The command may have run before the line went dead, so it isn't sent twice.
    func testALostPhoneIsForgottenWithoutRepeatingTheCommand() {
        var taps = 0
        let phone = Phone(store: store) { _, payload, _ in
            if payload["cmd"] as? String == "tap" { taps += 1 }
            throw Failure("The iPhone stopped answering. Check the screen before retrying.")
        }
        XCTAssertThrowsError(try phone.tap(x: 1, y: 1))
        XCTAssertEqual(taps, 1)
        XCTAssertNil(store.currentSession)
    }
}
