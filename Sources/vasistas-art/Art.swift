import AppKit
import SwiftUI
import VasistasKit
import VasistasUI

/// `vasistas-art icon FOLDER` writes a Mac iconset, `phone FOLDER` the icon of the iPhone app,
/// `readme FOLDER` the pictures of the README, and `pages FOLDER` every page, light and dark.
@main
@MainActor
enum Art {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard arguments.count == 3, ["icon", "readme", "phone", "pages"].contains(arguments[1]) else {
            print("usage: vasistas-art icon|readme|phone|pages FOLDER")
            exit(64)
        }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: arguments[2], isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if arguments[1] == "phone" {
            // Square and opaque: iOS rounds the corners itself.
            try save(IconFace().frame(width: 1024, height: 1024), 1, folder.appendingPathComponent("Icon.png"),
                     opaque: true)
        } else if arguments[1] == "icon" {
            for size in [16, 32, 128, 256, 512] {
                for scale in [1, 2] {
                    let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
                    try save(IconArt(), CGFloat(size * scale) / 1024, folder.appendingPathComponent(name))
                }
            }
        } else {
            guard let demo = ImageRenderer(content: DemoPhone()).at(scale: 3) else {
                throw Failure("Couldn't draw the demo screen.")
            }
            if arguments[1] == "pages" {
                for page in ProcessInfo.processInfo.environment["PAGES"]?.components(separatedBy: ",")
                    ?? ["iPhone", "Activity", "Agents", "Setup", "Open App", "Find"] {
                    for dark in [true, false] {
                        let name = "\(page)-\(dark ? "dark" : "light").png"
                        try photographApp(screen: demo, page: page, dark: dark, to: folder.appendingPathComponent(name))
                    }
                }
                return
            }
            try save(IconArt(), 0.25, folder.appendingPathComponent("icon.png"))
            try save(Hero(screen: demo), 2, folder.appendingPathComponent("hero.png"))
            try save(Phone(screen: demo), 2, folder.appendingPathComponent("phone.png"))
            try photographApp(screen: demo, to: folder.appendingPathComponent("window.png"))
        }
    }

    private static func save(_ view: some View, _ scale: CGFloat, _ url: URL, opaque: Bool = false) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        renderer.isOpaque = opaque
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw Failure("Couldn't draw \(url.lastPathComponent).")
        }
        try png.write(to: url)
    }
}

private extension ImageRenderer {
    @MainActor func at(scale: CGFloat) -> NSImage? {
        self.scale = scale
        return nsImage
    }
}

func demoActivities(_ now: Date) -> [Activity] {
    func done(_ kind: Activity.Kind, _ title: String, _ ago: TimeInterval) -> Activity {
        Activity(kind: kind, title: title, date: now.addingTimeInterval(-ago))
    }
    return [
        done(.open, "Open Market", 48), done(.look, "Looked at the screen", 44),
        done(.read, "Read through a list", 37), done(.search, "Scroll to “Lemons”", 31),
        done(.tap, "Tap “Sourdough”", 16), done(.wait, "Wait for “2 of 6”", 9), done(.tap, "Tap “Tomatoes”", 1)
    ]
}

private func demoState(_ screen: NSImage) -> PhoneState {
    var state = PhoneState()
    state.image = screen
    state.connection = .live
    state.now = Date()
    state.activities = demoActivities(state.now)
    state.ripples = [Ripple(point: CGPoint(x: 45, y: 418), byAgent: true)]
    return state
}

/// The phone alone, lit as when an agent is at work.
private struct Phone: View {
    let screen: NSImage

    var body: some View {
        PhonePicture(state: demoState(screen))
            .frame(width: 320, height: 660)
            .padding(80)
            .background(Theme.paper)
    }
}

private struct Hero: View {
    let screen: NSImage

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Mark(size: 40)
                    Text("Vasistas").font(.system(size: 27, weight: .semibold)).tracking(-0.8)
                }
                Headline("Your agents,", "on your real iPhone.", size: 58).padding(.top, 54)
                Text("See it, tap it, type in it and copy from it,\nfrom your Mac. No iPhone Mirroring needed.")
                    .font(.system(size: 19)).lineSpacing(5).foregroundStyle(Theme.muted)
                    .padding(.top, 26)
                HStack(spacing: 10) {
                    ForEach(["Open Code", "Claude Code", "any MCP client"], id: \.self) {
                        Text($0).font(.system(size: 14, weight: .medium))
                            .padding(.horizontal, 15).padding(.vertical, 9)
                            .background(Theme.panel, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.rule))
                    }
                }
                .padding(.top, 40)
            }
            .foregroundStyle(Theme.ink)
            .padding(.leading, 90)
            Spacer()
            PhonePicture(state: demoState(screen))
                .frame(width: 278, height: 572)
                .padding(.trailing, 120)
        }
        .frame(width: 1280, height: 640)
        .background(Theme.paper)
        .environment(\.colorScheme, .dark)
    }
}
