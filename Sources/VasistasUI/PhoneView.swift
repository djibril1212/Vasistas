import SwiftUI
import VasistasKit

/// The live screen: click to tap, drag to swipe, type on the Mac's keyboard.
struct PhoneView: View {
    @ObservedObject var model: AppModel
    @Binding var inspector: Bool
    @State private var pressed: Date?
    @FocusState private var focused: Bool

    private var state: PhoneState { model.state }

    var body: some View {
        VStack(spacing: 18) {
            PhoneFrame(image: state.image, points: state.points, ripples: state.ripples,
                       working: state.working, dimmed: state.connection != .live && state.image != nil,
                       animated: true, gesture: touch)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) { message }
            controls
        }
        .padding(.horizontal, 28).padding(.top, 20).padding(.bottom, 22)
        .background { Ambience(image: state.image).ignoresSafeArea() }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat], action: type)
        .onPasteCommand(of: [.plainText]) { _ in
            if let text = NSPasteboard.general.string(forType: .string) { model.key(text) }
        }
        .onAppear { focused = true }
        .task { await model.watch() }
        .onDisappear { model.leaveMirror() }
        .navigationTitle("iPhone")
        .navigationSubtitle(state.summary)
        .toolbar { toolbar }
        // The backdrop runs up to the top edge, behind the glass buttons.
        .background(ClearTitleBar())
        .sheet(isPresented: $model.showingApps, onDismiss: { focused = true }) {
            AppPicker(model: model)
        }
        .sheet(isPresented: $model.showingFind, onDismiss: { focused = true }) {
            FindControls(model: model)
        }
        .inspector(isPresented: $inspector) {
            Inspector(model: model).inspectorColumnWidth(min: 240, ideal: 280, max: 360)
        }
    }

    @ViewBuilder private var message: some View {
        let failure: String? = {
            if model.changingRunner { return state.progress ?? "Updating session…" }
            switch state.connection {
            case .failed(let message): return message
            case .stopped: return "Runner stopped. Your iPhone will stay disconnected until you start it again."
            case .blocked: return "Access stopped on your iPhone. Open Vasistas there and tap Allow again to reconnect."
            default: return nil
            }
        }()
        if let text = state.notice ?? failure {
            VStack(spacing: 10) {
                Text(text)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                if state.notice == nil && !model.changingRunner {
                    if state.connection == .stopped { RunnerButton(model: model) }
                    else { Button("Try Again", action: model.retry) }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .glassSurface(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .frame(maxWidth: 340)
            .padding(24)
            .transition(.opacity)
        }
    }

    /// What the phone's own buttons and gestures would do, within reach of the pointer.
    private var controls: some View {
        GlassGroup {
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Button { model.gesture(.back) } label: { Label("Back", systemImage: "chevron.backward") }
                        .help("Back (⌘[)")
                    Button(action: model.home) { Label("Home", systemImage: "house") }
                        .help("Home Screen (⇧⌘H)")
                    Button { model.gesture(.appSwitcher) } label: { Label("App Switcher", systemImage: "square.on.square") }
                        .help("App Switcher (⌃⌘H)")
                    Button(action: model.rotate) { Label("Rotate", systemImage: "rotate.right") }
                        .help("Turn the iPhone (⌘→)")
                }
                .disabled(!model.canControl || model.showingSheet)
                .padding(5)
                .glassSurface(in: Capsule())

                Button { [paused = state.paused] in model.setPaused(!paused) } label: {
                    Label(state.paused ? "Allow Agents" : "Pause Agents",
                          systemImage: state.paused ? "play.fill" : "pause.fill")
                }
                .help(state.paused ? "Allow agents again (⌘.)" : "Cut off agents (⌘.)")
                .padding(5)
                .glassSurface(in: Circle(), tint: state.paused ? .orange : nil)
            }
            .buttonStyle(BarButtonStyle())
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Group {
                Button { model.showingApps = true } label: { Label("Open App", systemImage: "square.grid.2x2") }
                    .help("Open an iPhone app (⌘O)")
                Button { model.showingFind = true } label: { Label("Find on iPhone", systemImage: "magnifyingglass") }
                    .help("Find on the current iPhone screen (⌘F)")
                Menu {
                    Button("Copy Mac Clipboard to iPhone", action: model.sendClipboard)
                    Button("Copy iPhone Clipboard to Mac", action: model.fetchClipboard)
                } label: { Label("Clipboard", systemImage: "doc.on.clipboard") }
                    .help("Move text between the Mac and the iPhone")
            }.disabled(!model.canControl || model.showingSheet)
        }
        ToolbarGap()
        ToolbarItem(placement: .primaryAction) {
            Button { inspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.trailing") }
                .help("Show what agents do (⌥⌘I)")
        }
    }

    private func type(_ press: KeyPress) -> KeyPress.Result {
        guard model.canControl, !model.showingSheet, press.modifiers.isDisjoint(with: [.command, .control]) else { return .ignored }
        switch press.key {
        case .return: model.key("\n")
        case .delete: model.key("\u{8}")
        case .escape, .tab, .upArrow, .downArrow, .leftArrow, .rightArrow: return .ignored
        default:
            // Function keys arrive as private-use characters.
            guard !press.characters.isEmpty,
                  !press.characters.unicodeScalars.contains(where: { (0xF700...0xF8FF).contains($0.value) })
            else { return .ignored }
            model.key(press.characters)
        }
        return .handled
    }

    /// A short press taps, a long one holds, and a drag swipes.
    private func touch(_ scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { _ in if pressed == nil { pressed = Date(); focused = true } }
            .onEnded { value in
                let held = Date().timeIntervalSince(pressed ?? Date())
                pressed = nil
                let start = CGPoint(x: value.startLocation.x / scale, y: value.startLocation.y / scale)
                let end = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
                if hypot(end.x - start.x, end.y - start.y) < 8 {
                    model.tap(start, hold: held > 0.45 ? held : 0)
                } else {
                    model.swipe(start, end)
                }
            }
    }
}

/// Beside the phone: what is going on, and what agents just did.
struct Inspector: View {
    @ObservedObject var model: AppModel

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.state.headline.0 + " " + model.state.headline.1).font(.title3.weight(.semibold))
                    Text(model.state.autonomous ? "Agents act without asking." : "Agents ask before sensitive actions.")
                        .font(.callout)
                        .foregroundStyle(model.state.autonomous ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }
            Section("Recent Activity") {
                if model.state.activities.isEmpty {
                    Text("What your agent does shows up here.").foregroundStyle(.secondary)
                }
                ForEach(model.state.activities.reversed()) { ActivityRow(item: $0, now: model.state.now) }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
    }
}

/// Just the phone of a state, without controls, for still pictures.
public struct PhonePicture: View {
    let state: PhoneState
    public init(state: PhoneState) { self.state = state }

    public var body: some View {
        PhoneFrame(image: state.image, points: state.points, ripples: state.ripples, working: state.working,
                   dimmed: false, animated: false) { _ in DragGesture() }
    }
}
