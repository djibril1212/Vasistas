import SwiftUI
import VasistasUI

/// A made-up app on a made-up phone, so that no picture ever shows a real one.
struct DemoPhone: View {
    private let items: [(String, String, Bool)] = [
        ("Oat milk", "2 cartons", true), ("Sourdough", "from the corner bakery", true),
        ("Tomatoes", "the small ones", false), ("Basil", "one pot", false),
        ("Lemons", "4", false), ("Coffee beans", "250 g", false)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("9:41").font(.system(size: 17, weight: .semibold))
                Spacer()
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
            }
            .font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 30).padding(.top, 20)

            Text("Saturday\nmarket").font(.system(size: 46, weight: .bold)).tracking(-1.6)
                .padding(.horizontal, 24).padding(.top, 38)
            Text("2 of 6 in the basket").font(.system(size: 16)).foregroundStyle(.secondary)
                .padding(.horizontal, 24).padding(.top, 8)

            VStack(spacing: 10) {
                ForEach(items, id: \.0) { name, detail, done in
                    HStack(spacing: 14) {
                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 24))
                            .foregroundStyle(done ? Color(red: 0.16, green: 0.62, blue: 0.40) : Color(white: 0.72))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).font(.system(size: 18, weight: .medium)).strikethrough(done)
                            Text(detail).font(.system(size: 14)).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16).frame(height: 64)
                    .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .padding(.horizontal, 16).padding(.top, 26)

            Spacer()
            Text("Add item").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(.black, in: Capsule())
                .padding(.horizontal, 24).padding(.bottom, 44)
        }
        .frame(width: 402, height: 874)
        .background(Color(red: 0.955, green: 0.945, blue: 0.925))
        .foregroundStyle(.black)
        .environment(\.colorScheme, .light)
    }
}
