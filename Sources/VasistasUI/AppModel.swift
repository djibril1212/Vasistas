import AppKit
import SwiftUI
import VasistasKit

/// What the app knows about the iPhone right now.
public struct PhoneState {
    public enum Connection: Equatable {
        case connecting, live, stopped, blocked
        case failed(String)
    }

    public var image: NSImage?
    public var points = CGSize(width: 402, height: 874)
    public var connection = Connection.connecting
    public var paused = false
    public var autonomous = false
    /// Oldest first.
    public var activities: [Activity] = []
    public var ripples: [Ripple] = []
    /// A short-lived message about something that just failed or succeeded.
    public var notice: String?
    /// What the runner is doing while it gets ready.
    public var progress: String?
    public var now = Date()

    public init() {}

    /// An agent touched the phone or looked at it a moment ago.
    public var working: Bool {
        connection == .live && !paused && activities.last.map { now.timeIntervalSince($0.date) < 6 } == true
    }

    var headline: (String, String) {
        switch connection {
        case .stopped: return ("Runner", "stopped.")
        case .blocked: return ("Access stopped", "on iPhone.")
        case _ where paused: return ("Agents are", "paused.")
        case .connecting: return ("Reaching your", "iPhone…")
        case .failed: return ("Your iPhone", "is out of reach.")
        case .live: return working ? ("An agent is", "at work.") : ("Your iPhone,", "on your Mac.")
        }
    }

    var summary: String {
        switch connection {
        case .stopped: return "Runner stopped"
        case .blocked: return "Access stopped on iPhone"
        case .connecting: return progress ?? "Connecting"
        case .failed: return "Not connected"
        case .live: return paused ? "Live · agents paused" : "Live"
        }
    }
}

/// Keeps the app's state current and sends what you do to the phone.
@MainActor
public final class AppModel: ObservableObject {
    @Published public var state = PhoneState()
    @Published public var showingApps = false
    @Published public var showingFind = false
    var showingSheet: Bool { showingApps || showingFind }
    public let store: Store
    let phone: any PhoneControl & Sendable
    /// The real runner, absent when the app is drawn with a pretend phone.
    let runner: Phone?

    // Touches and keys leave in the order they were made.
    private var lastAction: Task<Void, Never>?
    private var pendingKeys: Task<Void, Never>?
    private var inputGeneration = 0
    private var watchID: UUID?
    var canControl: Bool { state.connection == .live && state.image != nil && !changingRunner }
    private var typed = ""
    private var seen: UUID?
    private var noticeNumber = 0
    private var retryNow = false
    @Published private(set) var changingRunner = false

    public init(phone: any PhoneControl & Sendable, store: Store) {
        self.phone = phone
        self.store = store
        runner = phone as? Phone
        if store.runnerStopped { state.connection = .stopped }
        state.paused = store.paused
        state.autonomous = store.autonomous
        state.activities = store.activities()
        seen = state.activities.last?.id
        runner?.log = { [weak self] message in
            DispatchQueue.main.async { self?.state.progress = message }
        }
        Task { [weak self] in
            while self != nil && !Task.isCancelled {
                self?.follow()
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    // MARK: Watching

    /// Mirrors the screen until the view goes away.
    public func watch() async {
        let id = UUID()
        watchID = id
        defer { if watchID == id { leaveMirror() } }
        let phone = phone
        var shown: Data?
        while !Task.isCancelled && watchID == id {
            if changingRunner || store.runnerStopped {
                if state.connection != .stopped { disconnect(.stopped) }
                shown = nil
                try? await Task.sleep(for: .milliseconds(300))
                continue
            }
            do {
                let generation = inputGeneration
                let screen = try await Task.detached { try phone.screen() }.value
                guard watchID == id, generation == inputGeneration, !Task.isCancelled,
                      !changingRunner, !store.runnerStopped else { continue }
                // A still screen costs nothing to leave as it is.
                if state.image == nil || screen.jpeg != shown {
                    guard screen.width > 0, screen.height > 0, let image = NSImage(data: screen.jpeg) else {
                        throw Failure("Couldn’t display the iPhone screen.")
                    }
                    shown = screen.jpeg
                    state.image = image
                    state.points = CGSize(width: screen.width, height: screen.height)
                }
                if state.connection != .live { state.connection = .live }
                if state.progress != nil { state.progress = nil }
                try? await Task.sleep(for: .milliseconds(80))
            } catch {
                guard watchID == id, !Task.isCancelled, !changingRunner else { continue }
                shown = nil
                if error is RunnerStopped { disconnect(.stopped); continue }
                if (error as? Paused)?.onPhone == true { disconnect(.blocked) }
                else { disconnect(.failed(error.localizedDescription)) }
                // A failed start means a build: don't insist, unless asked to.
                retryNow = false
                for _ in 0..<100 where !retryNow && !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        }
    }

    func leaveMirror() {
        watchID = nil
        if state.connection == .live { disconnect(.connecting) }
    }

    private func disconnect(_ connection: PhoneState.Connection) {
        if showingApps { showingApps = false }
        if showingFind { showingFind = false }
        inputGeneration += 1
        pendingKeys?.cancel()
        pendingKeys = nil
        state.connection = connection
        state.progress = nil
        state.image = nil
        state.ripples = []
        typed = ""
    }

    public func retry() {
        retryNow = true
        disconnect(.connecting)
    }

    /// Follows what agents do, and the switches set from elsewhere.
    private func follow() {
        if !changingRunner {
            if store.runnerStopped && state.connection != .stopped { disconnect(.stopped) }
            if !store.runnerStopped && state.connection == .stopped { retry() }
        }
        let activities = store.activities()
        // Ages are shown in seconds: redrawing more often than that shows nothing new.
        if Date().timeIntervalSince(state.now) >= 1 { state.now = Date() }
        if state.paused != store.paused { state.paused = store.paused }
        if state.autonomous != store.autonomous { state.autonomous = store.autonomous }
        if activities != state.activities {
            withAnimation(.easeOut(duration: 0.25)) { state.activities = activities }
            if let last = activities.last, last.id != seen, !last.failed, let x = last.x, let y = last.y {
                ripple(CGPoint(x: x, y: y), byAgent: true)
            }
            seen = activities.last?.id
        }
    }

    // MARK: Touching

    public func tap(_ point: CGPoint, hold: TimeInterval) {
        guard canControl else { return }
        ripple(point, byAgent: false)
        perform { try $0.tap(x: point.x, y: point.y, hold: hold, double: false) }
    }

    public func swipe(_ start: CGPoint, _ end: CGPoint) {
        perform { try $0.swipe(x1: start.x, y1: start.y, x2: end.x, y2: end.y) }
    }

    func openApp(_ bundle: String) { perform { try $0.open(bundle: bundle) } }

    public func home() { perform { try $0.home() } }

    public func gesture(_ gesture: SystemGesture) { perform { try gesture.perform(on: $0) } }

    public func zoom(in closer: Bool) { perform { try $0.zoom(in: closer) } }

    public func press(_ button: HardwareButton) { perform { try $0.press(button) } }

    public func rotate() {
        let next: Orientation = state.points.width > state.points.height ? .portrait : .landscape
        perform { try $0.rotate(next) }
    }

    /// Keys pressed while the previous ones are on their way leave together.
    public func key(_ characters: String) {
        guard canControl, !showingSheet else { return }
        typed += characters
        guard pendingKeys == nil else { return }
        pendingKeys = Task {
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { flushKeys() }
        }
    }

    private func flushKeys() {
        pendingKeys?.cancel()
        pendingKeys = nil
        let text = typed
        typed = ""
        guard !text.isEmpty else { return }
        enqueue({ try $0.type(text) }) { _, _ in }
    }

    /// Read after any input already sent from the mirror. Filtering happens on the Mac.
    func readControls(_ complete: @escaping (Result<Controls, Error>) -> Void) {
        guard canControl, showingFind else { return }
        flushKeys()
        enqueue({ try $0.elements() }, onFailure: { complete(.failure($0)) }) { model, controls in
            if model.showingFind { complete(.success(controls)) }
        }
    }

    public func fetchClipboard() {
        guard canControl else { return }
        flushKeys()
        enqueue({ try $0.readClipboard() }) { model, text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            model.notify("iPhone clipboard copied to the Mac.")
        }
    }

    public func sendClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string) else {
            return notify("The Mac clipboard holds no text.")
        }
        perform(then: "Mac clipboard copied to the iPhone.") { try $0.writeClipboard(text) }
    }

    public func saveScreenshot() {
        guard let data = state.image?.tiffRepresentation,
              let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else {
            return notify("There is no screen to save yet.")
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "iPhone.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try png.write(to: url) } catch { notify(error.localizedDescription) }
    }

    // MARK: Agents and runner

    public func setPaused(_ value: Bool) {
        do { try store.setPaused(value) }
        catch { notify("Couldn’t change agent access. " + error.localizedDescription) }
        state.paused = store.paused
    }

    public func setAutonomous(_ autonomous: Bool) {
        do { try store.setAutonomous(autonomous) }
        catch { notify("Couldn’t change autonomy. " + error.localizedDescription) }
        state.autonomous = store.autonomous
    }

    public func clearHistory() {
        store.clearActivities()
        state.activities = []
    }

    func setRunner(starting: Bool) {
        guard let runner, !changingRunner else { return }
        changingRunner = true
        disconnect(.stopped)
        Task {
            defer { changingRunner = false }
            do {
                try await Task.detached {
                    if starting { try runner.start() } else { try runner.stop() }
                }.value
                if starting { retry() }
            } catch {
                if store.runnerStopped { notify(error.localizedDescription) }
                else { disconnect(.failed(error.localizedDescription)) }
            }
        }
    }

    private func perform(then done: String? = nil, _ action: @escaping @Sendable (any PhoneControl) throws -> Void) {
        guard canControl else { return }
        flushKeys()
        enqueue(action) { model, _ in
            if let done { model.notify(done) }
        }
    }

    // Wait for earlier input without blocking the main thread. A stopped
    // session invalidates both queued work and results still in flight.
    private func enqueue<T: Sendable>(_ action: @escaping @Sendable (any PhoneControl) throws -> T,
                                      onFailure: ((Error) -> Void)? = nil,
                                      then complete: @escaping (AppModel, T) -> Void) {
        let previous = lastAction
        let generation = inputGeneration
        let phone = phone
        lastAction = Task { [weak self] in
            await previous?.value
            guard let self, self.canControl, self.inputGeneration == generation else { return }
            let result = await Task.detached(priority: .userInitiated) { Result { try action(phone) } }.value
            guard self.canControl, self.inputGeneration == generation else { return }
            switch result {
            case .success(let value): complete(self, value)
            case .failure(let error):
                if error is RunnerStopped { self.disconnect(.stopped) }
                else if (error as? Paused)?.onPhone == true { self.disconnect(.blocked) }
                else if let onFailure { onFailure(error) }
                else { self.notify(error.localizedDescription) }
            }
        }
    }

    /// Shows a message long enough to be read.
    public func notify(_ message: String) {
        noticeNumber += 1
        let number = noticeNumber
        withAnimation { state.notice = message }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            if number == noticeNumber { withAnimation { state.notice = nil } }
        }
    }

    private func ripple(_ point: CGPoint, byAgent: Bool) {
        let ripple = Ripple(point: point, byAgent: byAgent)
        state.ripples.append(ripple)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            state.ripples.removeAll { $0.id == ripple.id }
        }
    }
}
