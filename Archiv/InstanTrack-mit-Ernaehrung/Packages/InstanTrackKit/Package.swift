// swift-tools-version: 6.0
import PackageDescription

/// InstanTrackKit holds everything that is pure domain logic:
/// models, deterministic engines (history, progression, conversion,
/// recommendation, nutrition), the seeded exercise library and the
/// small value types shared between the app and its widget extension.
/// It has no UI and no network code, so it can be tested with `swift test`.
let package = Package(
    name: "InstanTrackKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "InstanTrackKit", targets: ["InstanTrackKit"])
    ],
    targets: [
        .target(
            name: "InstanTrackKit",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "InstanTrackKitTests",
            dependencies: ["InstanTrackKit"]
        )
    ]
)
