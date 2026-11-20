// swift-tools-version: 6.0
// TrafficEngine: the traffic simulation of Traffic Simulation, without any UI, so that it can be
// unit-tested on its own with `swift test` (grid, road network, car-following model, junctions,
// congestion-aware routing).
// GameCore: the rules of the game on top of it (map, buildings, road drawing with a stock of
// road tiles, eraser, camera), also without UI.
import PackageDescription

let package = Package(
    name: "TrafficEngine",
    platforms: [
        .iOS("26.0"),
        // macOS only lets `swift test` run the unit tests on the Codemagic Mac, without a
        // simulator. The app itself is iOS and iPadOS only.
        .macOS("15.0"),
    ],
    products: [
        .library(name: "TrafficEngine", targets: ["TrafficEngine"]),
        .library(name: "GameCore", targets: ["GameCore"]),
    ],
    targets: [
        .target(name: "TrafficEngine"),
        .target(name: "GameCore", dependencies: ["TrafficEngine"]),
        .testTarget(
            name: "TrafficEngineTests",
            dependencies: ["TrafficEngine"]
        ),
        .testTarget(
            name: "GameCoreTests",
            dependencies: ["GameCore", "TrafficEngine"]
        ),
    ]
)
