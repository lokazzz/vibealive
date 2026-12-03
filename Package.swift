// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "VibeAlive",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "VibeAliveCore"),
        .executableTarget(
            name: "VibeAlive",
            dependencies: ["VibeAliveCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "VibeAliveCoreTests", dependencies: ["VibeAliveCore"]),
    ]
)
