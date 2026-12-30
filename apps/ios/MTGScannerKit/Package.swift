// swift-tools-version: 6.1

import Foundation
import PackageDescription

// A clean checkout does not require the optional locally staged decoder.
let turboJPEGPath = ".offline-assets/TurboJPEG.xcframework"
let packageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let hasOfflineDecoder = FileManager.default.fileExists(
    atPath: packageDirectory.appendingPathComponent(turboJPEGPath + "/Info.plist").path
)
let offlineDecoderTargets: [Target] = hasOfflineDecoder ? [
    .binaryTarget(name: "TurboJPEG", path: turboJPEGPath),
    .target(name: "SharedJPEG", dependencies: ["TurboJPEG"], publicHeadersPath: "include")
] : []

let package = Package(
    name: "MTGScannerKit",
    platforms: [
        .iOS(.v18)
    ],
    products: [
        .library(
            name: "MTGScannerKit",
            targets: ["MTGScannerKit"]
        ),
        .library(
            name: "MTGScannerFixtures",
            targets: ["MTGScannerFixtures"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/nalexn/ViewInspector", exact: "0.10.5")
    ],
    targets: [
        .target(
            name: "MTGScannerKit",
            dependencies: hasOfflineDecoder ? ["SharedJPEG"] : [],
            path: "Sources/MTGScannerKit",
            resources: [
                .process("Resources")
            ]
        ),
        .target(
            name: "MTGScannerFixtures",
            dependencies: ["MTGScannerKit"],
            path: "Sources/MTGScannerFixtures",
            resources: [
                .process("Resources/FixtureFrames")
            ]
        ),
        .testTarget(
            name: "MTGScannerKitTests",
            dependencies: [
                "MTGScannerKit", "MTGScannerFixtures",
                .product(name: "ViewInspector", package: "ViewInspector")
            ],
            path: "Tests/MTGScannerKitTests",
            resources: [
                .process("CropEvaluationFixtures")
            ]
        )
    ] + offlineDecoderTargets
)
