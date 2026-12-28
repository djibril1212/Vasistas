import SwiftUI

/// The little window in a door: a white frame, light behind it, its sash tipped open towards you.
struct WindowGlyph: View {
    var body: some View {
        GeometryReader { proxy in
            let (w, h) = (proxy.size.width, proxy.size.height)
            let frame = w * 0.085
            let inner = CGSize(width: w - frame * 2, height: h - frame * 2)
            ZStack(alignment: .top) {
                arch(w, radius: w * 0.09).fill(.white)
                arch(inner.width, radius: w * 0.04)
                    .fill(LinearGradient(colors: Theme.spectrum, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: inner.width, height: inner.height)
                    .offset(y: frame)
                // The sash, hinged on the sill and leaning into the room.
                Sash(spread: w * 0.13)
                    .fill(LinearGradient(colors: [Color(white: 1), Color(white: 0.80)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(Sash(spread: w * 0.13).stroke(.black.opacity(0.10), lineWidth: max(0.5, w * 0.006)))
                    .frame(width: w, height: h * 0.44)
                    .shadow(color: .black.opacity(0.45), radius: w * 0.07, y: -w * 0.035)
                    .offset(y: h * 0.56)
                // Its pane of glass, and the latch.
                ZStack {
                    Sash(spread: w * 0.10).fill(Color(white: 0.10))
                    Sash(spread: w * 0.10)
                        // The light carries on through it.
                        .fill(LinearGradient(colors: Array(Theme.spectrum.suffix(3)), startPoint: .topLeading,
                                             endPoint: .bottomTrailing))
                        .opacity(0.88)
                    // The glint that says it is glass.
                    Sash(spread: w * 0.10)
                        .fill(LinearGradient(stops: [.init(color: .clear, location: 0.30),
                                                     .init(color: .white.opacity(0.45), location: 0.44),
                                                     .init(color: .clear, location: 0.58)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .frame(width: w - frame * 2.4, height: h * 0.29)
                .offset(y: h * 0.635)
                Capsule().fill(Color(white: 0.2))
                    .frame(width: w * 0.2, height: h * 0.028)
                    .offset(y: h * 0.584)
            }
            .frame(width: w, height: h)
        }
    }

    private func arch(_ width: CGFloat, radius: CGFloat) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: width / 2, bottomLeadingRadius: radius,
                               bottomTrailingRadius: radius, topTrailingRadius: width / 2, style: .circular)
    }
}

/// A rounded trapezoid, wider by `spread` on each side at the top than at the bottom.
private struct Sash: Shape {
    let spread: CGFloat

    func path(in rect: CGRect) -> Path {
        let corner = rect.width * 0.06
        let points = [CGPoint(x: rect.minX - spread * 0.5, y: rect.minY),
                      CGPoint(x: rect.maxX + spread * 0.5, y: rect.minY),
                      CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        for index in 1...4 {
            path.addArc(tangent1End: points[index % 4], tangent2End: points[(index + 1) % 4], radius: corner)
        }
        path.closeSubpath()
        return path
    }
}

/// The icon's square face, to be masked by whoever shows it.
public struct IconFace: View {
    public init() {}

    public var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.16), Color(white: 0.02)], startPoint: .top, endPoint: .bottom)
            GeometryReader { proxy in
                let side = proxy.size.width
                WindowGlyph()
                    .frame(width: side * 0.46, height: side * 0.62)
                    .position(x: side / 2, y: side / 2)
            }
        }
    }
}

/// The mark, as drawn in the app and on its pages.
public struct Mark: View {
    let size: CGFloat
    public init(size: CGFloat) { self.size = size }

    public var body: some View {
        IconFace()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: max(0.5, size * 0.006)))
    }
}

/// The Mac app icon, on the 1024 point grid.
public struct IconArt: View {
    public init() {}

    public var body: some View {
        Mark(size: 824)
            .shadow(color: .black.opacity(0.35), radius: 18, y: 12)
            .frame(width: 1024, height: 1024)
    }
}
