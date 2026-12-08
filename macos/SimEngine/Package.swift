// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SimEngine",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "fulofilo-sim", targets: ["fulofilo-sim"]),
        .library(name: "SimEngineCore", targets: ["SimEngineCore"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "SimEngineCore",
            dependencies: [],
            path: "Sources/SimEngineCore"
        ),
        .executableTarget(
            name: "fulofilo-sim",
            dependencies: ["SimEngineCore"],
            path: "Sources/fulofilo-sim"
        ),
        .testTarget(
            name: "SimEngineTests",
            dependencies: ["SimEngineCore"],
            path: "Tests/SimEngineTests"
        )
    ]
)
