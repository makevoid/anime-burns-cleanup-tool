// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BurnInspector",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "BurnInspector", targets: ["BurnInspector"]),
        .executable(name: "burn-inspector", targets: ["BurnInspectorCLI"]),
        .library(name: "BurnCore", targets: ["BurnCore"]),
        .library(name: "BurnProcessing", targets: ["BurnProcessing"]),
        .library(name: "BurnMedia", targets: ["BurnMedia"]),
        .library(name: "BurnOllama", targets: ["BurnOllama"])
    ],
    targets: [
        .target(name: "BurnCore"),
        .target(name: "BurnProcessing", dependencies: ["BurnCore"], resources: [.copy("Resources/Bilateral.metal")]),
        .target(name: "BurnMedia", dependencies: ["BurnCore"]),
        .target(name: "BurnOllama", dependencies: ["BurnCore"]),
        .target(name: "BurnPlayback", linkerSettings: [.linkedFramework("AVKit")]),
        .executableTarget(name: "BurnInspector", dependencies: ["BurnCore", "BurnProcessing", "BurnMedia", "BurnOllama", "BurnPlayback"]),
        .executableTarget(name: "BurnInspectorCLI", dependencies: ["BurnCore", "BurnProcessing", "BurnMedia"]),
        .testTarget(name: "BurnInspectorTests", dependencies: ["BurnCore", "BurnProcessing", "BurnMedia", "BurnOllama", "BurnPlayback"])
    ],
    swiftLanguageModes: [.v5]
)
