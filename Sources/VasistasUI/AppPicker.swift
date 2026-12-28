import SwiftUI
import VasistasKit

/// Search names first and bundle identifiers second. Two apps can share a name.
enum AppSearch {
    static func matches(_ apps: [VasistasKit.App], query: String) -> [VasistasKit.App] {
        func fold(_ value: String) -> String {
            value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
        }
        let term = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        var seen = Set<String>()
        var groups = Array(repeating: [VasistasKit.App](), count: 4)
        for app in apps where !app.bundle.isEmpty && seen.insert(app.bundle).inserted {
            let name = fold(app.name)
            let bundle = fold(app.bundle)
            if term.isEmpty || name == term || bundle == term { groups[0].append(app) }
            else if name.hasPrefix(term) { groups[1].append(app) }
            else if name.contains(term) { groups[2].append(app) }
            else if bundle.contains(term) { groups[3].append(app) }
        }
        return groups.flatMap { $0 }
    }
}

/// The app list stays in this sheet and is discarded when it closes.
struct AppPicker: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var searching: Bool
    @State private var query = ""
    @State private var selection: String?
    @State private var apps: [VasistasKit.App]?
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        let matches = AppSearch.matches(apps ?? [], query: query)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search iPhone apps", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($searching)
                    .onSubmit { open(selection) }
                    .onKeyPress(.downArrow) { move(1, in: matches) }
                    .onKeyPress(.upArrow) { move(-1, in: matches) }
                if !query.isEmpty {
                    Button { query = ""; searching = true } label: {
                        Label("Clear Search", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(18)
            Divider()
            Group {
                if let error {
                    VStack(spacing: 12) {
                        Image(systemName: "iphone.slash").font(.title).foregroundStyle(.secondary)
                        Text(error).multilineTextAlignment(.center).foregroundStyle(.secondary)
                        Button("Try Again") { attempt += 1 }
                    }.padding(24)
                } else if apps == nil {
                    ProgressView("Reading apps from your iPhone…").controlSize(.small)
                } else if matches.isEmpty {
                    ContentUnavailableView("No apps found", systemImage: "square.grid.2x2",
                                           description: Text("Try a name or bundle identifier."))
                } else {
                    ScrollViewReader { reader in
                        List(matches, id: \.bundle, selection: $selection) { app in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(app.name).fontWeight(.medium)
                                Text(app.bundle).font(.caption).foregroundStyle(.secondary)
                            }
                            .lineLimit(1)
                            .padding(.vertical, 3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .simultaneousGesture(TapGesture(count: 2).onEnded { open(app.bundle) })
                            .listRowSeparator(.hidden)
                            .tag(app.bundle)
                        }
                        .listStyle(.inset)
                        .scrollContentBackground(.hidden)
                        .onChange(of: selection) { _, selected in
                            if let selected { reader.scrollTo(selected) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                if apps != nil {
                    Text(matches.count == 1 ? "1 app" : "\(matches.count) apps")
                        .foregroundStyle(.secondary).font(.callout)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Open") { open(selection) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selection == nil || !model.canControl)
            }.padding(14)
        }
        .frame(width: 440, height: 440)
        .background(Theme.panel)
        .onChange(of: query) { _, term in
            selection = AppSearch.matches(apps ?? [], query: term).first?.bundle
        }
        .task(id: attempt) {
            searching = true
            error = nil
            let phone = model.phone
            do {
                let found = try await Task.detached { try phone.apps() }.value
                guard !Task.isCancelled, model.canControl else { return }
                apps = found
                selection = AppSearch.matches(found, query: query).first?.bundle
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    private func move(_ step: Int, in matches: [VasistasKit.App]) -> KeyPress.Result {
        guard !matches.isEmpty else { return .ignored }
        let index = matches.firstIndex { $0.bundle == selection } ?? -1
        selection = matches[max(0, min(index + step, matches.count - 1))].bundle
        return .handled
    }

    private func open(_ bundle: String?) {
        guard let bundle, model.showingApps, model.canControl else { return }
        model.showingApps = false
        model.openApp(bundle)
    }
}
