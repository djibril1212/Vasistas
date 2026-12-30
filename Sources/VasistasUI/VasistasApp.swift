import AppKit
import SwiftUI
import VasistasKit

enum Place: String, CaseIterable, Identifiable {
    case phone = "iPhone", activity = "Activity", agents = "Agents", setup = "Setup"
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .phone: return "iphone"
        case .activity: return "waveform"
        case .agents: return "sparkles"
        case .setup: return "checklist"
        }
    }
}

/// Sidebar on the leading side, the chosen pane beside it.
public struct MainView: View {
    @ObservedObject var model: AppModel
    @State private var section: Place?
    @AppStorage("inspector") private var inspector = true

    /// `page` names the pane to open, for pictures of the app.
    public init(model: AppModel, page: String? = nil) {
        self.model = model
        if let page { _section = State(initialValue: Place(rawValue: page)); return }
        // Nothing set up yet: start where that is done.
        _section = State(initialValue: model.runner != nil && (try? model.store.config()) == nil ? .setup : .phone)
    }

    public var body: some View {
        NavigationSplitView {
            List(Place.allCases, selection: $section) { item in
                Label(item.rawValue, systemImage: item.symbol).tag(item)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 190, max: 240)
        } detail: {
            switch section ?? .phone {
            case .phone: PhoneView(model: model, inspector: $inspector)
            case .activity: ActivityView(model: model)
            case .agents: AgentsView(model: model)
            case .setup: SetupView(model: model)
            }
        }
        .focusedSceneValue(\.inspector, $inspector)
        .frame(minWidth: 720, minHeight: 620)
    }
}

private struct InspectorKey: FocusedValueKey { typealias Value = Binding<Bool> }

extension FocusedValues {
    var inspector: Binding<Bool>? {
        get { self[InspectorKey.self] }
        set { self[InspectorKey.self] = newValue }
    }
}

/// Every action of the toolbar, also in the menu bar, with its shortcut.
private struct PhoneCommands: Commands {
    @ObservedObject var model: AppModel
    @FocusedValue(\.inspector) private var inspector

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open iPhone App…") { model.showingApps = true }
                .keyboardShortcut("o")
                .disabled(!model.canControl || model.showingSheet)
            Button("Save Screenshot…", action: model.saveScreenshot).keyboardShortcut("s").disabled(!model.canControl)
        }
        CommandGroup(after: .textEditing) {
            Button("Find on iPhone…") { model.showingFind = true }
                .keyboardShortcut("f")
                .disabled(!model.canControl || model.showingSheet)
        }
        SidebarCommands()
        CommandGroup(after: .sidebar) {
            Button(inspector?.wrappedValue == true ? "Hide Inspector" : "Show Inspector") {
                inspector?.wrappedValue.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(inspector == nil)
        }
        CommandMenu("Phone") {
            Group {
                Button("Back") { model.gesture(.back) }.keyboardShortcut("[")
                Button("Home Screen", action: model.home).keyboardShortcut("h", modifiers: [.command, .shift])
                Button("App Switcher") { model.gesture(.appSwitcher) }.keyboardShortcut("h", modifiers: [.command, .control])
                Button("Notifications") { model.gesture(.notifications) }.keyboardShortcut("n", modifiers: [.command, .control])
                Button("Control Center") { model.gesture(.controlCenter) }.keyboardShortcut("c", modifiers: [.command, .control])
                Button("Search") { model.gesture(.spotlight) }.keyboardShortcut("k")
                Divider()
                Button("Zoom In") { model.zoom(in: true) }.keyboardShortcut("+")
                Button("Zoom Out") { model.zoom(in: false) }.keyboardShortcut("-")
                Button("Rotate", action: model.rotate).keyboardShortcut(.rightArrow)
                Divider()
                Button("Volume Up") { model.press(.volumeUp) }
                Button("Volume Down") { model.press(.volumeDown) }
                Button("Action Button") { model.press(.action) }
                Divider()
                Button("Copy Mac Clipboard to iPhone", action: model.sendClipboard)
                    .keyboardShortcut("v", modifiers: [.command, .option])
                Button("Copy iPhone Clipboard to Mac", action: model.fetchClipboard)
                    .keyboardShortcut("c", modifiers: [.command, .option])
            }.disabled(!model.canControl || model.showingSheet)
        }
        CommandMenu("Agents") {
            Button(model.state.paused ? "Allow Agents" : "Pause Agents") { [paused = model.state.paused] in model.setPaused(!paused) }
                .keyboardShortcut(".")
            Button("Clear Activity", action: model.clearHistory).keyboardShortcut("k", modifiers: [.command, .shift])
        }
    }
}

// The action is determined by the displayed label, even if another client
// changes the runner state between this render and the click.
struct RunnerButton: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let starting = model.state.connection == .stopped
        Button(starting ? "Start Runner" : "Stop Runner") { model.setRunner(starting: starting) }
            .disabled(model.changingRunner)
    }
}

/// The off switch within reach while the window is closed.
private struct MenuBarMenu: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.state.connection == .stopped || model.state.connection == .blocked ? model.state.summary
             : model.state.paused ? "Agents are paused"
             : model.state.working ? "An agent is at work" : "Agents may use your iPhone")
        Button(model.state.paused ? "Allow Agents" : "Pause Agents") { [paused = model.state.paused] in model.setPaused(!paused) }
        Divider()
        Button("Open Vasistas") {
            openWindow(id: "main")
            NSApp.activate()
        }
        SettingsLink { Text("Settings…") }
        RunnerButton(model: model)
        Divider()
        Button("Quit Vasistas") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Run from a terminal there is no bundle, so these have to be said.
        NSApp.setActivationPolicy(.regular)
        if Bundle.main.bundleIdentifier == nil {
            NSApp.applicationIconImage = ImageRenderer(content: IconArt()).nsImage
        }
        NSApp.activate()
        if Self.isTemporary(Bundle.main.bundleURL) { askToMove() }
    }

    /// Inside the disk image, or in the hidden read-only place macOS runs a fresh download from.
    /// Agents and Setup would remember a path that is gone the next day.
    static func isTemporary(_ app: URL) -> Bool {
        app.pathExtension == "app" && (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
    }

    private func askToMove() {
        let alert = NSAlert()
        alert.messageText = "Move Vasistas to Applications"
        alert.informativeText = "Drag Vasistas onto the Applications folder, then open it from there."
        alert.addButton(withTitle: "Quit")
        alert.runModal()
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        UserDefaults.standard.object(forKey: "menuBarExtra") as? Bool == false
    }
}

public struct VasistasApp: SwiftUI.App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel
    @AppStorage("menuBarExtra") private var menuBarExtra = true

    public init() {
        let store = Store()
        _model = StateObject(wrappedValue: AppModel(phone: Phone(store: store), store: store))
    }

    public var body: some Scene {
        Window("Vasistas", id: "main") {
            MainView(model: model)
        }
        .defaultSize(width: 1040, height: 860)
        .commands { PhoneCommands(model: model) }

        Settings { SettingsView(model: model) }

        MenuBarExtra(isInserted: $menuBarExtra) {
            MenuBarMenu(model: model)
        } label: {
            Image(systemName: model.state.paused ? "iphone.slash" : "iphone")
                .accessibilityLabel(model.state.paused ? "Vasistas, agents paused" : "Vasistas")
        }
    }
}
