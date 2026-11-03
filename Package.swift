// swift-tools-version: 6.0
import PackageDescription

let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "RedInk",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(name: "RedInk", targets: ["RedInk"]),
    ],
    targets: [
        // Foundation-only: gradeable, testable and runnable without a device.
        .target(name: "RedInkCore", swiftSettings: v5),

        // The SwiftUI app.
        .target(
            name: "RedInk",
            dependencies: ["RedInkCore"],
            resources: [
                .copy("Content/demo_paper.json")
            ],
            swiftSettings: v5
        ),

        // Host-side marking corpus runner. Not a product, so the iOS build
        // never compiles it: `swift run --scratch-path .build-host EngineCheck`.
        .executableTarget(
            name: "EngineCheck",
            dependencies: ["RedInkCore"],
            swiftSettings: v5
        ),
    ]
)
