import AppKit
import SwiftUI
import VasistasKit
import VasistasUI

/// A phone that only shows the demo app, so that the real Mac app can be photographed.
private final class PicturePhone: PhoneControl, @unchecked Sendable {
    let jpeg: Data
    init(jpeg: Data) { self.jpeg = jpeg }
    func screen() throws -> Screen { Screen(jpeg: jpeg, width: 402, height: 874) }
    func elements() throws -> Controls { Controls(elements: demoControls, keyboard: false) }
    func tap(x: Double, y: Double, hold: Double, double: Bool) throws {}
    func swipe(x1: Double, y1: Double, x2: Double, y2: Double, hold: Double, duration: Double, linger: Double) throws {}
    func pinch(x: Double, y: Double, from: Double, to: Double) throws {}
    func back() throws {}
    func type(_ text: String, delete: Int, clear: Bool) throws {}
    func home() throws {}
    func press(_ button: HardwareButton) throws {}
    func rotate(_ orientation: Orientation) throws {}
    func open(bundle: String) throws {}
    func close(bundle: String) throws {}
    func openLink(_ url: String) throws {}
    func siri(_ request: String) throws {}
    func apps() throws -> [VasistasKit.App] { demoApps }
    func readClipboard() throws -> String { "" }
    func writeClipboard(_ text: String) throws {}
}

private let demoApps = ["Calendar", "Clock", "Garden", "Maps", "Market", "Notes", "Photos", "Recipes", "Weather"].map {
    VasistasKit.App(name: $0, bundle: "com.example." + $0.lowercased())
}

/// The rows of `DemoPhone`, where the picture shows them.
private let demoControls = [
    ("Oat milk", "2 cartons", 270), ("Sourdough", "from the corner bakery", 345), ("Tomatoes", "the small ones", 419),
    ("Basil", "one pot", 493), ("Lemons", "4", 567), ("Coffee beans", "250 g", 641), ("Add item", "", 803)
].map { Element(kind: "button", label: $0.0, value: $0.1, x: 201, y: $0.2, width: 370, height: 64) }

/// Draws itself as the window in use without taking the keyboard from whoever is at the Mac.
private final class LitWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    // What AppKit asks before dimming titles and controls. Pictures only: never in the app.
    @objc(_hasActiveAppearance) var activeAppearance: Bool { true }
    @objc(_hasKeyAppearance) var keyAppearance: Bool { true }
    @objc(_hasMainAppearance) var mainAppearance: Bool { true }
}

/// Opens the app's window on the pretend phone and saves what it draws.
/// "Open App" and "Find" are the sheets of the iPhone page.
@MainActor
func photographApp(screen: NSImage, page: String = "iPhone", dark: Bool = true, to url: URL) throws {
    guard let tiff = screen.tiffRepresentation,
          let jpeg = NSBitmapImageRep(data: tiff)?.representation(using: .jpeg, properties: [:]) else {
        throw Failure("Couldn't draw the demo screen.")
    }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vasistas-art-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try JSONEncoder().encode(demoActivities(Date())).write(to: folder.appendingPathComponent("activity.json"))

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let model = AppModel(phone: PicturePhone(jpeg: jpeg), store: Store(folder: folder))
    let sheet = ["Open App", "Find"].contains(page)
    let window = LitWindow(contentRect: .zero,
                           styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentViewController = NSHostingController(rootView: MainView(model: model, page: sheet ? "iPhone" : page)
        .environment(\.controlActiveState, .key))
    window.title = page
    window.toolbarStyle = .unified
    window.setContentSize(NSSize(width: 1100, height: 820))
    window.center()
    window.orderBack(nil)
    // Long enough for the first picture of the phone and the last animation.
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.6))

    if sheet {
        if page == "Find" { model.showingFind = true } else { model.showingApps = true }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.2))
        guard window.attachedSheet != nil else { throw Failure("The \(page) sheet didn't open.") }
    }
    guard let image = pictureOfOwnWindow(window.attachedSheet ?? window),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        throw Failure("Couldn't photograph the window.")
    }
    try png.write(to: url)
    window.close()
}

/// Glass only exists once the window server has composed the window, so redrawing the views
/// misses it. A process may read its own windows without the screen recording permission.
/// The function is unavailable to Swift in recent SDKs, though macOS still provides it.
@MainActor
private func pictureOfOwnWindow(_ window: NSWindow) -> CGImage? {
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
    let onlyThisWindow: UInt32 = 1 << 3, withoutShadow: UInt32 = 1 << 0, fullResolution: UInt32 = 1 << 3
    return unsafeBitCast(symbol, to: Capture.self)(.null, onlyThisWindow, UInt32(window.windowNumber),
                                                   withoutShadow | fullResolution)?.takeRetainedValue()
}
