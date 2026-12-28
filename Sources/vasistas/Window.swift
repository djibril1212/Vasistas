import AppKit
import SwiftUI
import VasistasKit

/// A window that shows the iPhone and passes clicks, drags and typing to it.
@MainActor
final class Mirror: ObservableObject {
    @Published var image: NSImage?
    @Published var size = CGSize(width: 402, height: 874)
    @Published var message = "Connecting to the iPhone…"
    @Published var paused: Bool
    private let phone: Phone
    private let store: Store
    // Touches and keys leave in the order they were made.
    private let actions = DispatchQueue(label: "vasistas.actions", qos: .userInteractive)
    private var typed = ""

    init(phone: Phone, store: Store) {
        self.phone = phone
        self.store = store
        paused = store.paused
    }

    func watch() async {
        let phone = phone
        while !Task.isCancelled {
            do {
                let screen = try await Task.detached { try phone.screen() }.value
                image = NSImage(data: screen.jpeg)
                size = CGSize(width: screen.width, height: screen.height)
                message = ""
                try? await Task.sleep(for: .milliseconds(80))
            } catch {
                message = error.localizedDescription
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    func perform(_ action: @escaping @Sendable (Phone) throws -> Void) {
        let phone = phone
        actions.async { [weak self] in
            do { try action(phone) }
            catch {
                let text = error.localizedDescription
                Task { @MainActor in self?.message = text }
            }
        }
    }

    /// Keys pressed while the previous ones are on their way leave together.
    func key(_ characters: String) {
        let idle = typed.isEmpty
        typed += characters
        guard idle else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            let text = typed
            typed = ""
            perform { try $0.type(text) }
        }
    }

    func togglePause() {
        try? store.setPaused(!paused)
        paused = store.paused
    }

    func sendClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        perform { try $0.writeClipboard(text) }
    }

    func fetchClipboard() {
        let phone = phone
        actions.async {
            guard let text = try? phone.readClipboard() else { return }
            DispatchQueue.main.async {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
    }
}

struct MirrorView: View {
    @ObservedObject var mirror: Mirror
    @State private var pressed: Date?

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let scale = min(proxy.size.width / mirror.size.width, proxy.size.height / mirror.size.height)
                ZStack {
                    Color.black
                    if let image = mirror.image {
                        Image(nsImage: image).resizable()
                            .frame(width: mirror.size.width * scale, height: mirror.size.height * scale)
                            .gesture(touch(scale))
                    }
                    if !mirror.message.isEmpty {
                        Text(mirror.message).multilineTextAlignment(.center).padding()
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10)).padding()
                    }
                }
            }
            HStack {
                Button("Home", systemImage: "house") { mirror.perform { try $0.home() } }
                Button("Send clipboard", systemImage: "arrow.down.doc") { mirror.sendClipboard() }
                    .help("Copy the Mac clipboard to the iPhone")
                Button("Get clipboard", systemImage: "arrow.up.doc") { mirror.fetchClipboard() }
                    .help("Copy the iPhone clipboard to the Mac")
                Spacer()
                Button(mirror.paused ? "Allow agents" : "Pause agents",
                       systemImage: mirror.paused ? "play.fill" : "pause.fill") { mirror.togglePause() }
            }.labelStyle(.iconOnly).padding(8)
        }
        .task { await mirror.watch() }
    }

    /// A short press taps, a long one holds, and a drag swipes.
    private func touch(_ scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { _ in if pressed == nil { pressed = Date() } }
            .onEnded { value in
                let held = Date().timeIntervalSince(pressed ?? Date())
                pressed = nil
                let start = CGPoint(x: value.startLocation.x / scale, y: value.startLocation.y / scale)
                let end = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
                if hypot(end.x - start.x, end.y - start.y) < 8 {
                    mirror.perform { try $0.tap(x: start.x, y: start.y, hold: held > 0.45 ? held : 0, double: false) }
                } else {
                    mirror.perform { try $0.swipe(x1: start.x, y1: start.y, x2: end.x, y2: end.y, hold: 0) }
                }
            }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

enum Window {
    static func open(phone: Phone, store: Store) {
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.setActivationPolicy(.regular)
            let mirror = Mirror(phone: phone, store: store)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 402, height: 914),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "Vasistas"
            window.contentView = NSHostingView(rootView: MirrorView(mirror: mirror))
            if let visible = NSScreen.main?.visibleFrame, visible.height < window.frame.height {
                window.setContentSize(NSSize(width: (visible.height - 80) * 0.45, height: visible.height - 80))
            }
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.modifierFlags.contains(.command) {
                    switch event.charactersIgnoringModifiers {
                    case "v": if let text = NSPasteboard.general.string(forType: .string) { mirror.key(text) }
                    case "c": mirror.fetchClipboard()
                    case "q", "w": app.terminate(nil)
                    default: return event
                    }
                    return nil
                }
                switch event.keyCode {
                case 36, 76: mirror.key("\n")
                case 51: mirror.key("\u{8}")
                default:
                    // Function and arrow keys arrive as private-use characters.
                    guard let characters = event.characters,
                          !characters.unicodeScalars.contains(where: { (0xF700...0xF8FF).contains($0.value) })
                    else { return event }
                    mirror.key(characters)
                }
                return nil
            }
            app.activate()
            withExtendedLifetime(delegate) { app.run() }
        }
    }
}
