import AppKit
import SwiftUI
import VasistasKit
import VasistasUI

/// A phone that only shows the demo app, so that the real Mac app can be photographed.
private final class PicturePhone: PhoneControl, @unchecked Sendable {
    let jpeg: Data
    init(jpeg: Data) { self.jpeg = jpeg }
    func screen() throws -> Screen { Screen(jpeg: jpeg, width: 402, height: 874) }
    func elements() throws -> Controls { Controls(elements: [], keyboard: false) }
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
    func apps() throws -> [VasistasKit.App] { [] }
    func readClipboard() throws -> String { "" }
    func writeClipboard(_ text: String) throws {}
}

/// Opens the app's window on the pretend phone and saves what it draws.
@MainActor
func photographApp(screen: NSImage, to url: URL) throws {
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
    app.appearance = NSAppearance(named: .darkAqua)
    let model = AppModel(phone: PicturePhone(jpeg: jpeg), store: Store(folder: folder))
    let window = NSWindow(contentViewController: NSHostingController(rootView: MainView(model: model)))
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    window.toolbarStyle = .unified
    window.setContentSize(NSSize(width: 1100, height: 820))
    window.center()
    window.makeKeyAndOrderFront(nil)
    app.activate()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 3))

    guard let frame = window.contentView?.superview,
          let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else {
        throw Failure("Couldn't photograph the window.")
    }
    frame.cacheDisplay(in: frame.bounds, to: bitmap)
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw Failure("Couldn't draw \(url.lastPathComponent).")
    }
    try png.write(to: url)
    window.close()
}
