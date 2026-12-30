import SwiftUI
import VasistasKit

/// The top of a settings page: what it is about, in a symbol and a sentence.
struct PageIntro: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 60, height: 60)
                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .accessibilityHidden(true)
            Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 400)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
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
        Form {
            Section {
                PageIntro(symbol: "sparkles", title: "Agents",
                          detail: "Let the coding agents on this Mac see and use your iPhone.")
            }
            Section("On This Mac") {
                ForEach(Agent.allCases) { row($0) }
            }
            Section {
                LabeledContent {
                    SettingsLink { Text("Change…") }
                } label: {
                    Text(model.state.autonomous ? "Agents act without asking" : "Agents ask before sensitive actions")
                    Text(model.state.autonomous
                         ? "They can send, delete and change things on their own."
                         : "They are told to wait for your word before sending, buying, deleting or posting.")
                }
            } footer: {
                Text("Any other agent that speaks MCP can run “\(model.command) mcp”.")
                    .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Agents")
        .task { refresh() }
        .alert("Couldn't connect", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private func row(_ agent: Agent) -> some View {
        LabeledContent {
            HStack {
                Button("Copy Setup") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(agent.instructions(command: model.command), forType: .string)
                    model.notify("Copied.")
                }
                .help(agent.instructions(command: model.command))
                if installed.contains(agent) && !connected.contains(agent) {
                    Button(busy == agent ? "Connecting…" : "Connect") { connect(agent) }
                        .mainButton()
                        .disabled(busy != nil)
                }
            }
        } label: {
            Text(agent.name)
            if connected.contains(agent) {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text("Connected")
                }
            } else {
                Text(installed.contains(agent) ? "Not connected" : "Not found on this Mac")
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
        Form {
            Section {
                PageIntro(symbol: "iphone.gen3", title: "Set Up Your iPhone",
                          detail: "Unlock it, turn on Developer Mode in Settings → Privacy & Security, and connect it by cable the first time.")
            }
            Section {
                ForEach(checks) { check in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: check.ok ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .foregroundStyle(check.ok ? AnyShapeStyle(.green) : AnyShapeStyle(.orange))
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
                if checks.isEmpty { Text(checking ? "Checking…" : "Not checked yet").foregroundStyle(.secondary) }
            } header: {
                HStack {
                    Text("Checklist")
                    if checking { ProgressView().controlSize(.mini) }
                }
            }
            if devices.count > 1 || teams.count > 1 {
                Section {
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
            AndroidSection(model: model, problem: $problem) { Task { await refresh() } }
            Section {} footer: {
                HStack {
                    RunnerButton(model: model)
                    Spacer()
                    Button("Check Again") { Task { await refresh() } }.disabled(checking)
                    Button("Set Up This iPhone", action: configure).mainButton()
                }
                .controlSize(.large)
            }
        }
        .formStyle(.grouped)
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

/// Pairs an Android phone that waits for a computer on the same Wi-Fi.
private struct AndroidSection: View {
    @ObservedObject var model: AppModel
    @Binding var problem: String?
    let paired: () -> Void
    @State private var phones: [String] = []
    @State private var address = ""
    @State private var pairing = false
    @State private var code: String?
    @State private var answer: ((Bool) -> Void)?

    var body: some View {
        Section {
            ForEach(phones, id: \.self) { phone in
                LabeledContent {
                    Button("Pair…") { pair(phone, isAddress: false) }.disabled(pairing)
                } label: {
                    Label(phone, systemImage: "wifi")
                }
            }
            LabeledContent {
                HStack {
                    TextField("Address", text: $address, prompt: Text("e.g. 192.168.1.20"))
                        .labelsHidden()
                        .frame(width: 150)
                        .onSubmit(pairTyped)
                    Button("Pair…", action: pairTyped).disabled(pairing || address.isEmpty)
                }
            } label: {
                Text(phones.isEmpty ? "Address shown on the phone" : "Another phone")
            }
        } header: {
            HStack {
                Text("Android over Wi-Fi (early)")
                if pairing { ProgressView().controlSize(.mini) }
            }
        } footer: {
            Text("In Vasistas on the phone, choose Connect over Wi-Fi. It then shows up here.")
                .foregroundStyle(.secondary)
        }
        .task {
            // A copy without a phone behind it only draws pictures.
            guard model.runner != nil else { return }
            while !Task.isCancelled {
                phones = await Task.detached { WiFi.nearby() }.value
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .alert(code.map { "\($0.prefix(3)) \($0.suffix(3))" } ?? "", isPresented: Binding(get: { code != nil }, set: { if !$0 { code = nil } })) {
            Button("It’s the Same") { reply(true) }
            Button("No", role: .cancel) { reply(false) }
        } message: {
            Text("Does the phone show the same code? Answer on both. If they differ, someone else may be trying to connect.")
        }
    }

    private func reply(_ same: Bool) {
        answer?(same)
        answer = nil
        code = nil
    }

    private func pairTyped() {
        let typed = address.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty, !pairing { pair(typed, isAddress: true) }
    }

    private func pair(_ target: String, isAddress: Bool) {
        pairing = true
        let store = model.store
        Task {
            do {
                try await Task.detached {
                    try WiFi.pair(target, isAddress: isAddress, store: store) { digits in
                        let answered = DispatchSemaphore(value: 0)
                        final class Answer: @unchecked Sendable { var same = false }
                        let result = Answer()
                        DispatchQueue.main.async {
                            answer = { result.same = $0; answered.signal() }
                            code = digits
                        }
                        // The phone gives up after a minute as well.
                        if answered.wait(timeout: .now() + 60) == .timedOut { DispatchQueue.main.async { reply(false) } }
                        return result.same
                    }
                }.value
                model.notify("Paired. Choose Start Runner to begin.")
                model.retry()
            } catch { problem = error.localizedDescription }
            pairing = false
            paired()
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
