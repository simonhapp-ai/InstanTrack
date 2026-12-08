// swift-tools-version: 6.0
import PackageDescription

/// InstanTrackKit holds everything that is pure domain logic: nutrition models and math,
/// the bundled food library, the German text parser, goals, the diary streak and the
/// friends' flames. No UI, no network – testable with `swift test`.
let package = Package(
    name: "InstanTrackKit",
    defaultLocalization: "de",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "InstanTrackKit", targets: ["InstanTrackKit"])
    ],
    targets: [
        .target(name: "InstanTrackKit", resources: [.process("Resources")]),
        .testTarget(name: "InstanTrackKitTests", dependencies: ["InstanTrackKit"])
    ]
)
