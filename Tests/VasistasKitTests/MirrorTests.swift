import AppKit
import XCTest
@testable import VasistasKit
@testable import VasistasUI

final class MirrorTests: XCTestCase {
    private let store = Store(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))

    override func setUpWithError() throws {
        try store.write(Session(token: "test", address: "::1"), "session.json")
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: store.folder) }

    @MainActor private func mirror(_ request: @escaping Phone.Request) -> AppModel {
        let model = AppModel(phone: Phone(store: store, request: request), store: store)
        model.state.image = NSImage(size: NSSize(width: 20, height: 40))
        model.state.connection = .live
        return model
    }

    func testAppSearchRanksNamesAndKeepsDistinctAppsWithTheSameName() {
        let apps = [
            App(name: "Write", bundle: "example.notes"),
            App(name: "Quick Notes", bundle: "example.quick"),
            App(name: "Notes Pro", bundle: "example.pro"),
            App(name: "Notes", bundle: "example.one"),
            App(name: "Notes", bundle: "example.two"),
            App(name: "Notes", bundle: "example.two"),
            App(name: "Météo", bundle: "example.weather")
        ]
        XCTAssertEqual(AppSearch.matches(apps, query: " NOTES ").map(\.bundle),
                       ["example.one", "example.two", "example.pro", "example.quick", "example.notes"])
        XCTAssertEqual(AppSearch.matches(apps, query: "meteo").first?.name, "Météo")
        XCTAssertEqual(AppSearch.matches(apps, query: "example.one").count, 1)
        XCTAssertTrue(AppSearch.matches(apps, query: "nothing").isEmpty)
    }

    @MainActor func testOpeningAnAppUsesItsExactBundle() async {
        let opened = expectation(description: "Open selected app")
        let model = mirror { _, payload, _ in
            XCTAssertEqual(payload["cmd"] as? String, "open")
            XCTAssertEqual(payload["bundle"] as? String, "example.two")
            opened.fulfill()
            return (["ok": true], Data())
        }
        model.openApp("example.two")
        await fulfillment(of: [opened], timeout: 2)
        model.showingApps = true
        model.leaveMirror()
        XCTAssertFalse(model.showingApps)
    }

    @MainActor func testFindReadsAfterPendingKeysAndKeepsTheSearchOnTheMac() async throws {
        let typed = expectation(description: "Previous typing delivered")
        let read = expectation(description: "Read visible names")
        let filtered = expectation(description: "Matched on Mac")
        let item = Element(kind: "button", label: "Général", value: "", x: 10, y: 20, width: 10, height: 5)
        let data = try JSONEncoder().encode(Controls(elements: [item], keyboard: false))
        let model = mirror { _, payload, _ in
            switch payload["cmd"] as? String {
            case "type":
                XCTAssertEqual(payload["text"] as? String, "before")
                typed.fulfill()
            case "elements": read.fulfill()
            default: XCTFail("Find must not act on the phone")
            }
            return (["ok": true], data)
        }
        model.key("before")
        model.showingFind = true
        model.key("general")
        model.readControls { result in
            XCTAssertEqual(try? Inspection(query: "general").matches(in: result.get()), [item])
            filtered.fulfill()
        }
        await fulfillment(of: [typed, read, filtered], timeout: 2, enforceOrder: true)
        model.leaveMirror()
        XCTAssertFalse(model.showingFind)
    }

    @MainActor func testBlockingThePhoneDismissesSearchAndClearsTheMirror() async {
        let model = mirror { _, payload, _ in
            XCTAssertEqual(payload["cmd"] as? String, "elements")
            return (["error": "stopped-on-phone", "ok": false], Data())
        }
        model.showingFind = true
        model.readControls { _ in XCTFail("A blocked phone must not return a snapshot") }
        for _ in 0..<100 where model.showingFind { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.showingFind)
        XCTAssertNil(model.state.image)
        XCTAssertEqual(model.state.connection, .blocked)
    }

    @MainActor func testBufferedKeysLeaveBeforeNextTap() async {
        let typed = expectation(description: "Typed")
        let tapped = expectation(description: "Tapped")
        let model = mirror { _, payload, _ in
            switch payload["cmd"] as? String {
            case "type":
                XCTAssertEqual(payload["text"] as? String, "ab")
                typed.fulfill()
            case "tap": tapped.fulfill()
            default: XCTFail("Unexpected command")
            }
            return (["ok": true], Data())
        }
        model.key("a")
        model.key("b")
        model.tap(CGPoint(x: 10, y: 20), hold: 0)
        await fulfillment(of: [typed, tapped], timeout: 2, enforceOrder: true)
    }

    @MainActor func testLeavingMirrorClearsImageAndCancelsInput() async {
        let sent = expectation(description: "No delayed keys or hidden window commands")
        sent.isInverted = true
        let model = mirror { _, _, _ in
            sent.fulfill()
            return (["ok": true], Data())
        }
        model.key("pending")
        model.leaveMirror()
        model.home()
        model.tap(.zero, hold: 0)
        XCTAssertFalse(model.canControl)
        XCTAssertNil(model.state.image)
        XCTAssertTrue(model.state.ripples.isEmpty)
        await fulfillment(of: [sent], timeout: 0.25)
    }

    @MainActor func testLateFrameDoesNotReopenHiddenMirror() async {
        let started = expectation(description: "Capture started")
        let release = DispatchSemaphore(value: 0)
        let model = mirror { _, _, _ in
            started.fulfill()
            _ = release.wait(timeout: .now() + 2)
            return (["ok": true, "width": 20.0, "height": 40.0], Data([0]))
        }
        let watch = Task { await model.watch() }
        await fulfillment(of: [started], timeout: 2)
        model.leaveMirror()
        release.signal()
        await watch.value
        XCTAssertEqual(model.state.connection, .connecting)
        XCTAssertNil(model.state.image)
    }

    @MainActor func testPauseIsIdempotentWhenAnotherClientHasAlreadyPaused() async throws {
        let model = mirror { _, _, _ in
            XCTFail("Pausing agents must not contact the phone.")
            return ([:], Data())
        }
        try store.setPaused(true)
        model.setPaused(true)
        XCTAssertTrue(store.paused)
        XCTAssertTrue(model.state.paused)
    }

    @MainActor func testStaleStopButtonCannotStartRunner() async throws {
        let stopped = expectation(description: "Stop sent")
        let model = mirror { _, payload, _ in
            XCTAssertEqual(payload["cmd"] as? String, "stop")
            stopped.fulfill()
            return (["ok": true], Data())
        }
        try store.setRunnerStopped(true)
        model.setRunner(starting: false)
        await fulfillment(of: [stopped], timeout: 2)
        while model.changingRunner { await Task.yield() }
        XCTAssertTrue(store.runnerStopped)
        XCTAssertEqual(model.state.connection, .stopped)
    }
}
