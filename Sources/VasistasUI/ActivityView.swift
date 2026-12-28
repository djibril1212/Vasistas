import SwiftUI
import VasistasKit

struct ActivityRow: View {
    let item: Activity
    let now: Date

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.failed ? "exclamationmark" : item.kind.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(item.failed ? Theme.bad : Theme.ink)
                .frame(width: 24, height: 24)
                .background(Theme.raised, in: Circle())
            Text(item.title).lineLimit(1)
            Spacer(minLength: 6)
            Text(age).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.failed ? "Failed: \(item.title), \(age)" : "\(item.title), \(age)")
    }

    private var age: String {
        let seconds = max(0, Int(now.timeIntervalSince(item.date)))
        if seconds < 5 { return "now" }
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        if seconds < 86400 { return "\(seconds / 3600)h" }
        return "\(seconds / 86400)d"
    }
}

extension Activity.Kind {
    var symbol: String {
        switch self {
        case .look: return "eye"
        case .tap: return "hand.tap"
        case .swipe: return "hand.draw"
        case .type: return "keyboard"
        case .home: return "house"
        case .open: return "square.grid.2x2"
        case .apps: return "list.bullet"
        case .clipboard: return "doc.on.clipboard"
        case .search: return "magnifyingglass"
        case .wait: return "hourglass"
        case .gesture: return "hand.point.up.left"
        case .zoom: return "plus.magnifyingglass"
        case .rotate: return "rotate.right"
        case .button: return "button.programmable"
        case .link: return "link"
        case .close: return "xmark.app"
        case .voice: return "mic"
        case .read: return "text.viewfinder"
        }
    }
}

/// Everything agents did lately. What they typed or copied is never kept.
struct ActivityView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Group {
            if model.state.activities.isEmpty {
                ContentUnavailableView("No activity yet", systemImage: "waveform",
                                       description: Text("What agents do on your iPhone shows up here."))
            } else {
                List(model.state.activities.reversed()) { item in
                    HStack {
                        ActivityRow(item: item, now: model.state.now)
                        Text(item.date, format: .dateTime.hour().minute().second())
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .frame(width: 70, alignment: .trailing)
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.paper)
        .navigationTitle("Activity")
        .toolbar {
            Button(action: model.clearHistory) { Label("Clear Activity", systemImage: "trash") }
                .disabled(model.state.activities.isEmpty)
                .help("Clear Activity (⇧⌘K)")
        }
    }
}
