// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ControlPlane",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "ControlPlaneKit", targets: ["ControlPlaneKit"]),
        .library(name: "ControlPlaneUI", targets: ["ControlPlaneUI"]),
        .executable(name: "ControlPlaneApp", targets: ["ControlPlaneApp"]),
        .executable(name: "SnapshotTool", targets: ["SnapshotTool"]),
    ],
    targets: [
        .target(name: "ControlPlaneKit"),
        .target(
            name: "ControlPlaneUI",
            dependencies: ["ControlPlaneKit"]
        ),
        .executableTarget(
            name: "ControlPlaneApp",
            dependencies: ["ControlPlaneKit", "ControlPlaneUI"]
        ),
        .executableTarget(
            name: "SnapshotTool",
            dependencies: ["ControlPlaneKit", "ControlPlaneUI"]
        ),
        .testTarget(
            name: "ControlPlaneKitTests",
            dependencies: ["ControlPlaneKit"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
