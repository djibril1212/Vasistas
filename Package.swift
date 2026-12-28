// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Vasistas",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "vasistas", targets: ["vasistas"])],
    targets: [
        .target(name: "VasistasKit"),
        .target(name: "VasistasUI", dependencies: ["VasistasKit"]),
        .executableTarget(name: "vasistas", dependencies: ["VasistasKit", "VasistasUI"]),
        // Draws the icon and the pictures of the README from the real views.
        .executableTarget(name: "vasistas-art", dependencies: ["VasistasKit", "VasistasUI"]),
        .testTarget(name: "VasistasKitTests", dependencies: ["VasistasKit", "VasistasUI"])
    ]
)
