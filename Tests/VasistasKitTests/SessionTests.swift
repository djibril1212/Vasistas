import XCTest
@testable import VasistasKit

final class SessionTests: XCTestCase {
    private let store = Store(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let config = Config(device: "first", team: "example", runner: "test")
    private let session = Session(token: "session", address: "::1", device: "first", team: "example")

    override func setUpWithError() throws {
        try store.save(config)
        try store.write(session, "session.json")
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: store.folder) }

    func testSessionIsPublishedOnlyAfterSuccessfulPing() throws {
        var candidate = session
        candidate.token = "candidate"
        var ready = false
        let phone = Phone(store: store) { _, payload, _ in
            XCTAssertEqual(payload["cmd"] as? String, "ping")
            XCTAssertEqual(payload["token"] as? String, candidate.token)
            return (["ok": ready], Data())
        }
        XCTAssertFalse(try phone.publishIfReady(candidate))
        XCTAssertEqual(store.currentSession, session)
        ready = true
        XCTAssertTrue(try phone.publishIfReady(candidate))
        XCTAssertEqual(store.currentSession, candidate)
    }

    /// Both easily end up elsewhere, so the iPhone itself checks what they opened.
    func testSearchAndTheAppSwitcherAreLeftToTheRunner() throws {
        var sent: [[String: Any]] = []
        var works = true
        let phone = Phone(store: store) { _, payload, _ in
            sent.append(payload)
            return (works ? ["ok": true, "width": 400.0, "height": 800.0]
                    : ["ok": false, "error": "Search didn't open."], Data([1]))
        }
        for gesture in [SystemGesture.appSwitcher, .spotlight] {
            sent = []
            try gesture.perform(on: phone)
            XCTAssertEqual(sent.map { $0["cmd"] as? String }, ["gesture"])
            XCTAssertEqual(sent[0]["name"] as? String, gesture.rawValue)
        }
        sent = []
        try SystemGesture.notifications.perform(on: phone)
        XCTAssertEqual(sent.map { $0["cmd"] as? String }, ["screen", "swipe"])
        works = false
        XCTAssertThrowsError(try SystemGesture.spotlight.perform(on: phone))
    }

    func testStartupErrorsIdentifyTheFailingStep() {
        XCTAssertTrue(Phone.explain("VASISTAS_XCTEST_UNAVAILABLE", log: "runner.log").contains("XCTest"))
        XCTAssertTrue(Phone.explain("VASISTAS_LISTENER_FAILED", log: "runner.log").contains("listen"))
    }

    func testStopOnMacBlocksDirectDeviceOperations() throws {
        try store.setRunnerStopped(true)
        let phone = Phone(store: store) { _, _, _ in
            XCTFail("No runner request expected")
            throw Failure("unexpected")
        }
        XCTAssertThrowsError(try phone.apps()) { XCTAssertTrue($0 is RunnerStopped) }
        XCTAssertThrowsError(try phone.readClipboard()) { XCTAssertTrue($0 is RunnerStopped) }
        XCTAssertThrowsError(try phone.writeClipboard("text")) { XCTAssertTrue($0 is RunnerStopped) }
    }

    func testPhoneDeniesDirectOperationsEvenWhenPingSucceeds() throws {
        let phone = Phone(store: store) { _, request, _ in
            XCTAssertEqual(request["token"] as? String, self.session.token)
            if request["cmd"] as? String == "ping" { return (["ok": true], Data()) }
            XCTAssertEqual(request["cmd"] as? String, "access")
            return (["ok": false, "error": "stopped-on-phone"], Data())
        }
        XCTAssertTrue(phone.isRunning)
        XCTAssertThrowsError(try phone.apps()) { XCTAssertEqual(($0 as? Paused)?.onPhone, true) }
        XCTAssertThrowsError(try phone.readClipboard()) { XCTAssertEqual(($0 as? Paused)?.onPhone, true) }
        XCTAssertThrowsError(try phone.writeClipboard("text")) { XCTAssertEqual(($0 as? Paused)?.onPhone, true) }
    }

    func testAccessRevokedDuringReadDiscardsContents() throws {
        var blocked = false
        let phone = Phone(store: store) { _, _, _ in
            (blocked ? ["ok": false, "error": "stopped-on-phone"] : ["ok": true], Data())
        }
        XCTAssertThrowsError(try phone.withDeviceAccess(reading: true) { device in
            XCTAssertEqual(device, config.device)
            blocked = true
            return "sensitive"
        }) { XCTAssertEqual(($0 as? Paused)?.onPhone, true) }
        XCTAssertTrue(blocked)
    }

    func testNoWriteIfPausedAfterAccessCheck() throws {
        let phone = Phone(store: store) { _, _, _ in
            try self.store.setPaused(true)
            return (["ok": true], Data())
        }
        phone.beforeSending = { try self.store.requireActive() }
        XCTAssertThrowsError(try phone.withDeviceAccess(reading: false) { _ in
            XCTFail("Must not write")
        }) { XCTAssertTrue($0 is Paused) }
    }

    func testCannotSwitchPhoneOrSigningTeamWithAnActiveSession() throws {
        var next = config
        next.team = "other"
        XCTAssertThrowsError(try store.save(next))
        next = config
        next.device = "second"
        XCTAssertThrowsError(try store.save(next))
        XCTAssertEqual(store.currentSession, session)
        try store.setRunnerStopped(true)
        try store.save(next)
        XCTAssertTrue(store.runnerStopped)
        XCTAssertNil(store.read(Session.self, "session.json"))
        try store.write(session, "session.json")
        XCTAssertNil(store.currentSession)
    }

    func testReadCannotMoveToAnotherSession() throws {
        let phone = Phone(store: store) { _, _, _ in (["ok": true], Data()) }
        XCTAssertThrowsError(try phone.withDeviceAccess(reading: true) { _ in
            var next = session
            next.token = "new"
            try store.write(next, "session.json")
            return "sensitive"
        }) { XCTAssertTrue($0.localizedDescription.contains("session changed")) }
    }

    /// Xcode writes beside the project it opens. The app's own copy is signed and must stay untouched.
    func testRunnerCarriedByTheAppIsBuiltFromACopy() throws {
        let files = FileManager.default
        let carried = store.folder.appendingPathComponent("Vasistas.app/Contents/Resources/Runner")
        try files.createDirectory(at: carried, withIntermediateDirectories: true)
        let source = carried.appendingPathComponent("Runner.swift")
        try Data("old".utf8).write(to: source)
        let config = Config(device: "phone", team: "TEAM", runner: carried.path)

        let copy = try store.runnerSources(config)
        XCTAssertNotEqual(copy.path, carried.path)
        try Data("new".utf8).write(to: source)
        XCTAssertEqual(try String(contentsOf: store.runnerSources(config).appendingPathComponent("Runner.swift"), encoding: .utf8), "new")

        try files.removeItem(at: carried)
        XCTAssertThrowsError(try store.runnerSources(config))
        XCTAssertEqual(try store.runnerSources(Config(device: "phone", team: "TEAM", runner: "/code/Runner")).path, "/code/Runner")
    }
}
