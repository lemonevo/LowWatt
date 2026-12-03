// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LowWatt",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "LowWatt",
            path: "Sources/LowWatt"
        )
    ]
)
