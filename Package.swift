// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LookAlive",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "LookAlive", targets: ["LookAlive"])
    ],
    targets: [
        // Pure, dependency-free logic. No camera, no UI, no networking.
        // Everything here is unit-testable in isolation.
        .target(
            name: "LookAliveCore"
        ),
        // The app: camera + Vision + SwiftUI menu-bar UI.
        .executableTarget(
            name: "LookAlive",
            dependencies: ["LookAliveCore"],
            swiftSettings: [
                // Ensure `#if DEBUG` reliably strips dev-only tools from release builds.
                .define("DEBUG", .when(configuration: .debug))
            ]
        )
    ]
)
