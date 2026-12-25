// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Backshift",
    platforms: [.macOS(.v14)],
    targets: [
        // Layout tables, conversion and decisions. No windows, no events, fully unit tested.
        .target(name: "BackshiftCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        // The menu bar app.
        .executableTarget(
            name: "Backshift",
            dependencies: ["BackshiftCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Types on a real keyboard event stream into real apps and checks what they contain.
        .executableTarget(
            name: "backshift-e2e",
            dependencies: ["BackshiftCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "BackshiftCoreTests",
            dependencies: ["BackshiftCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
