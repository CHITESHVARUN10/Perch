// swift-tools-version: 6.0
import PackageDescription

/// Smaller code, which also means less to load. Nothing here is slow enough to miss the speed.
let small: [SwiftSetting] = [.unsafeFlags(["-Osize"], .when(configuration: .release))]

let package = Package(
    name: "Perch",
    platforms: [.macOS("26.0")],
    products: [.executable(name: "Perch", targets: ["Perch"])],
    targets: [
        .target(
            name: "CPrivate",
            // Media.m loads its frameworks itself, so naming them mustn't link them.
            cSettings: [.unsafeFlags(["-fno-autolink", "-fobjc-arc"])],
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .target(name: "DisplayKit", dependencies: ["CPrivate"], swiftSettings: small),
        .target(name: "LauncherKit", swiftSettings: small),
        .target(name: "WindowKit", swiftSettings: small),
        .executableTarget(name: "Perch", dependencies: ["CPrivate", "DisplayKit", "LauncherKit", "WindowKit"],
                          swiftSettings: small),
        .testTarget(name: "DisplayKitTests", dependencies: ["DisplayKit"]),
        .testTarget(name: "LauncherKitTests", dependencies: ["LauncherKit"]),
        .testTarget(name: "WindowKitTests", dependencies: ["WindowKit"]),
    ]
)
