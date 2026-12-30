// swift-tools-version: 5.9
import PackageDescription

// SwiftPM records the minimum macOS as the SDK of the program too. macOS then takes it for an
// app of that time and draws its windows in the old style. Say what it is really built with.
#if compiler(>=6.2)
let modern: [LinkerSetting] = [.unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "macos",
                                             "-Xlinker", "14.0", "-Xlinker", "26.0"])]
#else
let modern: [LinkerSetting] = []
#endif

let package = Package(
    name: "Vasistas",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "vasistas", targets: ["vasistas"])],
    targets: [
        .target(name: "VasistasKit"),
        .target(name: "VasistasUI", dependencies: ["VasistasKit"]),
        .executableTarget(name: "vasistas", dependencies: ["VasistasKit", "VasistasUI"],
                          linkerSettings: modern),
        // Draws the icon and the pictures of the README from the real views.
        .executableTarget(name: "vasistas-art", dependencies: ["VasistasKit", "VasistasUI"],
                          linkerSettings: modern),
        .testTarget(name: "VasistasKitTests", dependencies: ["VasistasKit", "VasistasUI"])
    ]
)
