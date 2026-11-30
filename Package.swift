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
    ],
    targets: [
        .target(name: "ControlAppKit"),
        .target(
            name: "ControlAppUI",
            dependencies: ["ControlAppKit"]
        ),
        .executableTarget(
            name: "ControlApp",
            dependencies: ["ControlAppKit", "ControlAppUI"]
        ),
        .executableTarget(
            name: "SnapshotTool",
            dependencies: ["ControlAppKit", "ControlAppUI"]
        ),
        .testTarget(
            name: "ControlAppKitTests",
            dependencies: ["ControlAppKit"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
