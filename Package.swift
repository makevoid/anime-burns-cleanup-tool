// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BurnInspector",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BurnCore", targets: ["BurnCore"]),
        .library(name: "BurnProcessing", targets: ["BurnProcessing"]),
    ],
    targets: [
        .target(name: "BurnCore"),
        .target(name: "BurnProcessing", dependencies: ["BurnCore"], resources: [.copy("Resources/Bilateral.metal")]),
    ],
    swiftLanguageModes: [.v5]
)
