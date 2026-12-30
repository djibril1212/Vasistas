import Network
import XCTest
@testable import VasistasKit

final class WiFiTests: XCTestCase {
    private let store = Store(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let pairing = WiFi.Pairing(token: "key", address: "192.168.1.20", name: "Pixel")
    private var sent: [[String: Any]] = []

    override func setUpWithError() throws {
        try store.save(Config(device: "certificate", team: WiFi.team, runner: ""))
        try store.write(pairing, "wifi.json")
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: store.folder) }

    private func phone(_ answer: @escaping ([String: Any]) throws -> [String: Any]) -> Phone {
        Phone(store: store) { address, payload, _ in
            XCTAssertEqual(address, "192.168.1.20")
            // The certificate is always checked, and the key only goes through the encrypted channel.
            XCTAssertEqual(payload["pin"] as? String, "certificate")
            XCTAssertNil(payload["handshake"])
            self.sent.append(payload)
            return (try answer(payload), Data())
        }
    }

    /// The phone works them out on its own, in Java: the recipe can't change on one side only.
    func testBothEndsWorkOutTheSameDigits() {
        XCTAssertEqual(WiFi.digits(certificate: "cert", key: "key", nonce: "nonce"), "481791")
        XCTAssertNotEqual(WiFi.digits(certificate: "other", key: "key", nonce: "nonce"), "481791")
    }

    func testAddresses() throws {
        XCTAssertEqual(try WiFi.endpoint("192.168.1.20"), .hostPort(host: "192.168.1.20", port: 27184))
        XCTAssertEqual(try WiFi.endpoint("192.168.1.20:80"), .hostPort(host: "192.168.1.20", port: 80))
        XCTAssertEqual(try WiFi.endpoint("bonjour:Pixel 7: mine"),
                       .service(name: "Pixel 7: mine", type: WiFi.service, domain: "local.", interface: nil))
        for wrong in ["", "phone", "192.168.1.20:", "192.168.1.20:1:2", "192.168.1.20:99999"] {
            XCTAssertThrowsError(try WiFi.endpoint(wrong), wrong)
        }
    }

    func testAnEndedSessionBeginsAgainWithTheSameKey() throws {
        var active = false
        let phone = phone { payload in
            if payload["cmd"] as? String == "begin" { active = true }
            return active ? ["ok": true] : ["ok": false, "error": Android.noSession]
        }
        try phone.home()
        XCTAssertEqual(sent.map { $0["cmd"] as? String }, ["begin", "home"])
        active = false
        // A touch was meant for a screen that may have changed since.
        XCTAssertThrowsError(try phone.tap(x: 1, y: 1))
        XCTAssertEqual(sent.map { $0["cmd"] as? String }, ["begin", "home", "tap", "begin"])
        XCTAssertEqual(store.currentSession?.token, "key")
    }

    func testAPhoneThatForgotThisMacSaysHowToGoOn() throws {
        let phone = phone { _ in ["ok": false, "error": "not-paired"] }
        XCTAssertThrowsError(try phone.start()) { XCTAssertTrue($0.localizedDescription.contains("Pair it again")) }
        XCTAssertNil(store.currentSession)
    }

    /// Anyone on the network can refuse a connection in the phone's place.
    func testOnlyThePhoneItselfConfirmsAStop() throws {
        var away = false
        let phone = phone { _ in
            if away { throw Link.Unreachable(refused: true) }
            return ["ok": true]
        }
        try phone.start()
        away = true
        XCTAssertThrowsError(try phone.stop())
        XCTAssertTrue(store.runnerStopped)
        away = false
        XCTAssertNoThrow(try phone.stop())
        XCTAssertNil(store.currentSession)
    }

    func testPairingDoesNotTakeOverAnotherPhonesSession() throws {
        try store.save(Config(device: "iphone", team: "TEAM", runner: ""))
        try store.write(Session(token: "t", address: "::1", device: "iphone", team: "TEAM"), "session.json")
        XCTAssertThrowsError(try WiFi.pair("192.0.2.1", isAddress: true, store: store) { _ in XCTFail("Asked"); return true })
        XCTAssertNotNil(store.currentSession)
    }
}
