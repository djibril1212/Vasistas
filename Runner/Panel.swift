import SwiftUI
import UIKit

/// The same access switch is available both during a test and from the Home Screen.
final class Panel: NSObject {
    private let window: UIWindow

    static var stopped: Bool {
        get { UserDefaults.standard.bool(forKey: "stopped") }
        set { UserDefaults.standard.set(newValue, forKey: "stopped") }
    }

    init(online: Bool = true, scene: UIWindowScene? = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first) {
        window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: UIScreen.main.bounds)
        super.init()
        let controller = UIHostingController(rootView: AccessView(online: online))
        controller.view.backgroundColor = .black
        window.overrideUserInterfaceStyle = .dark
        window.windowLevel = .alert + 1
        window.rootViewController = controller
        window.makeKeyAndVisible()
    }
}

private struct AccessView: View {
    let online: Bool
    @State private var blocked = Panel.stopped
    // The test bundle and the Home Screen host share the same loose PNG.
    private static let mark = Bundle.main.url(forResource: "VasistasMark", withExtension: "png")
        .flatMap { UIImage(contentsOfFile: $0.path) }
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize

    private var status: LocalizedStringKey {
        blocked ? "Blocked" : online ? "Connected" : "Offline"
    }

    private var tint: Color {
        blocked ? .orange : online ? Color(red: 0.38, green: 0.93, blue: 0.62) : .secondary
    }

    private var title: LocalizedStringKey {
        blocked ? "Access blocked." : online ? "Your Mac can see this iPhone." : "No active session."
    }

    private var detail: LocalizedStringKey {
        if blocked {
            return "Your Mac cannot see or control this iPhone. The block stays in place across sessions."
        }
        if online {
            return "Agents on your Mac can read the screen, tap and type. You can stop them here at any time."
        }
        return "Start a session on your Mac to connect. Opening Vasistas here never starts remote access."
    }

    var body: some View {
        GeometryReader { area in
            ScrollView {
                VStack(spacing: 0) {
                    header
                    Spacer(minLength: 36)
                    if verticalSize != .compact && !typeSize.isAccessibilitySize {
                        connection
                            .frame(height: 154)
                            .padding(.bottom, 40)
                            .accessibilityHidden(true)
                    }
                    Text(title)
                        .font(.system(.largeTitle, weight: .semibold))
                        .tracking(-0.9)
                        .accessibilityAddTraits(.isHeader)
                        .frame(maxWidth: 310)
                    Text(detail)
                        .font(.body)
                        .foregroundStyle(Color(white: 0.7))
                        .lineSpacing(3)
                        .frame(maxWidth: 340)
                        .padding(.top, 16)
                    Spacer(minLength: 40)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480, minHeight: area.size.height)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            action
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(.black)
        }
        .background(Color.black.ignoresSafeArea())
    }

    private var header: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if let mark = Self.mark {
                Image(uiImage: mark)
                    .resizable().frame(width: 38, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .accessibilityHidden(true)
            }
            Text(verbatim: "Vasistas").font(.headline)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
            HStack(spacing: 7) {
                Circle().fill(tint).frame(width: 8, height: 8)
                Text(status).font(.subheadline.weight(.medium))
            }
            .foregroundStyle(tint)
            .padding(.vertical, 7).padding(.horizontal, 12)
            .background(tint.opacity(0.12), in: Capsule())
            .accessibilityIdentifier("access.status")
        }
        .padding(.top, 20)
        .padding(.bottom, 18)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var connection: some View {
        let active = online && !blocked
        return HStack(spacing: 14) {
            Image(systemName: "laptopcomputer")
                .font(.system(size: 66, weight: .light))
            if active {
                HStack(spacing: 7) {
                    ForEach([Color.orange, .pink, .purple, .blue, .mint], id: \.self) { color in
                        Circle().fill(color).frame(width: 6, height: 6)
                    }
                }
            } else {
                Image(systemName: blocked ? "lock.fill" : "ellipsis")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(tint).frame(width: 58)
            }
            Image(systemName: "iphone")
                .font(.system(size: 54, weight: .light))
        }
        .foregroundStyle(.white.opacity(active ? 1 : 0.72))
        .background {
            RadialGradient(colors: [tint.opacity(active ? 0.18 : 0.10), .clear],
                           center: .center, startRadius: 0, endRadius: 148)
                .frame(width: 300, height: 300)
        }
    }

    private var action: some View {
        Button {
            Panel.stopped.toggle()
            blocked = Panel.stopped
            UIAccessibility.post(notification: .announcement, argument: blocked
                ? String(localized: "Access blocked.") : String(localized: "Access allowed."))
        } label: {
            Label(blocked ? LocalizedStringKey("Allow again") : "Stop access", systemImage: blocked ? "lock.open" : "lock")
                .font(.headline)
                .multilineTextAlignment(.center)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(blocked ? .white : .black)
                .background(blocked ? Color(white: 0.16) : .white, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 480)
        .accessibilityIdentifier("access.toggle")
    }
}
