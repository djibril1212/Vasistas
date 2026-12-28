import XCTest
@testable import VasistasKit

private final class FakePhone: PhoneControl {
    var calls: [String] = []
    var onLookup: () -> Void = {}
    func screen() throws -> Screen { onLookup(); return Screen(jpeg: Data(), width: 400, height: 800) }
    func tap(x: Double, y: Double, hold: Double, double: Bool) throws { calls.append("tap \(x) \(y) \(hold) \(double)") }
    func swipe(x1: Double, y1: Double, x2: Double, y2: Double, hold: Double) throws { calls.append("swipe") }
    func type(_ text: String) throws { calls.append("type \(text)") }
    func home() throws { calls.append("home") }
    func open(bundle: String) throws { calls.append("open \(bundle)") }
    func apps() throws -> [App] {
        onLookup()
        return [App(name: "Notes", bundle: "com.apple.mobilenotes"), App(name: "Voice Memos", bundle: "com.apple.VoiceMemos"),
         App(name: "Keynote", bundle: "com.apple.Keynote")]
    }
    func readClipboard() throws -> String { "copied" }
    func writeClipboard(_ text: String) throws { calls.append("clipboard \(text)") }
}

final class VasistasKitTests: XCTestCase {
    private var folder: URL!
    private var store: Store!
    private var phone: FakePhone!
    private var server: MCPServer!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = Store(folder: folder)
        phone = FakePhone()
        server = MCPServer(phone: phone, store: store)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func call(_ tool: String, _ arguments: [String: Any] = [:]) throws -> (text: String, failed: Bool) {
        let reply = try XCTUnwrap(server.handle(["id": 1, "method": "tools/call",
                                                  "params": ["name": tool, "arguments": arguments]]))
        let result = try XCTUnwrap(reply["result"] as? [String: Any])
        let content = try XCTUnwrap(result["content"] as? [[String: Any]])
        return (content.compactMap { $0["text"] as? String }.joined(), result["isError"] as? Bool ?? false)
    }

    func testHandshakeListsTools() throws {
        let hello = try XCTUnwrap(server.handle(["id": 1, "method": "initialize", "params": [:]]))
        XCTAssertNotNil((hello["result"] as? [String: Any])?["instructions"])
        XCTAssertNil(server.handle(["method": "notifications/initialized"]))
        let list = try XCTUnwrap(server.handle(["id": 2, "method": "tools/list"]))
        let tools = try XCTUnwrap((list["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 9)
        XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: list))
    }

    func testActionsReachThePhone() throws {
        _ = try call("phone_tap", ["x": 10, "y": 20, "hold": 99])
        _ = try call("phone_type", ["text": "hi", "submit": true])
        _ = try call("phone_open_app", ["app": "notes"])
        XCTAssertEqual(phone.calls, ["tap 10.0 20.0 5.0 false", "type hi\n", "open com.apple.mobilenotes"])
        XCTAssertEqual(try call("phone_clipboard_read").text, "copied")
    }

    func testAmbiguousAppAndBadInputDoNothing() throws {
        XCTAssertTrue(try call("phone_open_app", ["app": "note"]).failed)
        XCTAssertTrue(try call("phone_tap", ["x": 1]).failed)
        XCTAssertTrue(try call("phone_type").failed)
        XCTAssertEqual(phone.calls, [])
    }

    func testPauseCutsOffAgents() throws {
        try store.setPaused(true)
        let reply = try call("phone_home")
        XCTAssertTrue(reply.failed)
        XCTAssertTrue(reply.text.contains("paused"))
        XCTAssertEqual(phone.calls, [])
        try store.setPaused(false)
        XCTAssertFalse(try call("phone_home").failed)
    }

    func testPauseDuringPreparationStopsTheAction() throws {
        phone.onLookup = { [store] in try? store?.setPaused(true) }
        XCTAssertTrue(try call("phone_open_app", ["app": "notes"]).failed)
        try store.setPaused(false)
        XCTAssertTrue(try call("phone_swipe", ["direction": "up"]).failed)
        XCTAssertEqual(phone.calls, [])
    }

    func testCommandIsCheckedRightBeforeItLeaves() throws {
        try store.write(Session(token: "t", address: "::1"), "session.json")
        let real = Phone(store: store)
        real.beforeSending = { throw Failure("cancelled") }
        XCTAssertThrowsError(try real.home()) { XCTAssertEqual($0.localizedDescription, "cancelled") }
    }

    func testFindingTextPrefersExactAndRefusesGuesses() throws {
        let words = [Word(text: "Réglages", x: 1, y: 1), Word(text: "Réglages avancés", x: 2, y: 2),
                     Word(text: "OK", x: 3, y: 3), Word(text: "OK", x: 4, y: 4)]
        XCTAssertEqual(try ScreenText.find("reglages", in: words).x, 1)
        XCTAssertEqual(try ScreenText.find("avancés", in: words).x, 2)
        XCTAssertThrowsError(try ScreenText.find("OK", in: words))
        XCTAssertThrowsError(try ScreenText.find("Absent", in: words))
    }

    func testReplyWaitsForEveryByte() throws {
        let header = Data("{\"ok\":true,\"bytes\":4}\n".utf8)
        XCTAssertNil(try Link.parse(header + Data("ab".utf8)))
        XCTAssertEqual(try Link.parse(header + Data("abcd".utf8))?.1, Data("abcd".utf8))
        XCTAssertThrowsError(try Link.parse(Data("{\"bytes\":-1}\n".utf8)))
    }

    func testOnlyPhysicalIOSDevicesAreOffered() {
        func entry(_ reality: String, _ udid: String) -> [String: Any] {
            ["hardwareProperties": ["reality": reality, "platform": "iOS", "udid": udid],
             "deviceProperties": ["name": "Phone"]]
        }
        let found = Apple.parseDevices(["devices": [entry("simulated", "A"), entry("physical", "B")]])
        XCTAssertEqual(found, [Device(udid: "B", name: "Phone")])
    }
}
