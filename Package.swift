// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MiloCat",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "CatCore"),
        .executableTarget(name: "MiloCat", dependencies: ["CatCore"]),
        .testTarget(name: "CatCoreTests", dependencies: ["CatCore"]),
    ]
)
