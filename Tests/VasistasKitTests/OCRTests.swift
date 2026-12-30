import XCTest
@testable import VasistasKit

final class OCRTests: XCTestCase {
    func testFastPassSharesTheBudgetAndOnlyRunsIfAccurateVisionIsUnavailable() throws {
        let words = [Word(text: "Fresh", x: 10, y: 20)]
        for problem in [RecognitionWorker.Problem.busy, .timedOut] {
            let result = try ScreenText.read(timeout: 1) { budget in
                XCTAssertGreaterThan(budget, 0)
                XCTAssertLessThan(budget, 1)
                throw problem
            } fallback: { budget in
                XCTAssertGreaterThan(budget, 0)
                XCTAssertLessThanOrEqual(budget, 1)
                return words
            }
            XCTAssertEqual(result, words)
        }
        XCTAssertEqual(try ScreenText.read(timeout: 1, accurate: { _ in words }, fallback: { _ in
            XCTFail("Unnecessary fallback"); return []
        }), words)
        XCTAssertEqual(try ScreenText.read(timeout: 1, accurate: { _ in throw Failure("Model unavailable") },
                                           fallback: { _ in words }), words)
        XCTAssertThrowsError(try ScreenText.read(timeout: 1, accurate: { _ in throw Failure("Invalid image") },
                                                 fallback: { _ in throw Failure("Invalid image") }))
    }

    func testTimeoutRejectsQueuedCapturesAndDiscardsTheLateResult() throws {
        let worker = RecognitionWorker()
        let release = DispatchSemaphore(value: 0)
        XCTAssertThrowsError(try worker.run(timeout: 0.02) {
            _ = release.wait(timeout: .now() + 2)
            return [Word(text: "Old", x: 1, y: 1)]
        }) { XCTAssertEqual($0 as? RecognitionWorker.Problem, .timedOut) }
        XCTAssertThrowsError(try worker.run(timeout: 1) {
            XCTFail("No more work should start while the first capture is still being read.")
            return []
        }) { XCTAssertEqual($0 as? RecognitionWorker.Problem, .busy) }
        release.signal()

        let fresh = [Word(text: "New", x: 2, y: 2)]
        let deadline = DispatchTime.now() + 2
        while true {
            do {
                let words = try worker.run(timeout: 1) { fresh }
                XCTAssertEqual(words, fresh)
                break
            } catch RecognitionWorker.Problem.busy where DispatchTime.now() < deadline {
                Thread.sleep(forTimeInterval: 0.001)
            }
        }
    }

    func testFailedRecognitionFreesTheSlot() throws {
        let worker = RecognitionWorker()
        XCTAssertThrowsError(try worker.run(timeout: 1) { throw Failure("Unreadable image") })
        XCTAssertEqual(try worker.run(timeout: 1) { [] }, [])
    }

    private let store = Store(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: store.folder.path) {
            try FileManager.default.removeItem(at: store.folder)
        }
    }

    private func phoneWithButton() throws -> Phone {
        try store.write(Session(token: "test", address: "::1"), "session.json")
        let button = Element(kind: "button", label: "Pay", value: "", x: 50, y: 60, width: 80, height: 45)
        let data = try JSONEncoder().encode(Controls(elements: [button], keyboard: false))
        return Phone(store: store) { _, payload, _ in
            switch payload["cmd"] as? String {
            case "screen": return (["ok": true, "width": 400.0, "height": 800.0], Data([1]))
            case "elements": return (["ok": true], data)
            default: XCTFail("Unexpected action during a read"); throw Failure("Unexpected action")
            }
        }
    }

    func testPartialScreenIsMarkedAndCannotBeUsedForATextTap() throws {
        let phone = try phoneWithButton()
        let slow: ScreenText.Recognizer = { _, _ in throw RecognitionWorker.Problem.timedOut }
        let screen = try phone.screen()
        let partial = try Look.read(screen, from: phone, allowPartial: true, recognize: slow)
        XCTAssertTrue(partial.description.contains("Text recognition unavailable"))
        XCTAssertTrue(partial.description.contains("Pay"))
        XCTAssertThrowsError(try partial.find("Pay"))
        XCTAssertThrowsError(try Look.read(screen, from: phone, recognize: slow))
    }

    func testIncompleteScreenCannotProveAbsenceOrTriggerASwipe() throws {
        let navigator = Navigator(phone: try phoneWithButton(), beat: 0) { _, _ in
            throw RecognitionWorker.Problem.busy
        }
        XCTAssertThrowsError(try navigator.wait(for: "Loading", gone: true))
        XCTAssertThrowsError(try navigator.scroll(to: "Missing"))
        XCTAssertThrowsError(try navigator.collect())
    }

    func testWaitLimitsRecognitionToItsRemainingTime() throws {
        let navigator = Navigator(phone: try phoneWithButton(), beat: 0) { _, budget in
            XCTAssertLessThanOrEqual(budget, 0.3)
            return []
        }
        XCTAssertTrue(try navigator.wait(for: "Pay", timeout: 0.3).met)
    }
}
