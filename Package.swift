// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OldHand",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "OldHandCore", resources: [.copy("Web")]),
        .executableTarget(name: "OldHand", dependencies: ["OldHandCore"]),
        .testTarget(name: "OldHandCoreTests", dependencies: ["OldHandCore"]),
    ]
)
