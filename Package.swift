// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Vasistas",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "vasistas", targets: ["vasistas"])],
    targets: [
        .target(name: "VasistasKit"),
        .executableTarget(name: "vasistas", dependencies: ["VasistasKit"]),
        .testTarget(name: "VasistasKitTests", dependencies: ["VasistasKit"])
    ]
)
