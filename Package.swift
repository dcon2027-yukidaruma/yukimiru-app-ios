// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Yukimiru",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [.library(name: "YukimiruCore", targets: ["YukimiruCore"])],
    targets: [
        .target(name: "YukimiruCore"),
        .testTarget(name: "YukimiruCoreTests", dependencies: ["YukimiruCore"]),
        .testTarget(name: "YukimiruIntegrationTests", dependencies: ["YukimiruCore"]),
    ]
)
