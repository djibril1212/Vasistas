import SwiftUI
import VasistasKit

/// One read per refresh. The preview and its highlights stay together while the
/// live phone moves on. Neither selecting a match nor pressing Return taps it.
@MainActor
struct FindControls: View {
    private struct Snapshot {
        let controls: Controls
        let image: NSImage
        let points: CGSize
        let date = Date()
    }

    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var searching: Bool
    @State private var query = ""
    @State private var snapshot: Snapshot?
    @State private var error: String?
    @State private var matches: [Element] = []
    @State private var selection: Int?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find buttons, fields and text on iPhone", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($searching)
                    .onKeyPress(.downArrow) { move(1) }
                    .onKeyPress(.upArrow) { move(-1) }
                if !query.isEmpty {
                    Button { query = ""; searching = true } label: {
                        Label("Clear Search", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
                Button(action: refresh) {
                    Label("Refresh", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                }
                .keyboardShortcut("r")
                .help("Read the current iPhone screen again (⌘R)")
                .disabled(snapshot == nil && error == nil)
            }.padding(16)
            Divider()
            Group {
                if let snapshot {
                    HStack(spacing: 0) {
                        PhoneFrame(image: snapshot.image, points: snapshot.points, ripples: [],
                                   working: false, dimmed: false, animated: false, highlight: highlight) { _ in
                            DragGesture()
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .padding(14).frame(width: 248)
                        .background { Ambience(image: snapshot.image) }
                        Divider()
                        results
                    }
                } else if let error {
                    VStack(spacing: 12) {
                        Text(error).multilineTextAlignment(.center).foregroundStyle(.secondary)
                        Button("Try Again", action: refresh)
                    }.padding(24)
                } else {
                    ProgressView("Reading iPhone controls…").controlSize(.small)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                if let snapshot {
                    HStack {
                        Text(matches.count == 1 ? "1 match" : "\(matches.count) matches")
                        Text("·  Snapshot at \(snapshot.date.formatted(date: .omitted, time: .standard))")
                    }.font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding(14)
        }
        .frame(width: 610, height: 484)
        .onAppear(perform: refresh)
        .onExitCommand { dismiss() }
        .onChange(of: query) { filter() }
    }

    @ViewBuilder private var results: some View {
        if matches.isEmpty {
            ContentUnavailableView("No matches", systemImage: "magnifyingglass",
                                   description: Text("Try another name or refresh after the screen changes."))
        } else {
            ScrollViewReader { reader in
                List(selection: $selection) {
                    ForEach(Array(matches.enumerated()), id: \.offset) { index, item in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.label.isEmpty ? item.value : item.label).fontWeight(.medium)
                            if !item.value.isEmpty && !item.label.isEmpty && item.value != item.label {
                                Text(item.value).foregroundStyle(.secondary)
                            }
                            Text("\(item.kind.capitalized) · \(item.x), \(item.y)")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .lineLimit(2).padding(.vertical, 4)
                        .help(item.value.isEmpty || item.label == item.value ? item.label : item.value)
                        .listRowSeparator(.hidden).tag(index)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .onChange(of: selection) { _, value in
                    if let value { reader.scrollTo(value) }
                }
                .onChange(of: query) { reader.scrollTo(0, anchor: .top) }
            }
        }
    }

    private var highlight: CGRect? {
        guard let selection, matches.indices.contains(selection) else { return nil }
        let item = matches[selection]
        let size = CGSize(width: item.width, height: item.height)
        return CGRect(x: CGFloat(item.x) - size.width / 2, y: CGFloat(item.y) - size.height / 2,
                      width: size.width, height: size.height)
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard !matches.isEmpty else { return .ignored }
        selection = max(0, min((selection ?? -1) + step, matches.count - 1))
        return .handled
    }

    private func filter() {
        guard let snapshot else { return }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let search = try? Inspection(query: term.isEmpty ? nil : term)
        matches = search?.matches(in: snapshot.controls) ?? []
        selection = matches.indices.first
    }

    private func refresh() {
        searching = true
        snapshot = nil
        matches = []
        selection = nil
        error = nil
        model.readControls { result in
            guard model.showingFind, let image = model.state.image else { return }
            do {
                snapshot = Snapshot(controls: try result.get(), image: image, points: model.state.points)
                filter()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
