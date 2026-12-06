// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LockCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "LockCore",
            targets: ["LockCore"]
        )
    ],
    targets: [
        .target(
            name: "LockCore"
        ),
        .testTarget(
            name: "LockCoreTests",
            dependencies: ["LockCore"]
        )
    ]
)
