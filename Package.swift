// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ControlPlane",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "ControlPlaneKit", targets: ["ControlPlaneKit"]),
        .executable(name: "ControlPlaneApp", targets: ["ControlPlaneApp"]),
    ],
    targets: [
        .target(name: "ControlPlaneKit"),
        .executableTarget(
            name: "ControlPlaneApp",
            dependencies: ["ControlPlaneKit"]
        ),
        .testTarget(
            name: "ControlPlaneKitTests",
            dependencies: ["ControlPlaneKit"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
