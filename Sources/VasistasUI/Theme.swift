import SwiftUI

/// Black paper, white ink, and one spectrum kept for the moments an agent is at work.
public enum Theme {
    public static let paper = Color.black
    public static let ink = Color.white
    public static let muted = Color(white: 0.62)
    public static let faint = Color(white: 0.40)
    public static let panel = Color(white: 0.065)
    public static let raised = Color(white: 0.12)
    public static let rule = Color(white: 0.15)
    public static let good = Color(red: 0.38, green: 0.93, blue: 0.62)
    public static let bad = Color(red: 1.0, green: 0.42, blue: 0.42)

    public static let spectrum: [Color] = [
        Color(red: 1.00, green: 0.82, blue: 0.36), Color(red: 1.00, green: 0.47, blue: 0.32),
        Color(red: 0.98, green: 0.34, blue: 0.66), Color(red: 0.66, green: 0.45, blue: 1.00),
        Color(red: 0.35, green: 0.62, blue: 1.00), Color(red: 0.30, green: 0.90, blue: 0.86)
    ]

    public static func ring(_ angle: Double = 0) -> AngularGradient {
        AngularGradient(colors: spectrum + [spectrum[0]], center: .center, angle: .degrees(angle))
    }
}

/// A headline said twice as quietly the second time.
public struct Headline: View {
    let first: String
    let second: String
    let size: CGFloat
    let alignment: HorizontalAlignment

    public init(_ first: String, _ second: String, size: CGFloat = 26, alignment: HorizontalAlignment = .leading) {
        self.first = first
        self.second = second
        self.size = size
        self.alignment = alignment
    }

    public var body: some View {
        VStack(alignment: alignment, spacing: size * 0.04) {
            Text(first).foregroundStyle(Theme.ink)
            Text(second).foregroundStyle(Theme.muted)
        }
        .font(.system(size: size, weight: .medium))
        .tracking(-size * 0.04)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}
