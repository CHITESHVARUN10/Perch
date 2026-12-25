// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Perch",
    platforms: [.macOS("26.0")],
    products: [.executable(name: "Perch", targets: ["Perch"])],
    targets: [
        .target(name: "CPrivate", linkerSettings: [.linkedFramework("IOKit")]),
        .target(name: "DisplayKit", dependencies: ["CPrivate"]),
        .target(name: "LauncherKit"),
        .target(name: "WindowKit"),
        .executableTarget(name: "Perch", dependencies: ["CPrivate", "DisplayKit", "LauncherKit", "WindowKit"]),
        .testTarget(name: "DisplayKitTests", dependencies: ["DisplayKit"]),
        .testTarget(name: "LauncherKitTests", dependencies: ["LauncherKit"]),
        .testTarget(name: "WindowKitTests", dependencies: ["WindowKit"]),
    ]
)
