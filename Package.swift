// swift-tools-version: 6.0
import PackageDescription

let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "RedInk",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "RedInk", targets: ["RedInk"]),
        .library(name: "RedInkCore", targets: ["RedInkCore"]),
        .library(name: "RedInkDesk", targets: ["RedInkDesk"]),
        .library(name: "RedInkImport", targets: ["RedInkImport"]),
        .library(name: "RedInkAI", targets: ["RedInkAI"]),
    ],
    targets: [
        // Foundation-only: gradeable, testable and runnable without a device.
        .target(name: "RedInkCore", swiftSettings: v5),

        // The desk: which files the app reads and writes, and how a paper becomes
        // a saved mark. No UIKit, so this too runs on the host. The bundled demo
        // paper ships inside this target's resource bundle.
        .target(
            name: "RedInkDesk",
            dependencies: ["RedInkCore"],
            resources: [
                .copy("Content/demo_paper.json"),
                .copy("Content/9700-41-mj-2022.json"),
                .copy("Content/9700-41-mj-2022-qp.pdf"),
                .copy("Content/9700-41-mj-2023.json"),
                .copy("Content/9700-41-mj-2023-qp.pdf"),
                .copy("Content/9700-41-mj-2024.json"),
                .copy("Content/9700-41-mj-2024-qp.pdf"),
                .copy("Content/9700-41-on-2022.json"),
                .copy("Content/9700-41-on-2022-qp.pdf"),
                .copy("Content/9700-41-on-2023.json"),
                .copy("Content/9700-41-on-2023-qp.pdf"),
            ],
            swiftSettings: v5
        ),

        // The importer: Cambridge's printed layout turned back into a paper.
        // Foundation-only, so the grammar is graded on this machine against real
        // PDFs before any of it reaches the phone.
        .target(
            name: "RedInkImport",
            dependencies: ["RedInkCore"],
            swiftSettings: v5
        ),

        // On-device AI inference for answer feedback (P4)
        // Foundation + MLX Swift (iOS only)
        .target(
            name: "RedInkAI",
            dependencies: ["RedInkCore"],
            swiftSettings: v5
        ),

        // The SwiftUI app.
        .target(
            name: "RedInk",
            dependencies: ["RedInkCore", "RedInkDesk", "RedInkImport", "RedInkAI"],
            swiftSettings: v5
        ),

        // Host-side marking corpus runner. Not a product, so the iOS build
        // never compiles it: `swift run --scratch-path .build-host EngineCheck`.
        .executableTarget(
            name: "EngineCheck",
            dependencies: ["RedInkCore"],
            swiftSettings: v5
        ),

        // Host-side runner for the persistence layer: papers in, marks out, and
        // what survives closing the app.
        .executableTarget(
            name: "DeskCheck",
            dependencies: ["RedInkCore", "RedInkDesk"],
            swiftSettings: v5
        ),

        // Host-side runner for the importer's grammar. The Cambridge PDFs stay
        // outside the tree, so the real-file half of this only runs where the
        // fixtures have been downloaded.
        .executableTarget(
            name: "ImportCheck",
            dependencies: ["RedInkCore", "RedInkImport"],
            swiftSettings: v5
        ),

        // One-shot builder: real Cambridge PDFs in, bundled WrittenPaper JSONs
        // out. Runs only on the host; its output is committed to Content/.
        .executableTarget(
            name: "PaperBuild",
            dependencies: ["RedInkCore", "RedInkImport"],
            swiftSettings: v5
        ),
    ]
)
