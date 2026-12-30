import SwiftUI

/// A place on the screen that was just touched.
public struct Ripple: Identifiable, Equatable {
    public let id: UUID
    /// In points of the phone's screen.
    public let point: CGPoint
    public let byAgent: Bool

    public init(id: UUID = UUID(), point: CGPoint, byAgent: Bool) {
        self.id = id
        self.point = point
        self.byAgent = byAgent
    }
}

private struct RippleView: View {
    let byAgent: Bool
    let animated: Bool
    @State private var spread = false

    var body: some View {
        Circle()
            .strokeBorder(byAgent ? AnyShapeStyle(Theme.ring()) : AnyShapeStyle(Theme.ink), lineWidth: byAgent ? 4 : 2)
            .background(Circle().fill(.white.opacity(0.22)))
            .frame(width: 44, height: 44)
            .scaleEffect(animated ? (spread ? 1.5 : 0.4) : 1)
            .opacity(animated && spread ? 0 : 1)
            .shadow(color: .black.opacity(0.35), radius: 4)
            .onAppear { if animated { withAnimation(.easeOut(duration: 0.8)) { spread = true } } }
            .allowsHitTesting(false)
    }
}

/// The phone: its picture in a thin dark body, ringed with light while an agent works on it.
public struct PhoneFrame<Gestures: Gesture>: View {
    let image: NSImage?
    let points: CGSize
    let ripples: [Ripple]
    let working: Bool
    let dimmed: Bool
    let animated: Bool
    var highlight: CGRect? = nil
    let gesture: (CGFloat) -> Gestures

    public var body: some View {
        GeometryReader { proxy in
            let bezel: CGFloat = 9
            let scale = max(0.05, min((proxy.size.width - bezel * 2) / points.width,
                                      (proxy.size.height - bezel * 2) / points.height))
            let screen = CGSize(width: points.width * scale, height: points.height * scale)
            let corner = min(screen.width, screen.height) * 0.135
            let outer = RoundedRectangle(cornerRadius: corner + bezel, style: .continuous)

            ZStack {
                outer.fill(Color(white: 0.085))
                    .shadow(color: .black.opacity(working ? 0.10 : 0.30), radius: 24, y: 12)
                outer.strokeBorder(LinearGradient(colors: [Color(white: 0.42), Color(white: 0.16), Color(white: 0.30)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
                ZStack {
                    Color.black
                    if let image {
                        Image(nsImage: image).resizable().interpolation(.high)
                            .gesture(gesture(scale))
                    } else {
                        Mark(size: screen.width * 0.22).opacity(0.9)
                    }
                    if let highlight {
                        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
                        shape.fill(Color.accentColor.opacity(0.22))
                            .overlay(shape.strokeBorder(.white.opacity(0.85), lineWidth: 4.5))
                            .overlay(shape.strokeBorder(Color.accentColor, lineWidth: 2.5))
                            .frame(width: max(14, highlight.width * scale + 6),
                                   height: max(14, highlight.height * scale + 6))
                            .position(x: highlight.midX * scale, y: highlight.midY * scale)
                            .allowsHitTesting(false)
                    }
                    ForEach(ripples) { ripple in
                        RippleView(byAgent: ripple.byAgent, animated: animated)
                            .scaleEffect(max(0.7, scale))
                            .position(x: ripple.point.x * scale, y: ripple.point.y * scale)
                    }
                }
                .frame(width: screen.width, height: screen.height)
                .opacity(dimmed ? 0.45 : 1)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            }
            .frame(width: screen.width + bezel * 2, height: screen.height + bezel * 2)
            .background {
                outer.stroke(Theme.ring(-40), lineWidth: 10)
                    .blur(radius: 22)
                    .opacity(working ? 0.9 : 0)
                    .animation(.easeInOut(duration: 0.6), value: working)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}
