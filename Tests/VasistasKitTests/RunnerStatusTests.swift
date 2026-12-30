import XCTest
@testable import VasistasKit

final class RunnerStatusTests: XCTestCase {
    private let store = Store(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private let config = Config(device: "first", team: "example", runner: "test")
    private let session = Session(token: "test", address: "::1", device: "first", team: "example")

    override func tearDown() { try? FileManager.default.removeItem(at: store.folder) }

    func testStatusNeverStartsOrContactsAnUnselectedRunner() throws {
        let phone = Phone(store: store) { _, _, _ in
            XCTFail("No runner request expected")
            throw Link.Unreachable()
        }
        XCTAssertEqual(phone.status(), .unconfigured)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.folder.path))
        try store.save(config)
        XCTAssertEqual(phone.status(), .offline)
        var stale = session
        stale.device = "other"
        try store.write(stale, "session.json")
        XCTAssertEqual(phone.status(), .offline)
        try store.write(session, "session.json")
        try store.setRunnerStopped(true)
        XCTAssertEqual(phone.status(), .stopped)
    }

    func testProbeUsesOnlyAuthenticatedAccessAndRecognizesRefusals() throws {
        try store.save(config)
        try store.write(session, "session.json")
        let cases: [([String: Any], RunnerStatus)] = [
            (["ok": true], .ready),
            (["ok": false, "error": "stopped-on-phone"], .blocked),
            (["ok": false, "error": "Unknown command."], .incompatible),
            (["ok": false, "error": "unexpected"], .unreachable),
            ([:], .unreachable)
        ]
        for (reply, expected) in cases {
            var requests = 0
            let phone: any PhoneControl = Phone(store: store) { address, payload, timeout in
                requests += 1
                XCTAssertEqual(address, self.session.address)
                XCTAssertEqual(payload["cmd"] as? String, "access")
                XCTAssertEqual(payload["probe"] as? Bool, true)
                XCTAssertEqual(payload["token"] as? String, self.session.token)
                XCTAssertTrue((1...3).contains(timeout))
                return (reply, Data())
            }
            XCTAssertEqual(phone.status(), expected)
            XCTAssertEqual(requests, 1)
            XCTAssertEqual(store.currentSession, session)
        }
    }

    func testSimulatorNeedsNoPhysicalConfigurationAndDoesNotRetryFailures() throws {
        let local = Session(token: "test", address: "127.0.0.1")
        try store.write(local, "session.json")
        var calls = 0
        let phone = Phone(store: store) { _, _, _ in
            calls += 1
            throw Link.Unreachable()
        }
        XCTAssertEqual(phone.status(), .unreachable)
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(store.currentSession, local)
        phone.beforeSending = { throw Paused() }
        XCTAssertEqual(phone.status(), .unreachable)
        XCTAssertEqual(calls, 1)
    }

    func testRefusedConnectionMeansTheSessionEnded() throws {
        try store.save(config)
        try store.write(session, "session.json")
        let phone = Phone(store: store) { _, _, _ in throw Link.Unreachable(refused: true) }
        XCTAssertEqual(phone.status(), .offline)
        try phone.stop()
        XCTAssertTrue(store.runnerStopped)
        XCTAssertNil(store.read(Session.self, "session.json"))
    }

    func testStopKeepsTheSessionWhenThePhoneCannotBeReached() throws {
        try store.save(config)
        try store.write(session, "session.json")
        let phone = Phone(store: store) { _, _, _ in throw Link.Unreachable() }
        XCTAssertThrowsError(try phone.stop())
        XCTAssertTrue(store.runnerStopped)
        XCTAssertEqual(store.read(Session.self, "session.json"), session)
    }

    func testLateProbeCannotReportAnOldSessionAsReady() throws {
        try store.save(config)
        try store.write(session, "session.json")
        let phone = Phone(store: store) { _, _, _ in
            var replacement = self.session
            replacement.token = "replacement"
            try self.store.write(replacement, "session.json")
            return (["ok": true], Data())
        }
        XCTAssertEqual(phone.status(), .offline)
        let stopping = Phone(store: store) { _, _, _ in
            try self.store.setRunnerStopped(true)
            return (["ok": true], Data())
        }
        XCTAssertEqual(stopping.status(), .stopped)
    }
}
