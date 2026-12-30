import AppKit
import SwiftUI

// Liquid Glass comes from the system on macOS 26 and later. Earlier versions, and
// Xcode releases that don't know it, get the standard materials instead.
extension View {
    /// Glass for controls that float above content. Content itself never sits on glass.
    @ViewBuilder func glassSurface(in shape: some InsettableShape, tint: Color? = nil) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            glassEffect(.regular.tint(tint), in: shape)
        } else {
            materialSurface(in: shape, tint: tint)
        }
        #else
        materialSurface(in: shape, tint: tint)
        #endif
    }

    private func materialSurface(in shape: some InsettableShape, tint: Color?) -> some View {
        background(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.regularMaterial), in: shape)
            .overlay(shape.strokeBorder(.separator))
    }

    /// The one main action of a page.
    @ViewBuilder func mainButton() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) }
        #else
        buttonStyle(.borderedProminent)
        #endif
    }
}

/// Lets neighbouring pieces of glass share their light and blend.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else { content }
        #else
        content
        #endif
    }
}

/// Splits toolbar buttons into separate pieces of glass where the system draws them that way.
struct ToolbarGap: ToolbarContent {
    var body: some ToolbarContent {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { ToolbarSpacer(.fixed, placement: .primaryAction) }
        #else
        ToolbarItem(placement: .primaryAction) { EmptyView() }
        #endif
    }
}

/// A round symbol button for a floating bar. Only the hovered one shows its shape.
struct BarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 16, weight: .medium))
            .frame(width: 38, height: 38)
            .background(.primary.opacity(configuration.isPressed ? 0.18 : hovered && enabled ? 0.09 : 0), in: Circle())
            .contentShape(Circle())
            .opacity(enabled ? 1 : 0.35)
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.15), value: hovered)
    }
}

/// The colours of the phone's screen, spread softly behind it, so the glass has light to bend.
struct Ambience: View {
    let image: NSImage?
    @Environment(\.accessibilityReduceTransparency) private var plain
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if let image, !plain {
                GeometryReader { area in
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.low)
                        .scaledToFill()
                        .frame(width: area.size.width, height: area.size.height)
                        .blur(radius: 90, opaque: true)
                        .saturation(1.8)
                        .opacity(scheme == .dark ? 0.08 : 0.5)
                }
                .clipped()
            }
        }
        .accessibilityHidden(true)
    }
}

/// Removes the band behind the toolbar while its page is shown. Hiding the toolbar background
/// from SwiftUI leaves the band in place over content that doesn't scroll.
struct ClearTitleBar: NSViewRepresentable {
    final class Probe: NSView {
        private weak var changed: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            changed = window
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
        }

        override func viewWillMove(toWindow next: NSWindow?) {
            super.viewWillMove(toWindow: next)
            guard next == nil, let changed else { return }
            changed.titlebarAppearsTransparent = false
            changed.titlebarSeparatorStyle = .automatic
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}
