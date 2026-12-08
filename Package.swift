// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AnimeBurnsCleanupTool",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AnimeBurnsCleanupTool", targets: ["AnimeBurnsCleanupTool"]),
        .executable(name: "anime-burns-cleanup-tool", targets: ["AnimeBurnsCleanupToolCLI"]),
        .library(name: "BurnCore", targets: ["BurnCore"]),
        .library(name: "BurnProcessing", targets: ["BurnProcessing"]),
        .library(name: "BurnMedia", targets: ["BurnMedia"]),
        .library(name: "BurnPlayback", targets: ["BurnPlayback"])
    ],
    targets: [
        .target(name: "BurnCore"),
        .target(name: "BurnProcessing", dependencies: ["BurnCore"], resources: [.copy("Resources/Bilateral.metal")]),
        .target(name: "BurnMedia", dependencies: ["BurnCore"]),
        .target(name: "BurnPlayback", linkerSettings: [.linkedFramework("AVKit")]),
        .executableTarget(name: "AnimeBurnsCleanupTool", dependencies: ["BurnCore", "BurnProcessing", "BurnMedia", "BurnPlayback"]),
        .executableTarget(name: "AnimeBurnsCleanupToolCLI", dependencies: ["BurnCore", "BurnProcessing", "BurnMedia"]),
        .testTarget(name: "AnimeBurnsCleanupToolTests", dependencies: ["BurnCore", "BurnProcessing", "BurnMedia", "BurnPlayback"])
    ],
    swiftLanguageModes: [.v5]
)
