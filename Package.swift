// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ControlApp",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "ControlAppKit", targets: ["ControlAppKit"]),
        .library(name: "ControlAppUI", targets: ["ControlAppUI"]),
        .executable(name: "ControlApp", targets: ["ControlApp"]),
        .executable(name: "SnapshotTool", targets: ["SnapshotTool"]),
        .executable(name: "ReleaseTool", targets: ["ReleaseTool"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .target(name: "ControlAppKit"),
        .target(
            name: "ControlAppUI",
            dependencies: ["ControlAppKit"]
        ),
        .executableTarget(
            name: "ControlApp",
            dependencies: [
                "ControlAppKit",
                "ControlAppUI",
                .product(name: "Sparkle", package: "Sparkle"),
            ]
        ),
        .executableTarget(
            name: "SnapshotTool",
            dependencies: ["ControlAppKit", "ControlAppUI"]
        ),
        .executableTarget(
            name: "ReleaseTool",
            dependencies: ["ControlAppKit"]
        ),
        .testTarget(
            name: "ControlAppKitTests",
            dependencies: ["ControlAppKit"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
