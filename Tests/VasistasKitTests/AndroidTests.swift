import XCTest
@testable import VasistasKit

final class AndroidTests: XCTestCase {
    private let store = Store(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let session = Session(token: "0123456789abcdef", address: "127.0.0.1", device: "pixel", team: Android.team)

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

    /// The same words as in Session.java, with a value computed independently.
    func testProofMatchesThePhone() {
        XCTAssertEqual(Android.proof("key", "phone:nonce"), "7607df1de6975eae6cfae85c184e2a9ee09f09e749c399bdcf2a20efa6f274a4")
    }

    /// Something else answers on the port: it must learn neither the key nor the command.
    func testNothingIsSaidToAnImpostor() throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(listener) }
        var on: Int32 = 1
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(listener, $0, size) == 0 && listen(listener, 1) == 0 && getsockname(listener, $0, &size) == 0
            }
        }
        XCTAssertTrue(bound)
        var heard = Data()
        let done = expectation(description: "heard everything")
        DispatchQueue.global().async {
            let client = accept(listener, nil, nil)
            var chunk = [UInt8](repeating: 0, count: 4096)
            heard.append(contentsOf: chunk[0..<max(0, recv(client, &chunk, chunk.count, 0))])
            let lie = Data("{\"proof\":\"00\",\"nonce\":\"1\"}\n".utf8)
            _ = lie.withUnsafeBytes { Darwin.send(client, $0.baseAddress!, $0.count, 0) }
            while case let count = recv(client, &chunk, chunk.count, 0), count > 0 { heard.append(contentsOf: chunk[0..<count]) }
            close(client)
            done.fulfill()
        }
        XCTAssertThrowsError(try Link.request("127.0.0.1", session.sign(["cmd": "type", "text": "secret words"]),
                                              timeout: 5, port: Int(UInt16(bigEndian: address.sin_port)))) {
            XCTAssertTrue($0 is Link.Unreachable)
        }
        wait(for: [done], timeout: 5)
        let text = String(decoding: heard, as: UTF8.self)
        XCTAssertTrue(text.contains("hello"))
        XCTAssertFalse(text.contains("secret") || text.contains(session.token) || text.contains("type"))
    }
}
