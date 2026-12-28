import SwiftUI
import VasistasKit

/// A pane that opens with a two-tone headline and holds cards.
struct Pane<Content: View>: View {
    let first: String
    let second: String
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Headline(first, second, size: 30).padding(.bottom, 14)
                content
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(32)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.paper)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.rule))
    }
}

/// Plugs Vasistas into the coding agents of this Mac.
struct AgentsView: View {
    @ObservedObject var model: AppModel
    @State private var installed: [Agent] = []
    @State private var connected: Set<Agent> = []
    @State private var busy: Agent?
    @State private var problem: String?

    var body: some View {
        Pane(first: "Give your agents", second: "a phone.") {
            ForEach(Agent.allCases) { agent in
                Card { row(agent) }
            }
            Card {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.state.autonomous ? "Agents act without asking" : "Agents ask before sensitive actions")
                            .font(.headline)
                        Text(model.state.autonomous
                             ? "They can send, delete and change things on their own."
                             : "Sending, buying, deleting and posting wait for your word.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    SettingsLink { Text("Change…") }
                }
            }
            Text("Any other agent that speaks MCP can run “\(model.command) mcp”.")
                .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
        }
        .navigationTitle("Agents")
        .task { refresh() }
        .alert("Couldn't connect", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private func row(_ agent: Agent) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(agent.name).font(.headline)
                if connected.contains(agent) {
                    Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
                } else {
                    Text(installed.contains(agent) ? "Not connected" : "Not found on this Mac").foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Copy Setup") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(agent.instructions(command: model.command), forType: .string)
                model.notify("Copied.")
            }
            .help(agent.instructions(command: model.command))
            if installed.contains(agent) && !connected.contains(agent) {
                Button(busy == agent ? "Connecting…" : "Connect") { connect(agent) }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.ink)
                    .foregroundStyle(Theme.paper)
                    .disabled(busy != nil)
            }
        }
    }

    private func refresh() {
        installed = Agent.allCases.filter { $0.isInstalled() }
        connected = Set(Agent.allCases.filter { $0.isConnected() })
    }

    private func connect(_ agent: Agent) {
        busy = agent
        let command = model.command
        Task {
            do { try await Task.detached { try agent.connect(command: command) }.value }
            catch { problem = error.localizedDescription }
            busy = nil
            refresh()
        }
    }
}

/// What Vasistas needs, checked, with a way to get it.
struct SetupView: View {
    @ObservedObject var model: AppModel
    @State private var checks: [Check] = []
    @State private var checking = false
    @State private var devices: [Device] = []
    @State private var teams: [String] = []
    @State private var device = ""
    @State private var team = ""
    @State private var choosingFolder = false
    @State private var problem: String?

    var body: some View {
        Pane(first: "Set up once,", second: "then just plug in.") {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(checks) { check in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: check.ok ? "checkmark.circle.fill" : "circle.dashed")
                                .foregroundStyle(check.ok ? Theme.good : Theme.muted)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(check.name)
                                if !check.ok {
                                    Text(check.fix).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(check.ok ? "Done" : "Missing")
                    }
                    if checking { ProgressView().controlSize(.small) }
                }
            }
            if devices.count > 1 || teams.count > 1 {
                Card {
                    Form {
                        if devices.count > 1 {
                            Picker("iPhone", selection: $device) {
                                ForEach(devices, id: \.udid) { Text($0.name).tag($0.udid) }
                            }
                        }
                        if teams.count > 1 {
                            Picker("Signing team", selection: $team) {
                                ForEach(teams, id: \.self) { Text($0).tag($0) }
                            }
                        }
                    }
                }
            }
            HStack {
                Button("Set Up This iPhone", action: configure)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.ink)
                    .foregroundStyle(Theme.paper)
                Button("Check Again") { Task { await refresh() } }.disabled(checking)
                Spacer()
                Button(model.state.connection == .stopped ? "Start Runner" : "Stop Runner", action: model.toggleRunner)
                    .disabled(model.changingRunner)
            }
            Text("Unlock the iPhone, turn on Developer Mode in Settings → Privacy & Security, and connect it by cable the first time.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .navigationTitle("Setup")
        .task { await refresh() }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result { save(folder.appendingPathComponent("Runner")) }
        }
        .alert("Setup needs attention", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private func refresh() async {
        guard let runner = model.runner else { return }
        checking = true
        let store = model.store
        let found = await Task.detached {
            (Setup.checks(store: store, phone: runner), (try? Apple.devices()) ?? [], (try? Apple.teams()) ?? [])
        }.value
        (checks, devices, teams) = found
        let config = try? store.config()
        if device.isEmpty { device = config?.device ?? devices.first?.udid ?? "" }
        if team.isEmpty { team = config?.team ?? teams.first ?? "" }
        checking = false
    }

    private func configure() {
        // The app carries the runner; a copy run from the sources asks where they are.
        let known = (try? model.store.config()).map { URL(fileURLWithPath: $0.runner) }
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("Runner")
        if let runner = [bundled, known].compactMap({ $0 }).first(where: {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("Runner.swift").path)
        }) {
            save(runner)
        } else {
            choosingFolder = true
        }
    }

    private func save(_ runner: URL) {
        let (store, device, team) = (model.store, device, team)
        Task {
            do {
                try await Task.detached {
                    try Setup.configure(runner: runner, device: device.isEmpty ? nil : device,
                                        team: team.isEmpty ? nil : team, store: store)
                }.value
                model.notify("Saved.")
                model.retry()
            } catch { problem = error.localizedDescription }
            await refresh()
        }
    }
}

/// The app's settings window.
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @AppStorage("menuBarExtra") private var menuBarExtra = true
    @State private var confirming = false

    var body: some View {
        Form {
            Section {
                Toggle("Show Vasistas in the menu bar", isOn: $menuBarExtra)
            }
            Section("Agents") {
                Picker("Before sensitive actions", selection: Binding(
                    get: { model.state.autonomous },
                    set: { if $0 { confirming = true } else { model.setAutonomous(false) } })) {
                    Text("Ask me first").tag(false)
                    Text("Act without asking").tag(true)
                }
                .pickerStyle(.radioGroup)
                Text("Applies to agent sessions started afterwards. Pause, and Stop on the iPhone, always work.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .alert("Let agents act without asking?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Allow", role: .destructive) { model.setAutonomous(true) }
        } message: {
            Text("They will be able to send messages, buy, delete and change settings on your iPhone without your go-ahead, including if something on screen misleads them.")
        }
    }
}

extension AppModel {
    /// The program agents should run: the installed one if there is one, since it survives a new app build.
    var command: String {
        let installed = Agent.home.appendingPathComponent(".local/bin/vasistas").path
        if FileManager.default.isExecutableFile(atPath: installed) { return installed }
        return Bundle.main.executablePath ?? "vasistas"
    }
}
