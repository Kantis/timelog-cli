// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "timelog-cli",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TimelogCore"),
        .executableTarget(name: "timelog", dependencies: ["TimelogCore"]),
        .testTarget(name: "TimelogCoreTests", dependencies: ["TimelogCore"]),
    ]
)
